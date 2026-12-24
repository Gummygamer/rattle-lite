# Rattle

This folder contains the Rattle language: its compiler, program logic, standard library and examples. If you are new to Rattle, build the compiler below and then read [the guide](docs/GUIDE.md).

## Rattle Lite

### Runtime and Developer modes

Run from `rattle/`. Both modes use the executable in `build/rattle` as their
seed and refuse to start a compiler bootstrap implicitly. Install it with
`./bootstrap/install-community.sh` or supply your own compatible compiler.
The distribution includes a seed, Bazel and a parser. Its launcher is
`./bin/rattle-lite` from the extracted directory.

```sh
./rattle-lite runtime prepare
./rattle-lite runtime parse bootstrap/parser/src/main.rt
./rattle-lite runtime bazel build //tests/prover/claims/never_panics
./rattle-lite runtime verify //tests/prover/claims/never_panics
```

Runtime forwards other arguments to the installed compiler. Use the Bazel
wrapper for adaptive concurrency and Lite memory settings. Set
`RATTLE_MAX_JOBS=1` to limit concurrent jobs. These settings are scheduling
hints and cannot bound a single proof's memory consumption.

```sh
./rattle-lite developer code //compiler/syntax
./rattle-lite developer trial //compiler/syntax:syntax
./rattle-lite developer verify //compiler/syntax:syntax
./rattle-lite developer build
./rattle-lite developer run --help
./rattle-lite developer check
./rattle-lite developer release
```

Developer builds the edited compiler with its AnTT image at
`bazel-bin/compiler/cli/rattle/rattle.lite`. The first build compiles the
dependency graph. Subsequent builds reuse Bazel outputs for unchanged actions
in the same checkout. Keep Bazel's output directory on persistent storage.
Changing the seed, flags, worker count or shared interfaces can invalidate
many actions. A seed that cannot read new syntax or logic may require an
intermediate compiler or a fresh source bootstrap.

* `code` builds a library's code and dependencies. `build` links an unproved
  development compiler. `run` rebuilds it as needed and forwards arguments.
* `trial` uses an incremental theorem cache for one crate and accepts
  `--only PREFIX`. This is preliminary feedback. `verify` requests the
  theorem output group for a selected target and its dependencies.
* `check` runs the compiler proof and verdict suites using the installed seed.
  Neither the seed nor the linked compiler executable has a correctness theorem.
* `release` requires a clean Git checkout and source prerequisites. It builds
  from AnTT in an isolated clone at `build/releases/<commit>/source/rattle`,
  compares stages 4 and 5 and runs the suites with the resulting compiler.
  Rerun after interruption to resume the same revision. It leaves the seed
  untouched. Allow substantial time and disk space for each release revision.

### Prebuilt compiler

On Linux x86-64 with AVX2, run these commands from this directory.

```sh
./bootstrap/install-community.sh
./rattle-lazy prepare
./rattle-lazy bazel build //tests/prover/claims/never_panics
./rattle-lazy parse bootstrap/parser/src/main.rt
```

The installer checks the archive and executable SHA-256 hashes for the
[unofficial build](https://github.com/Kulikov2001/rattle/releases/tag/unofficial-build-3237c14).
This requires trusting a third-party binary. With an executable at `build/rattle`,
ordinary builds and verification skip source bootstrap. The Lite Bazel wrapper
selects concurrency from available memory and CPUs on each invocation.
The standalone syntax parser has a separate cache and may require a first build.
Use Bazel on PATH or install it at `build/tools/bazel`.

### Source alternative

This fork adds an opt-in low-concurrency build for x86-64 Linux. With the
[upstream prerequisites](#building-from-source) installed, run from this directory:

```sh
(cd ../antt && rustup target add x86_64-unknown-linux-musl)
./bootstrap-lite.sh
echo hello | bazel run --config=lite //tests/programs/cat
bazel test --config=lite //compiler:proved //compiler:verdicts
```

### Build on demand

Run from the Rattle subdirectory. Use a clean Git checkout for local bootstrap.
Without a local compiler, the first request builds through the earliest compiler that includes the
prover (stage 2). That compiler is slow. Stage 3 improves speed. Only the
full option checks the two optimized builds for byte equality.

```sh
./rattle-lazy prepare                         # print the compiler path
./rattle-lazy bazel build //tests/programs/cat
./rattle-lazy --dev prepare                   # upgrade to stage 3
./rattle-lazy --full prepare                  # complete all five stages
```

Unlike the one-job Lite bootstrap, lazy requests use CPU affinity, cgroup
quotas and available memory to choose concurrency. They reserve 2 GiB
and budget 4 GiB per job, with at least one job. This is a scheduling
estimate, not a memory limit. Set `RATTLE_MAX_JOBS=1` to cap concurrency.
The launcher also forwards compiler arguments. To share an existing trusted
bootstrap, point `build/lazy-source` at its build directory. This waits for
the requested stage in that directory, preferring the finished compiler.
It never starts or cancels the other build. Direct mode can reuse the shared
bootstrap’s named core and matching MIR batches while its checkpoint exists. Remove the symlink for local
bootstrapping. A shared compiler must match your sources.

For a core-only test with no program verification, bypass stages 1–5:

```sh
./rattle-lazy --unproved tests/prover/claims/never_panics/src/main.rt build/demo
```

This runs AnTT and the reference compiler on core and the input crate.
Use a dedicated source directory containing only that crate, without spaces
in the path. Choose a new output file. The backend proof is checked, but
the [reference frontend](reference/README.md) skips contracts, borrows and
other checks. The executable has no program safety guarantee. Even a small
example can take minutes. Normal requests never fall back to this mode.

### Use the parser before stage 1 finishes

```sh
./rattle-lazy parse --plan
./rattle-lazy parse --prepare
./rattle-lazy parse tests/prover/claims/never_panics/src/main.rt
```

The parser command links Rattle's own lexer and parser with a small driver.
Its dependency graph contains 12 of the 76 stage 1 crates. It parses a
single UTF-8 file, including the bodies of top-level functions. It does
not follow module files or check nested method bodies, names, types, borrows
or contracts. Exit status 0 indicates syntax acceptance, 1 a syntax error
and 2 an input error. Use only trusted input. This parser was bootstrapped
without program proofs.

With a trusted shared build, preparation reads the original item IDs and
translation intervals from the cache. It needs the named crates and the
selected MIR batches, but never waits for the shared compiler to link.
If the cache is incomplete, try again after the indicated batch is available.
Without a shared build, preparation boots AnTT and translates only the
parser dependency graph and driver. This cold path can still take substantial
time and RAM. The executable stays under `build/parser/`. Run
`bootstrap/check-parser.sh` for the parser smoke tests.

### Stage 1 and proof-only requests

```sh
./rattle-lazy stage1 --plan
./rattle-lazy stage1 core
./rattle-lazy stage1 --finish
./rattle-lazy verify --plan
./rattle-lazy verify --prepare
./rattle-lazy verify //tests/programs/cat
```

A stage 1 crate request names the prefix through that crate to preserve
numeric IDs, translates the selected crate to MIR, and defers assembly.
The local checkpoint keeps earlier translations for later requests. On a
shared serial bootstrap with a prepared MIR schedule, a request can compute
a future batch ahead of the main worker. This requires write access to the
trusted build. It publishes completed evaluations without replacing existing
ones. Only the original worker assembles the shared compiler. Its memory
monitor excludes the separate prefetch process. A saved crate is not a
runnable compiler. Finishing stage 1 still needs the complete compiler graph.

With an installed compiler, verification uses its prover directly.
Without one, the experimental proof command requires a stage 1 executable. With a shared
build it returns status 3 while waiting for that prerequisite. Locally it can
build stage 1. It generates a reduced CLI from upstream proof steps and builds
its dependency closure, saving each crate’s interface, codegen interface and
object under `build/prover-cache`. Input hashes include the compiler and
dependency keys. Bazel caches the target’s proof actions separately. Use
only trusted caches. Keep the original compiler sources available.

The proof target is a proved library or ordinary binary. A library requests
its theorem and dependencies. A binary requests a verdict with `--mir`,
including the program checks, without executable generation. Foreign images
and inline assembly are unsupported. This path has passed Bazel analysis and
simulated cache tests. Building the reduced CLI and checking a real target
still require validation on a finished stage 1. No direct-mode executable
inherits a proof from this separate path.

### Resuming an interrupted Lite bootstrap

Start from a clean Git checkout. Run `./bootstrap-lite.sh` again after an
interruption. Keep the checkout and its ignored `build/` directory in place.
Cargo reuses its artifacts, stage 1 reuses saved AnTT evaluations, and
completed compiler stages are reused. Assembly can repeat. An interrupted
stage 2–5 starts again from the beginning of that stage. The final byte
comparison still runs. Only resume your own trusted build directory.

A changed revision or dirty checkout blocks recovery. Restore the original
sources or explicitly discard the checkpoint with `./bootstrap-lite.sh --fresh`.
The regular bootstrap and builds given an existing compiler start over.
Automatic login recovery requires a user service invoking
`bootstrap/resume-login.sh` on a Linux system with cgroup v2 memory accounting
and GNU time. Run `bootstrap/check-resume.sh` to test recovery with mock stages.

The bootstrap uses one Cargo job, one stage-one checker job and one crate
step at a time. The temporary AnTT executable uses the upstream fast rebuild
settings (no fat LTO, 16 codegen units). The embedded prover keeps its
original release profile. All five stages still run, including the initial
backend proof check on a fresh build and the final byte comparison.

The Bazel profile runs one action at a time, caps Rattle and AnTT worker
requests at two, and releases analysis state between builds. Direct compiler
invocations can use `build/rattle build --threads 2` with their normal inputs.
Expect longer builds. A single proof or linker can still need substantial
RAM. No lower memory minimum has been established.

The profile leaves the proof rules, kernel, axioms, and verification limits
unchanged. Bootstrap equality alone establishes no correctness theorem.
See the [trust assumptions](docs/THREAT_MODEL.md). For upstream scheduling,
use `./bootstrap.sh` and omit `--config=lite`. Both modes share build outputs,
so run only one bootstrap at a time.

## How it works

- **Contracts**: Functions declare `requires` and `ensures` contracts written in AnTT. The compiler turns each function into proof obligations, discharges the routine ones from the borrow checker, and leaves the rest to a tactic or [handwritten proof](docs/BY_HAND.md).
- **Verified unsafe code**: `unsafe` blocks are verified along with everything else, so a verified program without foreign code has no undefined behavior.
- **A Rust dialect**: Rattle supports a Rust dialect, similar to how Rust handles editions. You can start from [ordinary Rust](tests/dialect/README.md) without contracts and get memory safety proofs, often without manual proof effort.
- **A verified backend**: Proofs are about MIR, the compiler's intermediate representation, and [the backend's theorem](compiler/backend/refinement/README.md) carries them down to the executable for programs without foreign code. The front end, which lowers source to MIR, is proven memory safe apart from its calls into AnTT, but we trust it to be correct.
- **Self-hosting**: The compiler is written in Rattle and [bootstraps from AnTT](#bootstrapping).

## Bootstrapping

The Rattle compiler is written in Rattle, so something else has to compile it first. We use AnTT for this, which means that you can [build the whole toolchain from source](#building-from-source) without a prebuilt Rattle binary.

1. **Build AnTT**: Cargo builds AnTT, which can run programs as well as check proofs. This currently trusts the production implementation of AnTT in Rust.
2. **Build a first compiler**: AnTT runs a small Rattle compiler that is itself written in AnTT, with a reference front end and a simple, verified backend. This compiles the real compiler's source into an executable.
3. **Self-host**: The compiler then rebuilds itself multiple times, ending with two O3 builds that must match byte for byte.

The final `rattle` executable is not verified, since it statically links AnTT and we build it without checking proofs. To avoid trusting it to check its own backend, we also [recheck those proofs](bootstrap/recheck/README.md) with AnTT alone. See [the bootstrap's README](bootstrap/README.md) for each stage and what is trusted.

## Limitations

Rattle only supports x86-64 Linux. The language and standard library are [incomplete](docs/GUIDE.md#what-is-missing).

A verified program can still abort by running out of stack or heap, and the backend's theorem allows a stack overflow at any call. [The threat model](docs/THREAT_MODEL.md) enumerates the trusted base and lists known holes.

## Getting started

You will need x86-64 Linux with AVX2, 16 GiB of memory, about 10 GB of disk, network access, gcc, and [Bazelisk](https://bazel.build/install/bazelisk) installed as `bazel`. [Build the compiler from source](#building-from-source), which takes four to six hours and also needs rustup and 32 GiB of memory, and then run the following from this folder.

```sh
echo hello | bazel run //tests/programs/cat   # prove a program that copies its input, and run it
bazel test //tests/runner/stack:stack_test    # run a crate's #[test] functions
```

The first build checks the logic and standard library, which takes about 5 minutes on 12 cores. See [`tests/outside`](tests/outside) for how to use Rattle from your own Bazel module.

## Building without proofs

`rattle build --unproved` skips all proofs, which is the fastest way to iterate. Rattle makes no guarantees for these builds, and even safe code can corrupt memory.

```sh
bazel build --output_groups=code //library/{core,os,access,heap,global,alloc,std}
build/rattle build --unproved --crate-name bank --output build/bank \
    --library-crates core,os,access,heap,global,alloc,std \
    $(for c in core os access heap global alloc std; do echo $c=bazel-bin/library/$c/$c.rti; done) \
    bank=tests/first_programs/bank/src/main.rt,core,std
build/bank
```

## Building from source

Bootstrapping the compiler takes four to six hours on 12 cores with 32 GiB of memory. You will need [rustup](https://rustup.rs), network access, Bash 4.4 or later, the GNU command line tools (coreutils 8.31 or later), and the x86 model in `../x86-model`. Then run:

```sh
(cd ../antt && rustup target add x86_64-unknown-linux-musl)
./bootstrap.sh
```

This builds AnTT with Cargo, uses AnTT to build a first compiler, and then rebuilds the compiler with itself four times, checking that the last two builds match byte for byte. The result is in `build/rattle`. A healthy run can be silent for an hour, and it prints a harmless note that some functions aren't compiled. After editing the compiler or the logic, run `./bootstrap.sh build/rattle` to rebuild from your existing compiler in about 45 minutes.

## Testing

The tests run unverified programs, so we recommend running them in a sandbox. These take about 90 and 45 minutes on 12 cores, and you should allow 32 GiB of memory and 100 GB of disk.

```sh
bazel test --define checked=off //...              # tests, and proofs of the logic, library and examples
bazel test //compiler:proved //compiler:verdicts   # the compiler's own proofs
```

The `rattle` executable checks these proofs itself, and it is not verified since it links AnTT and musl. You can [recheck the backend's proofs](bootstrap/recheck/README.md) with AnTT alone.

## Layout

| Folder | Contents |
|---|---|
| `compiler/` | The compiler, as ordinary Rattle crates |
| `library/` | `core`, `alloc`, `std` and the allocators, with their proofs |
| `logic/` | The semantics of MIR and the program logic, as AnTT libraries |
| `bootstrap/`, `reference/` | The backend and front end, written in AnTT, that bootstrap the compiler |
| `examples/` | Larger verified programs, such as [a compiler](examples/exprc/README.md), [zlib](examples/zlib/README.md) and [a ray tracer](examples/ray_tracer/README.md) |
| `tests/` | Compiler tests and [smaller verified programs](tests/programs/README.md) |
| `docs/` | The guide, the threat model, and references for [macros](docs/MACROS.md) and handwritten proofs |
| `tools/` | [The formatter](tools/format/README.md), [a tracer](tools/tracer/README.md) and other utilities |
| `bazel/`, `antt/` | Bazel rules and links to AnTT's libraries |
| `third_party/` | Ported code, and the licenses of the projects that Rattle builds on |

Each crate keeps its specifications in `specs/` and its proofs in `proofs/`. See [RELATED_WORK.md](RELATED_WORK.md) and [NOTICE](NOTICE) for the work that Rattle builds on.
