*> tests: math-op unit tests (task 6.2). Reads the fixed cases written by
*> python/mathops_ref.py (format documented there), runs MOP-MATVEC,
*> MOP-LAYERNORM, MOP-SOFTMAX and MOP-RELU on each, and checks every output
*> element against the NumPy float64 expected value within 1e-4.
*> Each element check counts as one PASS or FAIL. Prints "PASS n FAIL m".
*> RETURN-CODE: 0 all pass, 1 any FAIL, 2 bad or missing reference file.
*> Usage: bin/tests [path]   (default weights/mathops_ref.bin)
IDENTIFICATION DIVISION.
PROGRAM-ID. TESTS.

ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    SELECT REF-FILE ASSIGN TO T-REF-PATH
        ORGANIZATION IS SEQUENTIAL
        ACCESS MODE IS SEQUENTIAL
        FILE STATUS IS T-REF-STATUS.

DATA DIVISION.
FILE SECTION.
FD  REF-FILE
    RECORD CONTAINS 8 CHARACTERS.
01  REF-REC              PIC X(8).

WORKING-STORAGE SECTION.
*> Small stand-in for the loader's PARAM-VAL table.
01 PARAM-TABLE.
   05 PARAM-VAL COMP-2 OCCURS 4096 TIMES.
COPY "mathops-ws.cpy".

01 T-REF-PATH        PIC X(256) VALUE "weights/mathops_ref.bin".
01 T-REF-STATUS      PIC XX.
01 T-ARG             PIC X(256).

*> One 8-byte slot, viewed either as an int64 or as a float64.
01 FILE-SLOT.
   05 SLOT-BYTES     PIC X(8).
01 SLOT-INT  REDEFINES FILE-SLOT  PIC S9(18) COMP-5.
01 SLOT-DBL  REDEFINES FILE-SLOT  COMP-2.

01 T-MAGIC           PIC S9(18) COMP-5 VALUE 19590602.
01 T-NUM-CASES       PIC S9(18) COMP-5.
01 T-CASE            PIC S9(18) COMP-5.
01 T-OP              PIC S9(18) COMP-5.
01 T-N-IN            PIC S9(18) COMP-5.
01 T-N-OUT           PIC S9(18) COMP-5.
01 T-USE-BIAS        PIC S9(18) COMP-5.
01 T-W-OFF           PIC S9(18) COMP-5.
01 T-B-OFF           PIC S9(18) COMP-5.
01 T-G-OFF           PIC S9(18) COMP-5.
01 T-N-PARAMS        PIC S9(18) COMP-5.
01 T-K               PIC S9(18) COMP-5.
01 T-SLOT-NO         PIC S9(18) COMP-5 VALUE 0.

01 T-EXPECT-TABLE.
   05 T-EXPECT COMP-2 OCCURS 2000 TIMES.
01 T-ERR             COMP-2.
01 T-TOL             COMP-2 VALUE 0.0001.
01 T-PASS            PIC 9(9) COMP-5 VALUE 0.
01 T-FAIL            PIC 9(9) COMP-5 VALUE 0.
01 T-NAME            PIC X(10).
01 T-SHOW-GOT        PIC -9(5).9(9).
01 T-SHOW-EXP        PIC -9(5).9(9).
01 T-SHOW-ERR        PIC 9(5).9(9).
01 T-SHOW-N          PIC Z(8)9.
01 T-SHOW-M          PIC Z(8)9.
01 T-SHOW-CASE       PIC Z(3)9.
01 T-SHOW-K          PIC Z(3)9.

PROCEDURE DIVISION.
MAIN.
    ACCEPT T-ARG FROM COMMAND-LINE
    IF T-ARG NOT = SPACES
        MOVE T-ARG TO T-REF-PATH
    END-IF

    OPEN INPUT REF-FILE
    IF T-REF-STATUS NOT = "00"
        DISPLAY "TESTS ERROR: cannot open " FUNCTION TRIM(T-REF-PATH)
                " status " T-REF-STATUS
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF

    PERFORM T-READ-SLOT
    IF SLOT-INT NOT = T-MAGIC
        DISPLAY "TESTS ERROR: bad magic in " FUNCTION TRIM(T-REF-PATH)
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF
    PERFORM T-READ-SLOT
    MOVE SLOT-INT TO T-NUM-CASES

    PERFORM VARYING T-CASE FROM 1 BY 1 UNTIL T-CASE > T-NUM-CASES
        PERFORM T-RUN-CASE
    END-PERFORM
    CLOSE REF-FILE

    MOVE T-PASS TO T-SHOW-N
    MOVE T-FAIL TO T-SHOW-M
    DISPLAY "PASS " FUNCTION TRIM(T-SHOW-N) " FAIL " FUNCTION TRIM(T-SHOW-M)
    IF T-FAIL > 0
        MOVE 1 TO RETURN-CODE
    ELSE
        MOVE 0 TO RETURN-CODE
    END-IF
    STOP RUN.

*> Read one case: 8-slot header, params, inputs, expected; run the op; check.
T-RUN-CASE.
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-OP
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-N-IN
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-N-OUT
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-USE-BIAS
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-W-OFF
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-B-OFF
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-G-OFF
    PERFORM T-READ-SLOT  MOVE SLOT-INT TO T-N-PARAMS

    IF T-N-IN < 1 OR T-N-IN > 2000 OR T-N-OUT < 1 OR T-N-OUT > 2000
       OR T-N-PARAMS < 0 OR T-N-PARAMS > 4096
        MOVE T-CASE TO T-SHOW-CASE
        DISPLAY "TESTS ERROR: case " FUNCTION TRIM(T-SHOW-CASE)
                " has lengths outside test capacity"
        MOVE 2 TO RETURN-CODE
        STOP RUN
    END-IF

    PERFORM VARYING T-K FROM 1 BY 1 UNTIL T-K > T-N-PARAMS
        PERFORM T-READ-SLOT
        MOVE SLOT-DBL TO PARAM-VAL(T-K)
    END-PERFORM
    PERFORM VARYING T-K FROM 1 BY 1 UNTIL T-K > T-N-IN
        PERFORM T-READ-SLOT
        MOVE SLOT-DBL TO MOP-IN(T-K)
    END-PERFORM
    PERFORM VARYING T-K FROM 1 BY 1 UNTIL T-K > T-N-OUT
        PERFORM T-READ-SLOT
        MOVE SLOT-DBL TO T-EXPECT(T-K)
    END-PERFORM

    MOVE T-N-IN  TO MOP-N-IN
    MOVE T-N-OUT TO MOP-N-OUT
    MOVE T-W-OFF TO MOP-W-OFF
    MOVE T-B-OFF TO MOP-B-OFF
    MOVE T-G-OFF TO MOP-G-OFF
    IF T-USE-BIAS = 1
        MOVE 'Y' TO MOP-USE-BIAS
    ELSE
        MOVE 'N' TO MOP-USE-BIAS
    END-IF

    EVALUATE T-OP
        WHEN 1
            MOVE "MATVEC" TO T-NAME
            PERFORM MOP-MATVEC
        WHEN 2
            MOVE "LAYERNORM" TO T-NAME
            PERFORM MOP-LAYERNORM
        WHEN 3
            MOVE "SOFTMAX" TO T-NAME
            PERFORM MOP-SOFTMAX
        WHEN 4
            MOVE "RELU" TO T-NAME
            PERFORM MOP-RELU
        WHEN OTHER
            MOVE T-CASE TO T-SHOW-CASE
            DISPLAY "TESTS ERROR: case " FUNCTION TRIM(T-SHOW-CASE)
                    " has unknown op code"
            MOVE 2 TO RETURN-CODE
            STOP RUN
    END-EVALUATE

    PERFORM T-CHECK
    .

*> Compare MOP-OUT(1..T-N-OUT) with T-EXPECT within 1e-4, one PASS/FAIL per
*> element. The difference is written as a + b * -1 because gcobol 15.2
*> miscomputes the "-" operator on COMP-2 (see mathops-ws.cpy).
T-CHECK.
    PERFORM VARYING T-K FROM 1 BY 1 UNTIL T-K > T-N-OUT
        COMPUTE T-ERR = FUNCTION ABS(MOP-OUT(T-K) + T-EXPECT(T-K) * -1)
        IF T-ERR <= T-TOL
            ADD 1 TO T-PASS
        ELSE
            ADD 1 TO T-FAIL
            MOVE T-CASE TO T-SHOW-CASE
            MOVE T-K TO T-SHOW-K
            MOVE MOP-OUT(T-K) TO T-SHOW-GOT
            MOVE T-EXPECT(T-K) TO T-SHOW-EXP
            MOVE T-ERR TO T-SHOW-ERR
            DISPLAY "  FAIL case " FUNCTION TRIM(T-SHOW-CASE) " "
                    FUNCTION TRIM(T-NAME) " [" FUNCTION TRIM(T-SHOW-K)
                    "] got " T-SHOW-GOT " expected " T-SHOW-EXP
                    " err " T-SHOW-ERR
        END-IF
    END-PERFORM
    .

*> Read the next 8-byte slot into FILE-SLOT; a short file is a fatal error.
T-READ-SLOT.
    ADD 1 TO T-SLOT-NO
    READ REF-FILE INTO FILE-SLOT
        AT END
            DISPLAY "TESTS ERROR: " FUNCTION TRIM(T-REF-PATH)
                    " ended early at slot " T-SLOT-NO
            MOVE 2 TO RETURN-CODE
            STOP RUN
    END-READ
    .

COPY "mathops-pd.cpy".
