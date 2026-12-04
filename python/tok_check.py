"""Compare the COBOL Tokenizer (bin/tok_check) with python/textproc.py (task 9.1).

Writes test lines (raw UTF-8 bytes) to a temp file, runs bin/tok_check on it, and
checks that every line's COBOL token IDs equal textproc encode(tokenize(line)) and that
the COBOL decoded text equals train.decode() of the same tokens.

Usage: python python/tok_check.py [weights-path [vocab-path]]
Exit code 0 if everything matches, 1 otherwise.
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from textproc import encode, parse_vocab, tokenize, vocab_index  # noqa: E402
from train import decode  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TEST_LINES = [
    "it was a dark night, and the old house stood silent in the moonlight",
    "\u201cDon\u2019t go,\u201d she WHISPERED \u2014 the Door creaked\u2026 OPEN!",
    "\u2018Twas the night \u2013 (or was it?) -- \"yes\"; quite: so.",
    "the zzyzxqwv walked with frobnicated glee",
    "a" * 33 + " and " + "b" * 32 + " then",
    "caf\u00e9 na\u00efve \u00fcber stra\u00dfe \u00a3100 \u03b1\u03b2\u03b3 end",
    "Symbols*_[like]/these&are#separators 42 times 1959",
    "   leading and trailing spaces   ",
    "tab\there",
    "",
]


def parse_output(out):
    """Return the list of (ids, text) pairs after the reference block."""
    lines = out.splitlines()
    pairs = []
    i = 0
    # skip the built-in reference block (first IDS/TXT pair)
    seen_ref = False
    while i < len(lines):
        line = lines[i]
        if line.startswith("IDS:"):
            ids = [int(x) for x in line[4:].split()]
            txt = lines[i + 1]
            assert txt.startswith("TXT:"), txt
            txt = txt[5:].rstrip(" ")
            if seen_ref:
                pairs.append((ids, txt))
            seen_ref = True
            i += 2
        else:
            i += 1
    return pairs


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    weights = argv[0] if len(argv) > 0 else "weights/weights.bin"
    vocab_path = argv[1] if len(argv) > 1 else "data/vocab.txt"
    with open(os.path.join(REPO, vocab_path), encoding="utf-8") as f:
        vocab = parse_vocab(f.read())
    index = vocab_index(vocab)

    # Every vocab word (except <unk>) once, so every binary-search lookup is checked.
    # Lines stay under the 4096-byte COBOL TOK-TEXT buffer.
    test_lines = list(TEST_LINES)
    chunk = []
    for w in vocab[1:]:
        chunk.append(w)
        if sum(len(x) + 1 for x in chunk) > 3000:
            test_lines.append(" ".join(chunk))
            chunk = []
    if chunk:
        test_lines.append(" ".join(chunk))

    with tempfile.NamedTemporaryFile("wb", suffix=".txt", delete=False) as tmp:
        for line in test_lines:
            tmp.write(line.encode("utf-8") + b"\n")
        tmp_path = tmp.name
    try:
        proc = subprocess.run(
            [os.path.join(REPO, "bin", "tok_check"), weights, vocab_path, tmp_path],
            cwd=REPO, capture_output=True,
        )
    finally:
        os.unlink(tmp_path)
    out = proc.stdout.decode("utf-8", errors="replace")
    print(out, end="")
    if proc.returncode != 0:
        print(f"bin/tok_check exited {proc.returncode}")
        return 1

    pairs = parse_output(out)
    if len(pairs) != len(test_lines):
        print(f"MISMATCH: expected {len(test_lines)} lines of output, got {len(pairs)}")
        return 1
    fails = 0
    for line, (cob_ids, cob_txt) in zip(test_lines, pairs):
        py_ids = encode(tokenize(line), index)
        py_txt = decode([vocab[i] for i in py_ids])
        ok = cob_ids == py_ids and cob_txt == py_txt
        print(("MATCH   " if ok else "DIFFER  ") + repr(line))
        if not ok:
            fails += 1
            print(f"   python ids: {py_ids}\n   cobol  ids: {cob_ids}")
            print(f"   python txt: {py_txt!r}\n   cobol  txt: {cob_txt!r}")
    print(f"TOKENIZER PARITY {'PASS' if fails == 0 else 'FAIL'}: "
          f"{len(test_lines) - fails} of {len(test_lines)} lines match")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
