"""Export a GPT1959 checkpoint to the COBOL Weights_File (Req 3.1-3.4, 3.6).

Usage (inside Ubuntu-26.04, from the repo root):
    ~/gpt1959-venv/bin/python python/export.py --config config/tiny.json
    ~/gpt1959-venv/bin/python python/export.py --checkpoint weights/tiny.pt --out weights/weights.bin

File layout (every slot is 8 bytes, little-endian):
    bytes 0..55   Config_Header: 7 int64 slots
                  magic=19591959, version=1, dim, n_layers, vocab_size, seq_len, hidden_dim
    bytes 56..    all parameters as float64, in EXPORT ORDER (see tensor_specs), each
                  tensor flattened row-major; nn.Linear weights are (out, in).

offset(tensor_k) = 56 + 8 * sum(elements of tensors 1..k-1)

After writing, the file is read back with read_weights() and compared value for value
with the checkpoint; any difference (or a wrong file size) is a hard failure.

It then writes the Reference_File (paths.reference, see reference.py): the fixed
reference sentence's token IDs plus the float64 last-position logits, also verified by
read-back.
"""

import argparse
import os
import sys
from types import SimpleNamespace

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from config import MAX_LIMITS, MODEL_FIELDS, load_config  # noqa: E402
from model import expected_param_count  # noqa: E402

MAGIC = 19591959
VERSION = 1
HEADER_FIELDS = ("magic", "version") + MODEL_FIELDS  # 7 int64 slots
HEADER_BYTES = 8 * len(HEADER_FIELDS)  # 56


def tensor_specs(cfg):
    """Explicit export order from design.md.

    Returns a list of (display_name, state_dict_key, symbolic_shape, concrete_shape).
    """
    d, H, V, S = cfg.dim, cfg.hidden_dim, cfg.vocab_size, cfg.seq_len
    specs = [
        ("wte", "wte.weight", "(vocab_size, dim)", (V, d)),
        ("wpe", "wpe.weight", "(seq_len, dim)", (S, d)),
    ]
    per_layer = [
        ("ln1_g", "ln1.weight", "(dim)", (d,)),
        ("ln1_b", "ln1.bias", "(dim)", (d,)),
        ("Wq", "wq.weight", "(dim, dim)", (d, d)),
        ("bq", "wq.bias", "(dim)", (d,)),
        ("Wk", "wk.weight", "(dim, dim)", (d, d)),
        ("bk", "wk.bias", "(dim)", (d,)),
        ("Wv", "wv.weight", "(dim, dim)", (d, d)),
        ("bv", "wv.bias", "(dim)", (d,)),
        ("Wo", "wo.weight", "(dim, dim)", (d, d)),
        ("bo", "wo.bias", "(dim)", (d,)),
        ("ln2_g", "ln2.weight", "(dim)", (d,)),
        ("ln2_b", "ln2.bias", "(dim)", (d,)),
        ("W1", "w1.weight", "(hidden_dim, dim)", (H, d)),
        ("b1", "w1.bias", "(hidden_dim)", (H,)),
        ("W2", "w2.weight", "(dim, hidden_dim)", (d, H)),
        ("b2", "w2.bias", "(dim)", (d,)),
    ]
    for layer in range(cfg.n_layers):
        for name, key, sym, shape in per_layer:
            specs.append((f"{name}[{layer}]", f"layers.{layer}.{key}", sym, shape))
    specs += [
        ("lnf_g", "lnf.weight", "(dim)", (d,)),
        ("lnf_b", "lnf.bias", "(dim)", (d,)),
    ]
    return specs


def flatten_params(state_dict, cfg):
    """Concatenate all tensors in export order into one float64 vector.

    Asserts that the explicit order covers every state_dict entry exactly once, that each
    shape matches, and that the total equals the design's P formula.
    """
    specs = tensor_specs(cfg)
    keys = [key for _, key, _, _ in specs]
    if len(set(keys)) != len(keys):
        raise AssertionError("export order lists a tensor more than once")
    missing = set(state_dict) - set(keys)
    extra = set(keys) - set(state_dict)
    if missing or extra:
        raise AssertionError(f"export order mismatch: not exported {sorted(missing)}, "
                             f"not in checkpoint {sorted(extra)}")
    parts = []
    for _, key, _, shape in specs:
        arr = state_dict[key].detach().cpu().double().numpy()
        if tuple(arr.shape) != shape:
            raise AssertionError(f"{key}: shape {tuple(arr.shape)} != expected {shape}")
        parts.append(np.ascontiguousarray(arr).reshape(-1))  # row-major
    flat = np.concatenate(parts).astype("<f8")
    if flat.size != expected_param_count(cfg):
        raise AssertionError(f"param count {flat.size} != expected {expected_param_count(cfg)}")
    return flat


def header_values(cfg):
    return [MAGIC, VERSION] + [int(getattr(cfg, f)) for f in MODEL_FIELDS]


def write_weights(path, cfg, flat):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as f:
        f.write(np.asarray(header_values(cfg), dtype="<i8").tobytes())
        f.write(np.asarray(flat, dtype="<f8").tobytes())


def read_weights(path):
    """Parse a Weights_File. Returns (header dict, flat float64 params).

    Raises ValueError on bad magic/version, over-limit dims, or a size that does not
    match 56 + 8 * P.
    """
    with open(path, "rb") as f:
        raw = f.read()
    if len(raw) < HEADER_BYTES:
        raise ValueError(f"{path}: {len(raw)} bytes, shorter than the {HEADER_BYTES}-byte header")
    ints = np.frombuffer(raw[:HEADER_BYTES], dtype="<i8")
    header = {name: int(v) for name, v in zip(HEADER_FIELDS, ints)}
    if header["magic"] != MAGIC:
        raise ValueError(f"bad magic {header['magic']}, expected {MAGIC}")
    if header["version"] != VERSION:
        raise ValueError(f"bad version {header['version']}, expected {VERSION}")
    for name in MODEL_FIELDS:
        if not 1 <= header[name] <= MAX_LIMITS[name]:
            raise ValueError(f"{name} = {header[name]} outside 1..{MAX_LIMITS[name]}")
    p = expected_param_count(SimpleNamespace(**{n: header[n] for n in MODEL_FIELDS}))
    expected_size = HEADER_BYTES + 8 * p
    if len(raw) != expected_size:
        raise ValueError(f"{path}: size {len(raw)} bytes, expected {expected_size} (P = {p})")
    flat = np.frombuffer(raw[HEADER_BYTES:], dtype="<f8").copy()
    return header, flat


def format_spec_markdown(cfg, source=""):
    """FORMAT_SPEC.md text: header layout plus every tensor's index, shape, count, offset."""
    lines = [
        "# GPT1959 Weights_File format",
        "",
        "Generated by `python/export.py`. Do not edit by hand.",
        "",
        "Every slot is 8 bytes, little-endian. The file is a 56-byte Config_Header of",
        "7 int64 values followed by all parameters as float64 (IEEE 754), in the order",
        "below. Each tensor is flattened row-major; linear weights are `(out, in)`, so",
        "element `[o, i]` of a `(rows, cols)` tensor is at index `o * cols + i` within it.",
        "",
        "## Config_Header",
        "",
        "| Slot | Byte offset | Type | Field | Value |",
        "|---|---|---|---|---|",
    ]
    for i, (name, val) in enumerate(zip(HEADER_FIELDS, header_values(cfg))):
        lines.append(f"| {i} | {8 * i} | int64 LE | {name} | {val} |")
    lines += [
        "",
        "## Parameters",
        "",
        "Offset rule: `offset(tensor_k) = 56 + 8 * sum(elements of tensors 1..k-1)`.",
        "The `Byte offset` column applies that rule to the config below; the",
        "`First slot` column is the 0-based index into the parameter body",
        "(add 1 for a COBOL `PARAM-VAL` subscript).",
        "",
        f"Config{(' (' + source + ')') if source else ''}: "
        + ", ".join(f"{f}={getattr(cfg, f)}" for f in MODEL_FIELDS),
        "",
        "| # | Tensor | Shape | Shape here | Elements | First slot | Byte offset |",
        "|---|---|---|---|---|---|---|",
    ]
    total = 0
    for k, (name, _, sym, shape) in enumerate(tensor_specs(cfg), start=1):
        n = int(np.prod(shape))
        shape_txt = "(" + ", ".join(str(s) for s in shape) + ")"
        lines.append(f"| {k} | {name} | {sym} | {shape_txt} | {n} | {total} | {HEADER_BYTES + 8 * total} |")
        total += n
    lines += [
        "",
        "The output projection is tied to `wte`; there is no classifier matrix.",
        "",
        f"Total parameters P = {total}. File size = 56 + 8 * P = {HEADER_BYTES + 8 * total} bytes.",
        "",
        "P formula: `V*dim + S*dim + L*(2*dim + 4*dim*dim + 4*dim + 2*dim + (H*dim + H) "
        "+ (dim*H + dim)) + 2*dim`.",
        "",
    ]
    return "\n".join(lines)


def export(checkpoint, out, spec_path="docs/FORMAT_SPEC.md", reference=None,
           vocab_path="data/vocab.txt"):
    """Export checkpoint -> out, write FORMAT_SPEC.md, verify by read-back.

    Returns the parameter count P. Raises AssertionError/ValueError on any mismatch.
    """
    from train import load_checkpoint

    model, ckpt = load_checkpoint(checkpoint)
    cfg = SimpleNamespace(**ckpt["config"])
    state = ckpt["state_dict"]

    flat = flatten_params(state, cfg)
    write_weights(out, cfg, flat)

    # Read-back verification (Req 3.6).
    size = os.path.getsize(out)
    p = flat.size
    if size != HEADER_BYTES + 8 * p:
        raise AssertionError(f"{out}: size {size} != 56 + 8*{p}")
    header, back = read_weights(out)
    if [header[f] for f in HEADER_FIELDS] != header_values(cfg):
        raise AssertionError(f"header read back as {header}")
    offset = 0
    for name, key, _, shape in tensor_specs(cfg):
        n = int(np.prod(shape))
        expect = state[key].detach().cpu().double().numpy().reshape(-1)
        if not np.array_equal(back[offset:offset + n], expect):
            bad = int(np.argmax(back[offset:offset + n] != expect))
            raise AssertionError(f"read-back mismatch in {name} at element {bad}: "
                                 f"{back[offset + bad]!r} != {expect[bad]!r}")
        offset += n

    if spec_path:
        os.makedirs(os.path.dirname(spec_path) or ".", exist_ok=True)
        with open(spec_path, "w", encoding="utf-8") as f:
            f.write(format_spec_markdown(cfg, source=os.path.basename(checkpoint)))

    print(f"wrote {out}: {size} bytes, header {header}")
    print(f"read-back OK: all {p} parameters match the checkpoint")
    print(f"total parameter count: {p}")
    if spec_path:
        print(f"wrote {spec_path}")

    # Reference_File for the COBOL parity test (Req 3.5).
    if reference:
        import reference as ref

        vocab = ref.load_vocab(vocab_path)
        if len(vocab) != cfg.vocab_size:
            raise AssertionError(f"{vocab_path}: {len(vocab)} entries != vocab_size {cfg.vocab_size}")
        ids = ref.reference_token_ids(vocab)
        logits = ref.write_and_verify(model, cfg, ids, reference)
        rsize = os.path.getsize(reference)
        print(f"wrote {reference}: {rsize} bytes "
              f"(= 8*(1 + {len(ids)} + {cfg.vocab_size})), read-back OK")
        print(f"reference sentence: {ref.REFERENCE_SENTENCE!r}")
        print(f"reference token IDs: {ids}")
        top = np.argsort(-logits)[:5]
        print("top-5 next tokens: " + ", ".join(f"{vocab[i]!r} (id {i}, {logits[i]:.4f})" for i in top))
    return p


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--config", default="config/tiny.json",
                    help="config whose paths supply defaults (default: config/tiny.json)")
    ap.add_argument("--checkpoint", help="checkpoint .pt (default: paths.checkpoint)")
    ap.add_argument("--out", help="Weights_File to write (default: paths.weights)")
    ap.add_argument("--reference", help="Reference_File to write (default: paths.reference)")
    ap.add_argument("--vocab", help="Vocab_File for the reference sentence (default: paths.vocab)")
    ap.add_argument("--spec", default="docs/FORMAT_SPEC.md", help="FORMAT_SPEC.md path")
    args = ap.parse_args(argv)

    paths = {}
    if args.config and os.path.exists(args.config):
        paths = load_config(args.config).paths
    checkpoint = args.checkpoint or paths.get("checkpoint")
    out = args.out or paths.get("weights")
    reference = args.reference or paths.get("reference")
    vocab_path = args.vocab or paths.get("vocab", "data/vocab.txt")
    if not checkpoint or not out:
        ap.error("need --checkpoint and --out (or a config with paths.checkpoint/weights)")
    try:
        export(checkpoint, out, spec_path=args.spec, reference=reference, vocab_path=vocab_path)
    except (AssertionError, ValueError) as e:
        print(f"EXPORT FAILED: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
