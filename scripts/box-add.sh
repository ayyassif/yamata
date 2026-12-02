#!/usr/bin/env bash
set -euo pipefail

name=$1
local_box=$2
release_box=$3
url=$4
digest=$5

if [[ -s "$local_box" ]]; then
  echo "Using local build: $local_box"
  if [[ -s "$local_box.sha256" ]]; then
    (cd "$(dirname "$local_box")" && sha256sum -c "$(basename "$local_box").sha256")
  fi
  tar -tzf "$local_box" >/dev/null
  exec vagrant box add --force "$name" "$local_box"
fi

echo "Using release box: $url"
mkdir -p "$(dirname "$release_box")"
checksum="$release_box.sha256"
box_tmp="$release_box.part.$$"
checksum_tmp="$checksum.part.$$"
trap 'rm -f -- "$box_tmp" "$checksum_tmp"' EXIT

download() {
  echo "Downloading $1"
  curl -fL --retry 3 --output "$2" "$1" || {
    echo "Could not download $1. To build locally, run 'make build'." >&2
    return 1
  }
}

box=$release_box
sidecar=$checksum
if [[ ! -s "$checksum" ]]; then
  download "$url.sha256" "$checksum_tmp"
  sidecar=$checksum_tmp
fi
if [[ ! -s "$release_box" ]]; then
  download "$url" "$box_tmp"
  box=$box_tmp
fi

if ! printf '%s  %s\n' "$digest" "$box" | sha256sum -c - ||
   ! awk -v digest="$digest" -v file="$(basename "$release_box")" '
     NR == 1 && $1 == digest && ($2 == file || $2 == "*" file) { valid = 1 }
     END { exit !(NR == 1 && valid) }
   ' "$sidecar" ||
   ! tar -tzf "$box" >/dev/null; then
  echo "Release verification failed for $box or $sidecar. Run 'make clean-release' before retrying." >&2
  exit 1
fi

if [[ "$box" == "$box_tmp" ]]; then mv -- "$box_tmp" "$release_box"; fi
if [[ "$sidecar" == "$checksum_tmp" ]]; then mv -- "$checksum_tmp" "$checksum"; fi
vagrant box add --force "$name" "$release_box"
