#!/usr/bin/env python3
"""Build a phase-aligned, locally normalized takeoff layer from Orbit Drift."""
import argparse
import subprocess
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MASTER = ROOT / "game/assets/audio/music/orbit_drift_master.wav"
BASS = ROOT / "game/assets/audio/music/orbit_drift_bass.wav"
DRUMS = ROOT / "game/assets/audio/music/orbit_drift_drums.wav"
OUTPUT = ROOT / "game/assets/audio/music/orbit_drift_drums_bright.wav"
MAX_EVENT_GAIN = 2.2


def read_pcm(path: Path) -> tuple[np.ndarray, int]:
    with wave.open(str(path), "rb") as source:
        if source.getnchannels() != 2 or source.getsampwidth() != 2:
            raise ValueError(f"expected stereo PCM16: {path}")
        rate = source.getframerate()
        samples = np.frombuffer(source.readframes(source.getnframes()), dtype="<i2")
    return samples.astype(np.float64).reshape(-1, 2) / 32768.0, rate


def resample_master(path: Path, rate: int) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-ar", str(rate), "-ac", "2", "-f", "f32le", "-acodec", "pcm_f32le", "pipe:1"],
        check=True, capture_output=True,
    ).stdout
    return np.frombuffer(raw, dtype="<f4").astype(np.float64).reshape(-1, 2)


def bandpass(samples: np.ndarray, rate: int, low: float, high: float, skirt: float) -> np.ndarray:
    frequencies = np.fft.rfftfreq(len(samples), 1.0 / rate)
    low_edge = np.clip((frequencies - (low - skirt)) / skirt, 0.0, 1.0)
    high_edge = np.clip(((high + skirt) - frequencies) / skirt, 0.0, 1.0)
    mask = (0.5 - 0.5 * np.cos(np.pi * low_edge)) * (0.5 - 0.5 * np.cos(np.pi * high_edge))
    return np.fft.irfft(np.fft.rfft(samples, axis=0) * mask[:, None], n=len(samples), axis=0)


def local_rms(samples: np.ndarray, window: int, hop: int) -> np.ndarray:
    half = window // 2
    padded = np.concatenate((samples[-half:], samples, samples[:half]), axis=0)
    power = np.pad(np.cumsum(np.sum(padded * padded, axis=1), dtype=np.float64), (1, 0))
    centers = np.arange(0, len(samples), hop)
    starts = centers
    totals = power[starts + window] - power[starts]
    return np.sqrt(totals / (window * samples.shape[1]))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--master", type=Path, default=MASTER)
    parser.add_argument("--bass", type=Path, default=BASS)
    parser.add_argument("--drums", type=Path, default=DRUMS)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()

    drums, rate = read_pcm(args.drums)
    bass, bass_rate = read_pcm(args.bass)
    if bass_rate != rate or len(bass) != len(drums):
        raise ValueError("bass and drums must have matching 60 s loop format")
    master = resample_master(args.master, rate)
    if len(master) != len(drums):
        raise ValueError("resampled master and stems must have matching loop duration")

    source = (
        bandpass(master, rate, 500.0, 8000.0, 500.0) * 0.5
        + drums * 0.35
        + bandpass(drums, rate, 3000.0, 14000.0, 1000.0) * 0.5
    )
    hop = rate // 100
    window = round(rate * 0.08)
    target_ratio = 0.20
    source_rms = local_rms(source, window, hop)
    master_rms = local_rms(master, window, hop)
    gain = np.clip(target_ratio * master_rms / np.maximum(source_rms, 1e-8), 0.0, 16.0)
    kernel = np.array([1, 2, 3, 2, 1], dtype=np.float64)
    kernel /= kernel.sum()
    gain = sum(weight * np.roll(gain, offset - 2) for offset, weight in enumerate(kernel))
    sample_gain = np.interp(np.arange(len(source)), np.arange(len(gain)) * hop, gain, period=len(source))
    lift = source * sample_gain[:, None]

    def full_mix_peak(scale: float) -> float:
        return float(np.max(np.abs(master + bass * 0.1 + lift * (MAX_EVENT_GAIN * scale))))

    scale = 1.0
    if full_mix_peak(scale) > 0.90:
        lo, hi = 0.0, 1.0
        for _ in range(24):
            mid = (lo + hi) * 0.5
            if full_mix_peak(mid) <= 0.90:
                lo = mid
            else:
                hi = mid
        scale = lo
        lift *= scale

    pcm = np.clip(np.rint(lift * 32768), -32768, 32767).astype("<i2")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(args.output), "wb") as output:
        output.setnchannels(2)
        output.setsampwidth(2)
        output.setframerate(rate)
        output.writeframes(pcm.tobytes())
    print(f"wrote {args.output} ({len(pcm) / rate:.3f}s, {rate} Hz)")
    print(f"target RMS ratio {target_ratio:.2f}; gain cap 16x; safety scale {scale:.4f}; full-loop sample peak at gain {MAX_EVENT_GAIN:g}: {20*np.log10(full_mix_peak(1.0)):.2f} dBFS")


if __name__ == "__main__":
    main()
