import math
import wave
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "audio"
OUT.mkdir(parents=True, exist_ok=True)
SR = 44100


def write_wav(path: Path, samples: np.ndarray) -> None:
    samples = np.asarray(samples, dtype=np.float64)
    samples = samples - float(np.mean(samples))
    peak = float(np.max(np.abs(samples)))
    if peak > 0.0:
        samples = samples / peak * 0.86
    pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())


def make_horn() -> None:
    duration = 2.7
    n = int(SR * duration)
    t = np.arange(n, dtype=np.float64) / SR

    # A three-chime electric locomotive air horn (placeholder).
    freqs = [233.08, 311.13, 370.00]
    detunes_cents = [-4.0, 0.0, 5.0]
    phases = [0.0, 0.7, 1.9]
    # Slight pitch dip on onset, then steady.
    bend = 1.0 - 0.010 * np.exp(-t / 0.06)
    phase_accum = np.cumsum(2.0 * np.pi * bend / SR)

    sig = np.zeros(n, dtype=np.float64)
    rng = np.random.default_rng(20261215)
    for base, cents, ph in zip(freqs, detunes_cents, phases):
        f0 = base * (2.0 ** (cents / 1200.0))
        for h, amp in [(1, 0.50), (2, 0.28), (3, 0.17), (4, 0.10), (5, 0.06), (6, 0.04)]:
            sig += amp * np.sin(h * f0 * phase_accum + ph * h + 0.15 * np.sin(2.0 * np.pi * 5.2 * t + ph))

    # Airy breathiness and a little mechanical buzz.
    noise = rng.normal(0.0, 1.0, n)
    smooth = np.empty(n, dtype=np.float64)
    acc = 0.0
    for i in range(n):
        acc = 0.86 * acc + 0.14 * noise[i]
        smooth[i] = acc
    sig += 0.55 * smooth
    sig += 0.06 * np.sign(np.sin(2.0 * np.pi * 58.0 * t)) * np.sin(2.0 * np.pi * 0.5 * t)

    # Attack / sustain / release envelope.
    attack = 0.055
    release = 0.42
    env = np.ones(n, dtype=np.float64)
    env = np.minimum(env, t / attack)
    env = np.minimum(env, (duration - t) / release)
    env = np.clip(env, 0.0, 1.0)
    env = env ** 0.85
    # Gentle swell while held.
    env *= 0.93 + 0.07 * np.sin(np.pi * np.clip(t / duration, 0.0, 1.0))
    sig *= env

    # Soft saturation for brass/horn edge.
    sig = np.tanh(sig * 1.45) / 1.45
    # Fade exact endpoints to zero to avoid clicks.
    edge = min(256, n // 10)
    ramp = np.linspace(0.0, 1.0, edge)
    sig[:edge] *= ramp
    sig[-edge:] *= ramp[::-1]
    write_wav(OUT / "ss1_horn.wav", sig)


def make_engine_loop() -> None:
    duration = 4.0
    n = int(SR * duration)
    t = np.arange(n, dtype=np.float64) / SR

    # All frequencies are multiples of 0.25 Hz so the 4-second buffer loops cleanly.
    t_amp = 1.0 + 0.16 * np.sin(2.0 * np.pi * 0.5 * t) + 0.08 * np.sin(2.0 * np.pi * 1.0 * t + 1.1)
    sig = np.zeros(n, dtype=np.float64)
    hum = [(50.0, 0.22), (100.0, 0.34), (150.0, 0.18), (200.0, 0.12), (300.0, 0.08)]
    for f, amp in hum:
        sig += amp * t_amp * np.sin(2.0 * np.pi * f * t + 0.3 * np.sin(2.0 * np.pi * 0.5 * t + f * 0.01))

    # Traction-motor / gear whine layer (will be pitched further by AudioStreamPlayer).
    for idx, (f, amp) in enumerate([(220.0, 0.11), (330.0, 0.13), (440.0, 0.08), (660.0, 0.065), (880.0, 0.045), (1320.0, 0.025)]):
        ph = 0.2 + 0.5 * np.sin(2.0 * np.pi * 0.25 * t + idx)
        sig += amp * np.sin(2.0 * np.pi * f * t + ph)

    # Periodic band-limited "cooling air" noise generated in the frequency domain.
    rng = np.random.default_rng(700109)
    spec = np.zeros(n // 2 + 1, dtype=np.complex128)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    mask = (freqs >= 180.0) & (freqs <= 1800.0)
    weights = np.zeros_like(freqs)
    weights[mask] = 1.0 / np.power(freqs[mask], 0.55)
    phases = rng.uniform(0.0, 2.0 * np.pi, size=freqs.size)
    spec[mask] = weights[mask] * np.exp(1j * phases[mask])
    air = np.fft.irfft(spec, n=n)
    air = air / max(float(np.std(air)), 1e-9)
    sig += 0.035 * air

    # Mild saturation and DC removal.
    sig = np.tanh(sig * 1.15) / 1.15
    sig -= float(np.mean(sig))
    write_wav(OUT / "ss1_engine_loop.wav", sig)


if __name__ == "__main__":
    make_horn()
    make_engine_loop()
    print("Wrote", OUT / "ss1_horn.wav")
    print("Wrote", OUT / "ss1_engine_loop.wav")
