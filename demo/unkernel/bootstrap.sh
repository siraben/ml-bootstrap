#!/bin/sh
set -eu
cd /seed
trap 'rc=$?; echo "Bootstrap exit: $rc"' EXIT
mark() {
  read now rest < /proc/uptime
  echo "[$now] $1"
}
if [ -f stage0.sh ]; then
  mark 'hex0 → stage0'
  sh stage0.sh
  export M2_ARCH=aarch64 M2_OS=Linux M2LIBC_PATH=/seed/M2libc
  export PATH=/seed/AArch64/bin:$PATH
  export HCC_BIN_DIR=/seed/compiler MES_LIBC_DIR=/seed/mes TINYCC_DIR=/seed/source
  mark 'M2 → VM → ML compilers → CCC'
  OUT_DIR=$HCC_BIN_DIR sh scripts/ccc-chain.sh
  mark 'CCC → TinyCC stage 1'
  OUT_DIR=/seed/build sh scripts/tinycc-boot-hcc.sh
  cd build/artifact
else
  cd source
fi
mark 'Building AArch64 runtime with TinyCC stage 1'
./tcc -dumpversion
obj=/seed/objects
compile() {
  ./tcc -c -std=c11 -I include -I /seed/mes/include -o "$obj/$1.o" "$2"
}
compile runtime /seed/support/tcc-aarch64-runtime.c
compile support /seed/support/tcc-bootstrap-support.c
compile getopt /seed/mes/lib/libgetopt.c
compile arm64 lib/lib-arm64.c
link() {
  compiler=$1
  shift
  "$compiler" -nostdlib "$obj/crt1.o" -I . -I include -I /seed/mes/include "$@" \
    "$obj/runtime.o" "$obj/syscalls.o" "$obj/support.o" "$obj/getopt.o" "$obj/arm64.o"
}
previous=./tcc
for stage in 2 3 4; do
  mark "Building TinyCC stage $stage"
  link "$previous" -D__linux__=1 tcc.c -o "tcc-stage$stage"
  previous=./tcc-stage$stage
done
cmp tcc-stage3 tcc-stage4
sha256sum tcc-stage3 tcc-stage4
printf '%s\n' 'int main(void) { return 6 * 7; }' > check.c
link ./tcc-stage4 check.c -o check
rc=0
./check || rc=$?
test "$rc" = 42
mark 'TinyCC verified: stages 3 and 4 match; compiled program returned 42.'
