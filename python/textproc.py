"""GPT1959 shared tokenizer, vocabulary builder, and encoder.

The COBOL Tokenizer (cobol/tokenizer-*.cpy, task 9.1) MUST reproduce these rules byte
for byte. Normalization (rule 0) is defined on UTF-8 bytes; rules 1-4 only look at
ASCII, so they apply unchanged to the raw bytes COBOL reads (each byte of a remaining
UTF-8 multi-byte character is >= 128 and is a separator).

TOKENIZER RULES
  0. ASCII normalization, applied to the UTF-8 bytes before every other rule. Each byte
     sequence in this table is replaced by its ASCII bytes (NORMALIZE_TABLE below):
         E2 80 98  U+2018 left single quote   ->  '
         E2 80 99  U+2019 right single quote  ->  '
         E2 80 9C  U+201C left double quote   ->  "
         E2 80 9D  U+201D right double quote  ->  "
         E2 80 93  U+2013 en dash             ->  -
         E2 80 94  U+2014 em dash             ->  -
         E2 80 A6  U+2026 horizontal ellipsis ->  ...
     A COBOL implementation scans left to right: if the 3 bytes at the current position
     equal a table entry, emit the replacement and advance 3 bytes; otherwise pass the
     byte through and advance 1. This equals Python's sequential bytes.replace because
     the entries are complete UTF-8 characters (none overlaps another or itself) and the
     replacements are ASCII, so a replacement can never create a new match.
     Every other non-ASCII byte is left as-is (and becomes a separator under rule 4).
  1. Lowercase: ASCII 'A'-'Z' become 'a'-'z'. No other character is case-mapped.
  2. Word characters: ASCII 'a'-'z' and '0'-'9' (after rule 1). A maximal run of word
     characters is one word token.
  3. Punctuation: each of the 13 characters  . , ! ? ; : " ' ( ) -  is its own token,
     one token per character (so "--" is two "-" tokens and "..." is three "." tokens).
  4. Separators: EVERY other character is a separator and is never emitted. This covers
     whitespace (space, tab, CR, LF, ...), all other ASCII symbols (* _ [ ] / & ...),
     and all non-ASCII characters left after rule 0 (accented letters, Greek, £, ...).
     Consequences: "café" -> "caf"; after rule 0, "don’t" (curly apostrophe) and
     "don't" (ASCII apostrophe) both -> "don", "'", "t".

VOCABULARY (Vocab_File, data/vocab.txt)
  - ID 0 is always "<unk>" (the Unknown_Token).
  - IDs 1..vocab_size-1 are the most frequent corpus tokens (words and punctuation),
    sorted by descending count; ties are broken by ascending ASCII order of the token
    string, so the result is deterministic.
  - Tokens longer than MAX_WORD_LEN (32, the COBOL VOCAB-WORD PIC X(32) width) are never
    put in the vocabulary, so they encode to <unk> on both sides.
  - The file has exactly vocab_size lines, in ID order: "<token>\\t<id>\\n".
    (The entry count must equal the header vocab_size, Req 5.2.)

ENCODING
  Each token maps to its vocab ID; any token absent from the vocabulary maps to UNK_ID.
"""

from collections import Counter

UNK = "<unk>"
UNK_ID = 0
PUNCTUATION = frozenset('.,!?;:"\'()-')
MAX_WORD_LEN = 32

# Rule 0: UTF-8 byte sequence -> ASCII replacement. Keep in sync with the header table
# and with the COBOL Tokenizer.
NORMALIZE_TABLE = (
    (b"\xe2\x80\x98", b"'"),    # U+2018 left single quotation mark
    (b"\xe2\x80\x99", b"'"),    # U+2019 right single quotation mark
    (b"\xe2\x80\x9c", b'"'),    # U+201C left double quotation mark
    (b"\xe2\x80\x9d", b'"'),    # U+201D right double quotation mark
    (b"\xe2\x80\x93", b"-"),    # U+2013 en dash
    (b"\xe2\x80\x94", b"-"),    # U+2014 em dash
    (b"\xe2\x80\xa6", b"..."),  # U+2026 horizontal ellipsis
)

_WORD_CHARS = frozenset("abcdefghijklmnopqrstuvwxyz0123456789")
_LOWER = str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz")


def normalize_bytes(data):
    """Apply rule 0 to UTF-8 bytes: replace each NORMALIZE_TABLE sequence. Pure function."""
    for seq, ascii_repl in NORMALIZE_TABLE:
        data = data.replace(seq, ascii_repl)
    return data


def normalize(text):
    """Apply rule 0 to a str by normalizing its UTF-8 encoding."""
    return normalize_bytes(text.encode("utf-8")).decode("utf-8")


def tokenize(text):
    """Split text into tokens using the shared rules above (including rule 0). Pure function."""
    text = normalize(text).translate(_LOWER)  # ASCII-only lowercasing (str.lower would touch Unicode)
    tokens = []
    word = []
    for ch in text:
        if ch in _WORD_CHARS:
            word.append(ch)
            continue
        if word:
            tokens.append("".join(word))
            word = []
        if ch in PUNCTUATION:
            tokens.append(ch)
        # anything else is a separator
    if word:
        tokens.append("".join(word))
    return tokens


def build_vocab(tokens, vocab_size):
    """Return the vocabulary as a list of tokens indexed by ID (index 0 is <unk>).

    Raises ValueError if the corpus has too few distinct tokens to fill vocab_size,
    because the COBOL Loader requires exactly vocab_size entries.
    """
    if vocab_size < 2:
        raise ValueError(f"vocab_size must be at least 2, got {vocab_size}")
    counts = Counter(t for t in tokens if len(t) <= MAX_WORD_LEN)
    ranked = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    words = [w for w, _ in ranked[: vocab_size - 1]]
    if len(words) < vocab_size - 1:
        raise ValueError(
            f"corpus has only {len(words)} distinct tokens; need {vocab_size - 1} plus {UNK}"
        )
    return [UNK] + words


def vocab_index(vocab):
    """Map token -> ID for a vocab list."""
    return {w: i for i, w in enumerate(vocab)}


def encode(tokens, index):
    """Map tokens to IDs; tokens absent from index map to UNK_ID. Pure function."""
    return [index.get(t, UNK_ID) for t in tokens]


def format_vocab(vocab):
    """Return the Vocab_File text: one 'token<TAB>id' line per entry, in ID order."""
    return "".join(f"{w}\t{i}\n" for i, w in enumerate(vocab))


def parse_vocab(text):
    """Parse Vocab_File text back into a list indexed by ID."""
    vocab = []
    for n, line in enumerate(text.splitlines()):
        word, sid = line.split("\t")
        if int(sid) != n:
            raise ValueError(f"vocab line {n + 1}: expected id {n}, got {sid}")
        vocab.append(word)
    return vocab
