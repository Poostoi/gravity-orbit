#!/usr/bin/env python3
"""Generate a phase-aligned charge stem with fixed headroom for 0.90 gain."""

from pathlib import Path
import wave

import numpy as np


ROOT = Path(__file__).resolve().parents[2]
MASTER = ROOT / "game/assets/audio/music/orbit_drift_master.wav"
BASS = ROOT / "game/assets/audio/music/orbit_drift_bass.wav"
OUTPUT = ROOT / "game/assets/audio/music/orbit_drift_charge_bass.wav"
MAX_GAIN = 1.10
PEAK_LIMIT = 0.90


def read_pcm(path: Path) -> tuple[np.ndarray, int]:
    with wave.open(str(path), "rb") as source:
        if source.getsampwidth() != 2 or source.getnchannels() != 2:
            raise ValueError(f"expected stereo PCM16 WAV: {path}")
        samples = np.frombuffer(source.readframes(source.getnframes()), dtype="<i2")
        return samples.reshape(-1, 2).astype(np.float64) / 32768.0, source.getframerate()


master, master_rate = read_pcm(MASTER)
bass, bass_rate = read_pcm(BASS)
if len(master) / master_rate != len(bass) / bass_rate:
    raise ValueError("master and bass loop durations differ")

bass_times = np.arange(len(bass), dtype=np.float64) / bass_rate
master_times = np.arange(len(master), dtype=np.float64) / master_rate
master_at_bass_rate = np.stack(
    [np.interp(bass_times, master_times, master[:, channel]) for channel in range(2)],
    axis=1,
)
limited_mix = np.clip(master_at_bass_rate + MAX_GAIN * bass, -PEAK_LIMIT, PEAK_LIMIT)
charge_bass = (limited_mix - master_at_bass_rate) / MAX_GAIN
pcm = np.rint(np.clip(charge_bass, -1.0, 1.0) * 32767.0).astype("<i2")

with wave.open(str(OUTPUT), "wb") as target:
    target.setnchannels(2)
    target.setsampwidth(2)
    target.setframerate(bass_rate)
    target.writeframes(pcm.tobytes())

print(f"wrote {OUTPUT} ({len(pcm)} frames at {bass_rate} Hz)")
