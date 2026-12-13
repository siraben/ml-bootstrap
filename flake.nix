{
  description = "Bootstrap TinyCC through a self-hosting ML compiler ladder and a ZINC-style VM";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" ] (system:
      let
        pkgs = import nixpkgs { inherit system; };
        inherit (pkgs) lib;
        amd64 = system == "x86_64-linux";
        native = if amd64 then "amd64" else "aarch64";
        minimalBootstrap = pkgs.minimal-bootstrap;
        stage0 = minimalBootstrap.stage0-posix;
        m2libc = "${stage0.src}/M2libc";

        ccc = pkgs.callPackage ./nix/ccc-chain.nix {
          inherit minimalBootstrap;
          stdenv = pkgs.stdenvNoCC;
        };
        smoke = target: pkgs.callPackage ./nix/hcc-m1-smoke.nix {
          inherit minimalBootstrap m2libc target;
          hcc = ccc;
          pname = "ccc-smoke-${target}";
        };
        check = pkgs.runCommand "ccc-check" {
          nativeBuildInputs = [ ccc ];
          executableTests = smoke native;
        } ''
          echo 'long value;' > input.i
          for target in amd64 aarch64 riscv64 i386; do
            hcc1 --from-hcpp --target "$target" --m1-ir -o "$target.ir" input.i
            grep -qx "T $target" "$target.ir"
            size=8
            if [ "$target" = i386 ]; then size=4; fi
            grep -qx "z $size" "$target.ir"
            hcc-m1 --target "$target" "$target.ir" "$target.M1"
          done
          if hcc-m1 --target amd64 i386.ir wrong.M1 2>err; then exit 1; fi
          grep -q 'HCCIR target does not match' err
          ln -s "$executableTests" "$out"
        '';
      in {
        packages = { default = ccc; inherit ccc; };
        checks = { inherit check; } // lib.optionalAttrs amd64 {
          i386 = smoke "i386";
          aarch64 = smoke "aarch64";
          riscv64 = smoke "riscv64";
        };
        legacyPackages = {
          ccc = {
            chain = pkgs.callPackage ./nix/ccc-chain.nix { inherit minimalBootstrap; hostSeeds = true; };
            asHcc = ccc;
          };
          tests.ccc = { inherit check; };
        };
      });
}
