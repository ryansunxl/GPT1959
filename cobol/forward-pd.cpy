*> forward-pd.cpy : PROCEDURE DIVISION paragraphs for the Forward_Pass (FWD-).
*> COPY at the end of the PROCEDURE DIVISION, together with mathops-pd.cpy
*> and loader-pd.cpy. See forward-ws.cpy for the calling interface.
*>
*> Mirrors python/model.py (GPT1959) and design.md operation for operation:
*> pre-LN GPT-2, single attention head with scale 1/sqrt(dim), causal mask,
*> ReLU MLP, final LayerNorm and an output projection tied to wte.
*> FWD-RUN recomputes every position; FWD-RUN-NEXT computes only the newest
*> position and reads earlier keys/values from the per-layer KV cache.
*> No COMP-2 expression uses "-" (gcobol 15.2 bug, see mathops-ws.cpy);
*> integer COMP-5 subtraction is safe and is used for index arithmetic.

*> Entry point: FWD-TOKENS / FWD-N-TOKENS in, LOGIT-VAL(1..vocab_size) out.
FWD-RUN.
    *> Keep only the last seq_len tokens (Req 6.7).
    IF FWD-N-TOKENS > HDR-SEQ-LEN
        MOVE HDR-SEQ-LEN TO FWD-N
    ELSE
        MOVE FWD-N-TOKENS TO FWD-N
    END-IF
    IF FWD-N = 0
        DISPLAY "FORWARD ERROR: empty token sequence"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    COMPUTE FWD-BASE = FWD-N-TOKENS - FWD-N
    COMPUTE FWD-SCALE = 1 / FUNCTION SQRT(HDR-DIM)
    MOVE 1 TO FWD-P0
    PERFORM FWD-LAYERS
    .

*> Incremental entry point (see KV CACHE in forward-ws.cpy): same inputs
*> and outputs as FWD-RUN, but when the cache holds every earlier position
*> of the same window only the newest position is computed.
FWD-RUN-NEXT.
    IF FWD-N-TOKENS > HDR-SEQ-LEN
        MOVE HDR-SEQ-LEN TO FWD-N
    ELSE
        MOVE FWD-N-TOKENS TO FWD-N
    END-IF
    IF FWD-N = 0
        DISPLAY "FORWARD ERROR: empty token sequence"
        MOVE 1 TO RETURN-CODE
        STOP RUN
    END-IF
    COMPUTE FWD-BASE = FWD-N-TOKENS - FWD-N
    COMPUTE FWD-SCALE = 1 / FUNCTION SQRT(HDR-DIM)
    IF FWD-CACHE-N > 0 AND FWD-CACHE-BASE = FWD-BASE
            AND FWD-CACHE-N + 1 = FWD-N
        MOVE FWD-N TO FWD-P0
    ELSE
        MOVE 1 TO FWD-P0
    END-IF
    PERFORM FWD-LAYERS
    .

*> Positions FWD-P0..FWD-N through every layer, then the final LayerNorm
*> and logits; afterwards the cache covers positions 1..FWD-N.
FWD-LAYERS.
    PERFORM FWD-EMBED
    PERFORM VARYING FWD-L FROM 1 BY 1 UNTIL FWD-L > HDR-N-LAYERS
        MOVE OFF-LAYER(FWD-L) TO FWD-LOFF
        PERFORM FWD-ATTN-BLOCK
        PERFORM FWD-MLP-BLOCK
    END-PERFORM
    PERFORM FWD-FINAL
    MOVE FWD-N TO FWD-CACHE-N
    MOVE FWD-BASE TO FWD-CACHE-BASE
    .

*> x[p] = wte[t[p]] + wpe[p]   (token embedding + learned position embedding)
FWD-EMBED.
    PERFORM VARYING FWD-P FROM FWD-P0 BY 1 UNTIL FWD-P > FWD-N
        MOVE FWD-TOKENS(FWD-BASE + FWD-P) TO FWD-TOK
        IF FWD-TOK >= HDR-VOCAB-SIZE
            MOVE FWD-TOK TO FWD-SHOW-NUM
            DISPLAY "FORWARD ERROR: token id " FUNCTION TRIM(FWD-SHOW-NUM)
                    " is outside the vocabulary"
            MOVE 1 TO RETURN-CODE
            STOP RUN
        END-IF
        *> 0-based row starts; + d below gives the 1-based PARAM-VAL index
        COMPUTE FWD-IDX = OFF-WTE + FWD-TOK * HDR-DIM
        COMPUTE FWD-IDX2 = OFF-WPE + (FWD-P - 1) * HDR-DIM
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            COMPUTE X-VAL(FWD-P, FWD-D) =
                PARAM-VAL(FWD-IDX + FWD-D) + PARAM-VAL(FWD-IDX2 + FWD-D)
        END-PERFORM
    END-PERFORM
    .

*> Attention block of layer FWD-L (offset FWD-LOFF):
*>   a = LN1(x); q,k,v = Wq a + bq, Wk a + bk, Wv a + bv
*>   ctx[p] = sum_{j<=p} softmax_j(q[p].k[j] / sqrt(dim)) v[j]
*>   x = x + Wo ctx + bo
FWD-ATTN-BLOCK.
    *> LayerNorm 1 and the Q/K/V projections, one position at a time.
    PERFORM VARYING FWD-P FROM FWD-P0 BY 1 UNTIL FWD-P > FWD-N
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE X-VAL(FWD-P, FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        MOVE HDR-DIM TO MOP-N-IN
        COMPUTE MOP-G-OFF = FWD-LOFF + LN1-G-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + LN1-B-REL
        PERFORM MOP-LAYERNORM
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO A-VAL(FWD-P, FWD-D)
            MOVE MOP-OUT(FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        *> MOP-IN now holds a[p]; MATVEC leaves it unchanged for Q, K, V.
        MOVE HDR-DIM TO MOP-N-IN
        MOVE HDR-DIM TO MOP-N-OUT
        MOVE 'Y' TO MOP-USE-BIAS
        COMPUTE MOP-W-OFF = FWD-LOFF + WQ-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + BQ-REL
        PERFORM MOP-MATVEC
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO Q-VAL(FWD-P, FWD-D)
        END-PERFORM
        COMPUTE MOP-W-OFF = FWD-LOFF + WK-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + BK-REL
        PERFORM MOP-MATVEC
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO K-VAL(FWD-L, FWD-P, FWD-D)
        END-PERFORM
        COMPUTE MOP-W-OFF = FWD-LOFF + WV-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + BV-REL
        PERFORM MOP-MATVEC
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO V-VAL(FWD-L, FWD-P, FWD-D)
        END-PERFORM
    END-PERFORM

    *> Causal attention: query p looks only at key positions 1..p (Req 6.4).
    PERFORM VARYING FWD-P FROM FWD-P0 BY 1 UNTIL FWD-P > FWD-N
        PERFORM VARYING FWD-J FROM 1 BY 1 UNTIL FWD-J > FWD-P
            MOVE 0 TO FWD-ACC
            PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
                COMPUTE FWD-ACC = FWD-ACC
                    + Q-VAL(FWD-P, FWD-D) * K-VAL(FWD-L, FWD-J, FWD-D)
            END-PERFORM
            COMPUTE MOP-IN(FWD-J) = FWD-ACC * FWD-SCALE
        END-PERFORM
        MOVE FWD-P TO MOP-N-IN
        PERFORM MOP-SOFTMAX
        PERFORM VARYING FWD-J FROM 1 BY 1 UNTIL FWD-J > FWD-P
            MOVE MOP-OUT(FWD-J) TO SCORE-VAL(FWD-J)
        END-PERFORM
        *> ctx[p] = sum_j prob[j] * v[j]
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE 0 TO FWD-ACC
            PERFORM VARYING FWD-J FROM 1 BY 1 UNTIL FWD-J > FWD-P
                COMPUTE FWD-ACC = FWD-ACC
                    + SCORE-VAL(FWD-J) * V-VAL(FWD-L, FWD-J, FWD-D)
            END-PERFORM
            MOVE FWD-ACC TO C-VAL(FWD-P, FWD-D)
        END-PERFORM
    END-PERFORM

    *> Output projection Wo and the residual add.
    PERFORM VARYING FWD-P FROM FWD-P0 BY 1 UNTIL FWD-P > FWD-N
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE C-VAL(FWD-P, FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        MOVE HDR-DIM TO MOP-N-IN
        MOVE HDR-DIM TO MOP-N-OUT
        MOVE 'Y' TO MOP-USE-BIAS
        COMPUTE MOP-W-OFF = FWD-LOFF + WO-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + BO-REL
        PERFORM MOP-MATVEC
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO O-VAL(FWD-P, FWD-D)
            COMPUTE X-VAL(FWD-P, FWD-D) =
                X-VAL(FWD-P, FWD-D) + O-VAL(FWD-P, FWD-D)
        END-PERFORM
    END-PERFORM
    .

*> MLP block of layer FWD-L (offset FWD-LOFF):
*>   m = LN2(x); h = relu(W1 m + b1); f = W2 h + b2; x = x + f
FWD-MLP-BLOCK.
    PERFORM VARYING FWD-P FROM FWD-P0 BY 1 UNTIL FWD-P > FWD-N
        *> LayerNorm 2 -> m[p] (stored in A-ROW)
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE X-VAL(FWD-P, FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        MOVE HDR-DIM TO MOP-N-IN
        COMPUTE MOP-G-OFF = FWD-LOFF + LN2-G-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + LN2-B-REL
        PERFORM MOP-LAYERNORM
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO A-VAL(FWD-P, FWD-D)
            MOVE MOP-OUT(FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        *> W1: dim -> hidden_dim
        MOVE HDR-DIM TO MOP-N-IN
        MOVE HDR-HIDDEN-DIM TO MOP-N-OUT
        MOVE 'Y' TO MOP-USE-BIAS
        COMPUTE MOP-W-OFF = FWD-LOFF + W1-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + B1-REL
        PERFORM MOP-MATVEC
        *> ReLU
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-HIDDEN-DIM
            MOVE MOP-OUT(FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        MOVE HDR-HIDDEN-DIM TO MOP-N-IN
        PERFORM MOP-RELU
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-HIDDEN-DIM
            MOVE MOP-OUT(FWD-D) TO H-VAL(FWD-P, FWD-D)
            MOVE MOP-OUT(FWD-D) TO MOP-IN(FWD-D)
        END-PERFORM
        *> W2: hidden_dim -> dim, then the residual add
        MOVE HDR-HIDDEN-DIM TO MOP-N-IN
        MOVE HDR-DIM TO MOP-N-OUT
        MOVE 'Y' TO MOP-USE-BIAS
        COMPUTE MOP-W-OFF = FWD-LOFF + W2-REL
        COMPUTE MOP-B-OFF = FWD-LOFF + B2-REL
        PERFORM MOP-MATVEC
        PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
            MOVE MOP-OUT(FWD-D) TO O-VAL(FWD-P, FWD-D)
            COMPUTE X-VAL(FWD-P, FWD-D) =
                X-VAL(FWD-P, FWD-D) + O-VAL(FWD-P, FWD-D)
        END-PERFORM
    END-PERFORM
    .

*> Final LayerNorm on the last position, then logits = wte . z (tied, no bias).
FWD-FINAL.
    PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
        MOVE X-VAL(FWD-N, FWD-D) TO MOP-IN(FWD-D)
    END-PERFORM
    MOVE HDR-DIM TO MOP-N-IN
    MOVE OFF-LNF-G TO MOP-G-OFF
    MOVE OFF-LNF-B TO MOP-B-OFF
    PERFORM MOP-LAYERNORM
    PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-DIM
        MOVE MOP-OUT(FWD-D) TO Z-VAL(FWD-D)
        MOVE MOP-OUT(FWD-D) TO MOP-IN(FWD-D)
    END-PERFORM
    MOVE HDR-DIM TO MOP-N-IN
    MOVE HDR-VOCAB-SIZE TO MOP-N-OUT
    MOVE 'N' TO MOP-USE-BIAS
    MOVE OFF-WTE TO MOP-W-OFF
    PERFORM MOP-MATVEC
    PERFORM VARYING FWD-D FROM 1 BY 1 UNTIL FWD-D > HDR-VOCAB-SIZE
        MOVE MOP-OUT(FWD-D) TO LOGIT-VAL(FWD-D)
    END-PERFORM
    .
