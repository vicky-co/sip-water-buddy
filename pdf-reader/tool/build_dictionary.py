#!/usr/bin/env python3
"""Packs WordNet into the app's dictionary assets.

Usage: npm pack wordnet-db@3.1.14 && tar xzf wordnet-db-3.1.14.tgz
       python3 tool/build_dictionary.py package/dict
"""
import collections, gzip, pathlib, re, sys

SENSES_PER_PART = 3
out = pathlib.Path(__file__).resolve().parent.parent / "assets" / "dictionary"
src = pathlib.Path(sys.argv[1])
entries = collections.defaultdict(list)

for part, code in (("noun", "n"), ("verb", "v"), ("adj", "a"), ("adv", "r")):
    glosses = {}
    for line in (src / f"data.{part}").read_text("latin-1").splitlines():
        if line.startswith(" "):
            continue
        head, gloss = line.split("|", 1)
        glosses[head.split()[0]] = gloss.strip().replace("\t", " ")
    for line in (src / f"index.{part}").read_text("latin-1").splitlines():
        if line.startswith(" "):
            continue
        fields = line.split()
        word, count = fields[0].replace("_", " "), int(fields[2])
        # Offsets are listed most frequent sense first.
        for offset in fields[-count:][:SENSES_PER_PART]:
            entries[word].append(f"{code}\t{glosses[offset]}")

shards = collections.defaultdict(list)
for word in sorted(entries):
    key = word[0] if re.match("[a-z]", word) else "_"
    shards[key].append("\t\t".join([word, *entries[word]]))

out.mkdir(parents=True, exist_ok=True)
for key, lines in shards.items():
    data = ("\n".join(lines) + "\n").encode()
    (out / f"{key}.txt.gz").write_bytes(gzip.compress(data, 9, mtime=0))
print(len(entries), "words in", len(shards), "files")
