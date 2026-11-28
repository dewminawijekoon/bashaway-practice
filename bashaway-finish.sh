#!/usr/bin/env bash
# Usage: ./bashaway-finish.sh <question.zip>
# Extracts the original zip into the root folder as <name>/ (untouched, no cleanup) and copies the
# finished execute.sh from testground/work/<name>/ into it. Run only after the tests pass.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TG="$ROOT/testground"

[[ $# -eq 1 && -f $1 ]] || { echo "usage: $0 <question.zip>" >&2; exit 2; }

ZIP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
NAME="$(basename "$ZIP" .zip)"
[[ -n $NAME && $NAME != . && $NAME != .. && $NAME != testground ]] || { echo "bad zip name" >&2; exit 2; }
WORK="$TG/work/$NAME"
DEST="$ROOT/$NAME"

[[ -f $WORK/execute.sh ]] || { echo ">> No execute.sh in $WORK" >&2; exit 2; }

extract_zip() {
  local zip="$1" dest="$2" tmp
  tmp="$(mktemp -d)"
  if command -v unzip >/dev/null; then
    unzip -q -o "$zip" -d "$tmp" || { rm -rf "$tmp"; return 1; }
  elif command -v bsdtar >/dev/null; then
    bsdtar -xf "$zip" -C "$tmp" || { rm -rf "$tmp"; return 1; }
  else
    echo "need unzip or bsdtar" >&2; rm -rf "$tmp"; return 1
  fi
  rm -rf "$tmp/__MACOSX"
  rm -rf "$dest"
  mkdir -p "$dest"
  shopt -s dotglob nullglob
  local entries=("$tmp"/*)
  if [[ ${#entries[@]} -eq 1 && -d ${entries[0]} ]]; then
    entries=("${entries[0]}"/*)
  fi
  if [[ ${#entries[@]} -gt 0 ]]; then
    mv "${entries[@]}" "$dest"/
  fi
  shopt -u dotglob nullglob
  rm -rf "$tmp"
}

extract_zip "$ZIP" "$DEST" || { echo ">> EXTRACT FAILED: $NAME" >&2; exit 1; }
cp -f "$WORK/execute.sh" "$DEST/execute.sh"
chmod +x "$DEST/execute.sh"

echo ">> DONE: $DEST/execute.sh"