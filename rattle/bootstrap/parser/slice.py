# SPDX-License-Identifier: Apache-2.0
"""Select the original intervals without renumbering any cached declaration."""
import re
import sys
from pathlib import Path

work, out = map(Path, sys.argv[1:])
wanted = set((out / "names").read_text().split())
selected = wanted.copy()
starts = {}
for line in (work.parent / "bootstrap.crates").read_text().splitlines():
    name = line.split()[0]
    with (work / ("Crate_" + name)).open("rb") as stream:
        first = re.match(rb"record \{failures = \[\]; count = ([0-9]+);", stream.read(128))
    if not first:
        sys.exit("Incomplete declaration cache for " + name)
    starts[int(first[1])] = name
start = 0
for end in map(int, re.findall(r"\d+", (work / "Ends").read_text())):
    if start in starts:
        current = starts[start]
        wanted.discard(current)
    if end <= start:
        sys.exit("Invalid MIR interval")
    if current in selected:
        print(start, end, current)
    start = end
if wanted:
    sys.exit("Missing stage 1 crates: " + ", ".join(sorted(wanted)))
