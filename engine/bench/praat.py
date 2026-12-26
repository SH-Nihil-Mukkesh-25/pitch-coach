"""Compares the engine with Praat, the tool speech scientists use.

    pip install praat-parselmouth soundfile numpy
    cargo build --release --example measure
    python bench/praat.py recording.wav another.flac
"""
import json
import pathlib
import subprocess
import sys

import numpy as np
import parselmouth
import soundfile

MEASURE = pathlib.Path(__file__).parent.parent / "target/release/examples/measure"

print(f"{'recording':32}{'seconds':>8}{'Hz':>7}{'Praat':>7}{'melody':>8}{'Praat':>7}")
for name in sys.argv[1:]:
    sound, rate = soundfile.read(name, dtype="float32", always_2d=True)
    sound = sound.mean(axis=1)
    ours = json.loads(subprocess.run([MEASURE, str(rate)], input=sound.astype("<f4").tobytes(), capture_output=True, check=True).stdout)
    pitch = parselmouth.Sound(sound.astype(float), rate).to_pitch_ac(time_step=0.01, pitch_floor=65, pitch_ceiling=420)
    hz = pitch.selected_array["frequency"]
    hz = hz[hz > 0]
    semitones = 12 * np.log2(hz / np.median(hz))
    spread = semitones[abs(semitones) < 11].std()
    print(f"{pathlib.Path(name).name[-31:]:32}{len(sound) / rate:8.0f}{ours['hz']:7.0f}{np.median(hz):7.0f}{ours['melody']:8.2f}{spread:7.2f}")
