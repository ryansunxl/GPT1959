*> parity_test (task 7.2): COBOL Forward_Pass vs the Python reference logits.
*> Loads a Weights_File with loader-*.cpy, reads a Reference_File
*> (8-byte LE slots: int64 n, n int64 token IDs, vocab_size float64 logits),
*> runs FWD-RUN on the reference tokens and compares every last-position
*> logit with the Python value (Req 6.5, 6.6).
*>
*> Output ends with two lines:
*>   MAX_DIFF <value> AT <id>     <id> is the 0-based token ID (vocab index)
*>                                 with the largest absolute difference
*>   PARITY PASS | PARITY FAIL
*> RETURN-CODE: 0 = PASS, 1 = FAIL (any |diff| > 1e-4, or a NaN),
*>              2 = bad Reference_File (cannot open, n out of 1..1024,
*>                  token ID out of range, too short, or trailing data).
*> Loader errors (bad header, short weights file) stop inside the loader.
*>
*> Usage: bin/parity_test [weights-path [reference-path]]
*>        defaults: weights/weights.bin, weights/reference.bin
*>
*> gcobol 15.2 computes "-" / SUBTRACT wrongly on COMP-2, so differences
*> are written as a + b * -1.
IDENTIFICATION DIVISION.
PROGRAM-ID. PARITY-TEST.

ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    COPY "loader-sel.cpy".
    SELECT PT-REF-FILE ASSIGN TO PT-REF-PATH
        ORGANIZATION IS SEQUENTIAL
        ACCESS MODE IS SEQUENTIAL
        FILE STATUS IS PT-REF-STATUS.

DATA DIVISION.
FILE SECTION.
FD  PT-REF-FILE
    RECORD CONTAINS 8 CHARACTERS.
01  PT-REF-REC           PIC X(8).
*> loader-ws.cpy also opens WORKING-STORAGE SECTION.
COPY "loader-ws.cpy".
COPY "mathops-ws.cpy".
COPY "forward-ws.cpy".
01 PT-ARGS            PIC X(600).
01 PT-ARG-WEIGHTS     PIC X(256).
01 PT-ARG-REF         PIC X(256).
01 PT-REF-PATH        PIC X(256) VALUE "weights/reference.bin".
01 PT-REF-STATUS      PIC XX.
01 PT-MAX-TOKENS      PIC 9(9) COMP-5 VALUE 1024.
01 PT-TOL             COMP-2 VALUE 1.0E-4.
01 PT-N               PIC S9(18) COMP-5.
01 PT-ID              PIC S9(18) COMP-5.
01 PT-I               PIC 9(9) COMP-5.
01 PT-REF-LOGITS.
   05 PT-REF-LOGIT    COMP-2 OCCURS 2000 TIMES.
01 PT-DIFF            COMP-2.
01 PT-MAX-DIFF        COMP-2 VALUE 0.
01 PT-MAX-AT          PIC 9(9) COMP-5 VALUE 0.
01 PT-BAD-COUNT       PIC 9(9) COMP-5 VALUE 0.
01 PT-EOF-FLAG        PIC X VALUE 'N'.
   88 PT-AT-EOF       VALUE 'Y'.
01 PT-SHOW-NUM        PIC -Z(17)9.
01 PT-SHOW-NUM2       PIC Z(8)9.
01 PT-SHOW-ID         PIC Z(8)9.

PROCEDURE DIVISION.
PT-MAIN.
    ACCEPT PT-ARGS FROM COMMAND-LINE
    MOVE SPACES TO PT-ARG-WEIGHTS PT-ARG-REF
    UNSTRING PT-ARGS DELIMITED BY ALL SPACE
        INTO PT-ARG-WEIGHTS PT-ARG-REF
    END-UNSTRING
    IF PT-ARG-WEIGHTS NOT = SPACES
        MOVE PT-ARG-WEIGHTS TO LDR-WEIGHTS-PATH
    END-IF
    IF PT-ARG-REF NOT = SPACES
        MOVE PT-ARG-REF TO PT-REF-PATH
    END-IF

    *> Weights first: the header's vocab_size gives the logit count.
    PERFORM LDR-LOAD
    PERFORM PT-READ-REFERENCE

    PERFORM FWD-RUN

    *> Compare every logit. NOT (diff <= tol) also catches NaN.
    PERFORM VARYING PT-I FROM 1 BY 1 UNTIL PT-I > HDR-VOCAB-SIZE
        COMPUTE PT-DIFF =
            FUNCTION ABS(LOGIT-VAL(PT-I) + PT-REF-LOGIT(PT-I) * -1)
        IF NOT (PT-DIFF <= PT-TOL)
            ADD 1 TO PT-BAD-COUNT
        END-IF
        IF PT-I = 1 OR PT-DIFF > PT-MAX-DIFF
            MOVE PT-DIFF TO PT-MAX-DIFF
            COMPUTE PT-MAX-AT = PT-I - 1
        END-IF
    END-PERFORM

    MOVE HDR-VOCAB-SIZE TO PT-SHOW-NUM2
    DISPLAY "Compared " FUNCTION TRIM(PT-SHOW-NUM2)
            " logits, tolerance 1E-4"
    MOVE PT-BAD-COUNT TO PT-SHOW-NUM2
    DISPLAY "Logits over tolerance: " FUNCTION TRIM(PT-SHOW-NUM2)
    MOVE PT-MAX-AT TO PT-SHOW-ID
    *> Raw COMP-2 DISPLAY prints e.g. 4.44000000000000036E-15, which keeps
    *> tiny magnitudes (gcobol has no floating-point edited pictures).
    DISPLAY "MAX_DIFF " PT-MAX-DIFF " AT " FUNCTION TRIM(PT-SHOW-ID)
    IF PT-BAD-COUNT = 0
        DISPLAY "PARITY PASS"
        MOVE 0 TO RETURN-CODE
    ELSE
        DISPLAY "PARITY FAIL"
        MOVE 1 TO RETURN-CODE
    END-IF
    STOP RUN
    .

*> Read the Reference_File into FWD-TOKENS / FWD-N-TOKENS and PT-REF-LOGIT.
PT-READ-REFERENCE.
    OPEN INPUT PT-REF-FILE
    IF PT-REF-STATUS NOT = "00"
        DISPLAY "PARITY ERROR: cannot open reference file "
                FUNCTION TRIM(PT-REF-PATH) " (status " PT-REF-STATUS ")"
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF
    DISPLAY "Reference file: " FUNCTION TRIM(PT-REF-PATH)

    PERFORM PT-READ-SLOT
    MOVE SLOT-INT TO PT-N
    IF PT-N < 1 OR PT-N > PT-MAX-TOKENS
        MOVE PT-N TO PT-SHOW-NUM
        MOVE PT-MAX-TOKENS TO PT-SHOW-NUM2
        DISPLAY "PARITY ERROR: reference token count "
                FUNCTION TRIM(PT-SHOW-NUM) " outside 1.."
                FUNCTION TRIM(PT-SHOW-NUM2)
        CLOSE PT-REF-FILE
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE PT-N TO FWD-N-TOKENS

    PERFORM VARYING PT-I FROM 1 BY 1 UNTIL PT-I > FWD-N-TOKENS
        PERFORM PT-READ-SLOT
        MOVE SLOT-INT TO PT-ID
        IF PT-ID < 0 OR PT-ID >= HDR-VOCAB-SIZE
            MOVE PT-ID TO PT-SHOW-NUM
            MOVE PT-I TO PT-SHOW-NUM2
            DISPLAY "PARITY ERROR: reference token "
                    FUNCTION TRIM(PT-SHOW-NUM2) " has ID "
                    FUNCTION TRIM(PT-SHOW-NUM) " outside the vocabulary"
            CLOSE PT-REF-FILE
            MOVE 2 TO RETURN-CODE
            STOP RUN
        END-IF
        MOVE PT-ID TO FWD-TOKENS(PT-I)
    END-PERFORM

    PERFORM VARYING PT-I FROM 1 BY 1 UNTIL PT-I > HDR-VOCAB-SIZE
        PERFORM PT-READ-SLOT
        MOVE SLOT-DBL TO PT-REF-LOGIT(PT-I)
    END-PERFORM

    *> The file must end exactly here (catches a vocab_size mismatch).
    READ PT-REF-FILE INTO FILE-SLOT
        AT END SET PT-AT-EOF TO TRUE
    END-READ
    IF NOT PT-AT-EOF
        DISPLAY "PARITY ERROR: reference file has data after the "
                "expected n + vocab_size slots (vocab_size mismatch?)"
        CLOSE PT-REF-FILE
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF
    CLOSE PT-REF-FILE

    MOVE FWD-N-TOKENS TO PT-SHOW-NUM2
    DISPLAY "Reference tokens: " FUNCTION TRIM(PT-SHOW-NUM2)
    .

*> Read the next 8-byte slot into FILE-SLOT; a short file is fatal (exit 2).
PT-READ-SLOT.
    READ PT-REF-FILE INTO FILE-SLOT
        AT END
            DISPLAY "PARITY ERROR: reference file "
                    FUNCTION TRIM(PT-REF-PATH) " ended early"
            CLOSE PT-REF-FILE
            MOVE 2 TO RETURN-CODE
            STOP RUN
    END-READ
    .

COPY "loader-pd.cpy".
COPY "mathops-pd.cpy".
COPY "forward-pd.cpy".
