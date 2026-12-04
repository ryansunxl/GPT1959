*> tokenizer-pd.cpy : Tokenizer paragraphs (TOK-). See tokenizer-ws.cpy for
*> the rules and the interfaces of TOK-LOAD-VOCAB, TOK-ENCODE,
*> TOK-DECODE-ONE and TOK-DECODE-SEQ. COPY at the end of the PROCEDURE
*> DIVISION. No COMP-2 arithmetic is used here.

*> ---------------------------------------------------------------------
*> Load the Vocab_File ("word<TAB>id" per line, ids 0,1,2,... in order).
*> Must run after LDR-LOAD: the entry count is checked against
*> HDR-VOCAB-SIZE (Req 5.1, 5.2).
TOK-LOAD-VOCAB.
    OPEN INPUT TOK-VOCAB-FILE
    IF TOK-VOCAB-STATUS NOT = "00"
        DISPLAY "TOKENIZER ERROR: cannot open vocab file "
                FUNCTION TRIM(TOK-VOCAB-PATH)
                " (status " TOK-VOCAB-STATUS ")"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE 0 TO TOK-LINE-COUNT
    MOVE 'N' TO TOK-UNK-FOUND
    MOVE 'N' TO TOK-EOF-FLAG
    PERFORM UNTIL TOK-AT-EOF
        READ TOK-VOCAB-FILE
            AT END SET TOK-AT-EOF TO TRUE
            NOT AT END PERFORM TOK-PARSE-VOCAB-LINE
        END-READ
    END-PERFORM
    CLOSE TOK-VOCAB-FILE
    IF TOK-LINE-COUNT NOT = HDR-VOCAB-SIZE
        MOVE TOK-LINE-COUNT TO TOK-SHOW-NUM
        MOVE HDR-VOCAB-SIZE TO TOK-SHOW-NUM2
        DISPLAY "TOKENIZER ERROR: vocab file "
                FUNCTION TRIM(TOK-VOCAB-PATH) " has "
                FUNCTION TRIM(TOK-SHOW-NUM)
                " entries but the weights header vocab_size is "
                FUNCTION TRIM(TOK-SHOW-NUM2)
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    IF TOK-UNK-FOUND NOT = 'Y'
        DISPLAY "TOKENIZER ERROR: vocab file "
                FUNCTION TRIM(TOK-VOCAB-PATH) " has no <unk> entry"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE TOK-LINE-COUNT TO TOK-VOCAB-COUNT
    PERFORM TOK-SORT-VOCAB
    MOVE TOK-VOCAB-COUNT TO TOK-SHOW-NUM
    MOVE UNK-ID TO TOK-SHOW-NUM2
    DISPLAY "Vocab: " FUNCTION TRIM(TOK-SHOW-NUM) " entries, <unk> id "
            FUNCTION TRIM(TOK-SHOW-NUM2)
    .

*> Parse TOK-VOCAB-REC into entry TOK-LINE-COUNT + 1. Lines past the
*> 2000-entry capacity are only counted (the count check then fails).
TOK-PARSE-VOCAB-LINE.
    ADD 1 TO TOK-LINE-COUNT
    IF TOK-LINE-COUNT > 2000
        EXIT PARAGRAPH
    END-IF
    MOVE 0 TO TOK-TABPOS
    INSPECT TOK-VOCAB-REC TALLYING TOK-TABPOS
        FOR CHARACTERS BEFORE INITIAL X"09"
    IF TOK-TABPOS = 0 OR TOK-TABPOS > 32
        MOVE TOK-LINE-COUNT TO TOK-SHOW-NUM
        DISPLAY "TOKENIZER ERROR: vocab line " FUNCTION TRIM(TOK-SHOW-NUM)
                " is not 'word<TAB>id' with a 1-32 byte word: "
                FUNCTION TRIM(TOK-VOCAB-REC TRAILING)
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    *> Parse the decimal id in place: digits right after the TAB, then
    *> only blanks. Anything else gives -1, which fails the check below.
    *> (Copying the open-ended slice TOK-VOCAB-REC(TOK-TABPOS + 2:) into a
    *> longer field padded it with NUL bytes under gcobol 15.2, which also
    *> broke FUNCTION NUMVAL, so the id is parsed directly. NUL counts as
    *> blank for the same reason.)
    MOVE TOK-VOCAB-REC TO TOK-ID-TEXT
    MOVE 0 TO TOK-LINE-ID
    MOVE 0 TO TOK-I
    COMPUTE TOK-P = TOK-TABPOS + 2
    PERFORM VARYING TOK-J FROM TOK-P BY 1 UNTIL TOK-J > 80
        MOVE TOK-ID-TEXT(TOK-J:1) TO TOK-CH
        COMPUTE TOK-ORD = FUNCTION ORD(TOK-CH)
        IF TOK-ORD >= 49 AND TOK-ORD <= 58 AND TOK-I = TOK-J - TOK-P
                AND TOK-I < 9
            COMPUTE TOK-LINE-ID = TOK-LINE-ID * 10 + TOK-ORD - 49
            ADD 1 TO TOK-I
        ELSE
            IF TOK-CH NOT = SPACE AND TOK-ORD NOT = 1
                MOVE -1 TO TOK-LINE-ID
                EXIT PERFORM
            END-IF
        END-IF
    END-PERFORM
    IF TOK-I = 0
        MOVE -1 TO TOK-LINE-ID
    END-IF
    IF TOK-LINE-ID NOT = TOK-LINE-COUNT - 1
        MOVE TOK-LINE-COUNT TO TOK-SHOW-NUM
        COMPUTE TOK-SHOW-NUM2 = TOK-LINE-COUNT - 1
        DISPLAY "TOKENIZER ERROR: vocab line " FUNCTION TRIM(TOK-SHOW-NUM)
                " must have id " FUNCTION TRIM(TOK-SHOW-NUM2) ": "
                FUNCTION TRIM(TOK-VOCAB-REC TRAILING)
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE TOK-LINE-COUNT TO TOK-E
    MOVE SPACES TO VOCAB-WORD(TOK-E)
    MOVE TOK-VOCAB-REC(1:TOK-TABPOS) TO VOCAB-WORD(TOK-E)
    MOVE TOK-LINE-ID TO VOCAB-ID(TOK-E)
    *> Length without trailing spaces, so trailing spaces never matter.
    *> (gcobol rejects a subscripted item followed by a reference
    *> modification, so the word is examined through TOK-WORD.)
    MOVE VOCAB-WORD(TOK-E) TO TOK-WORD
    MOVE TOK-TABPOS TO TOK-WLEN
    PERFORM UNTIL TOK-WLEN = 0
        IF TOK-WORD(TOK-WLEN:1) NOT = SPACE
            EXIT PERFORM
        END-IF
        SUBTRACT 1 FROM TOK-WLEN
    END-PERFORM
    MOVE TOK-WLEN TO VOCAB-LEN(TOK-E)
    IF VOCAB-LEN(TOK-E) = 0
        MOVE TOK-LINE-COUNT TO TOK-SHOW-NUM
        DISPLAY "TOKENIZER ERROR: vocab line " FUNCTION TRIM(TOK-SHOW-NUM)
                " has an empty word"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE 'N' TO VOCAB-PUNCT(TOK-E)
    IF VOCAB-LEN(TOK-E) = 1
        MOVE TOK-WORD(1:1) TO TOK-CH
        PERFORM TOK-CLASSIFY-CH
        MOVE TOK-IS-PUNCT TO VOCAB-PUNCT(TOK-E)
    END-IF
    IF VOCAB-WORD(TOK-E) = "<unk>"
        MOVE VOCAB-ID(TOK-E) TO UNK-ID
        MOVE 'Y' TO TOK-UNK-FOUND
    END-IF
    .

*> Insertion sort of entry numbers by VOCAB-WORD (about 250k compares for
*> 999 entries, done once at load time).
TOK-SORT-VOCAB.
    PERFORM VARYING TOK-I FROM 1 BY 1 UNTIL TOK-I > TOK-VOCAB-COUNT
        MOVE TOK-I TO TOK-SORT-IDX(TOK-I)
    END-PERFORM
    PERFORM VARYING TOK-I FROM 2 BY 1 UNTIL TOK-I > TOK-VOCAB-COUNT
        MOVE TOK-SORT-IDX(TOK-I) TO TOK-KEY
        MOVE TOK-I TO TOK-J
        *> TOK-J is the hole; shift larger words right.
        PERFORM UNTIL TOK-J = 1
            IF VOCAB-WORD(TOK-SORT-IDX(TOK-J - 1)) > VOCAB-WORD(TOK-KEY)
                MOVE TOK-SORT-IDX(TOK-J - 1) TO TOK-SORT-IDX(TOK-J)
                SUBTRACT 1 FROM TOK-J
            ELSE
                EXIT PERFORM
            END-IF
        END-PERFORM
        MOVE TOK-KEY TO TOK-SORT-IDX(TOK-J)
    END-PERFORM
    .

*> Binary search: TOK-WORD -> TOK-FOUND-ID (UNK-ID if absent).
TOK-LOOKUP.
    MOVE UNK-ID TO TOK-FOUND-ID
    MOVE 1 TO TOK-LO
    MOVE TOK-VOCAB-COUNT TO TOK-HI
    PERFORM UNTIL TOK-LO > TOK-HI
        COMPUTE TOK-MID = (TOK-LO + TOK-HI) / 2
        MOVE TOK-SORT-IDX(TOK-MID) TO TOK-E
        EVALUATE TRUE
            WHEN VOCAB-WORD(TOK-E) = TOK-WORD
                MOVE VOCAB-ID(TOK-E) TO TOK-FOUND-ID
                EXIT PERFORM
            WHEN VOCAB-WORD(TOK-E) < TOK-WORD
                COMPUTE TOK-LO = TOK-MID + 1
            WHEN OTHER
                COMPUTE TOK-HI = TOK-MID - 1
        END-EVALUATE
    END-PERFORM
    .

*> Classify TOK-CH: TOK-IS-WORD-CH (a-z, 0-9) and TOK-IS-PUNCT (11 chars).
*> FUNCTION ORD is the byte value + 1 under the native collating sequence.
TOK-CLASSIFY-CH.
    MOVE 'N' TO TOK-IS-WORD-CH
    MOVE 'N' TO TOK-IS-PUNCT
    COMPUTE TOK-ORD = FUNCTION ORD(TOK-CH)
    IF (TOK-ORD >= 98 AND TOK-ORD <= 123)
            OR (TOK-ORD >= 49 AND TOK-ORD <= 58)
        MOVE 'Y' TO TOK-IS-WORD-CH
    ELSE
        IF TOK-CH = "." OR "," OR "!" OR "?" OR ";" OR ":"
                OR '"' OR "'" OR "(" OR ")" OR "-"
            MOVE 'Y' TO TOK-IS-PUNCT
        END-IF
    END-IF
    .

*> ---------------------------------------------------------------------
*> Encode TOK-TEXT(1:TOK-TEXT-LEN) into TOK-IDS / TOK-ID-COUNT (Req 5.3, 5.4).
TOK-ENCODE.
    MOVE 0 TO TOK-ID-COUNT
    MOVE 'N' TO TOK-TRUNCATED
    PERFORM TOK-NORMALIZE
    IF TOK-NORM-LEN = 0
        EXIT PARAGRAPH
    END-IF
    *> Rule 1: ASCII-only lowercasing, byte for byte.
    INSPECT TOK-NORM(1:TOK-NORM-LEN)
        CONVERTING "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                TO "abcdefghijklmnopqrstuvwxyz"
    MOVE 0 TO TOK-WSTART
    PERFORM VARYING TOK-P FROM 1 BY 1 UNTIL TOK-P > TOK-NORM-LEN
        MOVE TOK-NORM(TOK-P:1) TO TOK-CH
        PERFORM TOK-CLASSIFY-CH
        IF TOK-IS-WORD-CH = 'Y'
            IF TOK-WSTART = 0
                MOVE TOK-P TO TOK-WSTART
            END-IF
        ELSE
            IF TOK-WSTART > 0
                COMPUTE TOK-WEND = TOK-P - 1
                PERFORM TOK-EMIT-WORD
            END-IF
            IF TOK-IS-PUNCT = 'Y'
                MOVE SPACES TO TOK-WORD
                MOVE TOK-CH TO TOK-WORD(1:1)
                PERFORM TOK-LOOKUP
                PERFORM TOK-APPEND-ID
            END-IF
        END-IF
    END-PERFORM
    IF TOK-WSTART > 0
        MOVE TOK-NORM-LEN TO TOK-WEND
        PERFORM TOK-EMIT-WORD
    END-IF
    .

*> Emit the word TOK-NORM(TOK-WSTART..TOK-WEND); resets TOK-WSTART.
TOK-EMIT-WORD.
    COMPUTE TOK-WLEN = TOK-WEND - TOK-WSTART + 1
    IF TOK-WLEN > 32
        MOVE UNK-ID TO TOK-FOUND-ID
    ELSE
        MOVE SPACES TO TOK-WORD
        MOVE TOK-NORM(TOK-WSTART:TOK-WLEN) TO TOK-WORD
        PERFORM TOK-LOOKUP
    END-IF
    PERFORM TOK-APPEND-ID
    MOVE 0 TO TOK-WSTART
    .

TOK-APPEND-ID.
    IF TOK-ID-COUNT < TOK-MAX-IDS
        ADD 1 TO TOK-ID-COUNT
        MOVE TOK-FOUND-ID TO TOK-IDS(TOK-ID-COUNT)
    ELSE
        MOVE 'Y' TO TOK-TRUNCATED
    END-IF
    .

*> Rule 0: TOK-TEXT(1:TOK-TEXT-LEN) -> TOK-NORM(1:TOK-NORM-LEN). The output
*> is never longer than the input (3 bytes become 1 or 3).
TOK-NORMALIZE.
    MOVE 0 TO TOK-NORM-LEN
    IF TOK-TEXT-LEN > 4096
        MOVE 4096 TO TOK-TEXT-LEN
    END-IF
    MOVE 1 TO TOK-P
    PERFORM UNTIL TOK-P > TOK-TEXT-LEN
        MOVE 'N' TO TOK-IS-PUNCT
        IF TOK-P + 2 <= TOK-TEXT-LEN
                AND TOK-TEXT(TOK-P:1) = X"E2"
                AND TOK-TEXT(TOK-P + 1:1) = X"80"
            *> TOK-IS-PUNCT is borrowed as a "matched" flag here.
            MOVE 'Y' TO TOK-IS-PUNCT
            EVALUATE TOK-TEXT(TOK-P + 2:1)
                WHEN X"98"
                WHEN X"99"
                    ADD 1 TO TOK-NORM-LEN
                    MOVE "'" TO TOK-NORM(TOK-NORM-LEN:1)
                WHEN X"9C"
                WHEN X"9D"
                    ADD 1 TO TOK-NORM-LEN
                    MOVE '"' TO TOK-NORM(TOK-NORM-LEN:1)
                WHEN X"93"
                WHEN X"94"
                    ADD 1 TO TOK-NORM-LEN
                    MOVE "-" TO TOK-NORM(TOK-NORM-LEN:1)
                WHEN X"A6"
                    MOVE "..." TO TOK-NORM(TOK-NORM-LEN + 1:3)
                    ADD 3 TO TOK-NORM-LEN
                WHEN OTHER
                    MOVE 'N' TO TOK-IS-PUNCT
            END-EVALUATE
        END-IF
        IF TOK-IS-PUNCT = 'Y'
            ADD 3 TO TOK-P
        ELSE
            ADD 1 TO TOK-NORM-LEN
            MOVE TOK-TEXT(TOK-P:1) TO TOK-NORM(TOK-NORM-LEN:1)
            ADD 1 TO TOK-P
        END-IF
    END-PERFORM
    .

*> ---------------------------------------------------------------------
*> Decode one ID (Req 5.5). Out-of-range IDs decode as UNK-ID.
TOK-DECODE-ONE.
    IF TOK-DEC-ID >= TOK-VOCAB-COUNT
        MOVE UNK-ID TO TOK-DEC-ID
    END-IF
    COMPUTE TOK-E = TOK-DEC-ID + 1
    MOVE SPACES TO TOK-DEC-TEXT
    *> Opt-in <unk> display substitute (see TOK-UNK-SUBST), shown as a word.
    IF TOK-UNK-SUBST = 'Y' AND TOK-DEC-ID = UNK-ID
        IF TOK-DEC-AT-START = 'Y'
            MOVE TOK-UNK-DISPLAY TO TOK-DEC-TEXT
            MOVE TOK-UNK-DISPLAY-LEN TO TOK-DEC-LEN
        ELSE
            MOVE TOK-UNK-DISPLAY TO TOK-DEC-TEXT(2:32)
            COMPUTE TOK-DEC-LEN = TOK-UNK-DISPLAY-LEN + 1
        END-IF
        MOVE 'N' TO TOK-DEC-AT-START
        EXIT PARAGRAPH
    END-IF
    *> VOCAB-WORD is space-padded, so moving all 32 bytes is safe; only
    *> TOK-DEC-LEN bytes are meaningful.
    IF TOK-DEC-AT-START = 'Y' OR VOCAB-PUNCT(TOK-E) = 'Y'
        MOVE VOCAB-WORD(TOK-E) TO TOK-DEC-TEXT
        MOVE VOCAB-LEN(TOK-E) TO TOK-DEC-LEN
    ELSE
        MOVE VOCAB-WORD(TOK-E) TO TOK-DEC-TEXT(2:32)
        COMPUTE TOK-DEC-LEN = VOCAB-LEN(TOK-E) + 1
    END-IF
    MOVE 'N' TO TOK-DEC-AT-START
    .

*> Decode TOK-IDS(1..TOK-ID-COUNT) into TOK-DEC-OUT(1:TOK-DEC-OUT-LEN).
TOK-DECODE-SEQ.
    MOVE SPACES TO TOK-DEC-OUT
    MOVE 0 TO TOK-DEC-OUT-LEN
    MOVE 'Y' TO TOK-DEC-AT-START
    PERFORM VARYING TOK-Q FROM 1 BY 1 UNTIL TOK-Q > TOK-ID-COUNT
        MOVE TOK-IDS(TOK-Q) TO TOK-DEC-ID
        PERFORM TOK-DECODE-ONE
        MOVE TOK-DEC-TEXT(1:TOK-DEC-LEN)
            TO TOK-DEC-OUT(TOK-DEC-OUT-LEN + 1:TOK-DEC-LEN)
        ADD TOK-DEC-LEN TO TOK-DEC-OUT-LEN
    END-PERFORM
    .
