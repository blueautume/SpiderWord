#!/usr/bin/env python3
"""Build the compact watchOS graph from the same sources as WordWeb."""

import argparse
import json
from pathlib import Path
import re
import zlib


PROJECT = Path(__file__).resolve().parents[1]
SOURCE = PROJECT / "WordDataSources"
PARTS = ("noun", "verb", "adjective")
INFLECTION_KINDS = {"过去式", "过去分词", "现在分词", "复数", "第三人称单数", "比较级", "最高级"}


def read_source(name, variable):
    prefix = f"window.{variable} = "
    source = (SOURCE / f"{name}.js").read_text(encoding="utf-8")
    lines = source.splitlines()
    records = [(i, line) for i, line in enumerate(lines) if line.startswith(prefix)]
    if len(records) != 1 or not records[0][1].endswith(";"):
        raise ValueError(f"Missing or invalid {variable} in {name}.js")
    index, record = records[0]
    return json.loads(record[len(prefix):-1]), "\n".join(lines[:index]).strip()


def nearest_by_part(row, nodes):
    neighbors = [None] * len(PARTS)
    for edge in row:
        if edge is None:
            continue
        target = edge[0]
        if not 0 <= target < len(nodes):
            raise ValueError(f"Invalid graph destination {target}")
        part = PARTS.index(nodes[target][1])
        if neighbors[part] is None:
            neighbors[part] = target
    return neighbors


def example_inflections(text, headword, family):
    """Keep only inflected spellings actually used alongside this headword."""
    forms = set(re.findall(r"\w+", text.lower())) - {headword}
    return sorted(form for form in forms if any(
        shape["base"] == headword and INFLECTION_KINDS.intersection(shape["kind"].split("／"))
        for shape in family.get(form, {}).get("shape", [])
    ))


def make_library():
    base, base_credit = read_source("graph", "wordnetData")
    graph, graph_credit = read_source("pos-graph", "wordnetPosData")
    lexicon, lexicon_credit = read_source("lexicon", "wordnetLexicon")
    glosses, gloss_credit = read_source("pos-glosses", "wordnetPosGlosses")
    details, detail_credit = read_source("details-data", "wordnetDetails")
    family, family_credit = read_source("family-details", "wordnetFamilyDetails")

    spellings = [row[0] for row in base["words"]]
    nodes = graph["words"]
    if not len(spellings) == len(lexicon) == len(glosses) == len(details):
        raise ValueError("Headword data files disagree on the number of rows")
    if not len(nodes) == len(graph["in"]) == len(graph["out"]):
        raise ValueError("Word graph and edge rows have different lengths")

    node_rows = []
    start = None
    for node_id, (headword, part) in enumerate(nodes):
        if not 0 <= headword < len(spellings):
            raise ValueError(f"Invalid headword ID {headword}")
        if spellings[headword] == "moon" and part == "noun":
            start = node_id
        gloss = (glosses[headword] or {}).get(part) or lexicon[headword][0]
        node_rows.append([
            headword, PARTS.index(part), gloss,
            nearest_by_part(graph["in"][node_id], nodes),
            nearest_by_part(graph["out"][node_id], nodes),
        ])

    example_ids = {}
    example_rows = []
    for spelling, detail in zip(spellings, details):
        rows = []
        for example in detail.get("examples", []):
            text = example["text"].strip()
            if not text:
                continue
            example_id = example_ids.setdefault(text, len(example_ids))
            row = [
                example_id, text, example.get("translation") or "",
                example.get("source"), example.get("credit"),
            ]
            inflections = example_inflections(text, spelling.lower(), family)
            if inflections:
                row.append(inflections)
            rows.append(row)
        example_rows.append(rows)

    credits = "\n\n".join([
        "SpiderWord watchOS data attribution",
        "BNC/COCA word lists: https://www.wgtn.ac.nz/lals/resources/paul-nations-resources/vocabulary-lists\n"
        "LLM World of Words: https://github.com/LLMWorldOfWords/LWOW\n"
        "Linguabase: https://www.linguabase.org/",
        base_credit, graph_credit, lexicon_credit, gloss_credit, detail_credit, family_credit,
    ]) + "\n"
    return {
        "version": 1,
        "headwords": spellings,
        "nodes": node_rows,
        "examples": example_rows,
        "start": start if start is not None else 0,
    }, credits


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the checked-in output")
    args = parser.parse_args()
    archive, credits = make_library()
    raw = json.dumps(archive, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    # Apple's NSData .zlib format uses raw DEFLATE, without a zlib header.
    compressor = zlib.compressobj(level=9, wbits=-15)
    output = {
        "WatchLibrary.zlib": compressor.compress(raw) + compressor.flush(),
        "WatchCredits.txt": credits.encode("utf-8"),
    }
    destination = PROJECT / "WatchResources"
    destination.mkdir(exist_ok=True)
    for filename, content in output.items():
        path = destination / filename
        if args.check:
            if not path.is_file() or path.read_bytes() != content:
                parser.exit(1, f"{filename} needs regeneration\n")
        else:
            path.write_bytes(content)
    print(f'{len(archive["headwords"]):,} headwords, {len(archive["nodes"]):,} nodes, '
          f'{sum(map(len, archive["examples"])):,} examples, {len(output["WatchLibrary.zlib"]):,} compressed bytes')


if __name__ == "__main__":
    main()
