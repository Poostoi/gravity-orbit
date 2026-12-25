import json
from pathlib import Path

import librosa
import numpy as np
from scipy.signal import welch

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]


def metrics(y, sr):
    f, p = welch(y, sr, nperseg=4096)
    total = p.sum()
    return {
        'duration_s': round(len(y) / sr, 4),
        'rms_dbfs': round(float(20 * np.log10(np.sqrt(np.mean(y * y)) + 1e-12)), 2),
        'peak_dbfs': round(float(20 * np.log10(np.max(np.abs(y)) + 1e-12)), 2),
        'energy_above_2khz_pct': round(float(100 * p[f >= 2000].sum() / total), 2),
        'energy_above_4khz_pct': round(float(100 * p[f >= 4000].sum() / total), 2),
    }


music, sr = librosa.load('/home/helge/dow/Gravity_Leap.mp3', sr=22050)
old, _ = librosa.load(ROOT / 'game/assets/audio/sfx/charge_up_v2.wav', sr=sr)
onsets = librosa.onset.onset_strength(y=music, sr=sr, hop_length=128)
_, frames = librosa.beat.beat_track(onset_envelope=onsets, sr=sr, hop_length=128)
times = librosa.frames_to_time(frames, sr=sr, hop_length=128)
slope, intercept = np.polyfit(np.arange(len(times)), times, 1)
harmonic = librosa.effects.harmonic(music)
chroma = librosa.feature.chroma_stft(y=harmonic, sr=sr).mean(axis=1)
report = {
    'beat_fit_bpm': round(float(60 / slope), 3),
    'beat_fit_seconds': round(float(slope), 5),
    'beat_fit_residual_std_ms': round(float(np.std(times - (intercept + slope * np.arange(len(times)))) * 1000), 2),
    'note': 'Instrument identity and musical fit are not established by spectrum alone; prior key estimate correlation 0.343 is weak.',
    'harmonic_chroma': dict(zip(['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'], map(float, chroma))),
    'music_sections_at_game_gain_minus12': {},
    'old_charge_at_game_gain_minus5': metrics(old * 10 ** (-5 / 20), sr),
}
for start in [0, 8, 16, 24, 32, 40, 48, 56]:
    report['music_sections_at_game_gain_minus12'][str(start)] = metrics(music[start * sr:(start + 4) * sr] * 10 ** (-12 / 20), sr)
new_path = HERE / 'charge_up_v3.wav'
if new_path.exists():
    new, _ = librosa.load(new_path, sr=sr)
    report['new_charge_at_game_gain_minus5'] = metrics(new * 10 ** (-5 / 20), sr)
(HERE / 'analysis.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
