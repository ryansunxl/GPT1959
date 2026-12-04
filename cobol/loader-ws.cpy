*> loader-ws.cpy : FD, record and WORKING-STORAGE for the weight loader (LDR-).
*>
*> PLACEMENT: COPY this in the DATA DIVISION right after "FILE SECTION." and
*> after any FDs of the including program. It declares the Weights_File FD,
*> then opens "WORKING-STORAGE SECTION." itself, so the including program
*> must NOT write its own WORKING-STORAGE SECTION header. Its own
*> WORKING-STORAGE items (and other -ws copybooks, e.g. mathops-ws.cpy)
*> simply follow this COPY. Requires loader-sel.cpy in FILE-CONTROL and
*> loader-pd.cpy at the end of the PROCEDURE DIVISION.
*>
*> FILE FORMAT (docs/FORMAT_SPEC.md): every slot is 8 bytes little-endian.
*> 7 int64 header slots (magic, version, dim, n_layers, vocab_size, seq_len,
*> hidden_dim), then P float64 parameters. Both PIC S9(18) COMP-5 and COMP-2
*> are native little-endian on x86-64, so FILE-SLOT is simply REDEFINEd.
*>
*> OFFSETS ARE 0-BASED: every OFF-* and *-REL value is a 0-based offset into
*> PARAM-VAL, the same convention as mathops (MOP-W-OFF etc.). Element k
*> (0-based) of a tensor at offset OFF is PARAM-VAL(OFF + k + 1); a tensor
*> starting at PARAM-VAL(1) has offset 0. Pass them straight to mathops.
*> Layer l (1-based, l = 1..HDR-N-LAYERS) tensor T starts at
*>   OFF-LAYER(l) + T-REL        e.g. Wq of layer l: OFF-LAYER(l) + WQ-REL
*> All values are computed from the Config_Header only (Req 4.8).
FD  LDR-WEIGHTS-FILE
    RECORD CONTAINS 8 CHARACTERS.
01  LDR-WEIGHTS-REC      PIC X(8).

WORKING-STORAGE SECTION.
*> Path of the Weights_File. Callers may overwrite before PERFORM LDR-LOAD.
01 LDR-WEIGHTS-PATH      PIC X(256) VALUE "weights/weights.bin".
01 LDR-WEIGHTS-STATUS    PIC XX.

*> One 8-byte slot, viewed either as an int64 or as a float64. Other
*> readers of 8-byte files (e.g. reference.bin) may reuse it.
01 FILE-SLOT.
   05 SLOT-BYTES         PIC X(8).
01 SLOT-INT  REDEFINES FILE-SLOT  PIC S9(18) COMP-5.
01 SLOT-DBL  REDEFINES FILE-SLOT  COMP-2.

*> Config_Header as validated, in memory.
01 WS-HEADER.
   05 HDR-MAGIC          PIC S9(18) COMP-5.
   05 HDR-VERSION        PIC S9(18) COMP-5.
   05 HDR-DIM            PIC 9(9) COMP-5.
   05 HDR-N-LAYERS       PIC 9(9) COMP-5.
   05 HDR-VOCAB-SIZE     PIC 9(9) COMP-5.
   05 HDR-SEQ-LEN        PIC 9(9) COMP-5.
   05 HDR-HIDDEN-DIM     PIC 9(9) COMP-5.

*> Expected constants and Max_Limits.
01 LDR-EXPECT-MAGIC      PIC S9(18) COMP-5 VALUE 19591959.
01 LDR-EXPECT-VERSION    PIC S9(18) COMP-5 VALUE 1.
*> Raw header slots 1..7 as read (signed, before validation).
01 LDR-HDR-RAW-TABLE.
   05 LDR-HDR-RAW        PIC S9(18) COMP-5 OCCURS 7 TIMES.
*> Field names and limits for slots 3..7 (slots 1-2 are checked separately).
01 LDR-FIELD-NAMES-DATA.
   05 FILLER PIC X(10) VALUE "magic".
   05 FILLER PIC X(10) VALUE "version".
   05 FILLER PIC X(10) VALUE "dim".
   05 FILLER PIC X(10) VALUE "n_layers".
   05 FILLER PIC X(10) VALUE "vocab_size".
   05 FILLER PIC X(10) VALUE "seq_len".
   05 FILLER PIC X(10) VALUE "hidden_dim".
01 LDR-FIELD-NAMES REDEFINES LDR-FIELD-NAMES-DATA.
   05 LDR-FIELD-NAME     PIC X(10) OCCURS 7 TIMES.
01 LDR-LIMITS-TABLE.
   05 LDR-LIMIT          PIC S9(18) COMP-5 OCCURS 7 TIMES.

*> Flat parameter table, sized to Max_Limits (P = 3,704,320 <= 3,800,000).
01 WS-MODEL.
   05 PARAM-TABLE.
      10 PARAM-VAL       COMP-2 OCCURS 3800000 TIMES.
   05 PARAM-COUNT        PIC 9(9) COMP-5 VALUE 0.

*> Tensor offsets (0-based, see header comment).
01 WS-OFFSETS.
   05 OFF-WTE            PIC 9(9) COMP-5.
   05 OFF-WPE            PIC 9(9) COMP-5.
   05 OFF-LAYER          PIC 9(9) COMP-5 OCCURS 4 TIMES.
   05 LAYER-SIZE         PIC 9(9) COMP-5.
   05 OFF-LNF-G          PIC 9(9) COMP-5.
   05 OFF-LNF-B          PIC 9(9) COMP-5.
*> Within-layer offsets, relative to OFF-LAYER(l).
   05 LN1-G-REL          PIC 9(9) COMP-5.
   05 LN1-B-REL          PIC 9(9) COMP-5.
   05 WQ-REL             PIC 9(9) COMP-5.
   05 BQ-REL             PIC 9(9) COMP-5.
   05 WK-REL             PIC 9(9) COMP-5.
   05 BK-REL             PIC 9(9) COMP-5.
   05 WV-REL             PIC 9(9) COMP-5.
   05 BV-REL             PIC 9(9) COMP-5.
   05 WO-REL             PIC 9(9) COMP-5.
   05 BO-REL             PIC 9(9) COMP-5.
   05 LN2-G-REL          PIC 9(9) COMP-5.
   05 LN2-B-REL          PIC 9(9) COMP-5.
   05 W1-REL             PIC 9(9) COMP-5.
   05 B1-REL             PIC 9(9) COMP-5.
   05 W2-REL             PIC 9(9) COMP-5.
   05 B2-REL             PIC 9(9) COMP-5.

*> Internal scratch (do not rely on these from callers).
01 LDR-WORK.
   05 LDR-K              PIC 9(9) COMP-5.
   05 LDR-READ-COUNT     PIC 9(9) COMP-5.
   05 LDR-DD             PIC 9(9) COMP-5.
   05 LDR-EOF-FLAG       PIC X.
      88 LDR-AT-EOF      VALUE 'Y'.
   05 LDR-SHOW-RAW       PIC -Z(17)9.
   05 LDR-SHOW-NUM       PIC Z(8)9.
   05 LDR-SHOW-NUM2      PIC Z(8)9.
