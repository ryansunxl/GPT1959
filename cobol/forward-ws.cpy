*> forward-ws.cpy : WORKING-STORAGE for the Forward_Pass (FWD-).
*> COPY this into WORKING-STORAGE after loader-ws.cpy and mathops-ws.cpy;
*> COPY forward-pd.cpy at the end of the PROCEDURE DIVISION (together with
*> mathops-pd.cpy and loader-pd.cpy).
*>
*> INTERFACE (for parity_test, sampler, story_runner):
*>   1. PERFORM LDR-LOAD first (fills PARAM-VAL, WS-HEADER, WS-OFFSETS).
*>   2. Fill FWD-TOKENS(1..FWD-N-TOKENS) with 0-based token IDs, oldest
*>      first, and set FWD-N-TOKENS (1..1024). Every ID must be in
*>      0..HDR-VOCAB-SIZE-1; FWD-RUN stops with an error otherwise.
*>   3. PERFORM FWD-RUN.
*>   4. Read the next-token logits for the LAST position from
*>      LOGIT-VAL(1..HDR-VOCAB-SIZE); LOGIT-VAL(t + 1) is the logit of
*>      token ID t.
*>   If FWD-N-TOKENS > HDR-SEQ-LEN, only the last HDR-SEQ-LEN tokens are
*>   used (Req 6.7); FWD-N then holds the number of positions actually run.
*>   FWD-TOKENS is never modified.
*>
*> KV CACHE (incremental decoding):
*>   Every FWD-RUN / FWD-RUN-NEXT keeps the keys and values of each layer
*>   in K-VAL(l, p, d) / V-VAL(l, p, d) and records which positions they
*>   cover (FWD-CACHE-N positions, starting after token FWD-CACHE-BASE).
*>   PERFORM FWD-RUN-NEXT instead of FWD-RUN after appending exactly one
*>   token to FWD-TOKENS, with FWD-TOKENS(1..FWD-N-TOKENS - 1) unchanged
*>   since the previous run. It then computes only the newest position and
*>   reads earlier keys and values from the cache. It uses the same
*>   operations in the same order as FWD-RUN, so the logits are identical.
*>   If the cache does not line up (first call, window slid past seq_len,
*>   FWD-CACHE-N reset to 0) it falls back to a full run. A caller that
*>   changes earlier tokens must use FWD-RUN or MOVE 0 TO FWD-CACHE-N.
*>
*> The activation buffers below are sized to Max_Limits (seq_len 128,
*> dim 256, hidden_dim 1024, vocab_size 2000) and reused for every layer;
*> all loops run only to Config_Header bounds. Subscripts are 1-based:
*> X-VAL(p, d) is position p-1, feature d-1.

*> Caller-filled input token sequence (0-based IDs).
01 FWD-INPUT.
   05 FWD-N-TOKENS       PIC 9(9) COMP-5 VALUE 0.
   05 FWD-TOKENS         PIC 9(9) COMP-5 OCCURS 1024 TIMES.

01 WS-ACT.
*> residual stream x[p]
   05 X-ROW   OCCURS 128 TIMES.
      10 X-VAL   COMP-2 OCCURS 256 TIMES.
*> LayerNorm output: a[p] before attention, reused as m[p] before the MLP
   05 A-ROW   OCCURS 128 TIMES.
      10 A-VAL   COMP-2 OCCURS 256 TIMES.
*> query vectors
   05 Q-ROW   OCCURS 128 TIMES.
      10 Q-VAL   COMP-2 OCCURS 256 TIMES.
*> key and value vectors per layer (n_layers <= 4); this is the KV cache
   05 K-LAYER OCCURS 4 TIMES.
      10 K-ROW   OCCURS 128 TIMES.
         15 K-VAL   COMP-2 OCCURS 256 TIMES.
   05 V-LAYER OCCURS 4 TIMES.
      10 V-ROW   OCCURS 128 TIMES.
         15 V-VAL   COMP-2 OCCURS 256 TIMES.
*> attention context ctx[p]
   05 C-ROW   OCCURS 128 TIMES.
      10 C-VAL   COMP-2 OCCURS 256 TIMES.
*> Wo output o[p], reused as the MLP output f[p]
   05 O-ROW   OCCURS 128 TIMES.
      10 O-VAL   COMP-2 OCCURS 256 TIMES.
*> MLP hidden layer h[p] (after ReLU)
   05 H-ROW   OCCURS 128 TIMES.
      10 H-VAL   COMP-2 OCCURS 1024 TIMES.
*> attention probabilities for the current query position
   05 SCORE-VAL  COMP-2 OCCURS 128 TIMES.
*> final LayerNorm output of the last position
   05 Z-VAL      COMP-2 OCCURS 256 TIMES.
*> next-token logits of the last position (the FWD-RUN result)
   05 LOGIT-VAL  COMP-2 OCCURS 2000 TIMES.
*> scratch for softmax / sampling (used by the sampler, not by FWD-RUN)
   05 WORK-VEC   COMP-2 OCCURS 2000 TIMES.

*> Internal scratch (do not rely on these from callers, except FWD-N).
01 FWD-WORK.
   05 FWD-N              PIC 9(9) COMP-5.
   05 FWD-BASE           PIC 9(9) COMP-5.
   05 FWD-P              PIC 9(9) COMP-5.
   05 FWD-J              PIC 9(9) COMP-5.
   05 FWD-D              PIC 9(9) COMP-5.
   05 FWD-L              PIC 9(9) COMP-5.
   05 FWD-TOK            PIC 9(9) COMP-5.
   05 FWD-LOFF           PIC 9(9) COMP-5.
   05 FWD-IDX            PIC 9(9) COMP-5.
   05 FWD-IDX2           PIC 9(9) COMP-5.
   05 FWD-SCALE          COMP-2.
   05 FWD-ACC            COMP-2.
   05 FWD-PROB           COMP-2.
   05 FWD-SHOW-NUM       PIC Z(8)9.
*> first position to compute (1 = full run, FWD-N = newest only)
   05 FWD-P0             PIC 9(9) COMP-5.

*> KV cache state: positions 1..FWD-CACHE-N hold valid keys and values
*> for the window that starts after token FWD-CACHE-BASE.
01 FWD-CACHE.
   05 FWD-CACHE-N        PIC 9(9) COMP-5 VALUE 0.
   05 FWD-CACHE-BASE     PIC 9(9) COMP-5 VALUE 0.
