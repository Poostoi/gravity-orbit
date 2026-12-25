from pathlib import Path

import librosa
import numpy as np
import soundfile as sf

here = Path(__file__).resolve().parent
root = here.parents[3]
sr = 44100
music, _ = librosa.load('/home/helge/dow/Gravity_Leap.mp3', sr=sr, mono=False, offset=16, duration=8)
bed = music.T * 10 ** (-12 / 20)
versions = []
for source in [root / 'game/assets/audio/sfx/charge_up_v2.wav', here / 'charge_up_v3.wav']:
    effect, _ = sf.read(source)
    mix = bed.copy()
    for second in [1, 4]:
        start = second * sr
        mix[start:start + len(effect)] += effect[:, None] * 10 ** (-5 / 20)
    versions.append(mix)
comparison = np.concatenate([versions[0], np.zeros((sr, 2)), versions[1]])
assert np.max(np.abs(comparison)) < 1, 'Preview must not clip'
sf.write(here / 'charge_comparison.wav', comparison, sr, subtype='PCM_16')
print('Comparison: old 0–8 s; silence 8–9 s; new 9–17 s. Same music and game gains, no normalization.')
