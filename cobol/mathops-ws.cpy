*> mathops-ws.cpy : WORKING-STORAGE for the shared math primitives (MOP-).
*> COPY this into WORKING-STORAGE; COPY mathops-pd.cpy (the paragraphs) at
*> the end of the PROCEDURE DIVISION.
*>
*> CALLING CONVENTION (all ops):
*>   - Input vector is MOP-IN(1..MOP-N-IN); output vector is MOP-OUT(1..n),
*>     where n = MOP-N-OUT for MOP-MATVEC and n = MOP-N-IN for the others.
*>     Callers copy an activation row (X-VAL, A-VAL, SCORE-VAL, ...) into
*>     MOP-IN, set the length/offset fields, PERFORM the op, then copy MOP-OUT
*>     where it belongs. No op modifies MOP-IN, so MOP-IN can be reused for
*>     several ops in a row (e.g. Q, K and V projections of one LN output).
*>   - Lengths: 1 <= MOP-N-IN, MOP-N-OUT <= 2000. Not checked at run time;
*>     the loader's Max_Limits validation guarantees this for model shapes.
*>   - Parameter offsets (MOP-W-OFF, MOP-B-OFF, MOP-G-OFF) are 0-based offsets
*>     into PARAM-VAL: element k (0-based) of a tensor at offset OFF is
*>     PARAM-VAL(OFF + k + 1), matching the design's "base + row*cols + col + 1".
*>     So a tensor that starts at PARAM-VAL(1) has offset 0.
*>   - PARAM-VAL (COMP-2 OCCURS n) is NOT defined here. The including program
*>     must define it (normally via loader-ws.cpy).
*>   - Callers set every input field an op lists before each PERFORM; ops do
*>     not reset them. MOP-USE-BIAS in particular stays as last set.
*>
*> OPS (PERFORM by name):
*>   MOP-MATVEC    MOP-OUT(o) = sum_i W[o,i] * MOP-IN(i) + b[o],  o = 1..N-OUT
*>                 inputs: MOP-N-IN (in_features), MOP-N-OUT (out_features),
*>                         MOP-W-OFF (weight, row-major (out, in) as nn.Linear),
*>                         MOP-B-OFF (bias, N-OUT values),
*>                         MOP-USE-BIAS ('Y' add bias, 'N' no bias; 'N' is for
*>                         the tied wte output projection, W-OFF = OFF-WTE,
*>                         N-OUT = vocab_size, N-IN = dim).
*>   MOP-LAYERNORM MOP-OUT = g * (x - mean) / sqrt(var + EPS) + b
*>                 biased variance (divide by n, not n-1), EPS = 1e-5.
*>                 inputs: MOP-N-IN, MOP-G-OFF (gain), MOP-B-OFF (bias).
*>   MOP-SOFTMAX   MOP-OUT = exp(x - max) / sum(exp(x - max)); input MOP-N-IN.
*>                 Subtracting the max keeps every exp argument <= 0, so it
*>                 never overflows. Temperature scaling is the caller's job.
*>   MOP-RELU      MOP-OUT(i) = max(MOP-IN(i), 0); input MOP-N-IN.
*>
*> GCOBOL 15.2 PITFALL: the binary minus operator gives wrong results when
*> COMP-2 operands are involved (COMPUTE E = M - N with M=1.5, N=3 yields 0;
*> SUBTRACT and unary minus are also wrong). These ops therefore never use
*> "-" on COMP-2 values: a - b is written as a + b * -1, which is correct.
*> Any code that calls these ops (forward, sampler, tests) must do the same.
*>
*> Capacity 2000 covers vocab_size (2000), hidden_dim (1024), dim (256)
*> and seq_len (128, attention scores).
01 MOP-WORK.
   05 MOP-IN        COMP-2 OCCURS 2000 TIMES.
   05 MOP-OUT       COMP-2 OCCURS 2000 TIMES.
   05 MOP-N-IN      PIC 9(9) COMP-5 VALUE 0.
   05 MOP-N-OUT     PIC 9(9) COMP-5 VALUE 0.
   05 MOP-W-OFF     PIC 9(9) COMP-5 VALUE 0.
   05 MOP-B-OFF     PIC 9(9) COMP-5 VALUE 0.
   05 MOP-G-OFF     PIC 9(9) COMP-5 VALUE 0.
   05 MOP-USE-BIAS  PIC X VALUE 'Y'.
*> Internal scratch (do not rely on these from callers).
   05 MOP-I         PIC 9(9) COMP-5.
   05 MOP-O         PIC 9(9) COMP-5.
   05 MOP-W-IDX     PIC 9(9) COMP-5.
   05 MOP-ACC       COMP-2.
   05 MOP-MEAN      COMP-2.
   05 MOP-NEG-MEAN  COMP-2.
   05 MOP-VAR       COMP-2.
   05 MOP-INV-STD   COMP-2.
   05 MOP-DIFF      COMP-2.
   05 MOP-MAX       COMP-2.
   05 MOP-NEG-MAX   COMP-2.
   05 MOP-SUM       COMP-2.
   05 MOP-EPS       COMP-2 VALUE 0.00001.
