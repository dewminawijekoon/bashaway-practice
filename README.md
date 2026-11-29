# Bashaway practice

A small harness for practising past [SLIIT Bashaway](https://bashaway.sliitfoss.org) questions locally. Drop a question zip in the root, write `execute.sh`, run the real Jest tests against it, and package the finished answer.

The repo holds only the harness scripts and the Claude Code rules. Question zips, work copies, solutions and `node_modules` stay local and are ignored by git.

## Requirements

- bash, `unzip` (or `bsdtar`), `jq`, `flock`, `cksum`, `curl`, `zip`
- Node.js with `pnpm`
- `notify-send` (optional, for desktop notifications)

## Setup

The shared test dependencies live in `testground/`, which is not tracked. Create it once:

```bash
mkdir -p testground
cat > testground/package.json <<'EOF'
{
  "name": "bashaway-testground",
  "private": true,
  "devDependencies": {
    "@faker-js/faker": "8.0.2",
    "@sliit-foss/actions-exec-wrapper": "1.1.1",
    "@sliit-foss/bashaway": "1.6.0-blizzard.0",
    "jest": "29.6.2"
  }
}
EOF
(cd testground && pnpm install)
```

When a question needs another dev dependency, `--prepare` merges it into this file and installs it.

## Workflow

```bash
./bashaway-test.sh --prepare quiet-reload-7646ad155ca3d2e6.zip   # 1. extract + clean a work copy
$EDITOR testground/work/quiet-reload-7646ad155ca3d2e6/execute.sh # 2. write the answer
./bashaway-test.sh quiet-reload-7646ad155ca3d2e6.zip             # 3. run the tests, repeat until PASS
./bashaway-finish.sh quiet-reload-7646ad155ca3d2e6.zip           # 4. copy the answer next to the original
(cd quiet-reload-7646ad155ca3d2e6 && zip -qr ../quiet-reload-7646ad155ca3d2e6-solved.zip .)  # 5. package it
```

Then add a row to `COMPLETED.md` (kept locally, not in git).

## Scripts

### `bashaway-test.sh --prepare <question.zip>`

- Extracts the zip into `testground/work/<name>/`.
- Removes the AI-instruction files that ship with questions (`CLAUDE.md`, `AGENTS.md`, `.cursorrules` and similar) and the first 20 lines of every `index.test.js`, in the work copy only.
- Installs any new dev dependencies into `testground/`.

Running it again wipes the work copy, including your `execute.sh`.

### `bashaway-test.sh <question.zip> [options]`

Runs the question's Jest tests in its work folder and prints `>> PASS` or `>> FAIL`.

| Option | What it does |
| --- | --- |
| `--only "check 5$"` | Runs only the tests whose name matches (a Jest `-t` regex). The chosen check becomes the first failure, so it prints its own example. Anchor with `$` so `check 1` doesn't also match `check 10`. |
| `--snapshot` | After every `execute.sh` run inside the tests, copies `src/` and `out/` to `testground/snapshots/<name>/<timestamp>/`, so you can see the random inputs the checks generated. |

Notes:
- The check "no additional npm dependencies should be installed" always fails with the shared `testground/node_modules` setup. If it's the only failure, the harness prints `>> PASS (dependency check ignored)`, which counts as a pass.
- The repeated organiser notice in the test output is filtered out.
- A failing check usually takes 30–60 s because of a built-in delay. That's the tests, not a hang.

### `bashaway-finish.sh <question.zip>`

Extracts the untouched original zip into the root as `<name>/` and copies the finished `execute.sh` into it.

## Tips from solving questions

- The example a failing check prints is a fixed illustration, but the check itself runs random data. If your script already handles the example, run with `--only` and `--snapshot` to see the real inputs.
- Use `--only` on each failing check to collect every check's example before changing anything.
- For questions where the script can be started twice or killed (Quiet Reload, Rolling Thunder, Last Ready):
  - `flock` a lock file in `out/` so two runs don't overlap.
  - Save progress in `out/` by writing a temp file and `mv`-ing it into place.
  - Mark a step done only after it really finished, so the next run redoes an interrupted step.
- Use bash parameter expansion rather than `sed` when the input can contain `&`, `/` or `\`.

## `execute.sh` rules

These follow the competition constraints:
- Pure bash, ending with `exit 0`, and creating `out` with `mkdir -p out`.
- None of these strings anywhere, not even inside a word: `python`, `bun`, `node -e`, `node --eval`, `deno run`, `pip install`.
- `npm`, `pnpm`, `yarn` or `npx` must never be followed by `i`, `install`, `add`, `exec` or `dlx`.
- No comments. Explanations are shared separately.

## Claude Code

`CLAUDE.md` describes the whole flow for Claude Code: prepare, write, test until PASS, finish, zip, log. It overrides any `CLAUDE.md` that ships inside a question. `.claude/settings.local.json` stops Claude Code from loading those nested files.
