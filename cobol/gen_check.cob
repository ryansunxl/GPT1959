*> gen_check: driver for the Sampler and generation loop (task 10.1).
*> Loads a Weights_File and Vocab_File, then:
*>   1. Checks the first 5 MINSTD states from seed 1959, and from seed 0
*>      (which must be replaced by 1), against values from Python.
*>   2. Encodes a prompt and generates GC-N-NEW tokens four times:
*>        A  temperature 0 (argmax)
*>        B1 temperature 0.8, seed 1959
*>        B2 temperature 0.8, seed 1959 again  -> must equal B1 (Req 7.3)
*>        C  temperature 0.8, seed 4242        -> expected to differ from B1
*>      Each run streams its words, then prints the timing line and
*>         IDS-<run>: <id> <id> ...
*>      python/gen_check.py compares IDS-A with greedy decoding and IDS-B1 /
*>      IDS-C with a Python reimplementation of the sampler.
*> Prints GENCHECK PASS (RETURN-CODE 0) or GENCHECK FAIL (RETURN-CODE 1).
*> C equal to B1 is reported as a warning only, since it is possible.
*>
*> Usage: bin/gen_check [weights-path [vocab-path [n-new]]]
*>        defaults: weights/weights.bin, data/vocab.txt, 20
IDENTIFICATION DIVISION.
PROGRAM-ID. GEN-CHECK.
ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    COPY "loader-sel.cpy".
    COPY "tokenizer-sel.cpy".
DATA DIVISION.
FILE SECTION.
COPY "tokenizer-fd.cpy".
*> loader-ws.cpy also opens WORKING-STORAGE SECTION.
COPY "loader-ws.cpy".
COPY "tokenizer-ws.cpy".
COPY "mathops-ws.cpy".
COPY "forward-ws.cpy".
COPY "sampler-ws.cpy".
01 GC-ARGS            PIC X(1024).
01 GC-ARG-WEIGHTS     PIC X(256).
01 GC-ARG-VOCAB       PIC X(256).
01 GC-ARG-N           PIC X(16).
01 GC-N-NEW           PIC 9(9) COMP-5 VALUE 20.
01 GC-FAILS           PIC 9(4) VALUE 0.
01 GC-I               PIC 9(9) COMP-5.
01 GC-R               PIC 9(9) COMP-5.
01 GC-SAME            PIC X.
01 GC-TOTAL-UNK       PIC 9(9) COMP-5 VALUE 0.
01 GC-TOTAL-GEN       PIC 9(9) COMP-5 VALUE 0.
01 GC-SHOW-ID         PIC Z(9)9.
01 GC-LABEL           PIC X(4).
01 GC-PROMPT-TEXT     PIC X(80) VALUE "it was a dark night, and".
01 GC-PROMPT-COUNT    PIC 9(9) COMP-5.
01 GC-PROMPT-TABLE.
   05 GC-PROMPT-ID    PIC 9(9) COMP-5 OCCURS 1024 TIMES.
*> Generated IDs per run: 1 = A, 2 = B1, 3 = B2, 4 = C.
01 GC-RESULTS.
   05 GC-RUN OCCURS 4 TIMES.
      10 GC-RUN-COUNT PIC 9(9) COMP-5.
      10 GC-RUN-ID    PIC 9(9) COMP-5 OCCURS 1024 TIMES.
*> Expected MINSTD states (python: s = 16807 * s % 2147483647).
01 GC-LCG-DATA.
   05 FILLER PIC 9(10) VALUE 32924913.
   05 FILLER PIC 9(10) VALUE 1465715512.
   05 FILLER PIC 9(10) VALUE 495695447.
   05 FILLER PIC 9(10) VALUE 1064311016.
   05 FILLER PIC 9(10) VALUE 1483950049.
   05 FILLER PIC 9(10) VALUE 16807.
   05 FILLER PIC 9(10) VALUE 282475249.
   05 FILLER PIC 9(10) VALUE 1622650073.
   05 FILLER PIC 9(10) VALUE 984943658.
   05 FILLER PIC 9(10) VALUE 1144108930.
01 GC-LCG-TABLE REDEFINES GC-LCG-DATA.
   05 GC-LCG-EXP      PIC 9(10) OCCURS 10 TIMES.
01 GC-LCG-BASE        PIC 9(4) COMP-5.

PROCEDURE DIVISION.
GC-MAIN.
    ACCEPT GC-ARGS FROM COMMAND-LINE
    MOVE SPACES TO GC-ARG-WEIGHTS GC-ARG-VOCAB GC-ARG-N
    UNSTRING GC-ARGS DELIMITED BY ALL SPACE
        INTO GC-ARG-WEIGHTS GC-ARG-VOCAB GC-ARG-N
    END-UNSTRING
    IF GC-ARG-WEIGHTS NOT = SPACES
        MOVE GC-ARG-WEIGHTS TO LDR-WEIGHTS-PATH
    END-IF
    IF GC-ARG-VOCAB NOT = SPACES
        MOVE GC-ARG-VOCAB TO TOK-VOCAB-PATH
    END-IF
    IF GC-ARG-N NOT = SPACES
        COMPUTE GC-N-NEW = FUNCTION NUMVAL(GC-ARG-N)
    END-IF
    PERFORM LDR-LOAD
    PERFORM TOK-LOAD-VOCAB

    *> 1. PRNG sequence checks.
    MOVE 1959 TO SMP-SEED
    MOVE 0 TO GC-LCG-BASE
    PERFORM GC-CHECK-LCG
    MOVE 0 TO SMP-SEED
    MOVE 5 TO GC-LCG-BASE
    PERFORM GC-CHECK-LCG

    *> 2. Prompt.
    MOVE SPACES TO TOK-TEXT
    MOVE GC-PROMPT-TEXT TO TOK-TEXT
    MOVE FUNCTION LENGTH(FUNCTION TRIM(GC-PROMPT-TEXT TRAILING))
        TO TOK-TEXT-LEN
    PERFORM TOK-ENCODE
    MOVE TOK-ID-COUNT TO GC-PROMPT-COUNT
    PERFORM VARYING GC-I FROM 1 BY 1 UNTIL GC-I > GC-PROMPT-COUNT
        MOVE TOK-IDS(GC-I) TO GC-PROMPT-ID(GC-I)
    END-PERFORM
    DISPLAY "PROMPT: " FUNCTION TRIM(GC-PROMPT-TEXT TRAILING)
    DISPLAY "PROMPT-IDS:" WITH NO ADVANCING
    PERFORM VARYING GC-I FROM 1 BY 1 UNTIL GC-I > GC-PROMPT-COUNT
        MOVE GC-PROMPT-ID(GC-I) TO GC-SHOW-ID
        DISPLAY " " FUNCTION TRIM(GC-SHOW-ID) WITH NO ADVANCING
    END-PERFORM
    DISPLAY " "
    MOVE GC-N-NEW TO SMP-MAX-NEW

    *> A: temperature 0.
    MOVE 0 TO SMP-TEMPERATURE
    MOVE 1959 TO SMP-SEED
    MOVE "A" TO GC-LABEL
    MOVE 1 TO GC-R
    PERFORM GC-RUN-ONE

    *> B1, B2: temperature 0.8, seed 1959, twice.
    MOVE 0.8 TO SMP-TEMPERATURE
    MOVE 1959 TO SMP-SEED
    MOVE "B1" TO GC-LABEL
    MOVE 2 TO GC-R
    PERFORM GC-RUN-ONE
    MOVE 1959 TO SMP-SEED
    MOVE "B2" TO GC-LABEL
    MOVE 3 TO GC-R
    PERFORM GC-RUN-ONE

    *> C: temperature 0.8, seed 4242.
    MOVE 4242 TO SMP-SEED
    MOVE "C" TO GC-LABEL
    MOVE 4 TO GC-R
    PERFORM GC-RUN-ONE

    MOVE 2 TO GC-R
    MOVE 3 TO GC-I
    PERFORM GC-COMPARE-RUNS
    IF GC-SAME = 'Y'
        DISPLAY "B1 = B2 (seeded generation reproducible)"
    ELSE
        DISPLAY "  FAIL B1 and B2 differ with the same seed"
        ADD 1 TO GC-FAILS
    END-IF
    MOVE 4 TO GC-I
    PERFORM GC-COMPARE-RUNS
    IF GC-SAME = 'Y'
        DISPLAY "  WARN C equals B1 although the seed differs"
    ELSE
        DISPLAY "C differs from B1 (different seed)"
    END-IF

    MOVE GC-TOTAL-UNK TO GC-SHOW-ID
    DISPLAY "UNK: " FUNCTION TRIM(GC-SHOW-ID) WITH NO ADVANCING
    MOVE GC-TOTAL-GEN TO GC-SHOW-ID
    DISPLAY " of " FUNCTION TRIM(GC-SHOW-ID) " generated tokens"

    IF GC-FAILS = 0
        DISPLAY "GENCHECK PASS"
        MOVE 0 TO RETURN-CODE
    ELSE
        DISPLAY "GENCHECK FAIL"
        MOVE 1 TO RETURN-CODE
    END-IF
    STOP RUN
    .

*> Seed from SMP-SEED, draw 5 states, compare with GC-LCG-EXP(BASE + 1..5).
GC-CHECK-LCG.
    MOVE SMP-SEED TO GC-SHOW-ID
    DISPLAY "LCG seed " FUNCTION TRIM(GC-SHOW-ID) ":" WITH NO ADVANCING
    PERFORM SMP-INIT-PRNG
    PERFORM VARYING GC-I FROM 1 BY 1 UNTIL GC-I > 5
        PERFORM SMP-NEXT-UNIFORM
        MOVE SMP-STATE TO GC-SHOW-ID
        DISPLAY " " FUNCTION TRIM(GC-SHOW-ID) WITH NO ADVANCING
        IF SMP-STATE NOT = GC-LCG-EXP(GC-LCG-BASE + GC-I)
            DISPLAY " <- FAIL" WITH NO ADVANCING
            ADD 1 TO GC-FAILS
        END-IF
    END-PERFORM
    DISPLAY " "
    DISPLAY "  last uniform " SMP-UNIFORM
    .

*> Reset the context to the prompt and generate into run GC-R.
GC-RUN-ONE.
    PERFORM VARYING GC-I FROM 1 BY 1 UNTIL GC-I > GC-PROMPT-COUNT
        MOVE GC-PROMPT-ID(GC-I) TO FWD-TOKENS(GC-I)
    END-PERFORM
    MOVE GC-PROMPT-COUNT TO FWD-N-TOKENS
    PERFORM SMP-INIT-PRNG
    DISPLAY "--- run " FUNCTION TRIM(GC-LABEL) " ---"
    MOVE 'Y' TO TOK-DEC-AT-START
    MOVE 0 TO SMP-COL
    PERFORM SMP-GENERATE
    DISPLAY " "
    PERFORM SMP-SHOW-TIMING
    MOVE SMP-GEN-COUNT TO GC-RUN-COUNT(GC-R)
    ADD SMP-GEN-COUNT TO GC-TOTAL-GEN
    ADD SMP-UNK-COUNT TO GC-TOTAL-UNK
    DISPLAY "IDS-" FUNCTION TRIM(GC-LABEL) ":" WITH NO ADVANCING
    PERFORM VARYING GC-I FROM 1 BY 1 UNTIL GC-I > SMP-GEN-COUNT
        MOVE SMP-GEN-IDS(GC-I) TO GC-RUN-ID(GC-R, GC-I)
        MOVE SMP-GEN-IDS(GC-I) TO GC-SHOW-ID
        DISPLAY " " FUNCTION TRIM(GC-SHOW-ID) WITH NO ADVANCING
    END-PERFORM
    DISPLAY " "
    .

*> GC-SAME = 'Y' if runs GC-R and GC-I produced identical IDs.
GC-COMPARE-RUNS.
    MOVE 'Y' TO GC-SAME
    IF GC-RUN-COUNT(GC-R) NOT = GC-RUN-COUNT(GC-I)
        MOVE 'N' TO GC-SAME
    ELSE
        PERFORM VARYING GC-LCG-BASE FROM 1 BY 1
                UNTIL GC-LCG-BASE > GC-RUN-COUNT(GC-R)
            IF GC-RUN-ID(GC-R, GC-LCG-BASE) NOT = GC-RUN-ID(GC-I, GC-LCG-BASE)
                MOVE 'N' TO GC-SAME
            END-IF
        END-PERFORM
    END-IF
    .

COPY "loader-pd.cpy".
COPY "tokenizer-pd.cpy".
COPY "mathops-pd.cpy".
COPY "forward-pd.cpy".
COPY "sampler-pd.cpy".
