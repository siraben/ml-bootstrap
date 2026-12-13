{ runCommand, fetchurl, fetchgit, patch, binutils, qemu, stage0, ccc, tinyccSrc, mesLibc }:
let
  pins = import ./source-pins.nix;
  seeds = fetchgit {
    url = pins.STAGE0_POSIX_URL;
    rev = pins.STAGE0_POSIX_REV;
    fetchSubmodules = true;
    hash = "sha256-7ttlkYWAsVZuQpmxDrcxvnpIkaeGYEFmUY7PdmBtNOI=";
  };
  sdk = fetchurl {
    url = "https://registry.npmjs.org/unkernel/-/unkernel-0.3.0-261130-3ef745b.tgz";
    hash = "sha256-XBx94mY6bvWmasUnyOXrbLwrgV8PXY0IoPYnXat37pA=";
  };
  xterm = fetchurl {
    url = "https://registry.npmjs.org/@xterm/xterm/-/xterm-5.5.0.tgz";
    hash = "sha256-vZVPpyGHIXAYjMXX6D6I2zyDyaGKTo0kwng9JkkfWdI=";
  };
  fit = fetchurl {
    url = "https://registry.npmjs.org/@xterm/addon-fit/-/addon-fit-0.10.0.tgz";
    hash = "sha256-kXrESXJFPV7tUu3B5QJgx2OYzkjPIpDC5gZxECu6CzM=";
  };
  site = ../demo/unkernel;
  tools = "${binutils}/bin/${binutils.targetPrefix}";
in
runCommand "ml-bootstrap-unkernel" {
  nativeBuildInputs = [ stage0.mescc-tools patch ];
  MES_LIBC_DIR = mesLibc;
  HCC_BIN_DIR = ccc;
  HCC_SUPPORT_DIR = ../hcc/support;
  M2LIBC_PATH = "${seeds}/M2libc";
  TCC_RUNNER = "${qemu}/bin/qemu-aarch64";
} ''
  mkdir -p "$out"/{sdk,xterm,fit} common/objects
  tar -xzf ${sdk} --strip-components=1 -C "$out/sdk"
  tar -xzf ${xterm} --strip-components=1 -C "$out/xterm" package/LICENSE package/css/xterm.css package/lib/xterm.js
  tar -xzf ${fit} --strip-components=1 -C "$out/fit" package/LICENSE package/lib/addon-fit.js
  cp ${site}/{index.html,demo.mjs} "$out/"
  cp ${site}/bootstrap.sh common/
  cp -R ${mesLibc} common/mes
  cp -R ${tinyccSrc} common/source
  chmod -R u+w common/source
  patch -d common/source -p1 < ${../patches/upstreams/tinycc-mescc-source.patch}
  cp -R ${../hcc/support} common/support
  # Only the self-link step needs GNU-assembled startup and syscall stubs.
  for name in crt1 syscalls; do
    ${tools}as -o tmp.o common/support/tcc-aarch64-$name.s
    ${tools}objcopy -R .data -R .bss tmp.o common/objects/$name.o
  done
  pack() {
    tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -czf "$out/$1.tar.gz" -C "$1" .
  }
  cp -R common checkpoint
  HCC_TARGET=aarch64 OUT_DIR="$PWD/build" TINYCC_DIR="$PWD/common/source" \
    sh ${../scripts}/tinycc-boot-hcc.sh
  cp build/artifact/{tcc,config.h} checkpoint/source/
  # Embed the guest include path, not the Nix sandbox path, on self-build.
  substituteInPlace checkpoint/source/config.h \
    --replace-fail "$PWD/build/include" /seed/build/include
  pack checkpoint

  mv common stage0
  cp -R ${seeds}/{AArch64,M2libc,M2-Planet,M2-Mesoplanet,mescc-tools,aarch64.answers,after.kaem} stage0/
  install -Dm555 ${seeds}/bootstrap-seeds/POSIX/AArch64/hex0-seed stage0/hex0-seed
  cp ${site}/stage0.sh stage0/
  cp -R ${../scripts} stage0/scripts
  cp -R ${../ccc} stage0/ccc
  cp -R ${../hcc} stage0/hcc
  pack stage0
''
