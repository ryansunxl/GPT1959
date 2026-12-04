"""Unit tests for the rule 0 ASCII normalization in textproc.py."""
from pathlib import Path

import pytest

import textproc

CORPUS = Path(__file__).resolve().parent.parent / "data" / "corpus.txt"


def scan_normalize(data):
    """Left-to-right byte scanner, as the COBOL Tokenizer will implement rule 0."""
    table = dict(textproc.NORMALIZE_TABLE)
    out = bytearray()
    i = 0
    while i < len(data):
        repl = table.get(data[i:i + 3])
        if repl is not None:
            out += repl
            i += 3
        else:
            out.append(data[i])
            i += 1
    return bytes(out)


def test_table_entries_map_to_ascii():
    for seq, repl in textproc.NORMALIZE_TABLE:
        assert len(seq) == 3 and seq.decode("utf-8")
        assert repl.isascii()


def test_curly_apostrophe_matches_ascii():
    assert textproc.tokenize("Don\u2019t") == textproc.tokenize("don't") == ["don", "'", "t"]


def test_quotes_dashes_ellipsis():
    text = "\u201cYes\u2014no\u2013maybe\u2026\u201d \u2018a\u2019"
    assert textproc.tokenize(text) == [
        '"', "yes", "-", "no", "-", "maybe", ".", ".", ".", '"', "'", "a", "'",
    ]


def test_other_non_ascii_still_separates():
    assert textproc.tokenize("caf\u00e9 \u00a35") == ["caf", "5"]


def test_scanner_matches_normalize_bytes_on_edge_bytes():
    data = b"\xe2\x80\xe2\x80\x99\x99 \xe2\x80\x9c\xe2\x80\x9d \xc3\xa9\xe2"
    assert scan_normalize(data) == textproc.normalize_bytes(data)


@pytest.mark.skipif(not CORPUS.exists(), reason="data/corpus.txt not built")
def test_scanner_matches_normalize_bytes_on_corpus():
    data = CORPUS.read_bytes()
    assert scan_normalize(data) == textproc.normalize_bytes(data)
