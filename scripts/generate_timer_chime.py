"""Generate cookdex's original three-note timer chime using only the stdlib.

No recordings, sound fonts, or third-party audio assets are used. Running this
script replaces only the two platform WAV assets listed in OUTPUTS.
"""

import hashlib
import io
import math
from pathlib import Path
import struct
import wave


SAMPLE_RATE = 44100
DURATION_SECONDS = 2.7
NOTES = (587.33, 987.77, 783.99)
ONSETS = (0.00, 0.28, 0.56)
TAUS = (0.22, 0.22, 0.75)
GAINS = (0.80, 0.80, 0.90)
PARTIALS = ((1, 1.00, 1.00), (2, 0.18, 0.60), (4, 0.10, 0.35))
ATTACK = 0.006
PEAK = 0.70
OUTPUTS = (
    Path("flutter/windows/runner/resources/kitchen_timer.wav"),
    Path("flutter/android/app/src/main/res/raw/kitchen_timer.wav"),
)


def synthesize() -> bytes:
    """Owner-selected D5/B5/G5 recipe, mono 16-bit PCM, complete-file loop."""
    # Scalar equivalents of the owner's NumPy recipe keep the generator stdlib-only.
    n = int(DURATION_SECONDS * SAMPLE_RATE)
    out = [0.0] * n
    attack_frames = int(ATTACK * SAMPLE_RATE)
    for frequency, onset, tau, gain in zip(NOTES, ONSETS, TAUS, GAINS):
        i = int(onset * SAMPLE_RATE)
        for frame in range(n - i):
            t = frame / SAMPLE_RATE
            note = sum(level * math.sin(2 * math.pi * frequency * multiple * t)
                       * math.exp(-t / (tau * relative))
                       for multiple, level, relative in PARTIALS)
            if frame < attack_frames:
                note *= 0.5 - 0.5 * math.cos(math.pi * frame / attack_frames)
            out[i + frame] += gain * note
    fade_frames = int(0.03 * SAMPLE_RATE)
    for frame in range(fade_frames):
        out[n - fade_frames + frame] *= 1.0 - frame / (fade_frames - 1)
    scale = PEAK / max(abs(sample) for sample in out)
    pcm = struct.pack(f"<{n}h", *(round(sample * scale * 32767) for sample in out))
    output = io.BytesIO()
    with wave.open(output, "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(SAMPLE_RATE)
        audio.writeframes(pcm)
    return output.getvalue()


def main() -> None:
    data = synthesize()
    digest = hashlib.sha256(data).hexdigest()
    root = Path(__file__).resolve().parents[1]
    for relative_path in OUTPUTS:
        target = root / relative_path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        print(f"{relative_path.as_posix()}: {len(data)} bytes; SHA-256 {digest}")
    print(f"{DURATION_SECONDS:.1f} seconds; {SAMPLE_RATE} Hz; 16-bit PCM; mono")


if __name__ == "__main__":
    main()
