"""Compare bin/gen_check (COBOL sampler) with Python reference generation.

Runs bin/gen_check, parses its PROMPT-IDS / IDS-<run> / LCG lines, and checks:
  - LCG states for seed 1959 and seed 0 (replaced by 1) match MINSTD
  - IDS-A equals greedy decoding (train.greedy_generate) on the float64 model
  - IDS-B1 / IDS-C equal a Python reimplementation of the COBOL sampler
    (logits / T, max-subtracted softmax, MINSTD uniform, first ID whose
    cumulative probability exceeds u) with seeds 1959 / 4242 at T = 0.8

Usage: python python/gen_check.py [--checkpoint weights/tiny.pt]
           [--weights weights/weights.bin] [--vocab data/vocab.txt] [--n 20]
Exit code 0 if everything matches, 1 otherwise.
"""

import argparse
import os
import subprocess
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from train import greedy_generate, load_checkpoint  # noqa: E402

MODULUS = 2147483647
MULTIPLIER = 16807


def minstd(seed):
    """Yield successive MINSTD states; seed taken mod 2^31-1, 0 replaced by 1."""
    state = seed % MODULUS or 1
    while True:
        state = MULTIPLIER * state % MODULUS
        yield state


@torch.no_grad()
def sample_generate(model, ids, n_new, temperature, seed):
    """Python mirror of SMP-GENERATE / SMP-SAMPLE for temperature > 0."""
    seq = list(ids)
    out = []
    rng = minstd(seed)
    for _ in range(n_new):
        logits = model(torch.tensor(seq[-model.cfg.seq_len:]))[-1].double().numpy()
        z = logits / temperature
        e = np.exp(z - z.max())
        p = e / e.sum()
        u = next(rng) / MODULUS
        tok = len(p) - 1
        cum = 0.0
        for i, pi in enumerate(p):
            cum += pi
            if u < cum:
                tok = i
                break
        seq.append(tok)
        out.append(tok)
    return out


def parse(output):
    lines = {}
    for line in output.splitlines():
        if ":" in line and line.split(":")[0] in (
                "PROMPT-IDS", "IDS-A", "IDS-B1", "IDS-B2", "IDS-C", "LCG seed 1959", "LCG seed 0"):
            key, rest = line.split(":", 1)
            lines[key] = [int(x) for x in rest.split()]
    return lines


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--checkpoint", default="weights/tiny.pt")
    ap.add_argument("--weights", default="weights/weights.bin")
    ap.add_argument("--vocab", default="data/vocab.txt")
    ap.add_argument("--n", type=int, default=20)
    args = ap.parse_args(argv)

    run = subprocess.run(["bin/gen_check", args.weights, args.vocab, str(args.n)],
                         capture_output=True, text=True)
    print(run.stdout, end="")
    if run.returncode != 0:
        print(f"bin/gen_check exited {run.returncode}")
        return 1
    got = parse(run.stdout)
    model, _ = load_checkpoint(args.checkpoint)
    prompt = got["PROMPT-IDS"]

    expected = {
        "LCG seed 1959": [s for s, _ in zip(minstd(1959), range(5))],
        "LCG seed 0": [s for s, _ in zip(minstd(0), range(5))],
        "IDS-A": greedy_generate(model, prompt, args.n),
        "IDS-B1": sample_generate(model, prompt, args.n, 0.8, 1959),
        "IDS-C": sample_generate(model, prompt, args.n, 0.8, 4242),
    }
    fails = 0
    print("--- Python comparison ---")
    for key, want in expected.items():
        ok = got.get(key) == want
        fails += not ok
        print(f"{'OK  ' if ok else 'FAIL'} {key}: python {want}")
    print("PYGENCHECK PASS" if fails == 0 else "PYGENCHECK FAIL")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
