# GPT1959 setup

GPT1959 trains a small GPT in Python and runs it in pure COBOL (gcobol). Everything runs inside the `Ubuntu-26.04` WSL distribution on Windows. The repository lives in that distribution's Linux filesystem.

## 1. Install the WSL distribution

From a Windows PowerShell prompt:

```powershell
wsl --install -d Ubuntu-26.04
```

This installs alongside any existing `Ubuntu` distribution, which can stay the default. The project's Kiro hooks always name `Ubuntu-26.04` explicitly, so the default distribution doesn't matter.

If the distribution starts as `root` on first launch, create a normal user and make it the default:

```bash
adduser <name>
usermod -aG sudo <name>
printf '[user]\ndefault=<name>\n' | tee -a /etc/wsl.conf
```

Then run `wsl --terminate Ubuntu-26.04` from PowerShell and reopen the distribution.

## 2. Get the repository and open it in Kiro

Inside the distribution:

```bash
git clone <repository-url> ~/GPT1959
```

In Kiro, open the folder `\\wsl.localhost\Ubuntu-26.04\home\<name>\GPT1959`. If you use root, the path is `\\wsl.localhost\Ubuntu-26.04\root\GPT1959`.

## 3. Install the compiler and Python

```bash
sudo apt update
sudo apt install gcobol python3-venv python3-pip
```

gcobol 15.2 is the only supported compiler. Build flags are `gcobol -O3 -ffree-form -I cobol`.

Create the Python environment at `~/gpt1959-venv`, with CPU-only PyTorch:

```bash
python3 -m venv ~/gpt1959-venv
~/gpt1959-venv/bin/pip install --index-url https://download.pytorch.org/whl/cpu torch
~/gpt1959-venv/bin/pip install numpy pytest hypothesis
```

## 4. Full sequence (Stage 1, Tiny_Config)

Run these from `~/GPT1959` inside the distribution:

```bash
PY=~/gpt1959-venv/bin/python

$PY python/data_prep.py --config config/tiny.json   # download, clean, vocab, encode
$PY python/train.py     --config config/tiny.json   # about 2 minutes on CPU
$PY python/export.py    --config config/tiny.json   # weights.bin + reference.bin

scripts/build.sh     # compile all COBOL programs into bin/
scripts/test.sh      # math-op unit tests, prints PASS n FAIL m
scripts/parity.sh    # COBOL vs PyTorch logits, prints PARITY PASS
scripts/run.sh       # play the interactive Halloween story
```

`data_prep.py` skips texts already in `data/raw/`. Add `--skip-download` to work offline.

## 5. Stage 2 (Small_Config)

Stage 2 changes only config and data files. The COBOL code stays the same.

```bash
$PY python/data_prep.py --config config/small.json --skip-download
$PY python/train.py     --config config/small.json   # about 30 minutes on CPU
$PY python/export.py    --config config/small.json --spec docs/FORMAT_SPEC_small.md

scripts/parity.sh --weights weights/small_weights.bin --reference weights/small_reference.bin
scripts/run.sh    --weights weights/small_weights.bin --vocab data/small_vocab.txt
```

The small model is much slower in COBOL. Expect several seconds per generated token.

## Kiro hooks and commands

Hook definitions are in `.kiro/hooks/`:

- **Compile and test on save** runs `scripts/build.sh`, then `scripts/test.sh` if the build succeeds, whenever a `.cob` or `.cpy` file is saved.
- **Rebuild corpus** runs `data_prep.py --skip-download` when a new `.txt` file appears in `data/raw/`.

Kiro's current hook format has no manual (button) trigger. The two on-demand actions are therefore manual steering files in `.kiro/steering/`, which you run as slash commands in chat:

- `/training-log` reports the latest step, train loss, and validation loss using `python/log_tail.py`.
- `/demo` gives the command that builds and launches the story. You run it in your own terminal because the story is interactive.
