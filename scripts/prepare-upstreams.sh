#!/usr/bin/env sh
set -eu
repo_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
. "$repo_dir/scripts/lib/bootstrap.sh"
load_source_pins "$repo_dir"
require_cmd patch
out_dir=$(abspath "${OUT_DIR:-build/upstreams}")
cache=$(abspath "${SOURCE_CACHE_DIR:-build/source-cache}")
mkdir -p "$out_dir" "$cache"

prepare() {
  name=$1
  src=$2
  patch_file=$3
  if [ -z "$src" ]; then
    src=$cache/$name
    source_checkout "$name" "$4" "$5" "$src" "$6" "${7:-}" 0
  fi
  msg "prepare $name"
  copy_writable_tree "$src" "$out_dir/$name"
  (cd "$out_dir/$name" && patch -p1 < "$repo_dir/patches/upstreams/$patch_file")
}

prepare janneke-tinycc "${TINYCC_DIR:-}" tinycc-mescc-source.patch \
  "$JANNEKE_TINYCC_URL" "$JANNEKE_TINYCC_REV" "$JANNEKE_TINYCC_ARCHIVE_URL"
prepare gnu-mes "${GNU_MES_DIR:-}" gnu-mes-libc-hcc-bootstrap.patch \
  "$GNU_MES_URL" "$GNU_MES_REV" "$GNU_MES_ARCHIVE_URL" "${GNU_MES_FETCH_REF:-}"
