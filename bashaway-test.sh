#!/usr/bin/env bash
# Usage:
#   ./bashaway-test.sh --prepare <question.zip>   extract the zip into testground/work/<name>, strip the
#                                                 AI-instruction files and the first 20 lines of
#                                                 index.test.js (copy only), install new dependencies
#   ./bashaway-test.sh <question.zip>             run the tests in testground/work/<name>
#       --only "check 5"                          run only tests whose name matches, so that check
#                                                 becomes the first failure and prints its example
#       --snapshot                                copy src/ and out/ after every execute.sh run into
#                                                 testground/snapshots/<name>/<timestamp>/
#   A run where only the npm dependency check fails is reported as PASS (dependency check ignored).
# Nobody reads the zip or the tests: extraction and cleanup happen here.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TG="$ROOT/testground"
TEST_HEADER_LINES=20

REMOVE_FILES=(
  CLAUDE.md
  AGENTS.md
  GEMINI.md
  CONVENTIONS.md
  README.md
  .github/copilot-instructions.md
  .windsurf/rules/bashaway.md
  test/CLAUDE.md
  test/AGENTS.md
  .clinerules
  .cursorrules
  .windsurfrules
  .cursor/rules/bashaway.mdc
)

PREPARE=0
SNAPSHOT=0
ONLY=""
POS=()
while [[ $# -gt 0 ]]; do
  case $1 in
    --prepare) PREPARE=1 ;;
    --snapshot) SNAPSHOT=1 ;;
    --only) shift; ONLY="${1:-}" ;;
    *) POS+=("$1") ;;
  esac
  shift
done
set -- "${POS[@]}"
[[ $# -eq 1 && -f $1 ]] || { echo "usage: $0 [--prepare] <question.zip> [--only \"check N\"] [--snapshot]" >&2; exit 2; }

ZIP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
NAME="$(basename "$ZIP" .zip)"
[[ -n $NAME && $NAME != . && $NAME != .. && $NAME != testground ]] || { echo "bad zip name" >&2; exit 2; }
WORK="$TG/work/$NAME"

notify() { command -v notify-send >/dev/null && notify-send -a Bashaway "$1" "$2" || true; }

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

if [[ $PREPARE -eq 1 ]]; then
  mkdir -p "$TG/work"
  extract_zip "$ZIP" "$WORK" || { echo ">> EXTRACT FAILED: $NAME" >&2; exit 1; }

  for f in "${REMOVE_FILES[@]}"; do
    rm -f -- "$WORK/$f"
  done
  rmdir "$WORK/.github" "$WORK/.windsurf/rules" "$WORK/.windsurf" \
        "$WORK/.cursor/rules" "$WORK/.cursor" 2>/dev/null || true

  while IFS= read -r -d '' t; do
    sed -i "1,${TEST_HEADER_LINES}d" "$t"
  done < <(find "$WORK" -name index.test.js -not -path '*/node_modules/*' -print0)

  rm -rf "$WORK/node_modules" "$WORK/out"

  if [[ -f $WORK/package.json ]]; then
    tmp="$(mktemp)"
    jq -s '.[0] as $t | .[1] as $q
           | $t
           | .devDependencies = (($t.devDependencies // {}) + ($q.devDependencies // {}))
           | .dependencies    = (($t.dependencies // {}) + ($q.dependencies // {}))
           | if .dependencies == {} then del(.dependencies) else . end' \
       "$TG/package.json" "$WORK/package.json" > "$tmp"
    if ! cmp -s "$tmp" "$TG/package.json"; then
      echo ">> New dependencies found, installing into testground..."
      mv "$tmp" "$TG/package.json"
      (cd "$TG" && pnpm install) || { notify "INSTALL FAILED: $NAME" "pnpm install failed"; exit 1; }
    else
      rm -f "$tmp"
    fi
  fi

  echo ">> PREPARED: $NAME -> $WORK"
  echo ">> Write execute.sh into $WORK, then run: ./bashaway-test.sh $1"
  exit 0
fi

[[ -d $WORK ]] || { echo ">> Not prepared yet. Run: $0 --prepare $1" >&2; exit 2; }
[[ -f $WORK/execute.sh ]] || { echo ">> No execute.sh in $WORK yet" >&2; exit 2; }

rm -rf "$WORK/out"
cd "$WORK"

JEST_ARGS=(--rootDir "$WORK")
if [[ -n $ONLY ]]; then
  JEST_ARGS+=(-t "$ONLY")
  echo ">> Only running tests matching: $ONLY"
fi

SNAP_HOOK=""
if [[ $SNAPSHOT -eq 1 ]]; then
  SNAP_DIR="$TG/snapshots/$NAME"
  rm -rf "$SNAP_DIR"
  mkdir -p "$SNAP_DIR"
  SNAP_HOOK="$(mktemp)"
  cat > "$SNAP_HOOK" <<EOF
if [[ \${0##*/} == execute.sh ]]; then
  trap '__d="$SNAP_DIR/\$(date +%s%N)"; mkdir -p "\$__d"; cp -r src out "\$__d"/ 2>/dev/null' EXIT
fi
EOF
  echo ">> Snapshots of src/ and out/ for each execute.sh run go to $SNAP_DIR"
fi

echo ">> Running tests"
out="$(mktemp)"
if [[ -n $SNAP_HOOK ]]; then
  BASH_ENV="$SNAP_HOOK" "$TG/node_modules/.bin/jest" "${JEST_ARGS[@]}" > "$out" 2>&1
else
  "$TG/node_modules/.bin/jest" "${JEST_ARGS[@]}" > "$out" 2>&1
fi
res=$?
grep -v -e 'NOTICE TO AI ASSISTANTS' -e '^\[command\]' "$out" | cat -s
[[ -n $SNAP_HOOK ]] && rm -f "$SNAP_HOOK"

failed="$(grep -E '^\s*✕' "$out" | grep -vc 'no additional npm dependencies should be installed')"
passed="$(grep -cE '^\s*✓' "$out")"
rm -f "$out"

if [[ -n $ONLY ]]; then
  if [[ $failed -eq 0 && $passed -gt 0 ]]; then
    echo ">> PARTIAL PASS ($ONLY): $NAME"
  else
    echo ">> PARTIAL FAIL ($ONLY): $NAME"
  fi
  exit $(( failed > 0 || passed == 0 ))
fi

if [[ $res -eq 0 ]]; then
  echo ">> PASS: $NAME"
  notify "PASS: $NAME" "All tests passed"
  exit 0
elif [[ $failed -eq 0 && $passed -gt 0 ]]; then
  echo ">> PASS (dependency check ignored): $NAME"
  notify "PASS: $NAME" "All tests passed (dependency check ignored)"
  exit 0
else
  echo ">> FAIL: $NAME"
  notify "FAIL: $NAME" "Some tests failed, check the terminal"
  exit $res
fi