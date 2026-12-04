*> mathops-pd.cpy : PROCEDURE DIVISION paragraphs for the math primitives.
*> COPY at the end of the PROCEDURE DIVISION (after the main logic's
*> STOP RUN / GOBACK). Requires mathops-ws.cpy and a PARAM-VAL COMP-2 table
*> in WORKING-STORAGE. See mathops-ws.cpy for the full calling convention,
*> including why no COMP-2 expression here uses the "-" operator.

*> MOP-OUT(o) = sum_i PARAM-VAL(W-OFF + (o-1)*N-IN + i) * MOP-IN(i) + b[o]
*> Rows are contiguous, so one running index walks the whole weight matrix.
MOP-MATVEC.
    MOVE MOP-W-OFF TO MOP-W-IDX
    PERFORM VARYING MOP-O FROM 1 BY 1 UNTIL MOP-O > MOP-N-OUT
        MOVE 0 TO MOP-ACC
        PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
            ADD 1 TO MOP-W-IDX
            COMPUTE MOP-ACC = MOP-ACC + PARAM-VAL(MOP-W-IDX) * MOP-IN(MOP-I)
        END-PERFORM
        IF MOP-USE-BIAS = 'Y'
            COMPUTE MOP-ACC = MOP-ACC + PARAM-VAL(MOP-B-OFF + MOP-O)
        END-IF
        MOVE MOP-ACC TO MOP-OUT(MOP-O)
    END-PERFORM
    .

*> Biased-variance LayerNorm over MOP-IN(1..N-IN), EPS 1e-5.
*> x - mean is computed as x + (mean * -1) to avoid the gcobol COMP-2 minus bug.
MOP-LAYERNORM.
    MOVE 0 TO MOP-SUM
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        COMPUTE MOP-SUM = MOP-SUM + MOP-IN(MOP-I)
    END-PERFORM
    COMPUTE MOP-MEAN = MOP-SUM / MOP-N-IN
    COMPUTE MOP-NEG-MEAN = MOP-MEAN * -1
    MOVE 0 TO MOP-VAR
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        COMPUTE MOP-DIFF = MOP-IN(MOP-I) + MOP-NEG-MEAN
        COMPUTE MOP-VAR = MOP-VAR + MOP-DIFF * MOP-DIFF
    END-PERFORM
    COMPUTE MOP-VAR = MOP-VAR / MOP-N-IN
    COMPUTE MOP-INV-STD = 1 / FUNCTION SQRT(MOP-VAR + MOP-EPS)
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        COMPUTE MOP-DIFF = MOP-IN(MOP-I) + MOP-NEG-MEAN
        COMPUTE MOP-OUT(MOP-I) =
            PARAM-VAL(MOP-G-OFF + MOP-I) * MOP-DIFF * MOP-INV-STD
            + PARAM-VAL(MOP-B-OFF + MOP-I)
    END-PERFORM
    .

*> Numerically stable softmax: subtract the max before FUNCTION EXP
*> (as x + (max * -1), see the gcobol note in mathops-ws.cpy).
MOP-SOFTMAX.
    MOVE MOP-IN(1) TO MOP-MAX
    PERFORM VARYING MOP-I FROM 2 BY 1 UNTIL MOP-I > MOP-N-IN
        IF MOP-IN(MOP-I) > MOP-MAX
            MOVE MOP-IN(MOP-I) TO MOP-MAX
        END-IF
    END-PERFORM
    COMPUTE MOP-NEG-MAX = MOP-MAX * -1
    MOVE 0 TO MOP-SUM
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        COMPUTE MOP-DIFF = MOP-IN(MOP-I) + MOP-NEG-MAX
        COMPUTE MOP-OUT(MOP-I) = FUNCTION EXP(MOP-DIFF)
        COMPUTE MOP-SUM = MOP-SUM + MOP-OUT(MOP-I)
    END-PERFORM
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        COMPUTE MOP-OUT(MOP-I) = MOP-OUT(MOP-I) / MOP-SUM
    END-PERFORM
    .

*> MOP-OUT(i) = max(MOP-IN(i), 0)
MOP-RELU.
    PERFORM VARYING MOP-I FROM 1 BY 1 UNTIL MOP-I > MOP-N-IN
        IF MOP-IN(MOP-I) > 0
            MOVE MOP-IN(MOP-I) TO MOP-OUT(MOP-I)
        ELSE
            MOVE 0 TO MOP-OUT(MOP-I)
        END-IF
    END-PERFORM
    .
