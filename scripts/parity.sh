#!/usr/bin/env bash
# Run the COBOL Forward_Pass parity test against a Python Reference_File.
#   scripts/parity.sh [--weights PATH] [--reference PATH]
# Defaults: weights/weights.bin, weights/reference.bin (relative to the repo root).
# Builds all COBOL programs first, runs bin/parity_test, and exits with its
# exit code: 0 = PARITY PASS, 1 = PARITY FAIL, 2 = bad reference file.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() { echo "Usage: scripts/parity.sh [--weights PATH] [--reference PATH]"; }

weights="weights/weights.bin"
reference="weights/reference.bin"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --weights)   [[ $# -ge 2 ]] || { usage >&2; exit 2; }; weights="$2"; shift 2 ;;
        --reference) [[ $# -ge 2 ]] || { usage >&2; exit 2; }; reference="$2"; shift 2 ;;
        -h|--help)   usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

# Resolve user-given relative paths against the caller's directory, then
# run from the repo root so the defaults work from any cwd.
abspath() { if [[ "$1" = /* ]]; then echo "$1"; else echo "$PWD/$1"; fi; }
[[ "$weights" == "weights/weights.bin" ]] || weights="$(abspath "$weights")"
[[ "$reference" == "weights/reference.bin" ]] || reference="$(abspath "$reference")"
cd "$REPO_ROOT"

for f in "$weights" "$reference"; do
    if [[ "$f" == *" "* ]]; then
        echo "Paths with spaces are not supported: $f" >&2; exit 2
    fi
    if [[ ! -f "$f" ]]; then
        echo "File not found: $f" >&2; exit 2
    fi
done

"$REPO_ROOT/scripts/build.sh"

echo "Running bin/parity_test $weights $reference"
start=$(date +%s.%N)
code=0
bin/parity_test "$weights" "$reference" || code=$?
end=$(date +%s.%N)
awk -v s="$start" -v e="$end" 'BEGIN { printf "parity_test runtime: %.2f s\n", e - s }'
if [[ $code -ne 0 ]]; then
    echo "Parity test failed (exit $code)."
    exit "$code"
fi
echo "Parity test passed."
