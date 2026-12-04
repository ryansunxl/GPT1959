*> Spike (task 1.2): read an int64 and a float64 written by python/spike_write.py.
*> Proves the Weights_File record layout: fixed 8-byte SEQUENTIAL records,
*> mapped by REDEFINES onto PIC S9(18) COMP-5 and COMP-2 (both little-endian
*> on x86-64). Usage: bin/spike_read [path]   (default weights/spike.bin)
IDENTIFICATION DIVISION.
PROGRAM-ID. SPIKE-READ.

ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    SELECT SPIKE-FILE ASSIGN TO WS-SPIKE-PATH
        ORGANIZATION IS SEQUENTIAL
        ACCESS MODE IS SEQUENTIAL
        FILE STATUS IS WS-SPIKE-STATUS.

DATA DIVISION.
FILE SECTION.
FD  SPIKE-FILE
    RECORD CONTAINS 8 CHARACTERS.
01  SPIKE-REC            PIC X(8).

WORKING-STORAGE SECTION.
01  WS-SPIKE-PATH        PIC X(256) VALUE "weights/spike.bin".
01  WS-SPIKE-STATUS      PIC XX.
01  WS-ARG               PIC X(256).

*> One 8-byte slot, viewed either as an int64 or as a float64.
01  FILE-SLOT.
    05 SLOT-BYTES        PIC X(8).
01  SLOT-INT  REDEFINES FILE-SLOT  PIC S9(18) COMP-5.
01  SLOT-DBL  REDEFINES FILE-SLOT  COMP-2.

01  WS-INT               PIC S9(18) COMP-5.
01  WS-DBL               COMP-2.
01  WS-DIFF              COMP-2.
01  WS-INT-DISP          PIC -9(18).
01  WS-DBL-DISP          PIC -9.9(15).

PROCEDURE DIVISION.
MAIN-PARA.
    ACCEPT WS-ARG FROM COMMAND-LINE
    IF WS-ARG NOT = SPACES
        MOVE WS-ARG TO WS-SPIKE-PATH
    END-IF

    OPEN INPUT SPIKE-FILE
    IF WS-SPIKE-STATUS NOT = "00"
        DISPLAY "SPIKE FAIL: cannot open " FUNCTION TRIM(WS-SPIKE-PATH)
                " status " WS-SPIKE-STATUS
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF

    *> Slot 0: int64
    READ SPIKE-FILE INTO FILE-SLOT
        AT END
            DISPLAY "SPIKE FAIL: file ended before int slot"
            MOVE 1 TO RETURN-CODE
            STOP RUN
    END-READ
    MOVE SLOT-INT TO WS-INT

    *> Slot 1: float64
    READ SPIKE-FILE INTO FILE-SLOT
        AT END
            DISPLAY "SPIKE FAIL: file ended before double slot"
            MOVE 1 TO RETURN-CODE
            STOP RUN
    END-READ
    MOVE SLOT-DBL TO WS-DBL

    CLOSE SPIKE-FILE

    MOVE WS-INT TO WS-INT-DISP
    MOVE WS-DBL TO WS-DBL-DISP
    DISPLAY "int slot:    " WS-INT-DISP
    DISPLAY "double slot: " WS-DBL-DISP

    COMPUTE WS-DIFF = FUNCTION ABS(WS-DBL - 3.141592653589793)
    IF WS-INT = 19591959 AND WS-DIFF < 1.0E-12
        DISPLAY "SPIKE OK"
        MOVE 0 TO RETURN-CODE
        STOP RUN
    ELSE
        DISPLAY "SPIKE FAIL: values do not match"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF.
