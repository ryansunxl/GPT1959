*> load_check: driver for the weight loader (task 5.1).
*> Loads a Weights_File with loader-*.cpy, checks the parameter count P
*> against the count printed by python/export.py, checks P against the
*> design's closed-form formula, and, for the tiny config, checks several
*> computed tensor offsets against docs/FORMAT_SPEC.md ("First slot" column).
*> Prints LOAD OK (RETURN-CODE 0) or LOAD FAIL (RETURN-CODE 1). Loader
*> errors (bad header, short file) stop with RETURN-CODE 1 inside the loader.
*> Usage: bin/load_check [weights-path [expected-P]]
*>        defaults: weights/weights.bin, 168128 (tiny export)
IDENTIFICATION DIVISION.
PROGRAM-ID. LOAD-CHECK.

ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    COPY "loader-sel.cpy".

DATA DIVISION.
FILE SECTION.
*> loader-ws.cpy also opens WORKING-STORAGE SECTION.
COPY "loader-ws.cpy".
01 LC-ARGS            PIC X(512).
01 LC-ARG-PATH        PIC X(256).
01 LC-ARG-P           PIC X(32).
01 LC-EXPECT-P        PIC 9(9) COMP-5 VALUE 168128.
01 LC-FORMULA-P       PIC 9(9) COMP-5.
01 LC-FAILS           PIC 9(4) VALUE 0.
01 LC-NAME            PIC X(12).
01 LC-GOT             PIC 9(9) COMP-5.
01 LC-EXP             PIC 9(9) COMP-5.
01 LC-SHOW-GOT        PIC Z(8)9.
01 LC-SHOW-EXP        PIC Z(8)9.
01 LC-SHOW-DBL        PIC -9(3).9(15).

PROCEDURE DIVISION.
LC-MAIN.
    ACCEPT LC-ARGS FROM COMMAND-LINE
    MOVE SPACES TO LC-ARG-PATH LC-ARG-P
    UNSTRING LC-ARGS DELIMITED BY ALL SPACE
        INTO LC-ARG-PATH LC-ARG-P
    END-UNSTRING
    IF LC-ARG-PATH NOT = SPACES
        MOVE LC-ARG-PATH TO LDR-WEIGHTS-PATH
    END-IF
    IF LC-ARG-P NOT = SPACES
        COMPUTE LC-EXPECT-P = FUNCTION NUMVAL(LC-ARG-P)
    END-IF

    PERFORM LDR-LOAD

    *> P must match export.py's printed count.
    MOVE "P (export)" TO LC-NAME
    MOVE PARAM-COUNT TO LC-GOT
    MOVE LC-EXPECT-P TO LC-EXP
    PERFORM LC-CHECK

    *> P from the closed-form formula in design.md.
    COMPUTE LC-FORMULA-P =
          HDR-VOCAB-SIZE * HDR-DIM + HDR-SEQ-LEN * HDR-DIM
        + HDR-N-LAYERS * ( 2 * HDR-DIM
                         + 4 * HDR-DIM * HDR-DIM + 4 * HDR-DIM
                         + 2 * HDR-DIM
                         + HDR-HIDDEN-DIM * HDR-DIM + HDR-HIDDEN-DIM
                         + HDR-DIM * HDR-HIDDEN-DIM + HDR-DIM )
        + 2 * HDR-DIM
    MOVE "P (formula)" TO LC-NAME
    MOVE LC-FORMULA-P TO LC-EXP
    PERFORM LC-CHECK

    *> Offsets vs docs/FORMAT_SPEC.md, only meaningful for the tiny config.
    IF HDR-DIM = 64 AND HDR-N-LAYERS = 2 AND HDR-VOCAB-SIZE = 999
       AND HDR-SEQ-LEN = 64 AND HDR-HIDDEN-DIM = 256
        DISPLAY "Offset checks (0-based first slot, FORMAT_SPEC.md):"
        MOVE "wte"       TO LC-NAME  MOVE OFF-WTE TO LC-GOT
        MOVE 0      TO LC-EXP  PERFORM LC-CHECK
        MOVE "wpe"       TO LC-NAME  MOVE OFF-WPE TO LC-GOT
        MOVE 63936  TO LC-EXP  PERFORM LC-CHECK
        MOVE "ln1_g[0]"  TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + LN1-G-REL
        MOVE 68032  TO LC-EXP  PERFORM LC-CHECK
        MOVE "Wq[0]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + WQ-REL
        MOVE 68160  TO LC-EXP  PERFORM LC-CHECK
        MOVE "bk[0]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + BK-REL
        MOVE 76416  TO LC-EXP  PERFORM LC-CHECK
        MOVE "ln2_b[0]"  TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + LN2-B-REL
        MOVE 84864  TO LC-EXP  PERFORM LC-CHECK
        MOVE "W1[0]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + W1-REL
        MOVE 84928  TO LC-EXP  PERFORM LC-CHECK
        MOVE "W2[0]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + W2-REL
        MOVE 101568 TO LC-EXP  PERFORM LC-CHECK
        MOVE "b2[0]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(1) + B2-REL
        MOVE 117952 TO LC-EXP  PERFORM LC-CHECK
        MOVE "ln1_g[1]"  TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(2) + LN1-G-REL
        MOVE 118016 TO LC-EXP  PERFORM LC-CHECK
        MOVE "Wo[1]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(2) + WO-REL
        MOVE 130624 TO LC-EXP  PERFORM LC-CHECK
        MOVE "b1[1]"     TO LC-NAME
        COMPUTE LC-GOT = OFF-LAYER(2) + B1-REL
        MOVE 151296 TO LC-EXP  PERFORM LC-CHECK
        MOVE "lnf_g"     TO LC-NAME  MOVE OFF-LNF-G TO LC-GOT
        MOVE 168000 TO LC-EXP  PERFORM LC-CHECK
        MOVE "lnf_b"     TO LC-NAME  MOVE OFF-LNF-B TO LC-GOT
        MOVE 168064 TO LC-EXP  PERFORM LC-CHECK
    ELSE
        DISPLAY "Offset checks skipped (not the tiny config)"
    END-IF

    *> First and last parameter values, for a manual cross-check with NumPy.
    MOVE PARAM-VAL(1) TO LC-SHOW-DBL
    DISPLAY "PARAM-VAL(1) = " LC-SHOW-DBL
    MOVE PARAM-VAL(PARAM-COUNT) TO LC-SHOW-DBL
    DISPLAY "PARAM-VAL(P) = " LC-SHOW-DBL

    IF LC-FAILS = 0
        DISPLAY "LOAD OK"
        MOVE 0 TO RETURN-CODE
    ELSE
        DISPLAY "LOAD FAIL: " LC-FAILS " check(s) failed"
        MOVE 1 TO RETURN-CODE
    END-IF
    STOP RUN
    .

*> Compare LC-GOT with LC-EXP and report under LC-NAME.
LC-CHECK.
    MOVE LC-GOT TO LC-SHOW-GOT
    MOVE LC-EXP TO LC-SHOW-EXP
    IF LC-GOT = LC-EXP
        DISPLAY "  ok    " LC-NAME " " LC-SHOW-GOT
    ELSE
        DISPLAY "  FAIL  " LC-NAME " got " LC-SHOW-GOT
                " expected " LC-SHOW-EXP
        ADD 1 TO LC-FAILS
    END-IF
    .

COPY "loader-pd.cpy".
