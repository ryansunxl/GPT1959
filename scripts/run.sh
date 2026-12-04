#!/usr/bin/env bash
# Launch the interactive Halloween story (bin/story_runner).
#   scripts/run.sh [--weights PATH] [--vocab PATH] [--story PATH]
# Defaults: weights/weights.bin, data/vocab.txt, story/halloween.story
# (relative to the repo root). Builds all COBOL programs first, then runs
# the story with the console attached so choices can be typed.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() { echo "Usage: scripts/run.sh [--weights PATH] [--vocab PATH] [--story PATH]"; }

weights="weights/weights.bin"
vocab="data/vocab.txt"
story="story/halloween.story"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --weights) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; weights="$2"; shift 2 ;;
        --vocab)   [[ $# -ge 2 ]] || { usage >&2; exit 2; }; vocab="$2"; shift 2 ;;
        --story)   [[ $# -ge 2 ]] || { usage >&2; exit 2; }; story="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

# Resolve user-given relative paths against the caller's directory, then
# run from the repo root so the defaults work from any cwd.
abspath() { if [[ "$1" = /* ]]; then echo "$1"; else echo "$PWD/$1"; fi; }
[[ "$weights" == "weights/weights.bin" ]] || weights="$(abspath "$weights")"
[[ "$vocab" == "data/vocab.txt" ]] || vocab="$(abspath "$vocab")"
[[ "$story" == "story/halloween.story" ]] || story="$(abspath "$story")"
cd "$REPO_ROOT"

for f in "$weights" "$vocab" "$story"; do
    if [[ "$f" == *" "* ]]; then
        echo "Paths with spaces are not supported: $f" >&2; exit 2
    fi
    if [[ ! -f "$f" ]]; then
        echo "File not found: $f" >&2; exit 2
    fi
done

# Build quietly; on failure show the compiler output and stop.
build_log="$(mktemp)"
"$REPO_ROOT/scripts/build.sh" > "$build_log" 2>&1 || {
    cat "$build_log"; rm -f "$build_log"
    echo "Build failed; not starting the story." >&2; exit 1; }
rm -f "$build_log"

# exec keeps stdin/stdout attached to the terminal for interactive play.
exec bin/story_runner "$weights" "$vocab" "$story"
