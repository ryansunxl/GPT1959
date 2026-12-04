"""Train the GPT1959 model on the encoded corpus (Req 2.4, 2.5, 2.6).

Usage (inside Ubuntu-26.04, from the repo root):
    ~/gpt1959-venv/bin/python python/train.py --config config/tiny.json

Reads the Model_Config and training settings from the config file, splits the encoded
token IDs contiguously (the last val_fraction is validation), trains with AdamW in
float32 for speed, and every log_interval steps appends one line to the training log:

    step=100 train_loss=5.123456 val_loss=5.234567 elapsed_s=12.3

Both losses are mean cross-entropy over eval_batches batches drawn with a fixed
generator, so successive log lines are comparable. log_tail.py parses this format.

The checkpoint (paths.checkpoint) stores the state_dict converted to float64, plus the
model config values. Converting float32 to float64 is exact, so the exported weights
reproduce the trained model bit for bit. Load it with load_checkpoint().
"""

import argparse
import os
import sys
import time
from types import SimpleNamespace

import numpy as np
import torch
import torch.nn.functional as F

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from config import MODEL_FIELDS, load_config  # noqa: E402
from model import GPT1959, expected_param_count  # noqa: E402
from textproc import parse_vocab, tokenize, vocab_index, encode  # noqa: E402


def get_batch(data, batch_size, seq_len, gen):
    """Random (B, seq_len) input windows and their next-token targets from data."""
    starts = torch.randint(0, len(data) - seq_len - 1, (batch_size,), generator=gen)
    x = torch.stack([data[s : s + seq_len] for s in starts.tolist()])
    y = torch.stack([data[s + 1 : s + seq_len + 1] for s in starts.tolist()])
    return x, y


def loss_fn(model, x, y):
    logits = model(x)
    return F.cross_entropy(logits.reshape(-1, logits.size(-1)), y.reshape(-1))


@torch.no_grad()
def estimate_loss(model, data, cfg, n_batches, seed):
    """Mean loss over n_batches batches from a fixed-seed generator."""
    model.eval()
    gen = torch.Generator().manual_seed(seed)
    total = 0.0
    for _ in range(n_batches):
        x, y = get_batch(data, cfg.train["batch_size"], cfg.seq_len, gen)
        total += loss_fn(model, x, y).item()
    model.train()
    return total / n_batches


def load_checkpoint(path):
    """Return (float64 GPT1959 model in eval mode, checkpoint dict)."""
    ckpt = torch.load(path, map_location="cpu", weights_only=True)
    cfg = SimpleNamespace(**ckpt["config"])
    model = GPT1959(cfg).double()
    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    return model, ckpt


@torch.no_grad()
def greedy_generate(model, ids, n_new):
    """Append n_new argmax tokens to the list ids; returns the new tokens only."""
    seq = list(ids)
    out = []
    for _ in range(n_new):
        logits = model(torch.tensor(seq[-model.cfg.seq_len :]))
        nxt = int(torch.argmax(logits[-1]))
        seq.append(nxt)
        out.append(nxt)
    return out


def decode(tokens):
    """Join words with spaces; punctuation attaches to the preceding word (Req 5.5)."""
    from textproc import PUNCTUATION

    text = ""
    for t in tokens:
        if text and t not in PUNCTUATION:
            text += " "
        text += t
    return text


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--config", default="config/tiny.json")
    ap.add_argument("--steps", type=int, help="override train.steps (e.g. timing probe)")
    ap.add_argument("--log", help="override paths.log")
    ap.add_argument("--checkpoint", help="override paths.checkpoint")
    ap.add_argument("--prompt", default="it was a dark and stormy night",
                    help="prompt for the greedy sample printed after training")
    args = ap.parse_args(argv)

    cfg = load_config(args.config)  # exits before training if over Max_Limits
    tr = cfg.train
    steps = args.steps if args.steps is not None else tr["steps"]
    log_path = args.log or cfg.paths["log"]
    ckpt_path = args.checkpoint or cfg.paths["checkpoint"]

    seed = tr["seed"]
    torch.manual_seed(seed)
    np.random.seed(seed)

    ids = np.load(cfg.paths["encoded"]).astype(np.int64)
    if ids.max() >= cfg.vocab_size:
        sys.exit(f"encoded data has id {ids.max()} >= vocab_size {cfg.vocab_size}; rerun data_prep")
    data = torch.from_numpy(ids)
    n_val = int(len(data) * tr["val_fraction"])
    train_data, val_data = data[:-n_val], data[-n_val:]
    print(f"tokens: {len(data)} (train {len(train_data)}, val {len(val_data)})")

    model = GPT1959(cfg)  # float32 for training speed
    assert model.num_params() == expected_param_count(cfg)
    print(f"model params: {model.num_params()}  steps: {steps}  threads: {torch.get_num_threads()}")
    opt = torch.optim.AdamW(model.parameters(), lr=tr["learning_rate"],
                            weight_decay=tr["weight_decay"])

    os.makedirs(os.path.dirname(log_path) or ".", exist_ok=True)
    os.makedirs(os.path.dirname(ckpt_path) or ".", exist_ok=True)
    open(log_path, "w").close()  # fresh log for this run; lines are appended below

    gen = torch.Generator().manual_seed(seed)
    t0 = time.time()
    train_loss = val_loss = float("nan")
    for step in range(1, steps + 1):
        x, y = get_batch(train_data, tr["batch_size"], cfg.seq_len, gen)
        loss = loss_fn(model, x, y)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        opt.step()

        if step % tr["log_interval"] == 0 or step == steps:
            train_loss = estimate_loss(model, train_data, cfg, tr["eval_batches"], seed + 1)
            val_loss = estimate_loss(model, val_data, cfg, tr["eval_batches"], seed + 2)
            line = (f"step={step} train_loss={train_loss:.6f} "
                    f"val_loss={val_loss:.6f} elapsed_s={time.time() - t0:.1f}")
            print(line, flush=True)
            with open(log_path, "a", encoding="utf-8") as f:
                f.write(line + "\n")

    elapsed = time.time() - t0
    state = {k: v.detach().to(torch.float64) for k, v in model.state_dict().items()}
    torch.save({
        "config": {name: getattr(cfg, name) for name in MODEL_FIELDS},
        "state_dict": state,
        "steps": steps,
        "train_loss": train_loss,
        "val_loss": val_loss,
    }, ckpt_path)
    print(f"saved checkpoint: {ckpt_path}")
    print(f"total training wall-clock time: {elapsed:.1f} s ({elapsed / 60:.2f} min)")

    # Sanity check: reload the checkpoint and print a greedy continuation.
    m64, _ = load_checkpoint(ckpt_path)
    with open(cfg.paths["vocab"], "r", encoding="utf-8") as f:
        vocab = parse_vocab(f.read())
    prompt_ids = encode(tokenize(args.prompt), vocab_index(vocab))
    new = greedy_generate(m64, prompt_ids, 30)
    print(f"greedy sample: {decode([vocab[i] for i in prompt_ids])} >> {decode([vocab[i] for i in new])}")


if __name__ == "__main__":
    main()
