# Shared settings for GPT1959 scripts. Source this from every script:
#   source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# All scripts run inside the Ubuntu-26.04 WSL distro; none call wsl or PowerShell.

set -euo pipefail

# Repo root = parent of the scripts/ directory, so scripts work from any cwd.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

# Python venv holding torch, numpy, pytest, hypothesis.
VENV="$HOME/gpt1959-venv"
PY="$VENV/bin/python"
export VENV PY
