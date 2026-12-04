*> tokenizer-ws.cpy : WORKING-STORAGE for the Tokenizer (TOK-).
*>
*> PLACEMENT: COPY after COPY "loader-ws.cpy" (which opens WORKING-STORAGE
*> SECTION). Requires tokenizer-sel.cpy in FILE-CONTROL, tokenizer-fd.cpy in
*> the FILE SECTION before loader-ws.cpy, and tokenizer-pd.cpy at the end of
*> the PROCEDURE DIVISION.
*>
*> The rules are those of python/textproc.py (authoritative):
*>   0. Byte normalization: E2 80 98/99 -> ', E2 80 9C/9D -> ", E2 80 93/94
*>      -> -, E2 80 A6 -> ... (scan left to right, 3-byte match or copy 1).
*>   1. Only ASCII A-Z are lowercased.
*>   2. A maximal run of a-z / 0-9 is one word token.
*>   3. Each of the 11 characters  . , ! ? ; : " ' ( ) -  is its own token.
*>   4. Every other byte (whitespace, other symbols, any byte >= 128) is a
*>      separator. Words longer than 32 bytes, or absent from the vocab,
*>      encode to UNK-ID.
*>
*> INTERFACES (all IDs are 0-based vocab IDs, as in vocab.txt and FWD-TOKENS)
*>   TOK-LOAD-VOCAB  in : TOK-VOCAB-PATH, HDR-VOCAB-SIZE (run LDR-LOAD first)
*>                   out: WS-VOCAB, UNK-ID, TOK-VOCAB-COUNT
*>                   Stops with RETURN-CODE 1 if the file cannot be read, a
*>                   line is malformed, ids are not 0,1,2,... in order, <unk>
*>                   is missing, or the entry count differs from
*>                   HDR-VOCAB-SIZE (both counts are displayed).
*>   TOK-ENCODE      in : TOK-TEXT(1:TOK-TEXT-LEN)  raw bytes, may be UTF-8
*>                   out: TOK-IDS(1..TOK-ID-COUNT); TOK-TRUNCATED = 'Y' if
*>                   more than 1024 tokens were produced (the extra tokens
*>                   are dropped). The caller copies TOK-IDS into
*>                   FWD-TOKENS as needed.
*>   TOK-DECODE-ONE  in : TOK-DEC-ID, TOK-DEC-AT-START ('Y' when nothing has
*>                   been printed yet on this line of output)
*>                   out: TOK-DEC-TEXT(1:TOK-DEC-LEN) = the token text, with a
*>                   leading space unless at start or the token is
*>                   punctuation; TOK-DEC-AT-START is set to 'N'. Used by the
*>                   sampler to print each word as it is generated:
*>                       DISPLAY TOK-DEC-TEXT(1:TOK-DEC-LEN) WITH NO ADVANCING
*>   TOK-DECODE-SEQ  in : TOK-IDS(1..TOK-ID-COUNT)
*>                   out: TOK-DEC-OUT(1:TOK-DEC-OUT-LEN) (length 0 if empty)
*>   Decode matches python/train.py decode(): words joined with single
*>   spaces, punctuation attached to the preceding token with no space.

*> Path of the Vocab_File. Callers may overwrite before PERFORM TOK-LOAD-VOCAB.
01 TOK-VOCAB-PATH        PIC X(256) VALUE "data/vocab.txt".
01 TOK-VOCAB-STATUS      PIC XX.

*> Vocabulary, indexed by ID + 1 (entry k holds ID k - 1). VOCAB-LEN and
*> VOCAB-PUNCT are precomputed at load time for decoding.
01 WS-VOCAB.
   05 VOCAB-ENTRY OCCURS 2000 TIMES.
      10 VOCAB-WORD      PIC X(32).
      10 VOCAB-ID        PIC 9(9) COMP-5.
      10 VOCAB-LEN       PIC 9(4) COMP-5.
      10 VOCAB-PUNCT     PIC X.
   05 UNK-ID             PIC 9(9) COMP-5 VALUE 0.
01 TOK-VOCAB-COUNT       PIC 9(9) COMP-5 VALUE 0.
*> Entry numbers sorted by VOCAB-WORD, for binary search in TOK-LOOKUP.
01 TOK-SORT-TABLE.
   05 TOK-SORT-IDX       PIC 9(9) COMP-5 OCCURS 2000 TIMES.

*> Encode input and output.
01 TOK-TEXT              PIC X(4096).
01 TOK-TEXT-LEN          PIC 9(9) COMP-5 VALUE 0.
01 TOK-ID-COUNT          PIC 9(9) COMP-5 VALUE 0.
01 TOK-ID-TABLE.
   05 TOK-IDS            PIC 9(9) COMP-5 OCCURS 1024 TIMES.
01 TOK-MAX-IDS           PIC 9(9) COMP-5 VALUE 1024.
01 TOK-TRUNCATED         PIC X VALUE 'N'.

*> Decode input and output.
01 TOK-DEC-ID            PIC 9(9) COMP-5.
01 TOK-DEC-AT-START      PIC X VALUE 'Y'.
01 TOK-DEC-TEXT          PIC X(33).
01 TOK-DEC-LEN           PIC 9(4) COMP-5.
*> Optional display substitute for <unk> (opt-in, used by story_runner).
*> With TOK-UNK-SUBST = 'Y', TOK-DECODE-ONE / TOK-DECODE-SEQ decode UNK-ID
*> as TOK-UNK-DISPLAY(1:TOK-UNK-DISPLAY-LEN), treated as a word (leading
*> space unless at start). Only the text changes; IDs, sampling and
*> context are untouched. The default 'N' keeps decoding identical to
*> python/train.py decode(), which tok_check / gen_check rely on.
01 TOK-UNK-SUBST         PIC X VALUE 'N'.
01 TOK-UNK-DISPLAY       PIC X(32) VALUE "...".
01 TOK-UNK-DISPLAY-LEN   PIC 9(4) COMP-5 VALUE 3.
01 TOK-DEC-OUT           PIC X(33792).
01 TOK-DEC-OUT-LEN       PIC 9(9) COMP-5 VALUE 0.

*> Internal scratch (do not rely on these from callers).
01 TOK-WORK.
   05 TOK-NORM           PIC X(4096).
   05 TOK-NORM-LEN       PIC 9(9) COMP-5.
   05 TOK-P              PIC 9(9) COMP-5.
   05 TOK-Q              PIC 9(9) COMP-5.
   05 TOK-WSTART         PIC 9(9) COMP-5.
   05 TOK-WEND           PIC 9(9) COMP-5.
   05 TOK-WLEN           PIC 9(9) COMP-5.
   05 TOK-WORD           PIC X(32).
   05 TOK-FOUND-ID       PIC 9(9) COMP-5.
   05 TOK-CH             PIC X.
   05 TOK-ORD            PIC 9(4) COMP-5.
   05 TOK-IS-WORD-CH     PIC X.
   05 TOK-IS-PUNCT       PIC X.
   05 TOK-LO             PIC S9(9) COMP-5.
   05 TOK-HI             PIC S9(9) COMP-5.
   05 TOK-MID            PIC S9(9) COMP-5.
   05 TOK-E              PIC 9(9) COMP-5.
   05 TOK-I              PIC 9(9) COMP-5.
   05 TOK-J              PIC 9(9) COMP-5.
   05 TOK-KEY            PIC 9(9) COMP-5.
   05 TOK-LINE-COUNT     PIC 9(9) COMP-5.
   05 TOK-TABPOS         PIC 9(4) COMP-5.
   05 TOK-ID-TEXT        PIC X(80).
   05 TOK-LINE-ID        PIC S9(9) COMP-5.
   05 TOK-UNK-FOUND      PIC X.
   05 TOK-EOF-FLAG       PIC X.
      88 TOK-AT-EOF      VALUE 'Y'.
   05 TOK-SHOW-NUM       PIC Z(8)9.
   05 TOK-SHOW-NUM2      PIC Z(8)9.
