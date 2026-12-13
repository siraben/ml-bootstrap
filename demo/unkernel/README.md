# TinyCC in an AArch64 browser terminal

Open the [live checkpoint](https://siraben.github.io/ml-bootstrap/) or
[bootstrap from hex0](https://siraben.github.io/ml-bootstrap/?stage0).

To serve the site locally on x86_64 Linux:

```sh
nix build .#unkernel-demo
python3 -m http.server 18471 --bind 127.0.0.1 --directory result
```

Open a terminal below, then click the button or type `bootstrap`.
Reload the page to start with a fresh guest.

- [Checkpoint](http://127.0.0.1:18471/): the host's M2-built CCC cross-compiles
  TinyCC stage 1. QEMU checks its version before packaging. In the browser,
  this compiler builds its runtime and three more generations of TinyCC.
- [Full bootstrap](http://127.0.0.1:18471/?stage0): a separate payload contains
  no TinyCC executable or precompiled ML images. Starting with AArch64
  `hex0-seed`, the guest verifies six stage0 hashes, builds the ML compiler
  ladder and CCC, and compiles TinyCC stage 1 before the same self-build.
  Keep the tab open. This mode requests 2 GiB of guest memory.

Both modes compare stages 3 and 4 byte for byte, print their SHA-256 hashes,
and use stage 4 to compile and run a C program that must return 42. The guest
runs on [unkernel](https://github.com/pithings/unkernel). The guest OS and
shell utilities, prepared sources and Mes headers are inputs. Two startup
and syscall objects assembled by GNU binutils are used for self-linking,
not to produce stage 1.

## Browser test

With the server running, use Node.js and Chromium to exercise the button
and check the guest console:

```sh
export DEMO_URL=http://127.0.0.1:18471/
export PLAYWRIGHT_CORE=$(nix build --inputs-from . --no-link --print-out-paths nixpkgs#playwright-driver)
export CHROMIUM=$(command -v chromium)
node demo/unkernel/test.cjs
node demo/unkernel/test.cjs --stage0
```

The browser workflow runs the checkpoint on pull requests. The long run
is opt-in via workflow dispatch. Pushes to `demo/unkernel` and `master`
publish the tested site through GitHub Pages.
