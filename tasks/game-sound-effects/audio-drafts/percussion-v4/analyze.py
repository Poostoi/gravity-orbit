import hashlib
import json
from pathlib import Path

import librosa
import numpy as np
import soundfile as sf
from scipy.signal import butter, find_peaks, sosfiltfilt, welch

HERE = Path(__file__).resolve().parent
SOURCE = Path('/home/helge/dow/Gravity_Leap.mp3')
SR = 22050
BANDS = {'low': (45, 220), 'body': (220, 1800), 'air': (1800, 9000)}


def bandpass(y, low, high):
    return sosfiltfilt(butter(3, [low, high], btype='bandpass', fs=SR, output='sos'), y)


def profile(y):
    f, p = welch(y, SR, nperseg=min(4096, len(y)))
    return {name: round(float(p[(f >= lo) & (f < hi)].sum() / p.sum() * 100), 2)
            for name, (lo, hi) in BANDS.items()}


y, _ = librosa.load(SOURCE, sr=SR)
print('Loaded source; separating transient and sustained components...', flush=True)
D = librosa.stft(y, n_fft=2048, hop_length=256)
H, P = librosa.decompose.hpss(D, kernel_size=(41, 31), margin=(2, 3))
percussion = librosa.istft(P, hop_length=256, length=len(y))
harmonic = librosa.istft(H, hop_length=256, length=len(y))
sf.write(HERE / 'percussive_component.wav', percussion, SR, subtype='FLOAT')
sf.write(HERE / 'sustained_component.wav', harmonic, SR, subtype='FLOAT')

report = {
    'source': str(SOURCE), 'source_sha256': hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
    'duration_s': round(len(y) / SR, 3),
    'method': 'HPSS n_fft=2048 hop=256 kernel=(41,31) margin=(2,3); not instrument stems',
    'sections': [], 'candidates': {},
}
for start in range(4, 60, 8):
    segment = slice(start * SR, (start + 4) * SR)
    report['sections'].append({
        'start_s': start, 'source_band_energy_pct': profile(y[segment]),
        'transient_band_energy_pct': profile(percussion[segment]),
        'transient_to_sustained_energy_ratio': round(float(np.sum(percussion[segment] ** 2) / np.sum(harmonic[segment] ** 2)), 3),
    })

for name, bounds in BANDS.items():
    filtered = bandpass(percussion, *bounds)
    envelope = np.sqrt(np.convolve(filtered ** 2, np.ones(110) / 110, mode='same'))
    peaks, _ = find_peaks(envelope, distance=int(0.20 * SR), prominence=envelope.max() * 0.08)
    candidates = []
    for peak in peaks:
        if not 6 * SR < peak < 58 * SR:
            continue
        before = max(0, peak - int(0.055 * SR))
        threshold = envelope[peak] * 0.17
        quiet = np.flatnonzero(envelope[before:peak] < threshold)
        start = before + int(quiet[-1]) if len(quiet) else before
        start = max(0, start - int(0.002 * SR))
        tail = envelope[peak + int(.07 * SR):peak + int(.17 * SR)].mean()
        contrast = float(envelope[peak] / (tail + 1e-9))
        score = float(envelope[peak] * min(contrast, 8))
        candidates.append({'start_s': round(start / SR, 5), 'peak_s': round(peak / SR, 5),
                           'attack_ms': round((peak - start) / SR * 1000, 2),
                           'contrast': round(contrast, 3), 'score': round(score, 6)})
    report['candidates'][name] = sorted(candidates, key=lambda c: c['score'], reverse=True)[:8]

onsets = librosa.onset.onset_strength(y=y, sr=SR, hop_length=128)
_, frames = librosa.beat.beat_track(onset_envelope=onsets, sr=SR, hop_length=128)
times = librosa.frames_to_time(frames, sr=SR, hop_length=128)
slope, offset = np.polyfit(np.arange(len(times)), times, 1)
report['beat'] = {'bpm': round(float(60 / slope), 3), 'seconds': round(float(slope), 6),
                  'offset_s': round(float(offset), 6), 'residual_std_ms': round(float(np.std(times - offset - slope * np.arange(len(times))) * 1000), 2)}
(HERE / 'analysis.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2), flush=True)
