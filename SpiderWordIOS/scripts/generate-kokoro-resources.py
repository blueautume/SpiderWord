#!/usr/bin/env python3
"""Rebuild the bundled Kokoro model, af_heart voice and speech index for WordWeb."""

import argparse
from concurrent.futures import ProcessPoolExecutor
from contextlib import closing
import hashlib
from importlib.metadata import version
import json
import os
from pathlib import Path
import shutil
import sqlite3
from tempfile import TemporaryDirectory
import unicodedata

import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro

PROJECT = Path(__file__).resolve().parents[1]
MODEL = "kokoro-v1.0.int8.onnx"
VOICES = "voices-v1.0.bin"
VOICE = "af_heart"
MODEL_SHA256 = "6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb"
VOICES_SHA256 = "bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d"
VERSIONS = {"kokoro-onnx": "0.6.1", "onnxruntime": "1.32.0",
            "phonemizer": "3.6.0", "espeakng-loader": "0.2.4"}
SPOKEN_FORMS = {"dna": "D N A", "rna": "R N A", "etc": "et cetera", "pres": "president"}
# Foundation's CharacterSet.whitespacesAndNewlines includes U+200B; Python's
# str.strip() leaves it on one of the corpus's example sentences.
INDEX_WHITESPACE = "\t\n\v\f\r \u0085\u00a0\u1680" + "".join(map(chr, range(0x2000, 0x200C))) + "\u2028\u2029\u202f\u205f\u3000"


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def word_tokens(text):
    """Match WordQuiz.wordToken while retaining the exact spelling of every answer."""
    start = None
    for index, char in enumerate(text):
        if unicodedata.category(char)[0] in "LMN":
            if start is None:
                start = index
        elif start is not None:
            if char in "'’‐‑-" and index + 1 < len(text) and unicodedata.category(text[index + 1])[0] in "LMN":
                continue
            yield text[start:index]
            start = None
    if start is not None:
        yield text[start:]


def read_data(directory, name, variable):
    prefix = f"window.{variable} = "
    payload, = (line[len(prefix):-1] for line in (directory / (name + ".js")).read_text().splitlines()
                if line.startswith(prefix) and line.endswith(";"))
    return json.loads(payload)


def speech_texts(directory):
    graph = read_data(directory, "graph", "wordnetData")
    details = read_data(directory, "details-data", "wordnetDetails")
    words = {entry[0] for entry in graph["words"]}
    for detail in details:
        words.update(detail.get("family", []))
        for example in detail.get("examples", []):
            text = example["text"]
            words.add(text)
            # A quiz can use the capitalized or inflected spelling in the sentence.
            # Including all tokens also covers future changes to distractor selection.
            words.update(word_tokens(text))
    keys = {word.strip(INDEX_WHITESPACE) for word in words}
    keys.discard("")
    return sorted(keys)


def initialize_worker(assets):
    # The upstream eSpeak tokenizer has process-global state. Each worker owns
    # its session and calls the original tokenizer sequentially.
    global engine
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(str(assets / MODEL), sess_options=options, providers=["CPUExecutionProvider"])
    if [output.name for output in session.get_outputs()] != ["audio"]:
        raise ValueError("Expected the v1.0 audio-only model")
    engine = Kokoro.from_session(session, str(assets / VOICES))


def segments_for(text):
    spoken = SPOKEN_FORMS.get(text.lower(), text)
    # Use the same front end and batch boundaries as Kokoro.create in wordgame.
    # _prepare is intentionally pinned to the version checked in main().
    try:
        _, _, batches = engine._prepare(spoken, VOICE, 1.0, "en-us", False, 0.25, 0.1)
        records = []
        for ordinal, (phonemes, pause) in enumerate(batches):
            tokens = bytes(engine.tokenizer.tokenize(phonemes))
            if not 1 <= len(tokens) <= 510:
                raise ValueError("invalid token count")
            records.append((text, ordinal, tokens, int(24000 * pause)))
        return records
    except Exception as error:
        raise RuntimeError(f"Could not prepare {text!r}") from error


def write_index(path, texts, assets, jobs):
    with closing(sqlite3.connect(path)) as db, ProcessPoolExecutor(
        max_workers=jobs, initializer=initialize_worker, initargs=(assets,)
    ) as workers:
        db.execute("PRAGMA user_version = 1")
        db.execute("""CREATE TABLE segments (
            text TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            tokens BLOB NOT NULL CHECK (length(tokens) BETWEEN 1 AND 510),
            pause_samples INTEGER NOT NULL CHECK (pause_samples >= 0),
            PRIMARY KEY (text, ordinal)
        ) WITHOUT ROWID""")
        for index, records in enumerate(workers.map(segments_for, texts, chunksize=100), start=1):
            db.executemany("INSERT INTO segments VALUES (?, ?, ?, ?)", records)
            if index % 10000 == 0:
                print(f"Prepared {index:,} / {len(texts):,} texts", flush=True)
        db.commit()
        if texts != [row[0] for row in db.execute("SELECT DISTINCT text FROM segments ORDER BY text")]:
            raise ValueError("Missing speech text in the generated index")
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("SQLite integrity check failed")
        count, longest = db.execute("SELECT count(*), max(length(tokens)) FROM segments").fetchone()
        print(f"Verified {len(texts):,} texts, {count:,} segments, up to {longest} tokens per segment.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assets", type=Path, required=True, help="Directory containing the upstream release files")
    parser.add_argument("--sources", type=Path, default=PROJECT / "WordDataSources")
    parser.add_argument("--output", type=Path, default=PROJECT / "KokoroResources")
    parser.add_argument("--jobs", type=int, default=min(4, os.cpu_count() or 1))
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    for package, expected in VERSIONS.items():
        if version(package) != expected:
            parser.error(f"Expected {package}=={expected}")
    for name, expected in ((MODEL, MODEL_SHA256), (VOICES, VOICES_SHA256)):
        if digest(args.assets / name) != expected:
            parser.error(f"SHA-256 mismatch for {name}")
    texts = speech_texts(args.sources)
    args.output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as staging:
        staged = Path(staging)
        shutil.copyfile(args.assets / MODEL, staged / MODEL)
        with np.load(args.assets / VOICES, allow_pickle=False) as archive:
            voice = archive[VOICE]
            if voice.shape != (510, 1, 256) or voice.dtype != np.float32:
                raise ValueError("Unexpected af_heart shape or element type")
            voice.astype("<f4").tofile(staged / "af_heart.f32")
        write_index(staged / "speech.sqlite3", texts, args.assets, args.jobs)
        for name in (MODEL, "af_heart.f32", "speech.sqlite3"):
            (staged / name).replace(args.output / name)


if __name__ == "__main__":
    main()
