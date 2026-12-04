#!/usr/bin/env python3
"""Generate the watch's indexed AAC headword pack from the bundled Kokoro resources."""

import argparse
from concurrent.futures import ProcessPoolExecutor
import json
import os
from pathlib import Path
import sqlite3
import struct
import subprocess
from tempfile import NamedTemporaryFile, TemporaryDirectory
import wave

import numpy as np
import onnxruntime as ort

PROJECT = Path(__file__).resolve().parents[1]
SAMPLE_RATE = 24_000
BIT_RATE = 24_000
PACK_HEADER = struct.Struct("<4sI")
PACK_ENTRY = struct.Struct("<II")
INDEX_WHITESPACE = "\t\n\v\f\r \u0085\u00a0\u1680" + "".join(map(chr, range(0x2000, 0x200C))) + "\u2028\u2029\u202f\u205f\u3000"


def headwords():
    source = PROJECT / "WordDataSources" / "graph.js"
    prefix = "window.wordnetData = "
    payload, = (line[len(prefix):-1] for line in source.read_text(encoding="utf-8").splitlines()
                if line.startswith(prefix) and line.endswith(";"))
    return [entry[0].strip(INDEX_WHITESPACE) for entry in json.loads(payload)["words"]]


def initialize_worker(resources, scratch):
    global session, voice, database, wave_path, aac_path

    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(str(resources / "kokoro-v1.0.int8.onnx"), sess_options=options,
                                   providers=["CPUExecutionProvider"])
    voice = np.fromfile(resources / "af_heart.f32", dtype="<f4").reshape(510, 1, 256)
    database = sqlite3.connect((resources / "speech.sqlite3").as_uri() + "?mode=ro", uri=True)
    if database.execute("PRAGMA user_version").fetchone() != (1,):
        raise ValueError("Unsupported Kokoro speech index")
    wave_path = scratch / f"{os.getpid()}.wav"
    aac_path = scratch / f"{os.getpid()}.aac"


def trim_audio(samples):
    # Match the iOS engine's centered RMS trim, with 512-sample hops and a
    # threshold 60 dB below the loudest 2,048-sample window.
    hop = 512
    frames = 1 + len(samples) // hop
    energy = np.zeros(frames + 3)
    squared = np.square(samples, dtype=np.float64)
    for block, start in enumerate(range(0, len(samples), hop), start=2):
        energy[block] = squared[start:start + hop].sum()
    power = np.maximum(1e-10, np.convolve(energy, np.ones(4), mode="valid") / 2048)
    audible = np.flatnonzero(power > power.max() * 1e-6)
    if not len(audible):
        raise ValueError("Kokoro produced invalid audio")
    return samples[audible[0] * hop:(audible[-1] + 1) * hop]


def synthesize(text):
    chunks = []
    query = "SELECT tokens, pause_samples FROM segments WHERE text = ? ORDER BY ordinal"
    for tokens, pause in database.execute(query, (text,)):
        if not 1 <= len(tokens) <= len(voice) or not 0 <= pause <= SAMPLE_RATE:
            raise ValueError("Invalid Kokoro speech segment")
        audio, = session.run(["audio"], {
            "tokens": np.frombuffer(b"\x00" + tokens + b"\x00", dtype=np.uint8).astype(np.int64)[None],
            "style": voice[len(tokens) - 1],
            "speed": np.array([1.0], dtype=np.float32),
        })
        chunks.append(trim_audio(audio))
        chunks.append(np.zeros(pause, dtype=np.float32))
    if not chunks:
        raise ValueError("Missing Kokoro speech segments")
    return np.concatenate(chunks)


def validate_adts(clip):
    position = 0
    while position < len(clip):
        header = clip[position:position + 7]
        if len(header) != 7 or header[0] != 0xFF or header[1] & 0xF6 != 0xF0:
            raise ValueError("Invalid ADTS sync header")
        profile = header[2] >> 6
        rate = (header[2] >> 2) & 15
        channels = ((header[2] & 1) << 2) | (header[3] >> 6)
        if (profile, rate, channels) != (1, 6, 1):
            raise ValueError("Expected 24 kHz mono AAC-LC")
        length = ((header[3] & 3) << 11) | (header[4] << 3) | (header[5] >> 5)
        header_length = 7 if header[1] & 1 else 9
        if length <= header_length or position + length > len(clip):
            raise ValueError("Truncated ADTS frame")
        position += length
    if not position:
        raise ValueError("Empty AAC clip")


def encode_headword(text):
    try:
        samples = synthesize(text)
        with wave.open(str(wave_path), "wb") as output:
            output.setparams((1, 2, SAMPLE_RATE, 0, "NONE", "not compressed"))
            output.writeframes(np.round(np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes())
        aac_path.unlink(missing_ok=True)
        result = subprocess.run(["/usr/bin/afconvert", "-f", "adts", "-d", f"aac@{SAMPLE_RATE}",
                                 "-c", "1", "-b", str(BIT_RATE), "-q", "127", "-s", "0",
                                 str(wave_path), str(aac_path)], capture_output=True)
        if result.returncode:
            raise RuntimeError(result.stderr.decode(errors="replace").strip())
        clip = aac_path.read_bytes()
        validate_adts(clip)
        return clip
    except (OSError, RuntimeError, ValueError) as error:
        raise RuntimeError(f"Could not encode {text!r}: {error}") from error


def write_pack(destination, words, jobs):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="spiderword-aac-") as scratch, NamedTemporaryFile(
        dir=destination.parent, prefix=".words-", delete=False
    ) as output:
        temporary = Path(output.name)
        index = bytearray()
        offset = 0
        try:
            output.write(PACK_HEADER.pack(b"SWAC", len(words)))
            output.write(bytes(PACK_ENTRY.size * len(words)))
            resources = PROJECT / "KokoroResources"
            with ProcessPoolExecutor(max_workers=jobs, initializer=initialize_worker,
                                     initargs=(resources, Path(scratch))) as workers:
                # map returns clips in the input order, preserving the headword base IDs.
                for count, clip in enumerate(workers.map(encode_headword, words, chunksize=16), start=1):
                    index += PACK_ENTRY.pack(offset, len(clip))
                    output.write(clip)
                    offset += len(clip)
                    if count % 500 == 0:
                        print(f"Encoded {count:,} / {len(words):,} headwords", flush=True)
            output.seek(PACK_HEADER.size)
            output.write(index)
            output.close()
            temporary.chmod(0o644)
            temporary.replace(destination)
        finally:
            temporary.unlink(missing_ok=True)
    print(f"Wrote {len(words):,} headwords, {destination.stat().st_size:,} bytes, to {destination}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=min(6, os.cpu_count() or 1))
    parser.add_argument("--output", type=Path, default=PROJECT / "WatchResources" / "words.aacpack")
    arguments = parser.parse_args()
    if arguments.jobs < 1:
        parser.error("--jobs must be at least one")
    if not Path("/usr/bin/afconvert").is_file():
        parser.error("macOS afconvert is required")
    write_pack(arguments.output, headwords(), arguments.jobs)


if __name__ == "__main__":
    main()
