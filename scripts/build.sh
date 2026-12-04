#!/usr/bin/env bash
# Compile every cobol/*.cob into bin/ with gcobol.
#   scripts/build.sh
# Success is decided by gcobol's exit code only; compiler warnings are shown
# but never treated as failure.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

if [[ $# -gt 0 ]]; then
    case "$1" in
        -h|--help) echo "Usage: scripts/build.sh"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; echo "Usage: scripts/build.sh" >&2; exit 2 ;;
    esac
fi

cd "$REPO_ROOT"

# -ffree-form pins the source format; without it gcobol guesses the format
# from each file's contents. All project COBOL is free format.
flags=(-O3 -ffree-form -I cobol)

if ! command -v gcobol >/dev/null 2>&1; then
    echo "gcobol not found. Install it with: sudo apt install gcobol" >&2
    exit 1
fi

shopt -s nullglob
sources=(cobol/*.cob)
if [[ ${#sources[@]} -eq 0 ]]; then
    echo "No COBOL sources found in cobol/." >&2
    exit 1
fi

mkdir -p bin
echo "Building with gcobol ${flags[*]}"
failed=0
for src in "${sources[@]}"; do
    name="$(basename "$src" .cob)"
    # set -e must not abort on a failed compile, so capture the exit code explicitly.
    code=0
    output="$(gcobol "${flags[@]}" -o "bin/$name" "$src" 2>&1)" || code=$?
    if [[ $code -eq 0 ]]; then
        echo "  OK    $src -> bin/$name"
    else
        failed=$((failed + 1))
        echo "  FAIL  $src (exit $code)"
    fi
    if [[ -n "$output" ]]; then
        sed 's/^/        /' <<<"$output"
    fi
done

if [[ $failed -gt 0 ]]; then
    echo "Build failed: $failed of ${#sources[@]} program(s)."
    exit 1
fi
echo "Build succeeded: ${#sources[@]} program(s)."
