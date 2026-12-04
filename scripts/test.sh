#!/usr/bin/env bash
# Run the COBOL math-op unit tests (cobol/tests.cob).
#   scripts/test.sh
# Generates weights/mathops_ref.bin with the venv Python if it is missing,
# builds all COBOL programs, runs bin/tests, and exits with its exit code
# (non-zero on any FAIL or on a bad reference file).
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if [[ $# -gt 0 ]]; then
    case "$1" in
        -h|--help) echo "Usage: scripts/test.sh"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; echo "Usage: scripts/test.sh" >&2; exit 2 ;;
    esac
fi

cd "$REPO_ROOT"

ref="weights/mathops_ref.bin"
if [[ ! -f "$ref" ]]; then
    echo "Generating $ref"
    "$PY" python/mathops_ref.py "$ref"
fi

"$REPO_ROOT/scripts/build.sh"

echo "Running bin/tests"
code=0
bin/tests "$ref" || code=$?
if [[ $code -ne 0 ]]; then
    echo "Tests failed (exit $code)."
    exit "$code"
fi
echo "Tests passed."
