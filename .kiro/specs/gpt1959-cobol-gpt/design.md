# Design Document: GPT1959

## Overview

GPT1959 is a word-level GPT-2 style language model with two halves that must compute
**bit-for-bit comparable math**:

- A **Python/PyTorch** half for data preparation, training, export, and reference generation.
- A **pure COBOL** half (gcobol in the `Ubuntu-26.04` WSL distro) that loads the
  exported weights and runs inference in `COMP-2` double precision to drive an interactive,
  choice-based Halloween story.

The guiding constraint is a one-day deadline with a developer who is rusty on COBOL. Every
design choice below favors the **simplest option that still satisfies the requirements**: one
flat parameter table instead of nested `OCCURS`, one inference code path (full recompute, no
KV cache) instead of two, a uniform 8-byte binary record instead of mixed-width records, and a
hand-written LCG instead of compiler-specific randomness.

The model is small by construction. At the `Max_Limits` ceiling it is ~3.7M parameters
(~30 MB of `COMP-2`), and the Stage 1 `Tiny_Config` is ~168k parameters (~1.3 MB). Switching from
`Tiny_Config` to `Small_Config` requires swapping the `Weights_File` and `Vocab_File` only,
because every COBOL loop is bounded by `Config_Header` values, never by compile-time constants.

### Technology and language choices

| Concern | Choice |
|---|---|
| Inference arithmetic | COBOL `COMP-2` (IEEE 754 float64), native on x86-64 Linux |
| Data prep / training / export / reference | Python 3 + PyTorch |
| Reference tests | Python (NumPy/PyTorch) emitting expected values |
| Build orchestration | Bash scripts inside `Ubuntu-26.04` (`gcobol`); repo at `~/GPT1959` in the WSL filesystem |
| Parameter storage | Single flat `COMP-2` table with computed offsets |
| Weights file | Uniform 8-byte little-endian records (header ints + float64 params) |
| Inference strategy | Full recompute per token (no KV cache in Stage 1) |
| Output projection | **Tied** to the token embedding (no separate classifier matrix) |
| PRNG | Hand-written Park-Miller "MINSTD" LCG (multiplier 16807, modulus 2^31-1) |

## Architecture

### Component map

```
Python side (training & export)                COBOL side (inference & demo)
--------------------------------               ------------------------------
data_prep.py  --> corpus.txt                   story_runner.cob
              --> vocab.txt  ------------------>  ├─ loader.cpy   (reads Weights_File)
              --> sources.json                    ├─ tokenizer.cpy(uses Vocab_File)
train.py      --> checkpoint.pt                   ├─ forward.cpy  (Forward_Pass)
export.py     --> weights.bin  ----------------->  └─ sampler.cpy  (temperature + LCG)
              --> reference.bin ---> parity_test.cob
              --> FORMAT_SPEC.md
```

### Data flow (Stage 1, end to end)

1. `data_prep.py` downloads public-domain Gutenberg texts, strips license header/footer,
   records a sources manifest, lowercases + splits punctuation, builds the vocabulary
   (most frequent words up to `vocab_size`, plus `<unk>`), and encodes the corpus.
2. `train.py` reads a config file (`tiny.json` / `small.json`), validates it against
   `Max_Limits`, trains the `GPT_Model`, logs step/train-loss/val-loss, saves a checkpoint.
3. `export.py` writes `weights.bin` (Config_Header + parameters), a `reference.bin`
   (fixed token sequence + Python last-position logits), and `FORMAT_SPEC.md`; it then reads
   `weights.bin` back and confirms equality.
4. COBOL `story_runner` loads `weights.bin` and `vocab.txt`, validates both, loads the
   `Story_Graph_File`, and runs the interactive loop: present node → read choice → build
   prompt → `Forward_Pass` + `Sampler` to generate a continuation → move to target node.
5. `parity_test` loads `weights.bin` + `reference.bin`, runs `Forward_Pass` on the fixed
   sequence, and asserts every logit is within `1e-4` of the reference.

### Directory layout

```
GPT1959/
  python/            data_prep.py, train.py, export.py, model.py, reference.py
  cobol/             story_runner.cob, parity_test.cob, tests.cob,
                     loader.cpy, tokenizer.cpy, forward.cpy, sampler.cpy, mathops.cpy
  config/            tiny.json, small.json
  data/raw/          *.txt (gutenberg sources, gitignored)
  data/              corpus.txt, vocab.txt, sources.json
  weights/           weights.bin, reference.bin (gitignored)
  story/             halloween.story
  scripts/           common.sh, build.sh, test.sh, parity.sh, run.sh (bash, run inside WSL)
  docs/              FORMAT_SPEC.md
  .kiro/hooks/       *.kiro.hook
```

## The GPT_Model math (authoritative specification)

Python and COBOL implement **exactly** this math. `model.py` is the reference; the COBOL
`forward.cpy` mirrors it operation for operation.

### Shapes and conventions

- `dim` = embedding dimension, `L` = `n_layers`, `V` = `vocab_size`, `S` = `seq_len`,
  `H` = `hidden_dim`.
- Vectors are length `dim` unless noted. Matrices follow PyTorch `nn.Linear` convention:
  weight shape is **`(out_features, in_features)`**, stored **row-major**, and a linear layer
  computes `y[o] = sum_i W[o,i] * x[i] + b[o]`.
- LayerNorm epsilon is fixed at `EPS = 1e-5`, normalizing over the `dim` axis with the
  **biased** variance (divide by `dim`, not `dim-1`).
- Single attention head; the attention scale is `1 / sqrt(dim)`.
- **The output projection is tied to the token embedding.** There is no separate classifier
  matrix and no output bias: `logits[v] = sum_d wte[v,d] * x_final[d]`. This halves a large
  matrix, removes a tensor from the format, and guarantees Python and COBOL share one source
  of truth. Both `model.py` and `forward.cpy` use `wte` for the final projection.

### Forward pass (pre-LN GPT-2, single head, ReLU MLP)

Given token IDs `t[0..n-1]` with `n <= S` (if more than `S` tokens are supplied, keep only the
last `S`; see Req 6.7):

```
# 1. Embeddings
for p in 0..n-1:
    x[p] = wte[t[p]]  +  wpe[p]          # token + learned absolute position

# 2. Transformer layers
for l in 0..L-1:
    # --- attention block (pre-LN) ---
    for p: a[p] = layernorm(x[p], ln1_g[l], ln1_b[l])
    for p: q[p] = Wq[l]·a[p] + bq[l]
           k[p] = Wk[l]·a[p] + bk[l]
           v[p] = Wv[l]·a[p] + bv[l]
    for p (query position):
        for j in 0..p:                   # causal mask: only self + earlier
            score[j] = (q[p]·k[j]) / sqrt(dim)
        prob = softmax(score[0..p])      # max-subtracted softmax
        ctx[p] = sum_j prob[j] * v[j]
    for p: o[p] = Wo[l]·ctx[p] + bo[l]
    for p: x[p] = x[p] + o[p]            # residual

    # --- MLP block (pre-LN, ReLU) ---
    for p: m[p] = layernorm(x[p], ln2_g[l], ln2_b[l])
    for p: h[p] = relu(W1[l]·m[p] + b1[l])    # dim -> H
           f[p] = W2[l]·h[p] + b2[l]          # H -> dim
    for p: x[p] = x[p] + f[p]            # residual

# 3. Final norm + tied projection (only the last position is needed for next-token logits)
z = layernorm(x[n-1], lnf_g, lnf_b)
for v in 0..V-1: logits[v] = sum_d wte[v,d] * z[d]
```

Helper ops:

```
layernorm(x, g, b):
    mu  = mean(x)
    var = mean((x - mu)^2)               # biased
    return g * (x - mu)/sqrt(var + EPS) + b

softmax(s):                              # numerically stable (Req 6.3)
    m = max(s); e = exp(s - m); return e / sum(e)

relu(x): return max(x, 0)
```

### Python reference (`model.py`, abbreviated)

```python
class GPT1959(nn.Module):
    """Single-head, pre-LN, ReLU-MLP GPT-2. Output projection tied to wte."""
    def __init__(self, cfg):
        super().__init__()
        self.wte = nn.Embedding(cfg.vocab_size, cfg.dim)   # token embedding
        self.wpe = nn.Embedding(cfg.seq_len, cfg.dim)      # learned position embedding
        self.layers = nn.ModuleList(Block(cfg) for _ in range(cfg.n_layers))
        self.lnf = nn.LayerNorm(cfg.dim, eps=1e-5)
        # NOTE: no separate head; logits = x @ wte.weight.T  (tied)

    def forward(self, idx):               # idx: (n,)
        n = idx.size(0)
        x = self.wte(idx) + self.wpe(torch.arange(n))
        for blk in self.layers:
            x = blk(x)                     # pre-LN attn + residual, pre-LN MLP + residual
        x = self.lnf(x)
        logits = x @ self.wte.weight.T     # tied projection
        return logits                      # (n, vocab_size)
```

Every `nn.LayerNorm` uses `eps=1e-5`; attention uses `scale = dim ** -0.5`; the MLP is
`Linear(dim,H) -> ReLU -> Linear(H,dim)`. Each layer carries a comment explaining its role for
a transformer newcomer (Req 2.7).

## Weights_File format

### Design decision: uniform 8-byte little-endian records

The lowest-risk layout for gcobol is a file where **every
slot is exactly 8 bytes, little-endian**:

- **Header integers** are 8-byte signed integers (`COMP-5 PIC S9(18)`), which on x86-64 Linux
  are stored native little-endian. This satisfies Req 3.2 ("fixed-width little-endian
  integers"); the fixed width is 8.
- **Parameters** are 8-byte IEEE 754 doubles (`COMP-2`), also native little-endian on x86-64.

Because the header and the body use the same record width and the same byte order, the COBOL
`Loader` reads the whole file with one `ORGANIZATION IS SEQUENTIAL`, fixed 8-byte record, one
`READ` per slot. There is no mixed-width parsing, no manual byte-swapping, and no `REDEFINES`
gymnastics beyond mapping an 8-byte field onto either `COMP-5` or `COMP-2`. This is the single
most error-prone area for a rusty COBOL developer, so uniformity is worth the few extra header
bytes.

Rejected alternatives: 4-byte `BINARY-LONG` header ints (mixes 4- and 8-byte records in one
file, fragile to parse); storing header ints as doubles (violates Req 3.2's "integers"
and risks float-to-int rounding surprises).

### Byte layout

```
Offset (bytes)  Width  Type         Field
0               8      int64 LE     magic         = 19591959
8               8      int64 LE     version       = 1
16              8      int64 LE     dim
24              8      int64 LE     n_layers
32              8      int64 LE     vocab_size
40              8      int64 LE     seq_len
48              8      int64 LE     hidden_dim
56              ...    float64 LE   parameters, in the order below
```

Header is 7 int64 fields = 56 bytes. Parameters start at byte 56.

### Parameter order (row-major, exactly as written by `export.py`)

```
1.  wte           (vocab_size, dim)
2.  wpe           (seq_len, dim)
for l in 0..n_layers-1:
    3.  ln1_g[l]  (dim)
    4.  ln1_b[l]  (dim)
    5.  Wq[l]     (dim, dim)       # (out, in) row-major
    6.  bq[l]     (dim)
    7.  Wk[l]     (dim, dim)
    8.  bk[l]     (dim)
    9.  Wv[l]     (dim, dim)
    10. bv[l]     (dim)
    11. Wo[l]     (dim, dim)
    12. bo[l]     (dim)
    13. ln2_g[l]  (dim)
    14. ln2_b[l]  (dim)
    15. W1[l]     (hidden_dim, dim)
    16. b1[l]     (hidden_dim)
    17. W2[l]     (dim, hidden_dim)
    18. b2[l]     (dim)
19. lnf_g         (dim)
20. lnf_b         (dim)
# no classifier matrix: output projection is tied to wte
```

`FORMAT_SPEC.md` (Req 3.4) documents, for every tensor, its order index, shape, element count,
and the running byte offset rule: `offset(tensor_k) = 56 + 8 * sum(elements of tensors 1..k-1)`.

### Total parameter count

```
P = V*dim + S*dim
  + L*( 2*dim                        # ln1 g,b
      + 4*(dim*dim) + 4*dim          # Wq,Wk,Wv,Wo + biases
      + 2*dim                        # ln2 g,b
      + (H*dim + H) + (dim*H + dim) ) # MLP W1,b1,W2,b2
  + 2*dim                            # lnf g,b
```

At `Max_Limits` (dim 256, L 4, V 2000, S 128, H 1024): **P = 3,704,320** parameters
(512,000 wte + 32,768 wpe + 4 × 789,760 per layer + 512 lnf).

At the largest `Tiny_Config` (dim 64, L 2, V 999, S 64, H 256): **P = 168,128** parameters
(63,936 wte + 4,096 wpe + 2 × 49,984 per layer + 128 lnf).

## Memory footprint

| Item | At Max_Limits | Tiny_Config (dim 64, L 2, V 999, S 64, H 256) |
|---|---|---|
| Parameters (`COMP-2`, 8 B each) | ~29.6 MB | ~1.3 MB |
| Activations (see Activation buffers; fixed capacity) | ~2.8 MB | same capacity, small part used |
| Logits buffer (`V` doubles) | 16 KB | 8 KB |

The flat parameter table is declared once at `Max_Limits` capacity:

```cobol
       01 WS-MODEL.
          05 PARAM-TABLE.
             10 PARAM-VAL  COMP-2  OCCURS 3800000 TIMES.   *> ~30.4 MB ceiling
```

~30 MB of static `WORKING-STORAGE` is well within what gcobol handles on a 64-bit
host (static BSS, not stack). This is confirmed as feasible; a single flat table avoids the
real risk, which is dozens of nested `OCCURS` tables with per-tensor subscript bugs. The
`Tiny_Config` only *uses* the first ~168k slots, so Tiny touches little memory at run time even
though the capacity is fixed.

### Flat table with computed offsets

Rather than many nested `OCCURS` tables, one table holds all parameters and each tensor is
addressed by a computed base offset (all offsets derived from `Config_Header` values, never
constants — Req 4.8):

```cobol
       01 WS-OFFSETS.
          05 OFF-WTE    PIC 9(9) COMP-5.
          05 OFF-WPE    PIC 9(9) COMP-5.
          05 OFF-LAYER  PIC 9(9) COMP-5 OCCURS 4 TIMES.   *> base of each layer block
          05 LAYER-SIZE PIC 9(9) COMP-5.
          05 OFF-LNF-G  PIC 9(9) COMP-5.
          05 OFF-LNF-B  PIC 9(9) COMP-5.
```

Element access, e.g. `Wq[l]` row `o`, col `i`:
`PARAM-VAL( OFF-LAYER(l) + WQ-REL + o*dim + i + 1 )`, where `WQ-REL` is the within-layer
offset computed once from `dim`/`H`. A small set of paragraphs (`COMPUTE-OFFSETS`,
`GET-PARAM`) centralize this arithmetic so the forward pass reads naturally.

## COBOL inference strategy

### Decision: full recompute per token, single code path (no KV cache in Stage 1)

Generation re-runs the entire `Forward_Pass` over the whole current sequence for each new
token. This is the **same code** the `Parity_Test` exercises, so there is exactly one forward
implementation to validate and keep in sync with Python.

Justification against the 1 s/token target (Req 7.6): `Tiny_Config` is dim ≤ 64, S ≤ 64,
L ≤ 2. The dominant cost per token is the attention/MLP matmuls, roughly
`L * S * (4*dim^2 + 2*dim*H)` multiply-adds ≈ 2 * 64 * (4*4096 + 2*64*256) ≈ 6M MACs, which
comfortably completes under a second even at COBOL speeds with `-O3`. A KV cache would add a
second code path, mutable per-layer cache state, and a divergence risk from the parity path —
not worth it under a one-day deadline when the requirement is already met.

This estimate assumes roughly 50 ns per COBOL multiply-add (≈ 0.3 s/token); subscript and
offset arithmetic in COBOL can be slower than that, so the 1 s target has limited headroom and
should be measured early, right after the parity test passes.

For `Small_Config` (dim 256, S 128, L 4) the same formula gives
`4 * 128 * (4*65536 + 2*256*1024)` ≈ 400M MACs per token at a full 128-token context. At COBOL
speeds this is expected to be tens of seconds up to minutes per token, so a 40-token
continuation may take many minutes. Req 7.7 only requires measuring and reporting this, so
Stage 2 is a parity and portability demonstration, not an interactive one. The engine measures
and reports average seconds per token (Req 7.7). A KV cache is documented as an **optional Stage 2 optimization** that MUST
reproduce identical logits (and therefore still pass the parity test) before it is adopted;
it is out of scope for the MVP.

### Sampler and PRNG

Temperature sampling (Req 7.1): divide logits by temperature, apply the stable softmax, then
draw with a uniform `[0,1)` sample over the cumulative distribution. Temperature 0 selects the
argmax (Req 7.2).

The PRNG is a **hand-written Park-Miller "MINSTD" linear congruential generator** so results
are deterministic for a given seed and independent of `FUNCTION RANDOM` (Req 7.3):

```
state   = (16807 * state) mod 2147483647                    # 2^31 - 1
uniform = state / 2147483647.0                              # in (0, 1)
```

`state` is a `PIC 9(18) COMP-5` seeded from configuration with a value in `1..2147483646`
(a seed of 0 is replaced by 1, because 0 is a fixed point). The modulus is applied with
`FUNCTION MOD`. The largest intermediate product is below 16807 × 2^31 ≈ 3.6e13, which fits in
`PIC 9(18)`. The classic glibc constants (1103515245 × state) were rejected because the product
can reach ~2.4e18, which overflows an 18-digit field. The same constants are documented so the Python side can reproduce a sequence
if needed for a determinism test.

## Components and Interfaces

### Copybook structure

A COBOL `COPY` inserts text at one place in the source, and data definitions and paragraphs
belong in different divisions. Each component is therefore split into two copybooks:

- `<name>-ws.cpy`: `WORKING-STORAGE` items (and, for the Loader, the `FD` and record), copied
  into the `DATA DIVISION` of each main program.
- `<name>-pd.cpy`: paragraphs, copied at the end of the `PROCEDURE DIVISION` and invoked with
  `PERFORM`.

For example, `loader.cpy` in the component map means `loader-ws.cpy` plus `loader-pd.cpy`.
The file `SELECT` clause for the weights file goes in a third small copybook
(`loader-sel.cpy`) copied into `FILE-CONTROL`. Build commands pass `-I cobol` so gcobol
finds the copybooks. Paragraph names are prefixed by component (`LDR-`, `TOK-`,
`FWD-`, `SMP-`, `MOP-`) to avoid name clashes when several components are copied into one
program.

### Loader (`loader.cpy`)

1. Open `weights.bin` as `ORGANIZATION IS SEQUENTIAL`, fixed 8-byte record.
2. Read the 7 header slots into a `COMP-5` redefinition; read any parameter only after the
   header (Req 4.3).
3. Validate: `magic` and `version` match expected constants, else display the mismatched field
   and stop (Req 4.4). Each header dim ≤ its `Max_Limits`, else display field, value, limit,
   stop (Req 4.5).
4. Read exactly `P` parameters (computed from the header) into `PARAM-TABLE`; if the file ends
   early, display expected vs actual count and stop (Req 4.6).
5. Display the `Model_Config` and total parameter count (Req 4.7).
6. Compute all tensor offsets from header values (Req 4.8).

Each 8-byte record is mapped by `REDEFINES`:

```cobol
       01 FILE-SLOT.
          05 SLOT-BYTES  PIC X(8).
       01 SLOT-INT  REDEFINES FILE-SLOT  PIC S9(18) COMP-5.
       01 SLOT-DBL  REDEFINES FILE-SLOT  COMP-2.
```

### Tokenizer (`tokenizer.cpy`)

- Loads `vocab.txt` (one `word<TAB>id` per line) into a word table; if the entry count differs
  from header `vocab_size`, display both counts and stop (Req 5.2).
- **Shared tokenizer rules (must match Python exactly; the header of `python/textproc.py` is
  the source of truth):**
  0. ASCII normalization, before lowercasing: scan the UTF-8 bytes left to right; if the 3
     bytes at the current position are `E2 80 98` or `E2 80 99` emit `'`, `E2 80 9C` or
     `E2 80 9D` emit `"`, `E2 80 93` or `E2 80 94` emit `-`, `E2 80 A6` emit `...`, and
     advance 3 bytes; otherwise pass the byte through and advance 1.
  1. Lowercase only ASCII `A`-`Z`; no other character is case-mapped.
  2. Treat every byte that is not a word character or punctuation (whitespace, other ASCII
     symbols, any remaining non-ASCII byte) as a separator (never emitted as a token).
  3. Treat each character in the punctuation set `. , ! ? ; : " ' ( ) -` as its own token.
  4. A maximal run of ASCII `a`-`z`/`0`-`9` between separators/punctuation is one word token.
  These rules are intentionally minimal so both sides can match character-for-character.
- **Vocabulary order:** `<unk>` is ID 0; IDs 1 to `vocab_size`-1 are the most frequent corpus
  tokens by descending count, ties broken by ascending ASCII order; tokens longer than 32
  characters (the `PIC X(32)` word width) are never in the vocab, so they encode to `<unk>`.
- Encode: map each word token to its vocab ID; any word absent from the table emits the
  `<unk>` ID (Req 5.4).
- Decode: join word tokens with single spaces; attach a punctuation token to the preceding word
  with no space (Req 5.5).

### Forward_Pass (`forward.cpy`)

Implements the math specification above, using `mathops.cpy` for the shared primitives
(`MATVEC`, `LAYERNORM`, `SOFTMAX`, `RELU`). All loop bounds come from header values. If a
sequence longer than `seq_len` is supplied, only the most recent `seq_len` tokens are used
(Req 6.7). Produces `vocab_size` logits for the last position (Req 6.1).

### Sampler (`sampler.cpy`)

Temperature scaling, stable softmax, LCG draw, argmax at temperature 0, appends each sampled
token and repeats the forward pass until `max_new_tokens` is reached, displaying each word as
it is sampled (Req 7.4, 7.5).

### Story_Runner (`story_runner.cob`)

Loads and validates the `Story_Graph_File`, renders the start node, loops over choices, builds
prompts (most recent context + chosen option text, truncated from the end to the context
window), displays generated continuations, and handles endings with restart/quit. Title banner
and story text wrap to 80 columns (Req 8.9).

**Context window.** The Story_Runner keeps at most `SR-CONTEXT-WINDOW` tokens of context
(default 32, never more than `seq_len`). Before each generation it trims the prompt from the
front so that prompt length + `max_new_tokens` fits in the window (Req 8.5). Forward-pass cost
grows with context length, so this keeps Tiny under 1 s/token (Req 7.6).

**`<unk>` display.** When a sampled token is `<unk>`, the story output shows `...` instead
(Req 8.10). Sampling and context are unchanged: the `<unk>` ID is still sampled and appended.
The Parity_Test and the default decode used by tests keep the literal `<unk>`.

## Data Models

### Config_Header (in memory and on disk)

| Field | On-disk type | COBOL in-memory | Notes |
|---|---|---|---|
| magic | int64 LE | `PIC S9(18) COMP-5` | expected `19591959` |
| version | int64 LE | `PIC S9(18) COMP-5` | expected `1` |
| dim | int64 LE | `PIC 9(9) COMP-5` | ≤ 256 |
| n_layers | int64 LE | `PIC 9(9) COMP-5` | ≤ 4 |
| vocab_size | int64 LE | `PIC 9(9) COMP-5` | ≤ 2000 |
| seq_len | int64 LE | `PIC 9(9) COMP-5` | ≤ 128 |
| hidden_dim | int64 LE | `PIC 9(9) COMP-5` | ≤ 1024 |

### Parameter table (flat, `COMP-2`)

```cobol
       01 WS-MODEL.
          05 PARAM-TABLE.
             10 PARAM-VAL  COMP-2  OCCURS 3800000 TIMES.
          05 PARAM-COUNT   PIC 9(9) COMP-5.      *> P, computed from header
       01 WS-OFFSETS.
          05 OFF-WTE    PIC 9(9) COMP-5.
          05 OFF-WPE    PIC 9(9) COMP-5.
          05 OFF-LAYER  PIC 9(9) COMP-5 OCCURS 4 TIMES.
          05 LAYER-SIZE PIC 9(9) COMP-5.
          05 OFF-LNF-G  PIC 9(9) COMP-5.
          05 OFF-LNF-B  PIC 9(9) COMP-5.
```

All tensors live in `PARAM-TABLE`; a tensor element is reached via its computed base offset plus
a row-major index (`base + row*cols + col + 1`). Offsets are derived from `Config_Header` values.

### Activation buffers (`COMP-2`, sized to Max_Limits)

Each per-position buffer is a 2-D table: an outer `OCCURS 128` (positions, `seq_len` limit)
and an inner `OCCURS 256` (`dim` limit) or `OCCURS 1024` (`hidden_dim` limit).

```cobol
       01 WS-ACT.
          05 X-ROW   OCCURS 128 TIMES.                 *> residual stream x[p]
             10 X-VAL   COMP-2 OCCURS 256 TIMES.
          05 A-ROW   OCCURS 128 TIMES.                 *> LN output: a[p] (attn), reused as m[p] (MLP)
             10 A-VAL   COMP-2 OCCURS 256 TIMES.
          05 Q-ROW   OCCURS 128 TIMES.
             10 Q-VAL   COMP-2 OCCURS 256 TIMES.
          05 K-ROW   OCCURS 128 TIMES.
             10 K-VAL   COMP-2 OCCURS 256 TIMES.
          05 V-ROW   OCCURS 128 TIMES.
             10 V-VAL   COMP-2 OCCURS 256 TIMES.
          05 C-ROW   OCCURS 128 TIMES.                 *> attention context ctx[p]
             10 C-VAL   COMP-2 OCCURS 256 TIMES.
          05 O-ROW   OCCURS 128 TIMES.                 *> Wo output o[p], reused as MLP output f[p]
             10 O-VAL   COMP-2 OCCURS 256 TIMES.
          05 H-ROW   OCCURS 128 TIMES.                 *> MLP hidden h[p]
             10 H-VAL   COMP-2 OCCURS 1024 TIMES.
          05 SCORE-VAL  COMP-2 OCCURS 128 TIMES.       *> attention scores / probs for one query
          05 Z-VAL      COMP-2 OCCURS 256 TIMES.       *> final LN output, last position
          05 LOGIT-VAL  COMP-2 OCCURS 2000 TIMES.      *> next-token logits
          05 WORK-VEC   COMP-2 OCCURS 2000 TIMES.      *> scratch for softmax / sampling
```

Size: 7 × 128 × 256 × 8 B ≈ 1.8 MB, plus `H-ROW` 128 × 1024 × 8 B = 1 MB, plus small vectors,
for ≈ 2.8 MB. Buffers are reused across layers (not reallocated). `A-ROW` holds both the
pre-attention and pre-MLP LayerNorm outputs, and `O-ROW` holds both the attention output
projection and the MLP output, because each is consumed by its residual add before the next
use. All loops run only to the `Config_Header` bounds (`n`, `dim`, `hidden_dim`, `vocab_size`).
The `mathops` paragraphs take a source and destination by row/position index into these tables
(or into `PARAM-TABLE` by offset), with lengths passed in variables.

### Vocabulary table

```cobol
       01 WS-VOCAB.
          05 VOCAB-ENTRY OCCURS 2000 TIMES.
             10 VOCAB-WORD  PIC X(32).
             10 VOCAB-ID    PIC 9(9) COMP-5.
          05 UNK-ID         PIC 9(9) COMP-5.
```

### Story graph and game state

```cobol
       01 WS-STORY.
          05 START-NODE   PIC X(16).
          05 NODE-ENTRY OCCURS 64 TIMES.
             10 NODE-ID     PIC X(16).
             10 NODE-TEXT   PIC X(2048).
             10 IS-ENDING   PIC X VALUE 'N'.
             10 NUM-CHOICES PIC 9.
             10 CHOICE-ENTRY OCCURS 3 TIMES.
                15 CHOICE-TARGET PIC X(16).
                15 CHOICE-TEXT   PIC X(256).
       01 WS-GAME.
          05 CUR-NODE    PIC X(16).
          05 CONTEXT-TOKENS PIC 9(9) COMP-5 OCCURS 128 TIMES.
          05 CONTEXT-LEN  PIC 9(9) COMP-5.
```

### Reference_File

A token count `n` (int64), then `n` token IDs (int64, `n` ≥ 8), followed by the Python
last-position logits (`vocab_size` float64 values), written in the same uniform 8-byte
little-endian layout so COBOL reads it with
the Loader's record definition.

## Story_Graph_File format

A line-based text format, one directive per line, easy for COBOL to parse with
`UNSTRING`/prefix checks (no nested structures):

```
START n1

NODE n1
TEXT On a dark Halloween night you reach an old iron gate.
CHOICE 1 n2 Push the gate open and walk up the path
CHOICE 2 n3 Slip around the side through the overgrown garden

NODE n2
TEXT The hinges shriek. The door ahead stands ajar.
CHOICE 1 n4 Step inside
CHOICE 2 n3 Change your mind and head for the garden

NODE n4
END
TEXT A warm light spills out. You are home, and safe.
```

Rules:
- `START <id>` (once) names the start node.
- `NODE <id>` begins a node; `TEXT <...>` gives its opening text (may repeat for wrapped lines).
- `END` on a line within a node marks it an ending node (no choices).
- `CHOICE <n> <target-id> <choice text>` defines a numbered choice and its target node.
- Blank lines separate nodes and are ignored.

Validation (Req 8.2): every `CHOICE` target and the `START` id must reference a defined node;
every non-ending node must have 2 or 3 choices. On violation, display the offending node id and
stop. The shipped `halloween.story` has at least two distinct endings reachable from the start
(Req 8.8).

## Build toolchain

The repository lives in the Linux filesystem of the `Ubuntu-26.04` WSL distro at
`~/GPT1959` (cloned from GitHub), not on the Windows drive, so file I/O (weights loading,
checkpoint writes, compiles) avoids the slow `/mnt/c` path. Kiro opens it as
`\\wsl.localhost\Ubuntu-26.04\<home>\GPT1959`.

All scripts in `scripts/` are bash and run inside `Ubuntu-26.04`. Each script sources a shared
`scripts/common.sh` that sets `set -euo pipefail`, resolves the repo root from the script's own
location (so scripts work from any working directory), and defines the venv path
`$HOME/gpt1959-venv` and its Python `$PY`. No script calls `wsl` or PowerShell.

The only Windows-side commands are the Kiro hooks, because Kiro runs hook commands in
PowerShell. Each hook is a single `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "<cmd>"` call.
The distro is always named explicitly, because the machine's WSL default is `Ubuntu` 24.04,
which has no gcobol. Any `&&` sits inside the quoted bash command, so Windows PowerShell 5.1
(which has no `&&`) never parses it.

Success is determined by the gcobol exit code only. The scripts never treat compiler
warnings or stderr output as failure. They show the output and check the compiler's exit
status (Req 9.2).

All COBOL uses only features supported by gcobol 15.2.0 (Req 9.3): standard fixed/free-form source, `COMP-2`, `COMP-5`, `ORGANIZATION
SEQUENTIAL`, `UNSTRING`, intrinsic functions `EXP`, `SQRT`, `MOD`, `MAX`.

| Script | Action |
|---|---|
| `common.sh` | Sourced by the other scripts; strict mode, repo root, venv path and `$PY` |
| `build.sh` | Compile every `cobol/*.cob` with `gcobol -O3 -ffree-form -I cobol` into `bin/`; report success or compiler errors; exit non-zero on any failure (Req 9.1, 9.2) |
| `test.sh` | Run the COBOL unit-test suite (`tests.cob`) and report pass/fail counts |
| `parity.sh [--weights P] [--reference P]` | Run `parity_test` against `reference.bin` |
| `run.sh [--weights P] [--vocab P] [--story P]` | Launch `story_runner` with the current `weights.bin`/`vocab.txt`/story |

Source format: all COBOL is written in one consistent format. Free format is assumed; if the
installed gcobol does not auto-detect it, `build.sh` adds gcobol's free-form option. The
spike in task 1.2 confirms the exact flags.

A `SETUP.md` covers the `Ubuntu-26.04` distro, the apt install of gcobol, the
Python venv, and the full data→train→export→run sequence (Req 9.5).

**gcobol availability.** The target distro is `Ubuntu-26.04` (Ubuntu 26.04 LTS), installed
alongside the existing `Ubuntu` 24.04 distro, which stays the WSL default. Ubuntu 24.04 does not
package gcobol, which is why 26.04 is used. Inside `Ubuntu-26.04` everything comes from apt:

```
sudo apt install gcobol python3-venv python3-pip
```

This provides gcobol 15.2.0 and Python 3.14 with venv and pip (verified with a fixed-format
hello-world). PyTorch goes into a venv at `~/gpt1959-venv` inside the same distro.

### gcobol 15.2 constraints

Findings from building on gcobol 15.2.0:

- `COMP-2` subtraction (`-`, `SUBTRACT`, unary minus) gives wrong results, so the code
  writes `a - b` as `a + b * -1`.
- A subscript followed by reference modification (for example `ITEM(I)(1:4)`) is rejected.
- Moving an open-ended slice (`REC(N:)`) of a `LINE SEQUENTIAL` record pads with NULs.
- The build flags are `gcobol -O3 -ffree-form -I cobol`.

## Kiro hooks

Stored in `.kiro/hooks/` (which `.gitignore` keeps tracked — Req 10.6):

| Hook | Trigger | Matcher | Action |
|---|---|---|---|
| compile-and-test-on-save | File save | `\.(cob\|cpy)$` | run `scripts/build.sh`; run `scripts/test.sh` only if the build exit code is 0; report pass/fail counts (Req 10.1, 10.2) |
| data-pipeline-on-new-raw | File create | `data[\\/]raw[\\/].*\.txt$` | run `python/data_prep.py --config config/tiny.json --skip-download` with the venv Python inside `Ubuntu-26.04` (Req 10.3) |
| training-log-monitor | Manual (user-triggered) | — | run `python/log_tail.py <log path>` with the venv Python inside `Ubuntu-26.04`, report latest step, train loss, val loss (Req 10.4) |
| demo-launcher | Manual (user-triggered) | — | `scripts/run.sh`, which builds first (Req 10.5) |

Design notes on the hooks:

- **Every hook enters WSL once.** Kiro runs hook commands in Windows PowerShell, so each hook
  is one call of the form `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "<cmd>"`. Python
  hooks use the venv Python, for example
  `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "~/gpt1959-venv/bin/python python/log_tail.py <log path>"`.

- **Compile and test are one hook.** Kiro has no trigger that fires after another hook
  succeeds, so a separate "test-after-compile" hook cannot be chained. The save hook runs one
  command that gates the test on the build result:
  `wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "scripts/build.sh && scripts/test.sh"`.
  This requires `build.sh` to exit non-zero on any compile failure.
- **The training log monitor is manual.** File-save hooks fire when a file is saved in the
  editor, not when another process (the Trainer) appends to a file. A save trigger on the log
  would never fire during training. The monitor is a user-triggered hook that the developer
  clicks while training runs; `log_tail.py` prints the last logged step, train loss, and
  validation loss.
- **No re-trigger loop on raw data.** `data_prep.py` downloads into `data/raw/`. If those
  downloads fire file-create events, the hook would rerun the pipeline once per file. The hook
  passes `--skip-download` so it only re-processes files already in `data/raw/`, and
  `data_prep.py` skips downloading any file that already exists. The matcher accepts both `/`
  and `\` path separators because paths on Windows may use either.

## Error handling

| Condition | Handling | Req |
|---|---|---|
| Config value > Max_Limits (Python) | Stop before training, name the value | 2.3 |
| Bad magic/version | Name mismatched field, stop | 4.4 |
| Header dim > Max_Limits | Name field, value read, limit, stop | 4.5 |
| Weights file too short | Report expected vs actual param count, stop | 4.6 |
| Vocab count ≠ header vocab_size | Report both counts, stop | 5.2 |
| Unknown word | Emit `<unk>` id (not an error) | 1.7, 5.4 |
| Undefined node ref / bad choice count | Name node, stop | 8.2 |
| Invalid choice number | List valid numbers, reprompt | 8.4 |
| exp/overflow in softmax | Max-subtraction prevents overflow | 6.3 |

## Testing strategy

**Dual approach.** Property-based tests cover universal behavior across many generated inputs;
example/edge/integration tests cover specific scenarios, infrastructure, and timing.

- **Math-op unit tests** (`tests.cob`): `MATVEC`, `LAYERNORM`, `SOFTMAX`, `RELU` each compared
  against Python-computed expected values within `1e-4` (Req 6.8). Python emits the expected
  vectors as small reference files the COBOL test reads.
- **Parity test** (`parity_test.cob`): run `Forward_Pass` on the `reference.bin` token sequence;
  pass only if every logit is within `1e-4` of the reference; report max abs difference and the
  token index where it occurs (Req 6.5, 6.6). Run for both Tiny and Small Weights_Files with
  the same binary (Req 11.3, 4.8).
- **Tokenizer parity**: Python and COBOL encode the same in-vocab texts and must produce
  identical token IDs (Req 5.6).
- **Story graph validation**: feed malformed graphs (dangling targets, choice counts outside
  2–3) and assert the runner names the node and stops (Req 8.2).
- **Determinism**: generate twice with the same prompt/seed/temperature; assert identical token
  sequences (Req 7.3).
- **Performance smoke**: time Tiny generation (<1 s/token, Req 7.6) and Tiny training (<30 min,
  Req 2.6).

Each property test runs **at least 100 randomized iterations** and is tagged
**Feature: gpt1959-cobol-gpt, Property N: {property text}**.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of
a system — essentially, a formal statement about what the system should do. Properties serve as
the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: Forward-pass parity with Python

*For any* token sequence of length 1 to `seq_len` and any loaded model, the `Forward_Pass`
last-position logits computed in COBOL `COMP-2` SHALL differ from the Python-computed logits by
at most `1e-4` in absolute value for every vocabulary entry.

**Validates: Requirements 6.1, 6.2, 6.5, 6.6, 2.1, 11.3**

### Property 2: Math-op parity

*For any* valid input vectors/matrices within the model dimensions, the COBOL `MATVEC`,
`LAYERNORM`, and `RELU` operations SHALL each match the corresponding Python result within
`1e-4` in absolute value.

**Validates: Requirements 6.8, 6.2**

### Property 3: Softmax produces a stable valid distribution

*For any* finite score vector (including vectors with very large magnitude entries), the
`SOFTMAX` output SHALL contain only values in `[0,1]`, SHALL sum to `1` within `1e-6`, and SHALL
match the Python softmax within `1e-4`.

**Validates: Requirements 6.3, 7.1**

### Property 4: Causal attention independence

*For any* token sequence and any position `i`, changing any tokens after position `i` SHALL NOT
change the activations or logits computed at position `i`.

**Validates: Requirements 6.4**

### Property 5: Sequence-length truncation

*For any* token sequence longer than `seq_len`, the `Forward_Pass` output SHALL equal the output
computed from only the most recent `seq_len` tokens of that sequence.

**Validates: Requirements 6.7, 8.5**

### Property 6: Tokenizer parity

*For any* text composed only of vocabulary words and supported punctuation, the COBOL
`Tokenizer` SHALL produce exactly the same token ID sequence as the Python Data_Pipeline
encoder.

**Validates: Requirements 5.6, 5.3, 1.4**

### Property 7: Unknown-token fallback

*For any* word that is absent from the Vocab_File, encoding it SHALL emit the `<unk>` token ID.

**Validates: Requirements 1.7, 5.4**

### Property 8: Temperature-0 sampling is argmax

*For any* logit vector, sampling with temperature 0 SHALL return the index of the maximum logit.

**Validates: Requirements 7.2**

### Property 9: Seeded generation is reproducible

*For any* prompt, seed, and temperature, two generation runs SHALL produce identical token
sequences.

**Validates: Requirements 7.3**

### Property 10: Weight export round-trip

*For any* trained checkpoint, writing the Weights_File and reading it back SHALL reproduce every
parameter value equal to the checkpoint value.

**Validates: Requirements 3.6, 3.3**

### Property 11: Header bound validation

*For any* Config_Header in which some dimension field exceeds its Max_Limits value, the Loader
SHALL stop and report the offending field, the value read, and the limit.

**Validates: Requirements 4.5, 2.3**

### Property 12: Story graph validation

*For any* Story_Graph_File that references an undefined node, or in which a non-ending node has
fewer than 2 or more than 3 choices, the Story_Runner SHALL display an error naming the
offending node and stop.

**Validates: Requirements 8.2**
