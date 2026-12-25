import json
from pathlib import Path

import librosa
import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfiltfilt

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SR = 44100
GAIN = {'charge_up': -5, 'takeoff': -4, 'landing': -3}
analysis = json.loads((HERE / 'analysis.json').read_text())
percussion, source_rate = sf.read(HERE / 'percussive_component.wav')
percussion = librosa.resample(percussion, orig_sr=source_rate, target_sr=SR)
sources = []


def fade(y, attack=.003, release=.035):
    y = y.copy()
    a, r = min(int(attack * SR), len(y)), min(int(release * SR), len(y))
    y[:a] *= np.sin(np.linspace(0, np.pi / 2, a)) ** 2
    y[-r:] *= np.cos(np.linspace(0, np.pi / 2, r)) ** 2
    return y


def sample(name, index, duration, low, high):
    source = analysis['candidates'][name][index]
    start = round(source['start_s'] * SR)
    # Filter with context, then slice, to avoid a filter-start transient.
    pad = int(.1 * SR)
    context = percussion[start - pad:start + round(duration * SR) + pad]
    filtered = sosfiltfilt(butter(3, [low, high], btype='bandpass', fs=SR, output='sos'), context)
    y = fade(filtered[pad:-pad])
    sources.append({'band': name, 'candidate': index, 'source_start_s': source['start_s'],
                    'duration_s': duration, 'filter_hz': [low, high]})
    return y / max(np.max(np.abs(y)), 1e-9)


def add(destination, sound, start, gain=1):
    offset = round(start * SR)
    length = min(len(sound), len(destination) - offset)
    destination[offset:offset + length] += sound[:length] * gain


def level(y, rms_db, peak_db):
    target_rms, ceiling = 10 ** (rms_db / 20), 10 ** (peak_db / 20)
    gain = min(target_rms / np.sqrt(np.mean(y * y)), ceiling / np.max(np.abs(y)))
    return y * gain


def metrics(y):
    return {'duration_s': round(len(y) / SR, 4),
            'rms_dbfs': round(float(20 * np.log10(np.sqrt(np.mean(y * y)) + 1e-12)), 2),
            'peak_dbfs': round(float(20 * np.log10(np.max(np.abs(y)) + 1e-12)), 2),
            'clipped_samples': int(np.sum(np.abs(y) >= 1))}


ghosts = [sample('body', i, .095, 230, 4400) for i in range(4)]
charge = np.zeros(round(1.5 * SR))
rng = np.random.default_rng(132)
spacing = analysis['beat']['seconds'] / 8
hit = 0
time = 0.0
while time < 1.45:
    progress = min(time / 1.35, 1)
    strength = (.16 + .84 * progress ** 1.2) * rng.uniform(.82, 1.0)
    add(charge, ghosts[hit % len(ghosts)], time, strength)
    time += spacing + rng.uniform(-.003, .003)
    hit += 1
charge = level(fade(charge, .06, .05), -23, -9)

takeoff = sample('body', 1, .20, 150, 6500)
takeoff = level(takeoff, -20, -7)
landing = sample('low', 2, .26, 38, 700)
contact = sample('body', 2, .09, 450, 4000)
add(landing, contact, 0, .12)
landing = level(fade(landing), -21, -7)
effects = {'charge_up': charge, 'takeoff': takeoff, 'landing': landing}

report = {'source_sha256': analysis['source_sha256'], 'sources': sources,
          'charge': {'duration_s': 1.5, 'hit_count': hit, 'nominal_hit_spacing_s': spacing,
                     'jitter_s': .003, 'seed': 132, 'pitch_shift': False,
                     'note': 'Dense unaccented roll; not phase-synchronized to background music.'},
          'effects_at_game_gain': {}}
for name, y in effects.items():
    sf.write(HERE / f'{name}_v4.wav', y, SR, subtype='PCM_16')
    report['effects_at_game_gain'][name] = metrics(y * 10 ** (GAIN[name] / 20))

music, _ = librosa.load('/home/helge/dow/Gravity_Leap.mp3', sr=SR, mono=False, offset=16, duration=11)
bed = music.T * 10 ** (-12 / 20)
events = [('charge_up', 1.137, 1.1), ('takeoff', 2.487, None), ('landing', 3.31, None),
          ('charge_up', 6.03, .55), ('takeoff', 6.83, None), ('landing', 7.69, None)]
old = {name: sf.read(ROOT / f'game/assets/audio/sfx/{name}_v{3 if name == "charge_up" else 2}.wav')[0]
       for name in effects}
mixes = []
for kit in [old, effects]:
    mix = bed.copy()
    for name, when, hold in events:
        sound = kit[name]
        if hold is not None:
            sound = sound[:round(hold * SR)]
        for channel in range(2):
            add(mix[:, channel], sound, when, 10 ** (GAIN[name] / 20))
    assert np.max(np.abs(mix)) < 1
    mixes.append(mix)
sf.write(HERE / 'comparison.wav', np.concatenate([mixes[0], np.zeros((SR, 2)), mixes[1]]), SR, subtype='PCM_16')
sf.write(HERE / 'music_with_percussion.wav', mixes[1], SR, subtype='PCM_16')
solo = np.concatenate([charge * 10 ** (-5 / 20), np.zeros(round(.6 * SR)),
                       takeoff * 10 ** (-4 / 20), np.zeros(round(.6 * SR)), landing * 10 ** (-3 / 20)])
sf.write(HERE / 'three_effects_solo.wav', solo, SR, subtype='PCM_16')
report['preview'] = {'music_source_start_s': 16, 'old_range_s': [0, 11], 'new_range_s': [12, 23],
                     'events': events, 'peak': float(np.max(np.abs(mixes))),
                     'note': 'Same stereo music and scene gains, no master normalization. Events are not snapped to beats; charge is cut as in the game.'}
(HERE / 'render_report.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
