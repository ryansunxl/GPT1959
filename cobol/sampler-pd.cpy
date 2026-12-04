*> sampler-pd.cpy : PROCEDURE DIVISION paragraphs for the Sampler (SMP-).
*> COPY at the end of the PROCEDURE DIVISION together with loader-pd.cpy,
*> tokenizer-pd.cpy, mathops-pd.cpy and forward-pd.cpy. See sampler-ws.cpy
*> for the calling interface and configuration fields.

*> Seed the MINSTD generator from SMP-SEED; 0 (mod 2^31 - 1) becomes 1.
SMP-INIT-PRNG.
    COMPUTE SMP-STATE = FUNCTION MOD(SMP-SEED, SMP-MODULUS)
    IF SMP-STATE = 0
        MOVE 1 TO SMP-STATE
    END-IF
    .

*> state = (16807 * state) mod 2147483647; uniform = state / 2147483647.
*> The product is below 16807 * 2^31 (about 3.6e13), inside S9(18).
SMP-NEXT-UNIFORM.
    COMPUTE SMP-PRODUCT = SMP-MULTIPLIER * SMP-STATE
    COMPUTE SMP-STATE = FUNCTION MOD(SMP-PRODUCT, SMP-MODULUS)
    COMPUTE SMP-UNIFORM = SMP-STATE / SMP-MODULUS
    .

*> LOGIT-VAL(1..vocab_size) -> SMP-TOKEN (0-based ID).
SMP-SAMPLE.
    IF SMP-TEMPERATURE > 0
        PERFORM VARYING SMP-I FROM 1 BY 1 UNTIL SMP-I > HDR-VOCAB-SIZE
            COMPUTE MOP-IN(SMP-I) = LOGIT-VAL(SMP-I) / SMP-TEMPERATURE
        END-PERFORM
        MOVE HDR-VOCAB-SIZE TO MOP-N-IN
        PERFORM MOP-SOFTMAX
        PERFORM SMP-NEXT-UNIFORM
        *> SMP-BAN-UNK: drop <unk> from the distribution by zeroing its
        *> probability and scaling u by the remaining total, which samples
        *> from the renormalised distribution without COMP-2 subtraction.
        IF SMP-BAN-UNK = 'Y'
            MOVE 0 TO MOP-OUT(UNK-ID + 1)
            MOVE 0 TO SMP-CUM
            PERFORM VARYING SMP-I FROM 1 BY 1 UNTIL SMP-I > HDR-VOCAB-SIZE
                COMPUTE SMP-CUM = SMP-CUM + MOP-OUT(SMP-I)
            END-PERFORM
            COMPUTE SMP-UNIFORM = SMP-UNIFORM * SMP-CUM
        END-IF
        *> Walk the cumulative distribution; default to the last ID in
        *> case rounding leaves the running total just below u.
        COMPUTE SMP-TOKEN = HDR-VOCAB-SIZE - 1
        MOVE 0 TO SMP-CUM
        MOVE 'N' TO SMP-DONE
        PERFORM VARYING SMP-I FROM 1 BY 1
                UNTIL SMP-I > HDR-VOCAB-SIZE OR SMP-DONE = 'Y'
            COMPUTE SMP-CUM = SMP-CUM + MOP-OUT(SMP-I)
            IF SMP-UNIFORM < SMP-CUM
                COMPUTE SMP-TOKEN = SMP-I - 1
                MOVE 'Y' TO SMP-DONE
            END-IF
        END-PERFORM
    ELSE
        *> Argmax; strict > keeps the first maximum, like torch.argmax.
        *> With SMP-BAN-UNK = 'Y' the <unk> index is skipped.
        MOVE 'N' TO SMP-DONE
        MOVE 0 TO SMP-TOKEN
        PERFORM VARYING SMP-I FROM 1 BY 1 UNTIL SMP-I > HDR-VOCAB-SIZE
            IF SMP-BAN-UNK = 'Y' AND SMP-I = UNK-ID + 1
                CONTINUE
            ELSE
                IF SMP-DONE = 'N' OR LOGIT-VAL(SMP-I) > SMP-BEST
                    MOVE LOGIT-VAL(SMP-I) TO SMP-BEST
                    COMPUTE SMP-TOKEN = SMP-I - 1
                    MOVE 'Y' TO SMP-DONE
                END-IF
            END-IF
        END-PERFORM
    END-IF
    .

*> Generate SMP-MAX-NEW tokens after FWD-TOKENS, streaming each word.
SMP-GENERATE.
    IF FWD-N-TOKENS = 0
        DISPLAY "SAMPLER ERROR: SMP-GENERATE needs at least one context token"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    MOVE 0 TO SMP-GEN-COUNT SMP-UNK-COUNT SMP-ELAPSED-HS SMP-AVG-SEC
    PERFORM SMP-CLOCK
    MOVE SMP-NOW-HS TO SMP-START-HS
    PERFORM VARYING SMP-K FROM 1 BY 1 UNTIL SMP-K > SMP-MAX-NEW
        *> The first pass runs the whole prompt and fills the KV cache;
        *> later passes add one token each, so FWD-RUN-NEXT computes only
        *> the new position (it falls back to a full run when it must).
        IF SMP-K = 1
            PERFORM FWD-RUN
        ELSE
            PERFORM FWD-RUN-NEXT
        END-IF
        PERFORM SMP-SAMPLE
        PERFORM SMP-APPEND
        MOVE SMP-TOKEN TO TOK-DEC-ID
        PERFORM TOK-DECODE-ONE
        PERFORM SMP-EMIT
    END-PERFORM
    PERFORM SMP-CLOCK
    COMPUTE SMP-ELAPSED-HS = SMP-NOW-HS - SMP-START-HS
    IF SMP-GEN-COUNT > 0
        COMPUTE SMP-AVG-SEC ROUNDED =
            SMP-ELAPSED-HS / (100 * SMP-GEN-COUNT)
    END-IF
    .

*> Append SMP-TOKEN to FWD-TOKENS (cutting a full buffer to its last
*> seq_len - 1 tokens first) and to SMP-GEN-IDS.
SMP-APPEND.
    IF FWD-N-TOKENS >= 1024
        COMPUTE SMP-KEEP = HDR-SEQ-LEN - 1
        COMPUTE SMP-SHIFT = FWD-N-TOKENS - SMP-KEEP
        PERFORM VARYING SMP-I FROM 1 BY 1 UNTIL SMP-I > SMP-KEEP
            MOVE FWD-TOKENS(SMP-SHIFT + SMP-I) TO FWD-TOKENS(SMP-I)
        END-PERFORM
        MOVE SMP-KEEP TO FWD-N-TOKENS
    END-IF
    ADD 1 TO FWD-N-TOKENS
    MOVE SMP-TOKEN TO FWD-TOKENS(FWD-N-TOKENS)
    IF SMP-GEN-COUNT < 1024
        ADD 1 TO SMP-GEN-COUNT
        MOVE SMP-TOKEN TO SMP-GEN-IDS(SMP-GEN-COUNT)
    END-IF
    IF SMP-TOKEN = UNK-ID
        ADD 1 TO SMP-UNK-COUNT
    END-IF
    .

*> Display TOK-DEC-TEXT(1:TOK-DEC-LEN) without a newline, wrapping before
*> SMP-WRAP-WIDTH. Only a token with a leading space (a word that is not
*> first on the line) starts a new line; punctuation stays attached.
SMP-EMIT.
    IF SMP-WRAP-WIDTH > 0 AND SMP-COL > 0
            AND SMP-COL + TOK-DEC-LEN > SMP-WRAP-WIDTH
            AND TOK-DEC-TEXT(1:1) = SPACE AND TOK-DEC-LEN > 1
        DISPLAY " "
        DISPLAY TOK-DEC-TEXT(2:TOK-DEC-LEN - 1) WITH NO ADVANCING
        COMPUTE SMP-COL = TOK-DEC-LEN - 1
    ELSE
        DISPLAY TOK-DEC-TEXT(1:TOK-DEC-LEN) WITH NO ADVANCING
        ADD TOK-DEC-LEN TO SMP-COL
    END-IF
    .

*> Display the average seconds per token of the last SMP-GENERATE (Req 7.7).
SMP-SHOW-TIMING.
    MOVE SMP-GEN-COUNT TO SMP-SHOW-NUM
    MOVE SMP-AVG-SEC TO SMP-SHOW-AVG
    DISPLAY "[" FUNCTION TRIM(SMP-SHOW-NUM) " tokens, "
            FUNCTION TRIM(SMP-SHOW-AVG) " s/token]"
    .

*> SMP-NOW-HS = wall clock in hundredths of a second since a fixed epoch
*> (day number from INTEGER-OF-DATE, so midnight rollover is handled).
SMP-CLOCK.
    MOVE FUNCTION CURRENT-DATE TO SMP-NOW
    MOVE SMP-NOW(1:8)  TO SMP-NOW-DATE
    MOVE SMP-NOW(9:2)  TO SMP-NOW-HH
    MOVE SMP-NOW(11:2) TO SMP-NOW-MM
    MOVE SMP-NOW(13:2) TO SMP-NOW-SS
    MOVE SMP-NOW(15:2) TO SMP-NOW-CS
    COMPUTE SMP-NOW-HS =
        FUNCTION INTEGER-OF-DATE(SMP-NOW-DATE) * 8640000
        + SMP-NOW-HH * 360000 + SMP-NOW-MM * 6000
        + SMP-NOW-SS * 100 + SMP-NOW-CS
    .
