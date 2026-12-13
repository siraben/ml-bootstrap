# Linux imports minimal-bootstrap before applying package overlays. Intercept
# exactly that import, preserving the pinned nixpkgs staging logic afterwards.
{ nixpkgs, system }:
assert system == "x86_64-linux";
let
  pkgs = nixpkgs + "/pkgs";
  linux = pkgs + "/stdenv/linux";
  minimal = pkgs + "/os-specific/linux/minimal-bootstrap";
  bootstrap = args:
    (import minimal args).overrideScope (final: prev:
      (import ./ml-seed.nix {
        inherit minimal;
        inherit (args) lib fetchurl;
        inherit (final) kaem stage0-posix mes-libc;
      }) // {
        # The upstream aggregate includes a Mes interpreter version test.
        # Keep the other probes, testing the replacement compiler instead.
        tests = prev.tests // {
          bootstrap-chain = final.kaem.runCommand "ml-bootstrap-chain-test" { } ''
            ${args.lib.concatMapStringsSep "\n" (name: "echo ${final.${name}.tests.get-version}") [
              "bash" "bash_2_05" "binutils" "bison" "bzip2" "coreutils-musl"
              "diffutils" "findutils" "gawk" "gawk-mes" "gnugrep" "gnum4"
              "gnumake-musl" "gnused" "gnused-mes" "gnutar" "gnutar-latest"
              "gnutar-musl" "gzip" "heirloom" "python" "xz"
            ]}
            echo ${final.musl.tests.hello-world}
            echo ${final.tinycc-mes.compiler.tests.chain}
            echo ${final.tinycc-musl.compiler.tests.hello-world}
            mkdir ''${out}
          '';
        };
      });
  importStage = path:
    if toString path == minimal then bootstrap
    else if toString path == linux + "/stage0.nix" then builtins.scopedImport { import = importStage; } path
    else import path;
  stages = builtins.scopedImport { import = importStage; } (linux + "/default.nix");
in import nixpkgs {
  inherit system;
  config = { };
  stdenvStages = { lib, localSystem, config, overlays, ... }:
    stages { inherit lib localSystem config overlays; };
  overlays = [ (final: _: { minimal-bootstrap = final.stdenv.minimal-bootstrap; }) ];
}
