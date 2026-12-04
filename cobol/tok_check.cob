*> tok_check: driver for the Tokenizer (task 9.1).
*> Loads a Weights_File (for HDR-VOCAB-SIZE) and the Vocab_File, then:
*>   1. Encodes the reference sentence and compares with the IDs Python
*>      produces for it; decodes those IDs and displays the text.
*>   2. If a text file is given, encodes each of its lines and prints
*>         IDS: <id> <id> ...
*>         TXT: <decoded text>
*>      one pair per input line, for comparison with python/textproc.py
*>      (python/tok_check.py does this comparison).
*> Prints TOKCHECK PASS (RETURN-CODE 0) or TOKCHECK FAIL (RETURN-CODE 1).
*>
*> Usage: bin/tok_check [weights-path [vocab-path [text-file]]]
*>        defaults: weights/weights.bin, data/vocab.txt, no text file
*> The reference IDs are for the tiny vocab; with another vocab the
*> built-in check is skipped by passing "-" as the 4th argument.
IDENTIFICATION DIVISION.
PROGRAM-ID. TOK-CHECK.
ENVIRONMENT DIVISION.
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    COPY "loader-sel.cpy".
    COPY "tokenizer-sel.cpy".
    SELECT TC-TEXT-FILE ASSIGN TO TC-TEXT-PATH
        ORGANIZATION IS LINE SEQUENTIAL
        FILE STATUS IS TC-TEXT-STATUS.
DATA DIVISION.
FILE SECTION.
FD  TC-TEXT-FILE.
01  TC-TEXT-REC          PIC X(4096).
COPY "tokenizer-fd.cpy".
*> loader-ws.cpy also opens WORKING-STORAGE SECTION.
COPY "loader-ws.cpy".
COPY "tokenizer-ws.cpy".
01 TC-ARGS            PIC X(1024).
01 TC-ARG-WEIGHTS     PIC X(256).
01 TC-ARG-VOCAB       PIC X(256).
01 TC-ARG-TEXT        PIC X(256).
01 TC-ARG-SKIP        PIC X(8).
01 TC-TEXT-PATH       PIC X(256).
01 TC-TEXT-STATUS     PIC XX.
01 TC-FAILS           PIC 9(4) VALUE 0.
01 TC-I               PIC 9(9) COMP-5.
01 TC-EOF-FLAG        PIC X VALUE 'N'.
   88 TC-AT-EOF       VALUE 'Y'.
01 TC-SHOW-ID         PIC Z(8)9.
01 TC-REF-SENTENCE    PIC X(80) VALUE
   "it was a dark night, and the old house stood silent in the moonlight".
01 TC-REF-COUNT       PIC 9(9) COMP-5 VALUE 15.
01 TC-REF-DATA.
   05 FILLER PIC 9(4) VALUE 14.
   05 FILLER PIC 9(4) VALUE 13.
   05 FILLER PIC 9(4) VALUE 8.
   05 FILLER PIC 9(4) VALUE 285.
   05 FILLER PIC 9(4) VALUE 95.
   05 FILLER PIC 9(4) VALUE 1.
   05 FILLER PIC 9(4) VALUE 4.
   05 FILLER PIC 9(4) VALUE 2.
   05 FILLER PIC 9(4) VALUE 128.
   05 FILLER PIC 9(4) VALUE 154.
   05 FILLER PIC 9(4) VALUE 240.
   05 FILLER PIC 9(4) VALUE 585.
   05 FILLER PIC 9(4) VALUE 10.
   05 FILLER PIC 9(4) VALUE 2.
   05 FILLER PIC 9(4) VALUE 983.
01 TC-REF-TABLE REDEFINES TC-REF-DATA.
   05 TC-REF-ID       PIC 9(4) OCCURS 15 TIMES.
PROCEDURE DIVISION.
TC-MAIN.
    ACCEPT TC-ARGS FROM COMMAND-LINE
    MOVE SPACES TO TC-ARG-WEIGHTS TC-ARG-VOCAB TC-ARG-TEXT TC-ARG-SKIP
    UNSTRING TC-ARGS DELIMITED BY ALL SPACE
        INTO TC-ARG-WEIGHTS TC-ARG-VOCAB TC-ARG-TEXT TC-ARG-SKIP
    END-UNSTRING
    IF TC-ARG-WEIGHTS NOT = SPACES
        MOVE TC-ARG-WEIGHTS TO LDR-WEIGHTS-PATH
    END-IF
    IF TC-ARG-VOCAB NOT = SPACES
        MOVE TC-ARG-VOCAB TO TOK-VOCAB-PATH
    END-IF
    PERFORM LDR-LOAD
    PERFORM TOK-LOAD-VOCAB
    IF TC-ARG-SKIP NOT = "-"
        PERFORM TC-REFERENCE-CHECK
    END-IF
    IF TC-ARG-TEXT NOT = SPACES
        MOVE TC-ARG-TEXT TO TC-TEXT-PATH
        PERFORM TC-ENCODE-FILE
    END-IF
    IF TC-FAILS = 0
        DISPLAY "TOKCHECK PASS"
        MOVE 0 TO RETURN-CODE
    ELSE
        DISPLAY "TOKCHECK FAIL"
        MOVE 1 TO RETURN-CODE
    END-IF
    STOP RUN
    .

TC-REFERENCE-CHECK.
    MOVE SPACES TO TOK-TEXT
    MOVE TC-REF-SENTENCE TO TOK-TEXT
    MOVE FUNCTION LENGTH(FUNCTION TRIM(TC-REF-SENTENCE TRAILING))
        TO TOK-TEXT-LEN
    PERFORM TOK-ENCODE
    DISPLAY "Reference: " FUNCTION TRIM(TC-REF-SENTENCE TRAILING)
    PERFORM TC-SHOW-IDS
    IF TOK-ID-COUNT NOT = TC-REF-COUNT
        DISPLAY "  FAIL reference token count"
        ADD 1 TO TC-FAILS
    ELSE
        PERFORM VARYING TC-I FROM 1 BY 1 UNTIL TC-I > TC-REF-COUNT
            IF TOK-IDS(TC-I) NOT = TC-REF-ID(TC-I)
                MOVE TC-I TO TC-SHOW-ID
                DISPLAY "  FAIL reference token " FUNCTION TRIM(TC-SHOW-ID)
                ADD 1 TO TC-FAILS
            END-IF
        END-PERFORM
    END-IF
    PERFORM TOK-DECODE-SEQ
    DISPLAY "TXT: " TOK-DEC-OUT(1:TOK-DEC-OUT-LEN)
    IF TOK-DEC-OUT(1:TOK-DEC-OUT-LEN) NOT =
            "it was a dark night, and the old house stood silent in the moonlight"
        DISPLAY "  FAIL reference decode"
        ADD 1 TO TC-FAILS
    END-IF
    *> Decode one token at a time, as the sampler will.
    MOVE 'Y' TO TOK-DEC-AT-START
    DISPLAY "ONE: " WITH NO ADVANCING
    PERFORM VARYING TC-I FROM 1 BY 1 UNTIL TC-I > TOK-ID-COUNT
        MOVE TOK-IDS(TC-I) TO TOK-DEC-ID
        PERFORM TOK-DECODE-ONE
        DISPLAY TOK-DEC-TEXT(1:TOK-DEC-LEN) WITH NO ADVANCING
    END-PERFORM
    DISPLAY " "
    .

TC-ENCODE-FILE.
    OPEN INPUT TC-TEXT-FILE
    IF TC-TEXT-STATUS NOT = "00"
        DISPLAY "TOKCHECK ERROR: cannot open " FUNCTION TRIM(TC-TEXT-PATH)
                " (status " TC-TEXT-STATUS ")"
        ADD 1 TO TC-FAILS
        EXIT PARAGRAPH
    END-IF
    PERFORM UNTIL TC-AT-EOF
        READ TC-TEXT-FILE
            AT END SET TC-AT-EOF TO TRUE
            NOT AT END
                MOVE TC-TEXT-REC TO TOK-TEXT
                MOVE 4096 TO TOK-TEXT-LEN
                PERFORM UNTIL TOK-TEXT-LEN = 0
                        OR TOK-TEXT(TOK-TEXT-LEN:1) NOT = SPACE
                    SUBTRACT 1 FROM TOK-TEXT-LEN
                END-PERFORM
                PERFORM TOK-ENCODE
                PERFORM TC-SHOW-IDS
                PERFORM TOK-DECODE-SEQ
                IF TOK-DEC-OUT-LEN = 0
                    DISPLAY "TXT: "
                ELSE
                    DISPLAY "TXT: " TOK-DEC-OUT(1:TOK-DEC-OUT-LEN)
                END-IF
        END-READ
    END-PERFORM
    CLOSE TC-TEXT-FILE
    .

TC-SHOW-IDS.
    DISPLAY "IDS:" WITH NO ADVANCING
    PERFORM VARYING TC-I FROM 1 BY 1 UNTIL TC-I > TOK-ID-COUNT
        MOVE TOK-IDS(TC-I) TO TC-SHOW-ID
        DISPLAY " " FUNCTION TRIM(TC-SHOW-ID) WITH NO ADVANCING
    END-PERFORM
    DISPLAY " "
    .

COPY "loader-pd.cpy".
COPY "tokenizer-pd.cpy".
