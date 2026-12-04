*> loader-pd.cpy : PROCEDURE DIVISION paragraphs for the weight loader (LDR-).
*> COPY at the end of the PROCEDURE DIVISION (after the main logic's
*> STOP RUN / GOBACK). Requires loader-sel.cpy and loader-ws.cpy.
*>
*> Entry point: set LDR-WEIGHTS-PATH (optional), then PERFORM LDR-LOAD.
*> On success WS-HEADER, PARAM-VAL(1..PARAM-COUNT) and WS-OFFSETS are filled
*> and the Model_Config is displayed. On any error the loader displays a
*> "LOADER ERROR:" line, sets RETURN-CODE 1 and does STOP RUN.
*> Only integer (COMP-5) arithmetic is used here, so the gcobol COMP-2
*> subtraction bug does not apply.

LDR-LOAD.
    OPEN INPUT LDR-WEIGHTS-FILE
    IF LDR-WEIGHTS-STATUS NOT = "00"
        DISPLAY "LOADER ERROR: cannot open weights file "
                FUNCTION TRIM(LDR-WEIGHTS-PATH)
                " (file status " LDR-WEIGHTS-STATUS ")"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    PERFORM LDR-READ-HEADER
    PERFORM LDR-VALIDATE-HEADER
    PERFORM LDR-COMPUTE-OFFSETS
    PERFORM LDR-READ-PARAMS
    CLOSE LDR-WEIGHTS-FILE
    PERFORM LDR-DISPLAY-CONFIG
    .

*> Read the 7 header slots before any parameter (Req 4.3).
LDR-READ-HEADER.
    MOVE 'N' TO LDR-EOF-FLAG
    PERFORM VARYING LDR-K FROM 1 BY 1 UNTIL LDR-K > 7
        READ LDR-WEIGHTS-FILE INTO FILE-SLOT
            AT END
                DISPLAY "LOADER ERROR: weights file ended inside the header"
                        " before field " FUNCTION TRIM(LDR-FIELD-NAME(LDR-K))
                MOVE 1 TO RETURN-CODE
                STOP RUN
        END-READ
        MOVE SLOT-INT TO LDR-HDR-RAW(LDR-K)
    END-PERFORM
    .

*> Magic/version must match; each dimension must be in 1..Max_Limits.
LDR-VALIDATE-HEADER.
    IF LDR-HDR-RAW(1) NOT = LDR-EXPECT-MAGIC
        MOVE LDR-HDR-RAW(1) TO LDR-SHOW-RAW
        DISPLAY "LOADER ERROR: header field magic mismatch: read "
                FUNCTION TRIM(LDR-SHOW-RAW) ", expected 19591959"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    IF LDR-HDR-RAW(2) NOT = LDR-EXPECT-VERSION
        MOVE LDR-HDR-RAW(2) TO LDR-SHOW-RAW
        DISPLAY "LOADER ERROR: header field version mismatch: read "
                FUNCTION TRIM(LDR-SHOW-RAW) ", expected 1"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    *> Max_Limits: dim 256, n_layers 4, vocab_size 2000, seq_len 128,
    *> hidden_dim 1024.
    MOVE 0    TO LDR-LIMIT(1) LDR-LIMIT(2)
    MOVE 256  TO LDR-LIMIT(3)
    MOVE 4    TO LDR-LIMIT(4)
    MOVE 2000 TO LDR-LIMIT(5)
    MOVE 128  TO LDR-LIMIT(6)
    MOVE 1024 TO LDR-LIMIT(7)
    PERFORM VARYING LDR-K FROM 3 BY 1 UNTIL LDR-K > 7
        IF LDR-HDR-RAW(LDR-K) > LDR-LIMIT(LDR-K)
            MOVE LDR-HDR-RAW(LDR-K) TO LDR-SHOW-RAW
            MOVE LDR-LIMIT(LDR-K) TO LDR-SHOW-NUM
            DISPLAY "LOADER ERROR: header field "
                    FUNCTION TRIM(LDR-FIELD-NAME(LDR-K))
                    " value " FUNCTION TRIM(LDR-SHOW-RAW)
                    " exceeds Max_Limits " FUNCTION TRIM(LDR-SHOW-NUM)
            MOVE 1 TO RETURN-CODE
            STOP RUN
        END-IF
        IF LDR-HDR-RAW(LDR-K) < 1
            MOVE LDR-HDR-RAW(LDR-K) TO LDR-SHOW-RAW
            DISPLAY "LOADER ERROR: header field "
                    FUNCTION TRIM(LDR-FIELD-NAME(LDR-K))
                    " value " FUNCTION TRIM(LDR-SHOW-RAW)
                    " must be at least 1"
            MOVE 1 TO RETURN-CODE
            STOP RUN
        END-IF
    END-PERFORM
    MOVE LDR-HDR-RAW(1) TO HDR-MAGIC
    MOVE LDR-HDR-RAW(2) TO HDR-VERSION
    MOVE LDR-HDR-RAW(3) TO HDR-DIM
    MOVE LDR-HDR-RAW(4) TO HDR-N-LAYERS
    MOVE LDR-HDR-RAW(5) TO HDR-VOCAB-SIZE
    MOVE LDR-HDR-RAW(6) TO HDR-SEQ-LEN
    MOVE LDR-HDR-RAW(7) TO HDR-HIDDEN-DIM
    .

*> Offsets follow the export order in design.md / FORMAT_SPEC.md.
*> All are 0-based; PARAM-COUNT (P) is the end of the last tensor.
LDR-COMPUTE-OFFSETS.
    COMPUTE LDR-DD = HDR-DIM * HDR-DIM
    *> within one layer block
    MOVE 0 TO LN1-G-REL
    COMPUTE LN1-B-REL  = LN1-G-REL + HDR-DIM
    COMPUTE WQ-REL     = LN1-B-REL + HDR-DIM
    COMPUTE BQ-REL     = WQ-REL    + LDR-DD
    COMPUTE WK-REL     = BQ-REL    + HDR-DIM
    COMPUTE BK-REL     = WK-REL    + LDR-DD
    COMPUTE WV-REL     = BK-REL    + HDR-DIM
    COMPUTE BV-REL     = WV-REL    + LDR-DD
    COMPUTE WO-REL     = BV-REL    + HDR-DIM
    COMPUTE BO-REL     = WO-REL    + LDR-DD
    COMPUTE LN2-G-REL  = BO-REL    + HDR-DIM
    COMPUTE LN2-B-REL  = LN2-G-REL + HDR-DIM
    COMPUTE W1-REL     = LN2-B-REL + HDR-DIM
    COMPUTE B1-REL     = W1-REL    + HDR-HIDDEN-DIM * HDR-DIM
    COMPUTE W2-REL     = B1-REL    + HDR-HIDDEN-DIM
    COMPUTE B2-REL     = W2-REL    + HDR-DIM * HDR-HIDDEN-DIM
    COMPUTE LAYER-SIZE = B2-REL    + HDR-DIM
    *> whole-model layout
    MOVE 0 TO OFF-WTE
    COMPUTE OFF-WPE = OFF-WTE + HDR-VOCAB-SIZE * HDR-DIM
    MOVE 0 TO OFF-LAYER(1) OFF-LAYER(2) OFF-LAYER(3) OFF-LAYER(4)
    COMPUTE OFF-LAYER(1) = OFF-WPE + HDR-SEQ-LEN * HDR-DIM
    PERFORM VARYING LDR-K FROM 2 BY 1 UNTIL LDR-K > HDR-N-LAYERS
        COMPUTE OFF-LAYER(LDR-K) = OFF-LAYER(LDR-K - 1) + LAYER-SIZE
    END-PERFORM
    COMPUTE OFF-LNF-G = OFF-LAYER(1) + HDR-N-LAYERS * LAYER-SIZE
    COMPUTE OFF-LNF-B = OFF-LNF-G + HDR-DIM
    COMPUTE PARAM-COUNT = OFF-LNF-B + HDR-DIM
    .

*> Read exactly P doubles; a short file stops with expected vs actual.
LDR-READ-PARAMS.
    MOVE 0 TO LDR-READ-COUNT
    MOVE 'N' TO LDR-EOF-FLAG
    PERFORM VARYING LDR-K FROM 1 BY 1
            UNTIL LDR-K > PARAM-COUNT OR LDR-AT-EOF
        READ LDR-WEIGHTS-FILE INTO FILE-SLOT
            AT END
                MOVE 'Y' TO LDR-EOF-FLAG
            NOT AT END
                MOVE SLOT-DBL TO PARAM-VAL(LDR-K)
                ADD 1 TO LDR-READ-COUNT
        END-READ
    END-PERFORM
    IF LDR-READ-COUNT < PARAM-COUNT
        MOVE PARAM-COUNT TO LDR-SHOW-NUM
        MOVE LDR-READ-COUNT TO LDR-SHOW-NUM2
        DISPLAY "LOADER ERROR: weights file too short: expected "
                FUNCTION TRIM(LDR-SHOW-NUM) " parameters, read "
                FUNCTION TRIM(LDR-SHOW-NUM2)
        CLOSE LDR-WEIGHTS-FILE
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    *> Trailing data does not stop the load, but is reported.
    READ LDR-WEIGHTS-FILE INTO FILE-SLOT
        NOT AT END
            DISPLAY "LOADER WARNING: weights file has data after the "
                    "expected parameters"
    END-READ
    .

*> Req 4.7: show the Model_Config and total parameter count.
LDR-DISPLAY-CONFIG.
    DISPLAY "Loaded weights: " FUNCTION TRIM(LDR-WEIGHTS-PATH)
    MOVE HDR-DIM TO LDR-SHOW-NUM
    DISPLAY "  dim        " LDR-SHOW-NUM
    MOVE HDR-N-LAYERS TO LDR-SHOW-NUM
    DISPLAY "  n_layers   " LDR-SHOW-NUM
    MOVE HDR-VOCAB-SIZE TO LDR-SHOW-NUM
    DISPLAY "  vocab_size " LDR-SHOW-NUM
    MOVE HDR-SEQ-LEN TO LDR-SHOW-NUM
    DISPLAY "  seq_len    " LDR-SHOW-NUM
    MOVE HDR-HIDDEN-DIM TO LDR-SHOW-NUM
    DISPLAY "  hidden_dim " LDR-SHOW-NUM
    MOVE PARAM-COUNT TO LDR-SHOW-NUM
    DISPLAY "  parameters " LDR-SHOW-NUM
    .
