"""Write fixed math-op test vectors for cobol/tests.cob (task 6.2).

Usage: python python/mathops_ref.py [output path]   (default weights/mathops_ref.bin)

Expected values are computed with NumPy float64 using exactly the math in the
design: row-major (out, in) MATVEC, biased-variance LayerNorm with EPS 1e-5,
max-subtracted softmax, and ReLU.

File format (every slot is 8 bytes, little-endian, read by COBOL as one
8-byte SEQUENTIAL record mapped onto PIC S9(18) COMP-5 or COMP-2):

    slot 0           int64    magic = 19590602 ("mathops ref")
    slot 1           int64    C = number of cases
    then, for each of the C cases:
      8 int64 slots:  op        1=MATVEC 2=LAYERNORM 3=SOFTMAX 4=RELU
                      n_in      input length  (-> MOP-N-IN)
                      n_out     output length (-> MOP-N-OUT; = n_in except MATVEC)
                      use_bias  1 = 'Y', 0 = 'N' (MATVEC only)
                      w_off     0-based offset of W into PARAM-VAL (MATVEC)
                      b_off     0-based offset of the bias (MATVEC, LAYERNORM)
                      g_off     0-based offset of the gain (LAYERNORM)
                      n_params  number of PARAM-VAL values that follow
      n_params float64:  PARAM-VAL(1..n_params) for this case
      n_in     float64:  MOP-IN(1..n_in)
      n_out    float64:  expected MOP-OUT(1..n_out)

Unused fields are 0. n_params must not exceed the tests.cob PARAM-VAL capacity
(PARAM_CAPACITY below).
"""
import struct
import sys
from pathlib import Path

import numpy as np

MAGIC = 19590602
OP_MATVEC, OP_LAYERNORM, OP_SOFTMAX, OP_RELU = 1, 2, 3, 4
EPS = 1e-5
PARAM_CAPACITY = 4096
MAX_LEN = 2000

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = REPO_ROOT / "weights" / "mathops_ref.bin"


def ref_matvec(w, x, b):
    y = w @ x
    return y + b if b is not None else y


def ref_layernorm(x, g, b):
    mu = x.mean()
    var = ((x - mu) ** 2).mean()  # biased
    return g * (x - mu) / np.sqrt(var + EPS) + b


def ref_softmax(s):
    e = np.exp(s - s.max())
    return e / e.sum()


def ref_relu(x):
    return np.maximum(x, 0.0)


def matvec_case(w, x, b=None, w_off=0, b_off=0, filler=None):
    """Lay W (and b) into a params array at the given 0-based offsets."""
    w = np.asarray(w, dtype=np.float64)
    x = np.asarray(x, dtype=np.float64)
    n_out, n_in = w.shape
    end = w_off + w.size
    if b is not None:
        b = np.asarray(b, dtype=np.float64)
        assert b_off >= w_off + w.size or b_off + n_out <= w_off, "bias overlaps W"
        end = max(end, b_off + n_out)
    params = np.full(end, 0.0) if filler is None else filler(end)
    params[w_off:w_off + w.size] = w.reshape(-1)  # row-major (out, in)
    if b is not None:
        params[b_off:b_off + n_out] = b
    return dict(op=OP_MATVEC, n_in=n_in, n_out=n_out, use_bias=int(b is not None),
                w_off=w_off, b_off=b_off if b is not None else 0, g_off=0,
                params=params, x=x, expected=ref_matvec(w, x, b))


def layernorm_case(x, g, b, g_off=0, b_off=None):
    x = np.asarray(x, dtype=np.float64)
    n = x.size
    g = np.broadcast_to(np.asarray(g, dtype=np.float64), (n,))
    b = np.broadcast_to(np.asarray(b, dtype=np.float64), (n,))
    if b_off is None:
        b_off = g_off + n
    assert b_off >= g_off + n or b_off + n <= g_off, "bias overlaps gain"
    params = np.zeros(max(g_off, b_off) + n)
    params[g_off:g_off + n] = g
    params[b_off:b_off + n] = b
    return dict(op=OP_LAYERNORM, n_in=n, n_out=n, use_bias=0, w_off=0,
                b_off=b_off, g_off=g_off, params=params, x=x,
                expected=ref_layernorm(x, g, b))


def simple_case(op, x, fn):
    x = np.asarray(x, dtype=np.float64)
    return dict(op=op, n_in=x.size, n_out=x.size, use_bias=0, w_off=0, b_off=0,
                g_off=0, params=np.zeros(0), x=x, expected=fn(x))


def build_cases():
    rng = np.random.default_rng(1959)
    junk = lambda n: rng.uniform(-9.0, 9.0, n)  # nonzero filler catches offset bugs
    cases = [
        # MATVEC with bias at offset 0
        matvec_case([[1, 2, 3], [4, 5, 6]], [1, 0, -1], b=[0.5, -1], b_off=6),
        # MATVEC without bias (tied-projection style)
        matvec_case([[1, 2, 3], [4, 5, 6]], [1, 0, -1]),
        matvec_case(rng.normal(size=(3, 4)), rng.normal(size=4)),
        # MATVEC at non-zero offsets with junk in the surrounding slots
        matvec_case(rng.normal(size=(4, 5)), rng.normal(size=5), b=rng.normal(size=4),
                    w_off=10, b_off=37, filler=junk),
        matvec_case(rng.normal(size=(8, 16)), rng.normal(size=16), b=rng.normal(size=8),
                    w_off=7, b_off=200, filler=junk),
        # MATVEC without bias at a non-zero offset
        matvec_case(rng.normal(size=(6, 3)), rng.normal(size=3), w_off=123, filler=junk),
        # LAYERNORM
        layernorm_case([1, 2, 3, 4], 2.0, 0.5),
        layernorm_case(rng.normal(3.0, 5.0, size=8), rng.normal(size=8), rng.normal(size=8),
                       g_off=5, b_off=50),
        layernorm_case(rng.normal(size=64), rng.normal(1.0, 0.1, size=64),
                       rng.normal(0.0, 0.1, size=64), g_off=100, b_off=300),
        # constant input: variance 0, output = bias
        layernorm_case([2.5, 2.5, 2.5, 2.5], [1, 2, 3, 4], [0.1, -0.2, 0.3, -0.4], g_off=3),
        # SOFTMAX, including magnitudes that overflow exp without max-subtraction
        simple_case(OP_SOFTMAX, [1000, 1001, 1002], ref_softmax),
        simple_case(OP_SOFTMAX, [-1000, 0, -1], ref_softmax),
        simple_case(OP_SOFTMAX, [-1002, -1001, -1000, -1003], ref_softmax),
        simple_case(OP_SOFTMAX, [5.0], ref_softmax),
        simple_case(OP_SOFTMAX, [0.0, 0.0, 0.0, 0.0, 0.0], ref_softmax),
        simple_case(OP_SOFTMAX, rng.normal(0.0, 3.0, size=20), ref_softmax),
        # RELU with negatives and zeros
        simple_case(OP_RELU, [-2, 0, 3.5, -0.0, 1e-9, -1e-9, -1000, 1000], ref_relu),
        simple_case(OP_RELU, rng.normal(size=16), ref_relu),
    ]
    for c in cases:
        assert len(c["params"]) <= PARAM_CAPACITY
        assert 1 <= c["n_in"] <= MAX_LEN and 1 <= c["n_out"] <= MAX_LEN
        assert c["x"].size == c["n_in"] and c["expected"].size == c["n_out"]
    return cases


def write_file(path, cases):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<qq", MAGIC, len(cases)))
        for c in cases:
            f.write(struct.pack("<8q", c["op"], c["n_in"], c["n_out"], c["use_bias"],
                                c["w_off"], c["b_off"], c["g_off"], len(c["params"])))
            for arr in (c["params"], c["x"], c["expected"]):
                f.write(np.asarray(arr, dtype="<f8").tobytes())


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    cases = build_cases()
    write_file(out, cases)
    checks = sum(c["n_out"] for c in cases)
    print(f"Wrote {out}: {len(cases)} cases, {checks} element checks")


if __name__ == "__main__":
    main()
