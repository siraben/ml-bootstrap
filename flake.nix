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

        pins = import ./nix/source-pins.nix;
        mes = pkgs.applyPatches {
          name = "gnu-mes-ccc";
          src = pkgs.fetchgit {
            url = pins.GNU_MES_URL;
            rev = pins.GNU_MES_REV;
            hash = "sha256-Az/ICAZ9TADW7eCQXqKRbFZ471DG6K9UJcIFucZVu9k=";
          };
          patches = [ ./patches/upstreams/gnu-mes-libc-hcc-bootstrap.patch ];
        };
        mesLibc = pkgs.runCommand "gnu-mes-libc-ccc" {
          BOOTSTRAP_LIB = ./scripts/lib/bootstrap.sh;
          GNU_MES_DIR = mes;
          # Both hosts use the LP64 header view, not the target ABI.
          MES_LIBC_ARCH = "x86_64";
          MES_STRTOD_SOURCE = ./nix/sources/mes-libc/strtod.c;
          MES_LDEXP_SOURCE = ./nix/sources/mes-libc/ldexp-ldexpl.c;
          MES_SETJMP_SOURCE = ./nix/sources/mes-libc/x86_64-setjmp.c;
          MES_CONFIG_SOURCE = ./nix/sources/mes-libc/config.h;
        } ''
          OUT_DIR="$out" sh ${./scripts/prepare-mes-libc.sh}
        '';
        tinyccBuild = m1ArtifactsOnly: pkgs.callPackage ./nix/tinycc-boot-hcc.nix {
          inherit minimalBootstrap m2libc mesLibc m1ArtifactsOnly;
          target = native;
          hcc = ccc;
          pname = if m1ArtifactsOnly then "tinycc-m1-ccc" else "tinycc-boot-ccc";
          patchTool = pkgs.patch;
        };
        tinycc = tinyccBuild false;
        selfhost = pkgs.runCommand "tinycc-portable-selfhost" {
          nativeBuildInputs = [ stage0.mescc-tools pkgs.patch ];
          BOOTSTRAP_LIB = ./scripts/lib/bootstrap.sh;
          HCC_BIN_DIR = ccc;
          MES_LIBC_DIR = mesLibc;
          M2LIBC_PATH = m2libc;
          HCC_SUPPORT_DIR = ./hcc/support;
        } ''
          cp -R ${tinycc.src} source
          chmod -R u+w source
          patch -d source -p1 < ${./patches/upstreams/tinycc-mescc-source.patch}
          TINYCC_DIR="$PWD/source" TINYCC_SELFHOST=1 HCC_TARGET=amd64 OUT_DIR="$PWD/result" \
            sh ${./scripts/tinycc-boot-hcc.sh}
          touch "$out"
        '';
      in {
        packages = { default = ccc; inherit ccc tinycc; } // lib.optionalAttrs amd64 {
          unkernel-demo = pkgs.callPackage ./nix/unkernel-demo.nix {
            inherit stage0 ccc mesLibc;
            tinyccSrc = tinycc.src;
            binutils = pkgs.pkgsCross.aarch64-multiplatform.buildPackages.binutils;
          };
        };
        checks = { inherit check; } // lib.optionalAttrs amd64 {
          inherit tinycc selfhost;
          i386 = smoke "i386";
          aarch64 = smoke "aarch64";
          riscv64 = smoke "riscv64";
        };
        legacyPackages = {
          ccc = {
            chain = pkgs.callPackage ./nix/ccc-chain.nix { inherit minimalBootstrap; hostSeeds = true; };
            asHcc = ccc;
            inherit tinycc;
            tinyccM1 = tinyccBuild true;
          };
          tests.ccc = { inherit check; } // lib.optionalAttrs amd64 { inherit selfhost; };
        } // lib.optionalAttrs amd64 {
          mlPkgs = import ./nix/ml-pkgs.nix { nixpkgs = nixpkgs.outPath; inherit system; };
        };
      }) // {
        # Expose a separately bootstrapped package set; a normal overlay
        # cannot change the stdenv that was used to construct its own pkgs.
        overlays.default = _: prev:
          prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "x86_64-linux") {
            inherit (self.legacyPackages.x86_64-linux) mlPkgs;
          };
      };
}
