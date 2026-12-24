#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Assemble the proof-only command from the same sources as the full compiler."""
from pathlib import Path
from shutil import copyfile

src = Path("compiler/cli/rattle/src")
dest = Path("build/prover-cli/src")
(dest / "proofs").mkdir(parents=True, exist_ok=True)

def section(module, start, stop):
    text = (src / (module + ".rt")).read_text()
    begin = text.index(start)
    return text[begin:text.index(stop, begin)]

def replace(text, before, after):
    if text.count(before) != 1:
        raise ValueError(f"upstream CLI changed near {before!r}")
    return text.replace(before, after)

for module in ["assembly", "axioms", "ids", "inputs", "sources", "testing", "proofs/beside"]:
    copyfile(src / (module + ".rt"), dest / (module + ".rt"))

main = (src / "main.rt").read_text()
for module in ["build", "config", "expand", "foreign", "hosted", "interpret", "notes"]:
    main = replace(main, f"mod {module};\n", "")
main = replace(main, "Arguments, Level, Step", "Arguments, Step")
main = replace(main, "        Step::Expand => expand::run(&arguments, &pool),\n", "")
main = replace(main, section("main", "        Step::Verdict if", "        Step::Interface"),
    """        Step::Verdict if arguments.writes_mir => proofs::verdict(&arguments, &pool),
        Step::Verdict | Step::Interpret | Step::Build | Step::Bodies | Step::Export | Step::Expand =>
            Err(String::from("error: this command checks proofs and writes MIR only")),
""")
(dest / "main.rt").write_text(main)

proofs = (src / "proofs.rt").read_text()
proofs = replace(proofs, section("proofs", "/// For a program that calls foreign code.", "/// This and the notes"), "")
proofs = replace(proofs, "crate::proved::write_executable(arguments, &verdict, ids, config, pool)",
                 'Err(String::from("error: verdict requires --mir"))')
(dest / "proofs.rt").write_text(proofs)
(dest / "proved.rt").write_text("""use crate::bodies;
use crate::ids::Ids;
use cli::arguments::Arguments;
use cli::{disk, mir_file};
use prover::Verdict;

""" + section("proved", "/// For another backend.", "/// The second clause"))
(dest / "bodies.rt").write_text("""use cli::disk;
use cli::header::Kind;
use limits::CompilationConfig;
use mir_library::Bodies;

#[never_panics]
#[unconfined]
""" + section("bodies", "pub fn read_all(", "#[never_panics]"))

# Only the dependencies of the selected command modules. The bootstrap
# reader expects the same label format as the upstream BUILD files.
names = set("""antt mir_library codegen link_versions runtime base cli driver elaborate
encoding goals limits mir pool known_logic prover statements resolve types std""".split())
labels = []
for line in (src.parent / "BUILD.bazel").read_text().splitlines():
    label = line.strip().strip('",')
    name = label.split("/")[-1].split(":")[-1]
    if label.startswith("//") and name in names:
        labels.append(line)
        names.remove(name)
if names:
    raise ValueError(f"Missing dependencies: {names}")
(dest.parent / "BUILD.bazel").write_text("\n".join(labels) + "\n")
