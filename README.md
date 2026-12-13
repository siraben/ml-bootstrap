# ml-bootstrap

Bootstrap TinyCC through a small ML dialect, without an existing ML compiler.
M2-Planet builds a tree-walking interpreter and a ZINC-style bytecode VM.
The interpreter runs the first ML compiler on its own source. From there,
each compiler builds the next until the language can express a C frontend.

```text
stage0 → M2-Planet → interpreter + VM
  → data-lambda → algebraic data types → nested patterns → uncurrying
  → ML type checker → CCC → HCCIR → hcc-m1 → TinyCC
```

## Build and test

On x86_64 Linux with Nix flakes enabled:

```sh
nix build                       # M2-built CCC toolchain
./result/bin/hcpp tests/hcc/m1-smoke/examples/preprocessor-correctness.c
nix build .#tinycc              # build TinyCC and its final libraries
nix flake check                 # four smoke targets and both TinyCC builds
```

For a portable build without Nix, run `TINYCC_SELFHOST=1 sh scripts/bootstrap-ccc.sh`
on amd64 Linux. It fetches the pinned inputs and writes `build/tinycc-boot-ccc/bin/tcc`.

The self-host check compares the second and third TinyCC executables byte
for byte. This tests reproducibility, not the absence of compiler bugs.
Nix, shell tools and the host environment still participate in the build.

## Read the compilers

1. [data-lambda](ccc/docs/lambda-ladder.md) compiles closures and function
   calls directly to [binary bytecode](ccc/docs/mzbc.md). Its VM-built image
   must match the one produced by the interpreter.
2. The [next stages](ccc/stages/README.md) add algebraic data types and
   nested patterns. They emit textual assembly. An optional uncurrying pass
   lets saturated calls avoid allocating intermediate closures.
3. The [Hindley–Milner checker](ccc/mlc/mltc.ml) checks itself, the compiler
   stages and both [CCC frontends](ccc/cc/PORTING.md). The C compiler emits
   textual HCCIR for the vendored [`hcc-m1` backend](hcc/cbits/hcc_m1.c).

## Browser demo

[Run TinyCC in an AArch64 unkernel terminal](demo/unkernel/README.md).
Start from a CCC-built TinyCC checkpoint or build the full ML ladder from
hex0. Both routes compare TinyCC stages 3 and 4 and run a compiled C program.

## Bootstrap nixpkgs through ML

On x86_64 Linux, `mlPkgs` is a separate import of the pinned nixpkgs. It
[replaces the first TinyCC](nix/ml-pkgs.nix) in Linux stage0, **before**
nixpkgs constructs its standard environment. [The seed builder](nix/ml-seed.nix)
runs the ML ladder under `kaem` and uses CCC to compile TinyCC. It keeps the
Mes C library sources but needs neither the Mes interpreter nor MesCC.

```text
hex0 → M2 → ML → CCC → TinyCC → musl → GCC → glibc → stdenv → packages
```

This changes the bootstrap for dependencies too. The final packages use
normal nixpkgs compiler wrappers, not TinyCC directly. Expect a large rebuild
on the first invocation, even for Hello.

```sh
nix build .#mlPkgs.hello
./result/bin/hello
# Hello, world!

nix build .#mlPkgs.vim
./result/bin/vim --version
```

In another flake with `ml-bootstrap` as an input:

```nix
let
  pkgs = import nixpkgs {
    system = "x86_64-linux";
    overlays = [ ml-bootstrap.overlays.default ];
  };
in pkgs.mlPkgs.hello
```

The overlay exposes this package set under `pkgs.mlPkgs` without changing
`pkgs.hello`. To inspect a smaller milestone or trace build dependencies:

```sh
nix build .#mlPkgs.minimal-bootstrap.tinycc-mes.compiler
nix why-depends --derivation .#mlPkgs.vim .#mlPkgs.minimal-bootstrap.tinycc-bootstrappable.compiler
```

The stage0 import hook depends on the pinned nixpkgs layout. It does not
change upstream package sources or remove dependencies on Nix, the kernel,
source fetchers, or any prebuilt inputs a package explicitly requests.

## Portable bootstrap timings (through TinyCC, excluding GCC)

**102.29 seconds from the stage0 seeds to self-hosted TinyCC** on a Linux
system. These are medians of three serial runs of `TINYCC_SELFHOST=1 sh
scripts/bootstrap-ccc.sh`, each pinned to the same core with a fresh output
directory. Source downloads were cached. Each run rebuilt the six stage0
tools, verified their hashes and compared TinyCC stages 2 and 3.

| Stage | Wall time |
|---|---:|
| Prepare and patch sources | 0.08 s |
| stage0 seeds → verified M2 tools | 20.66 s |
| Prepare Mes libc | 0.46 s |
| M2 builds the VM and seed interpreter | 2 s |
| data-lambda and ADT compiler | 5 s |
| Assembler and pattern compiler | 10 s |
| Uncurrying and optimized assembler | 5 s |
| ML checker and stage type checks | 4 s |
| C frontend (`ccc-cc1`) | 21 s |
| Preprocessor (`ccpp`) | 5 s |
| M1 backend (`hcc-m1`) | 2 s |
| TinyCC through self-host | 27.63 s |
| **Total including stage0** | **102.29 s** |

Starting instead with M2 and prepared inputs, the compiler ladder took
53.41 s and the median through TinyCC was **81.07 s**. Peak RSS was
436 MiB. The [compiler script](scripts/ccc-chain.sh) reports whole seconds
and includes each frontend's type check in its build time. Medians and
rounded stage times need not add up to the measured total.

To see stage timings from a local Nix build, run `nix log .#ccc.asHcc`.
Build logs may be unavailable for cached outputs.

## Develop with OCaml

For faster iteration, compile the same frontend sources with `ocamlopt`.
This is optional and outside the bootstrap path.

```sh
nix shell --inputs-from . nixpkgs#ocaml nixpkgs#gcc -c sh scripts/ccc-native.sh
ccc/build/native/bin/hcpp tests/hcc/m1-smoke/examples/preprocessor-correctness.c
nix shell --inputs-from . nixpkgs#ocaml -c sh ccc/tests/crosscheck.sh
```

## Origins and license

The M1 backend, runtime support, executable tests and TinyCC build machinery
are adapted from [blynn-bootstrap](https://github.com/siraben/blynn-bootstrap/tree/1de20151ee10aed95bc5cfc16ee724e47432f8c5).
They are included here; the bootstrap does not fetch or build Blynn.

GPL-3.0-only. See [LICENSE](LICENSE).
