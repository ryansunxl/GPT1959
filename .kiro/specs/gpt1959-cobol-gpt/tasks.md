# Implementation Plan: GPT1959

## Overview

Stage 1 (Tiny_Config) is built end to end first, ordered so the riskiest COBOL pieces are proven early: the WSL toolchain, then reading Python-written binary values from COBOL, then the Python pipeline that produces real weights, then the COBOL loader, math ops, forward pass, and parity test. Tokenizer, sampler, and Story_Runner follow, then Kiro hooks and SETUP.md. Stage 2 (Small_Config) is a separate final group that changes only config and data files. It requires no changes to COBOL logic.

Languages: Python 3 + PyTorch (`python/`), COBOL (`cobol/`, gcobol in the `Ubuntu-26.04` WSL distro), bash scripts (`scripts/`) run inside `Ubuntu-26.04`, and hook files in `.kiro/hooks/`.

Required path for the ~1-day deadline: every task without `*`. Property-based tests and non-critical extras are marked `*`. The parity test (7.2) and the math-op unit tests (6.2) are required.

## Tasks

### Stage 1: Tiny_Config MVP

- [x] 1. Toolchain and binary I/O spike
  - [x] 1.1 Create the project skeleton and `scripts/build.sh` with a hello-world compile
    - Create directories from the design layout: `python/`, `cobol/`, `config/`, `data/raw/`, `weights/`, `story/`, `scripts/`, `docs/`, with `.gitkeep` files in `weights/` and `data/raw/`
    - Write `cobol/hello.cob` that displays a banner line
    - Write `scripts/common.sh`, sourced by every script: sets `set -euo pipefail`, resolves the repo root from the script's own location (so scripts work from any working directory), and defines the venv path `$HOME/gpt1959-venv` and its Python `$PY`
    - Write `scripts/build.sh`: sources `common.sh`, compiles every `cobol/*.cob` with `gcobol -O3 -ffree-form -I cobol`, writes binaries to `bin/`, prints per-program success or the full compiler error output, and exits non-zero on any failure
    - gcobol 15.2.0 is already installed in the `Ubuntu-26.04` WSL distro; `build.sh` runs inside that distro, determines success by the gcobol exit code only, and does not fail on compiler warnings
    - Delete the obsolete `scripts/build.ps1` and `scripts/common.ps1`
    - Create the Python venv inside `Ubuntu-26.04` at `~/gpt1959-venv` (`python3 -m venv`) and install CPU-only `torch`, `numpy`, `pytest`, and `hypothesis`; all later Python tasks run with this venv's Python in that distro
    - Use only features supported by gcobol in all COBOL source
    - _Requirements: 9.1, 9.2, 9.3_

  - [x] 1.2 Prove COBOL can read an int64 and a float64 written by Python
    - Write `python/spike_write.py` that writes `weights/spike.bin` with two little-endian 8-byte slots: int64 `19591959` and float64 `3.141592653589793`
    - Write `cobol/spike_read.cob` that opens the file as `ORGANIZATION IS SEQUENTIAL` with a fixed 8-byte record, maps the record via `REDEFINES` onto `PIC S9(18) COMP-5` and `COMP-2` as in the design's `FILE-SLOT`, reads both slots, displays them, and displays `SPIKE OK` only if the int equals 19591959 and the double is within 1e-12 of pi
    - Compile with `build.sh` and run `bin/spike_read` to confirm the record layout works with gcobol
    - _Requirements: 3.2, 3.3, 4.1, 4.3, 9.3_

- [x] 2. Data pipeline
  - [x] 2.1 Implement Gutenberg download, license stripping, and the sources manifest in `python/data_prep.py`
    - Download a fixed list of public domain Project Gutenberg Halloween works into `data/raw/`, skipping any file already present; add a `--skip-download` flag that processes only existing files
    - Strip text before the `*** START OF` marker and after the `*** END OF` marker
    - Write `data/sources.json` with title, author, and source URL for each included text
    - Concatenate cleaned texts into `data/corpus.txt`
    - _Requirements: 1.1, 1.2, 1.3_

  - [x] 2.2 Implement tokenization, vocabulary, encoding, and reporting
    - Implement the shared tokenizer rules from the design (lowercase ASCII, whitespace separates, each of `. , ! ? ; : " ' ( ) -` is its own token, maximal letter/digit runs are words) in `python/textproc.py`, and use it from `data_prep.py`
    - Read `vocab_size` from the config file passed with `--config`; keep the most frequent words up to `vocab_size` including `<unk>`
    - Write `data/vocab.txt` with one `word<TAB>id` per line; encode the corpus with unknown words mapped to the `<unk>` ID and save the encoded IDs for training
    - Print corpus bytes, total tokens, vocab size, and the percentage of `<unk>` tokens
    - _Requirements: 1.4, 1.5, 1.6, 1.7, 1.8_

  - [ ]* 2.3 Write unit tests for license stripping and tokenizer rules
    - pytest in `python/tests/test_data_prep.py`: header/footer removal, lowercasing, punctuation splitting, `<unk>` mapping, vocab file format
    - _Requirements: 1.2, 1.4, 1.6, 1.7_

- [x] 3. Model definition and training on Tiny_Config
  - [x] 3.1 Create `config/tiny.json` and config loading with Max_Limits validation
    - `tiny.json`: dim 64, n_layers 2, vocab_size within 200 to 999, seq_len 64, hidden_dim 256, plus training settings (steps, batch size, learning rate, log interval, log path)
    - `python/config.py`: load JSON, check each value against Max_Limits (dim 256, n_layers 4, vocab_size 2000, seq_len 128, hidden_dim 1024), and exit before training with a message naming any value over its limit
    - _Requirements: 2.2, 2.3_

  - [x] 3.2 Implement the GPT_Model in `python/model.py`
    - Token and position embeddings, pre-LN blocks with single-head causal attention (scale `dim ** -0.5`), ReLU MLP, residuals, final LayerNorm with `eps=1e-5`, and output projection tied to `wte`
    - Add a comment on each layer explaining its purpose for a transformer newcomer
    - _Requirements: 2.1, 2.7_

  - [x] 3.3 Implement `python/train.py` and train the tiny model
    - Train on the encoded corpus with a train/validation split; every `log_interval` steps append step, train loss, and validation loss to the training log file
    - Save the checkpoint to `weights/tiny.pt` and print total wall-clock training time
    - Run with `config/tiny.json` on CPU to produce the Stage 1 checkpoint
    - _Requirements: 2.4, 2.5, 2.6_

  - [ ]* 3.4 Write unit tests for config validation
    - pytest: each over-limit field is rejected with its name; a valid tiny config loads
    - _Requirements: 2.2, 2.3_

- [x] 4. Weight export and reference generation
  - [x] 4.1 Implement `python/export.py` with read-back verification
    - Write the Config_Header as 7 int64 LE slots (magic 19591959, version 1, dim, n_layers, vocab_size, seq_len, hidden_dim), then all parameters as float64 LE in the design's parameter order, row-major `(out, in)`
    - Generate `docs/FORMAT_SPEC.md` listing each tensor's order index, shape, element count, and the offset rule `56 + 8 * sum(previous elements)`
    - Read `weights.bin` back and fail if any value differs from the checkpoint; print the total parameter count
    - Run against `weights/tiny.pt` to produce `weights/weights.bin`
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.6_

  - [x] 4.2 Write the Reference_File from the exporter
    - Add `python/reference.py` and call it from `export.py`: run the model in float64 on a fixed sequence of at least 8 in-vocab token IDs and write `weights/reference.bin` as 8-byte LE slots: token count, token IDs, then `vocab_size` last-position logits
    - _Requirements: 3.5_

  - [ ]* 4.3 Write property test for weight export round-trip
    - **Property 10: Weight export round-trip**
    - Hypothesis: random small configs within Max_Limits, randomly initialized models, export then parse and compare every value; at least 100 iterations
    - **Validates: Requirements 3.6, 3.3**

- [x] 5. COBOL weight loader
  - [x] 5.1 Implement `cobol/loader.cpy` and a load-check driver
    - Split the loader into `loader-sel.cpy` (`SELECT`), `loader-ws.cpy` (`FD`, record, working storage), and `loader-pd.cpy` (`LDR-` paragraphs) as in the design's copybook structure; later components (mathops, forward, tokenizer, sampler) follow the same `-ws`/`-pd` split
    - Declare the flat `PARAM-TABLE` (`COMP-2 OCCURS 3800000`), header fields, and offset fields as in the design; read the 7 header slots before any parameter
    - Stop with a message naming the field if magic or version mismatches; stop with field, value, and limit if any dimension exceeds Max_Limits
    - Compute parameter count P and all tensor offsets from header values only; read P doubles and stop with expected vs actual count if the file ends early
    - Display the Model_Config and total parameter count
    - Write `cobol/load_check.cob` that COPYs the loader, loads `weights/weights.bin`, and checks that P matches the count printed by `export.py`
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8_

  - [ ]* 5.2 Write loader error tests, including the header bound property
    - **Property 11: Header bound validation**
    - pytest + Hypothesis in `python/tests/test_loader.py`: write headers with one random field over its limit, run `bin/load_check` in WSL, assert the output names the field, value, and limit; also test bad magic, bad version, and a truncated file
    - **Validates: Requirements 4.4, 4.5, 4.6, 2.3**

- [x] 6. COBOL math ops with unit tests
  - [x] 6.1 Implement `cobol/mathops.cpy`
    - Paragraphs `MATVEC` (row-major `(out, in)` weight at a PARAM-TABLE offset plus bias), `LAYERNORM` (biased variance, EPS 1e-5), `SOFTMAX` (subtract max before `FUNCTION EXP`), and `RELU`, all in `COMP-2`, with lengths passed as variables
    - _Requirements: 6.2, 6.3, 4.1_

  - [x] 6.2 Write math-op unit tests in `cobol/tests.cob` and `scripts/test.sh`
    - `python/mathops_ref.py` writes small fixed input/expected vectors for each op to `weights/mathops_ref.bin` using NumPy float64
    - `tests.cob` runs `MATVEC`, `LAYERNORM`, `SOFTMAX`, and `RELU` on those inputs, checks each output within 1e-4, and prints `PASS n FAIL m`
    - `test.sh` sources `common.sh`, builds if needed, runs `bin/tests`, and exits non-zero on any failure (exit code only)
    - _Requirements: 6.8, 6.3, 9.4_

  - [ ]* 6.3 Write property test for math-op parity
    - **Property 2: Math-op parity**
    - Add `cobol/mathops_driver.cob` that reads op inputs from a file and writes outputs; Hypothesis generates random vectors/matrices within model dims and compares with NumPy within 1e-4; at least 100 iterations
    - **Validates: Requirements 6.8, 6.2**

  - [ ]* 6.4 Write property test for softmax stability
    - **Property 3: Softmax produces a stable valid distribution**
    - Using `mathops_driver`, random finite score vectors including large magnitudes: all outputs in [0,1], sum to 1 within 1e-6, match NumPy within 1e-4
    - **Validates: Requirements 6.3, 7.1**

- [x] 7. Forward pass and parity test
  - [x] 7.1 Implement `cobol/forward.cpy`
    - Follow the design's forward pass operation for operation: embeddings, per-layer LN, Q/K/V, causal attention scores over positions 0..p only with scale `1/sqrt(dim)`, softmax, context, Wo, residual, LN, ReLU MLP, residual, final LN, tied projection through `wte`
    - Keep only the last `seq_len` tokens when the input is longer; all loop bounds from header values; activation buffers sized to Max_Limits and reused across layers
    - _Requirements: 6.1, 6.2, 6.4, 6.7, 4.2, 4.8_

  - [x] 7.2 Implement `cobol/parity_test.cob` and `scripts/parity.sh`
    - Load weights via the loader, read `reference.bin`, run the forward pass on the reference tokens, compare all `vocab_size` logits, print the max absolute difference and the token index where it occurs, and print `PARITY PASS` only if every difference is at most 1e-4
    - `parity.sh` sources `common.sh`, accepts optional `--weights` and `--reference` paths (defaults `weights/weights.bin`, `weights/reference.bin`), runs `bin/parity_test` with those paths, and exits non-zero on failure
    - Run on the tiny weights and fix any mismatch until it passes
    - _Requirements: 6.5, 6.6, 9.4, 11.1_

  - [ ]* 7.3 Write property test for forward-pass parity on random sequences
    - **Property 1: Forward-pass parity with Python**
    - Hypothesis generates random token sequences of length 1 to `seq_len`, writes a reference file with PyTorch float64 logits, runs `bin/parity_test` against it; at least 100 iterations
    - **Validates: Requirements 6.1, 6.2, 6.5, 6.6, 2.1, 11.3**

  - [ ]* 7.4 Write property test for causal attention independence
    - **Property 4: Causal attention independence**
    - Add an optional per-position final-hidden-state dump to `parity_test.cob`; for random sequences pairs that share a prefix up to position i, assert identical position-i values
    - **Validates: Requirements 6.4**

  - [ ]* 7.5 Write property test for sequence-length truncation
    - **Property 5: Sequence-length truncation**
    - Random sequences longer than `seq_len`: COBOL logits equal the PyTorch logits for the last `seq_len` tokens within 1e-4
    - **Validates: Requirements 6.7, 8.5**

- [x] 8. Checkpoint: parity test passes on Tiny_Config
  - Ensure all tests pass, ask the user if questions arise.

- [x] 9. COBOL tokenizer
  - [x] 9.1 Implement `cobol/tokenizer.cpy`
    - Load `vocab.txt` into `WS-VOCAB`, record the `<unk>` ID, and stop with both counts if the entry count differs from header `vocab_size`
    - Encode with the shared rules (lowercase, whitespace split, single-character punctuation tokens, letter/digit runs); unknown words emit `<unk>`
    - Decode by joining words with single spaces and attaching punctuation to the preceding word
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.5_

  - [ ]* 9.2 Write property test for tokenizer parity
    - **Property 6: Tokenizer parity**
    - Add `cobol/tok_driver.cob` that encodes stdin text and prints IDs; Hypothesis builds texts from vocab words and supported punctuation and compares with `textproc.py`; at least 100 iterations
    - **Validates: Requirements 5.6, 5.3, 1.4**

  - [ ]* 9.3 Write property test for unknown-token fallback
    - **Property 7: Unknown-token fallback**
    - Random words absent from the vocab encode to the `<unk>` ID in both `textproc.py` and `tok_driver`
    - **Validates: Requirements 1.7, 5.4**

- [x] 10. Sampler and text generation
  - [x] 10.1 Implement `cobol/sampler.cpy` with the generation loop
    - MINSTD LCG (`state = (16807 * state) mod 2147483647`, uniform `= state / 2147483647`) seeded from configuration, with a seed of 0 replaced by 1; temperature > 0 divides logits, applies softmax, and draws over the cumulative distribution; temperature 0 picks argmax
    - Generation loop: run the forward pass, sample, append the token, decode and display the word immediately, repeat until `max_new_tokens`
    - Measure elapsed time and display average seconds per token after each generation (always shown, for both configs; Req 7.7 only requires it for Small_Config, and showing it for Tiny also gives a quick check of Req 7.6)
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.7_

  - [ ]* 10.2 Write property test for temperature-0 argmax
    - **Property 8: Temperature-0 sampling is argmax**
    - Add `cobol/gen_driver.cob` exposing sample-from-logits and generate-from-prompt; random logit vectors at temperature 0 return the max index
    - **Validates: Requirements 7.2**

  - [ ]* 10.3 Write property test for seeded reproducibility
    - **Property 9: Seeded generation is reproducible**
    - Random prompt, seed, and temperature: two `gen_driver` runs produce identical token sequences
    - **Validates: Requirements 7.3**

- [ ] 11. Interactive story
  - [x] 11.1 Write `story/halloween.story`
    - Use the design's line format (`START`, `NODE`, `TEXT`, `CHOICE n target text`, `END`); 2 or 3 choices per non-ending node and at least 2 distinct endings reachable from the start node
    - _Requirements: 8.8_

  - [x] 11.2 Implement `cobol/story_runner.cob`
    - COPY loader, tokenizer, mathops, forward, and sampler; load weights, vocab, and story graph from paths given by arguments with defaults
    - Validate the graph: undefined `START` or `CHOICE` targets and non-ending nodes with fewer than 2 or more than 3 choices stop with a message naming the node
    - Display a title banner and wrap all story text to 80 columns; show node text and choices numbered from 1; on invalid input, list valid numbers and prompt again
    - On a valid choice, append choice text to context tokens, trim the prompt to the context window (`SR-CONTEXT-WINDOW`, default 32, at most `seq_len`) so prompt + `max_new_tokens` fits, generate and display the continuation, then move to the target node
    - Display a sampled `<unk>` as `...` in story output; still append the `<unk>` ID to the context
    - At an ending node, show the ending text and offer restart or quit
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 8.9, 8.10, 5.1, 7.4, 7.5, 11.1_

  - [x] 11.3 Write `scripts/run.sh`
    - Source `common.sh`, build if needed, then launch `bin/story_runner` with optional `--weights`, `--vocab`, and `--story` paths (defaults `weights/weights.bin`, `data/vocab.txt`, `story/halloween.story`), keeping the console interactive
    - _Requirements: 9.4_

  - [ ]* 11.4 Write property test for story graph validation
    - **Property 12: Story graph validation**
    - Hypothesis generates malformed graphs (dangling targets, 0, 1, or 4 choices on a non-ending node), runs `bin/story_runner` against them, asserts the output names the offending node and the program stops
    - **Validates: Requirements 8.2**

  - [ ]* 11.5 Write a Tiny_Config performance smoke test
    - Run a fixed-seed generation through `gen_driver` and assert average seconds per token is under 1
    - _Requirements: 7.6_

- [x] 12. Checkpoint: story runs end to end on Tiny_Config
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 13. Kiro hooks and setup instructions
  - [x] 13.1 Create the Kiro hooks in `.kiro/hooks/`
    - Kiro runs hook commands in Windows PowerShell, so each hook is a single `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "<cmd>"` call; Python hooks use `~/gpt1959-venv/bin/python`
    - compile-and-test-on-save: file-save hook matching `\.(cob|cpy)$` whose command is `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "scripts/build.sh && scripts/test.sh"` (the `&&` sits inside the quoted bash command, so the test runs only if the build exits 0), reporting pass and fail counts
    - data-pipeline-on-new-raw: file-create hook matching `data[\\/]raw[\\/].*\.txt$` runs `python/data_prep.py --config config/tiny.json --skip-download`
    - training-log-monitor: manual (user-triggered) hook that runs `python/log_tail.py <log path>` and reports the latest step, train loss, and validation loss; a save trigger is not used because the Trainer's writes do not fire editor save events
    - demo-launcher: manual hook that runs `scripts/run.sh`, which builds first
    - Confirm with `git check-ignore` that no `.gitignore` rule matches `.kiro/`
    - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5, 10.6_

  - [x] 13.2 Write `SETUP.md`
    - Install the distro with `wsl --install -d Ubuntu-26.04` (it sits alongside any existing `Ubuntu` distro, which can stay the default; the Kiro hooks always name `Ubuntu-26.04` explicitly)
    - Create a user account on first launch if the distro starts as root (`adduser <name>`, then set it as the default user)
    - Clone the repository to `~/GPT1959` in the distro's Linux filesystem and open it in Kiro via `\\wsl.localhost\Ubuntu-26.04\<home>\GPT1959`
    - Inside the distro: `sudo apt install gcobol python3-venv python3-pip`
    - Create the venv `~/gpt1959-venv` and install CPU-only PyTorch, NumPy, pytest, and Hypothesis
    - Then the full sequence inside the distro: data prep, train, export, `scripts/build.sh`, `scripts/test.sh`, `scripts/parity.sh`, `scripts/run.sh`
    - _Requirements: 9.5_

### Stage 2: Small_Config

Start only after Stage 1 is complete. No COBOL source changes are allowed in this group; only the config file, Weights_File, and Vocab_File change.

- [ ] 14. Switch to Small_Config
  - [x] 14.1 Create `config/small.json`
    - dim 256, n_layers 4, vocab_size within 500 to 2000, seq_len up to 128, hidden_dim within 1024, with its own log path
    - _Requirements: 2.2, 11.2_

  - [x] 14.2 Rebuild vocab, retrain, and export the small model
    - Run `data_prep.py --config config/small.json`, `train.py` with `small.json`, and `export.py` to produce small `weights.bin`, `reference.bin`, and `vocab.txt` (written to separate small-model paths so the tiny files stay available)
    - _Requirements: 11.2, 3.1, 3.5_

  - [x] 14.3 Run the parity test on the small weights
    - Run `scripts/parity.sh --weights <small weights> --reference <small reference>` with the unchanged COBOL binary; it must pass at 1e-4
    - _Requirements: 11.3, 4.8_

  - [x] 14.4 Measure seconds per token on Small_Config
    - Run `scripts/run.sh --weights <small weights> --vocab <small vocab>` and record the average seconds per token reported after generation
    - Use a small `max_new_tokens` (for example 5): full recompute is ~400M multiply-adds per token at a 128-token context, which may take tens of seconds to minutes per token in COBOL
    - _Requirements: 7.7, 11.2_

- [x] 15. Final checkpoint: Stage 2 parity passes
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped to meet the deadline. The parity test (7.2) and the math-op unit tests (6.2) are required.
- Property tests use Hypothesis in Python, drive compiled COBOL programs in WSL where needed, run at least 100 iterations, and are tagged `Feature: gpt1959-cobol-gpt, Property N: ...`.
- The spike files (`spike_write.py`, `spike_read.cob`) can stay as a regression check for the binary record layout.
- `.gitignore` already ignores `*.log`, `weights/*.bin`, and `data/raw/*.txt`, and keeps `.kiro/` tracked.
- Stage 2 is reachable by swapping files only because every COBOL loop bound and offset comes from the Config_Header.
- Deadline triage (Dec 4, 2026, 2:00 PM PST): the required path is 21 Stage 1 tasks plus 4 Stage 2 tasks. The highest-risk items are 7.1/7.2 (forward pass to parity) and 11.2 (Story_Runner parsing and wrapping). If parity is not passing by the morning of Dec 4, cut Stage 2 entirely and keep the hooks (13.1) and SETUP.md (13.2), since they are cheap and visible to judges.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2", "2.1", "3.1", "3.2", "6.1"] },
    { "id": 2, "tasks": ["2.2", "3.4", "6.2"] },
    { "id": 3, "tasks": ["2.3", "3.3", "6.3"] },
    { "id": 4, "tasks": ["4.1", "6.4"] },
    { "id": 5, "tasks": ["4.2", "5.1"] },
    { "id": 6, "tasks": ["4.3", "5.2", "7.1"] },
    { "id": 7, "tasks": ["7.2"] },
    { "id": 8, "tasks": ["7.3", "7.5"] },
    { "id": 9, "tasks": ["7.4"] },
    { "id": 10, "tasks": ["8"] },
    { "id": 11, "tasks": ["9.1", "11.1"] },
    { "id": 12, "tasks": ["9.2", "10.1"] },
    { "id": 13, "tasks": ["9.3", "10.2"] },
    { "id": 14, "tasks": ["10.3", "11.2"] },
    { "id": 15, "tasks": ["11.3", "11.4", "11.5"] },
    { "id": 16, "tasks": ["12"] },
    { "id": 17, "tasks": ["13.1"] },
    { "id": 18, "tasks": ["13.2"] },
    { "id": 19, "tasks": ["14.1"] },
    { "id": 20, "tasks": ["14.2"] },
    { "id": 21, "tasks": ["14.3", "14.4"] },
    { "id": 22, "tasks": ["15"] }
  ]
}
```
