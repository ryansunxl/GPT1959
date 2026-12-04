"""GPT1959 data pipeline.

Stage 1 of the pipeline (this file, task 2.1):
  1. Download a fixed list of public-domain Project Gutenberg Halloween works into
     data/raw/ (files already present are never re-downloaded).
  2. Strip the Project Gutenberg license header and footer from each text.
  3. Write data/sources.json (title, author, source URL of every included text).
  4. Concatenate the cleaned texts into data/corpus.txt.

With --config (task 2.2), it then tokenizes the corpus with python/textproc.py,
writes the Vocab_File (paths.vocab) and the encoded token IDs (paths.encoded, int32
.npy), and prints corpus bytes, total tokens, vocab size, and the <unk> percentage.

Usage:
  python python/data_prep.py [--config config/tiny.json] [--skip-download]
"""

import argparse
import http.client
import json
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import numpy as np

import textproc
from config import load_config

REPO_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = REPO_ROOT / "data" / "raw"
DATA_DIR = REPO_ROOT / "data"
CORPUS_PATH = DATA_DIR / "corpus.txt"
SOURCES_PATH = DATA_DIR / "sources.json"

URL_TEMPLATE = "https://www.gutenberg.org/cache/epub/{id}/pg{id}.txt"
# Official Project Gutenberg mirrors tried in order when the main site is unavailable.
MIRROR_TEMPLATES = [
    URL_TEMPLATE,
    "https://gutenberg.pglaf.org/cache/epub/{id}/pg{id}.txt",
]

# Fixed list of public-domain Project Gutenberg works (Req 1.1).
# Each entry is downloaded to data/raw/pg<id>.txt.
SOURCES = [
    {"id": 41, "title": "The Legend of Sleepy Hollow", "author": "Washington Irving"},
    {"id": 2148, "title": "The Works of Edgar Allan Poe, The Raven Edition, Volume 2",
     "author": "Edgar Allan Poe"},
    {"id": 84, "title": "Frankenstein; Or, The Modern Prometheus", "author": "Mary Wollstonecraft Shelley"},
    {"id": 345, "title": "Dracula", "author": "Bram Stoker"},
    {"id": 10007, "title": "Carmilla", "author": "Joseph Sheridan Le Fanu"},
    {"id": 43, "title": "The Strange Case of Dr. Jekyll and Mr. Hyde", "author": "Robert Louis Stevenson"},
    {"id": 209, "title": "The Turn of the Screw", "author": "Henry James"},
    {"id": 8486, "title": "Ghost Stories of an Antiquary", "author": "M. R. James"},
]

START_RE = re.compile(r"^\*\*\* ?START OF.*$", re.MULTILINE)
END_RE = re.compile(r"^\*\*\* ?END OF.*$", re.MULTILINE)


def raw_path(source):
    return RAW_DIR / f"pg{source['id']}.txt"


def source_url(source):
    return URL_TEMPLATE.format(id=source["id"])


def download_sources(sources, raw_dir=RAW_DIR):
    """Download each source into raw_dir, skipping files that already exist."""
    raw_dir.mkdir(parents=True, exist_ok=True)
    for src in sources:
        dest = raw_dir / f"pg{src['id']}.txt"
        if dest.exists():
            print(f"  skip   {dest.name} (already present)")
            continue
        data = None
        errors = []
        for template in MIRROR_TEMPLATES:
            url = template.format(id=src["id"])
            print(f"  fetch  {url}")
            req = urllib.request.Request(url, headers={"User-Agent": "GPT1959-data-prep"})
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    data = resp.read()
                break
            except (OSError, http.client.HTTPException) as exc:  # URLError, timeouts, resets
                errors.append(f"{url}: {exc}")
                print(f"         failed: {exc}")
        if data is None:
            raise SystemExit(f"error: could not download ebook {src['id']}:\n  " + "\n  ".join(errors))
        # Write to a temp name first so a failed download never leaves a partial file.
        tmp = dest.with_suffix(".part")
        tmp.write_bytes(data)
        tmp.replace(dest)
        time.sleep(1)  # be polite to gutenberg.org


def strip_gutenberg(text):
    """Remove the Project Gutenberg license header and footer (Req 1.2).

    Keeps only the text strictly between the '*** START OF' line and the
    '*** END OF' line. Raises ValueError if either marker is missing.
    """
    text = text.replace("\r\n", "\n").lstrip("\ufeff")
    start = START_RE.search(text)
    if start is None:
        raise ValueError("missing '*** START OF' marker")
    end = END_RE.search(text, start.end())
    if end is None:
        raise ValueError("missing '*** END OF' marker")
    return text[start.end():end.start()].strip() + "\n"


def build_corpus(sources, raw_dir=RAW_DIR, corpus_path=CORPUS_PATH, sources_path=SOURCES_PATH):
    """Clean every available raw text, write corpus.txt and sources.json.

    Returns the cleaned corpus text.
    """
    known = {f"pg{s['id']}.txt": s for s in sources}
    included = []
    parts = []
    for path in sorted(raw_dir.glob("*.txt")):
        meta = known.get(path.name)
        if meta is None:
            print(f"  warn   {path.name} is not in the source list (no manifest data); skipped")
            continue
        try:
            cleaned = strip_gutenberg(path.read_text(encoding="utf-8", errors="replace"))
        except ValueError as exc:
            print(f"  warn   {path.name}: {exc}; skipped")
            continue
        parts.append(cleaned)
        included.append({"title": meta["title"], "author": meta["author"], "url": source_url(meta)})
        print(f"  clean  {path.name}: {len(cleaned.encode('utf-8'))} bytes  ({meta['title']})")

    if not parts:
        raise SystemExit("error: no source texts found in data/raw/")

    corpus = "\n\n".join(parts)
    corpus_path.parent.mkdir(parents=True, exist_ok=True)
    corpus_path.write_text(corpus, encoding="utf-8")
    sources_path.write_text(json.dumps(included, indent=2) + "\n", encoding="utf-8")
    return corpus


def parse_args(argv=None):
    p = argparse.ArgumentParser(description="GPT1959 data pipeline")
    p.add_argument("--config", default=None,
                   help="model config file; enables tokenization, vocab, and encoding")
    p.add_argument("--skip-download", action="store_true",
                   help="process only files already present in data/raw/")
    return p.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    if not args.skip_download:
        print("Downloading sources:")
        download_sources(SOURCES)
    print("Cleaning texts:")
    corpus = build_corpus(SOURCES)
    print(f"Corpus: {CORPUS_PATH.relative_to(REPO_ROOT)} = {len(corpus.encode('utf-8'))} bytes")
    print(f"Manifest: {SOURCES_PATH.relative_to(REPO_ROOT)}")
    if args.config is None:
        print("No --config given; skipping tokenization and vocabulary.")
        return 0
    tokenize_and_encode(corpus, load_config(args.config))
    return 0


def tokenize_and_encode(corpus, cfg):
    """Build the vocab from the corpus, write vocab.txt and the encoded IDs, print stats."""
    vocab_path = REPO_ROOT / cfg.paths.get("vocab", "data/vocab.txt")
    encoded_path = REPO_ROOT / cfg.paths.get("encoded", f"data/{cfg.name}_tokens.npy")

    tokens = textproc.tokenize(corpus)
    try:
        vocab = textproc.build_vocab(tokens, cfg.vocab_size)
    except ValueError as exc:
        raise SystemExit(f"error: {exc}")
    ids = np.asarray(textproc.encode(tokens, textproc.vocab_index(vocab)), dtype=np.int32)

    vocab_path.parent.mkdir(parents=True, exist_ok=True)
    vocab_path.write_text(textproc.format_vocab(vocab), encoding="ascii", newline="\n")
    encoded_path.parent.mkdir(parents=True, exist_ok=True)
    np.save(encoded_path, ids)

    n_unk = int((ids == textproc.UNK_ID).sum())
    pct = 100.0 * n_unk / len(ids) if len(ids) else 0.0
    print(f"Vocab: {vocab_path.relative_to(REPO_ROOT)}")
    print(f"Encoded: {encoded_path.relative_to(REPO_ROOT)}")
    print("Stats:")
    print(f"  corpus bytes : {len(corpus.encode('utf-8'))}")
    print(f"  total tokens : {len(ids)}")
    print(f"  vocab size   : {len(vocab)}")
    print(f"  <unk> tokens : {n_unk} ({pct:.2f}%)")
    return vocab, ids


if __name__ == "__main__":
    sys.exit(main())
