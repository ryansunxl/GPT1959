"""Write and read the GPT1959 Reference_File used by the COBOL parity test (Req 3.5).

File layout (every slot is 8 bytes, little-endian, same as the Weights_File):
    slot 0              int64    n, the token count (1 <= n <= seq_len)
    slots 1..n          int64    the token IDs
    slots n+1..n+V      float64  the Python last-position logits (V = vocab_size)

File size = 8 * (1 + n + vocab_size) bytes.

The logits come from the float64 GPT1959 model run under torch.no_grad(), so they are
the exact values the COBOL Forward_Pass (COMP-2) must match within 1e-4.
"""

import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from textproc import UNK_ID, encode, parse_vocab, tokenize, vocab_index  # noqa: E402

# Fixed Halloween sentence for the Stage 1 parity test. Every token is in the tiny
# vocabulary (checked by reference_token_ids), and it yields at least 8 tokens.
REFERENCE_SENTENCE = "it was a dark night, and the old house stood silent in the moonlight"
MIN_REFERENCE_TOKENS = 8


def reference_token_ids(vocab, sentence=REFERENCE_SENTENCE):
    """Encode sentence with vocab (list indexed by ID); assert >= 8 tokens and no <unk>."""
    tokens = tokenize(sentence)
    ids = encode(tokens, vocab_index(vocab))
    if len(ids) < MIN_REFERENCE_TOKENS:
        raise AssertionError(f"reference sentence has {len(ids)} tokens, need >= {MIN_REFERENCE_TOKENS}")
    unknown = [t for t, i in zip(tokens, ids) if i == UNK_ID]
    if unknown:
        raise AssertionError(f"reference sentence has out-of-vocab tokens: {unknown}")
    return ids


@torch.no_grad()
def last_position_logits(model, token_ids):
    """float64 next-token logits (vocab_size,) for the last position of token_ids."""
    model = model.double().eval()
    idx = torch.tensor(list(token_ids), dtype=torch.long)
    return model(idx)[-1].to(torch.float64).cpu().numpy()


def write_reference(model, cfg, token_ids, path):
    """Run the float64 model on token_ids and write the Reference_File to path.

    token_ids may be any list of 1..seq_len IDs in 0..vocab_size-1.
    Returns the float64 logits that were written.
    """
    ids = [int(t) for t in token_ids]
    if not 1 <= len(ids) <= cfg.seq_len:
        raise ValueError(f"token count {len(ids)} outside 1..seq_len ({cfg.seq_len})")
    bad = [t for t in ids if not 0 <= t < cfg.vocab_size]
    if bad:
        raise ValueError(f"token IDs outside 0..{cfg.vocab_size - 1}: {bad}")
    logits = last_position_logits(model, ids)
    if logits.shape != (cfg.vocab_size,):
        raise AssertionError(f"logits shape {logits.shape} != ({cfg.vocab_size},)")
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as f:
        f.write(np.asarray([len(ids)] + ids, dtype="<i8").tobytes())
        f.write(np.asarray(logits, dtype="<f8").tobytes())
    return logits


def read_reference(path, vocab_size):
    """Parse a Reference_File. Returns (list of token IDs, float64 logits array).

    Raises ValueError if the count is invalid or the size is not 8 * (1 + n + vocab_size).
    """
    with open(path, "rb") as f:
        raw = f.read()
    if len(raw) < 8:
        raise ValueError(f"{path}: {len(raw)} bytes, too short for the token count")
    n = int(np.frombuffer(raw[:8], dtype="<i8")[0])
    if n < 1:
        raise ValueError(f"{path}: token count {n} < 1")
    expected = 8 * (1 + n + vocab_size)
    if len(raw) != expected:
        raise ValueError(f"{path}: size {len(raw)} bytes, expected {expected} "
                         f"(n = {n}, vocab_size = {vocab_size})")
    ids = [int(t) for t in np.frombuffer(raw[8:8 * (1 + n)], dtype="<i8")]
    logits = np.frombuffer(raw[8 * (1 + n):], dtype="<f8").copy()
    return ids, logits


def write_and_verify(model, cfg, token_ids, path):
    """write_reference, then read the file back and require exact equality."""
    logits = write_reference(model, cfg, token_ids, path)
    back_ids, back_logits = read_reference(path, cfg.vocab_size)
    if back_ids != [int(t) for t in token_ids]:
        raise AssertionError(f"{path}: token IDs read back as {back_ids}")
    if not np.array_equal(back_logits, logits):
        raise AssertionError(f"{path}: logits differ after read-back")
    return logits


def load_vocab(path):
    with open(path, "r", encoding="utf-8") as f:
        return parse_vocab(f.read())
