*> sampler-ws.cpy : WORKING-STORAGE for the Sampler and generation loop (SMP-).
*>
*> PLACEMENT: COPY after loader-ws.cpy, tokenizer-ws.cpy, mathops-ws.cpy and
*> forward-ws.cpy; COPY sampler-pd.cpy at the end of the PROCEDURE DIVISION
*> together with their -pd copybooks. The sampler uses LDR (header), TOK
*> (TOK-DECODE-ONE), MOP (MOP-SOFTMAX) and FWD (FWD-RUN).
*>
*> CONFIGURATION (caller-settable WS fields with defaults; design.md says the
*> PRNG is "seeded from configuration" without naming a source, so the caller,
*> e.g. story_runner, sets these before use):
*>   SMP-SEED         PRNG seed, default 1959 (the project's training seed).
*>                    Taken mod 2147483647; a result of 0 is replaced by 1
*>                    because 0 is a fixed point of the LCG.
*>   SMP-TEMPERATURE  default 0.8. > 0: divide logits, softmax, draw (Req 7.1).
*>                    <= 0: argmax, no PRNG draw consumed (Req 7.2).
*>   SMP-MAX-NEW      tokens per SMP-GENERATE call, default 20 (Req 7.4).
*>   SMP-WRAP-WIDTH   streamed output wraps before this column, default 80;
*>                    0 disables wrapping. SMP-COL is the current output
*>                    column; the caller sets it (0 at the start of a line)
*>                    and SMP-GENERATE keeps it up to date.
*>
*> PARAGRAPHS
*>   SMP-INIT-PRNG  in : SMP-SEED.  out: SMP-STATE. Call once per seed;
*>                  re-calling with the same seed restarts the sequence.
*>   SMP-NEXT-UNIFORM  advances SMP-STATE = (16807 * state) mod 2147483647
*>                  (Park-Miller MINSTD) and sets SMP-UNIFORM = state /
*>                  2147483647, which lies in (0, 1).
*>   SMP-SAMPLE     in : LOGIT-VAL(1..HDR-VOCAB-SIZE), SMP-TEMPERATURE,
*>                  SMP-STATE.  out: SMP-TOKEN (0-based token ID).
*>                  Temperature > 0: MOP-IN = logit / T, MOP-SOFTMAX, one
*>                  uniform draw u, pick the first ID whose cumulative
*>                  probability exceeds u (the last ID if rounding leaves the
*>                  total just below u). Temperature <= 0: first index of the
*>                  maximum logit (same tie rule as torch.argmax).
*>                  Overwrites MOP-IN / MOP-OUT / MOP-N-IN.
*>   SMP-GENERATE   in : FWD-TOKENS(1..FWD-N-TOKENS) = the prompt / context,
*>                  0-based IDs, at least 1 token (the caller fills FWD-TOKENS
*>                  directly, e.g. from TOK-IDS); SMP-MAX-NEW; SMP-TEMPERATURE;
*>                  SMP-STATE (PERFORM SMP-INIT-PRNG first); TOK-DEC-AT-START
*>                  ('Y' if nothing is printed yet on the line, so the first
*>                  word gets no leading space); SMP-COL.
*>                  For each new token: FWD-RUN (first token) or
*>                  FWD-RUN-NEXT (later tokens, KV cache), SMP-SAMPLE, append to
*>                  FWD-TOKENS, decode and DISPLAY ... WITH NO ADVANCING
*>                  (Req 7.4, 7.5). No newline is written at the end, so the
*>                  caller decides how to finish the line.
*>                  out: FWD-TOKENS / FWD-N-TOKENS = context plus the new
*>                       tokens (the caller reads the updated context here);
*>                       SMP-GEN-IDS(1..SMP-GEN-COUNT) = only the new tokens;
*>                       SMP-UNK-COUNT = how many new tokens were <unk>;
*>                       SMP-ELAPSED-HS = elapsed wall time in hundredths of
*>                       a second; SMP-AVG-SEC = average seconds per token.
*>                  If FWD-TOKENS is full (1024), the context is first cut to
*>                  its last HDR-SEQ-LEN - 1 tokens. This never changes the
*>                  logits, because FWD-RUN only reads the last seq_len tokens.
*>   SMP-SHOW-TIMING   DISPLAYs "[n tokens, s.sss s/token]" on its own line
*>                  (Req 7.7; shown for every config). SMP-GENERATE does not
*>                  call it, so the caller can end the text line first.
*>
*> TIMING uses FUNCTION CURRENT-DATE (resolution 1/100 s). The date part is
*> converted with FUNCTION INTEGER-OF-DATE, so crossing midnight is handled.
*> A change of the system clock or time zone during generation is not.
*>
*> <unk>: design.md does not say how to treat <unk> during sampling, so the
*> distribution is left unchanged and <unk> is displayed as the literal text
*> "<unk>", unless the caller sets TOK-UNK-SUBST = 'Y' (story_runner does),
*> which displays TOK-UNK-DISPLAY ("...") instead; the sampled ID and the
*> context are the same either way. SMP-UNK-COUNT lets callers report how
*> often it happens.
*>
*> GCOBOL 15.2: "-" is wrong on COMP-2 (see mathops-ws.cpy). No COMP-2
*> expression here uses it; the LCG and timing use integer COMP-5 fields.

*> Configuration (caller-settable).
01 SMP-SEED              PIC 9(18) COMP-5 VALUE 1959.
01 SMP-TEMPERATURE       COMP-2 VALUE 0.8.
01 SMP-MAX-NEW           PIC 9(9) COMP-5 VALUE 20.
01 SMP-WRAP-WIDTH        PIC 9(4) COMP-5 VALUE 80.
01 SMP-COL               PIC 9(4) COMP-5 VALUE 0.
*> 'Y' = never sample <unk> (its probability is removed and the rest
*> renormalised). Default 'N' keeps the gen_check parity with Python.
01 SMP-BAN-UNK           PIC X VALUE 'N'.

*> PRNG state and output.
01 SMP-STATE             PIC S9(18) COMP-5 VALUE 1.
01 SMP-UNIFORM           COMP-2.
01 SMP-MODULUS           PIC S9(18) COMP-5 VALUE 2147483647.
01 SMP-MULTIPLIER        PIC S9(18) COMP-5 VALUE 16807.

*> SMP-SAMPLE result.
01 SMP-TOKEN             PIC 9(9) COMP-5 VALUE 0.

*> SMP-GENERATE results.
01 SMP-GEN-COUNT         PIC 9(9) COMP-5 VALUE 0.
01 SMP-GEN-TABLE.
   05 SMP-GEN-IDS        PIC 9(9) COMP-5 OCCURS 1024 TIMES.
01 SMP-UNK-COUNT         PIC 9(9) COMP-5 VALUE 0.
01 SMP-ELAPSED-HS        PIC S9(18) COMP-5 VALUE 0.
01 SMP-AVG-SEC           PIC 9(6)V9(4) VALUE 0.

*> Internal scratch (do not rely on these from callers).
01 SMP-WORK.
   05 SMP-PRODUCT        PIC S9(18) COMP-5.
   05 SMP-I              PIC 9(9) COMP-5.
   05 SMP-K              PIC 9(9) COMP-5.
   05 SMP-KEEP           PIC 9(9) COMP-5.
   05 SMP-SHIFT          PIC 9(9) COMP-5.
   05 SMP-BEST           COMP-2.
   05 SMP-CUM            COMP-2.
   05 SMP-DONE           PIC X.
   05 SMP-NOW            PIC X(21).
   05 SMP-NOW-DATE       PIC 9(8).
   05 SMP-NOW-HH         PIC 99.
   05 SMP-NOW-MM         PIC 99.
   05 SMP-NOW-SS         PIC 99.
   05 SMP-NOW-CS         PIC 99.
   05 SMP-NOW-HS         PIC S9(18) COMP-5.
   05 SMP-START-HS       PIC S9(18) COMP-5.
   05 SMP-SHOW-NUM       PIC Z(8)9.
   05 SMP-SHOW-AVG       PIC Z(5)9.999.
