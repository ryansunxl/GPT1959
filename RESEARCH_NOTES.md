# Research Notes: GPT1959 Project

## Executive Summary

This document contains detailed research findings that inform the GPT1959 project implementation. Key findings: llama2.c provides an excellent blueprint for inference-only implementation, public domain Halloween content is readily available, and COBOL can handle neural network math with careful precision management.

---

## 1. llama2.c Architecture Analysis

**Source:** https://github.com/karpathy/llama2.c by Andrej Karpathy

### Overview
- Pure C implementation of Llama 2 inference
- ~700 lines of code in `run.c`
- Training in PyTorch, inference in C
- Supports models from 15M to 7B+ parameters

### Key Architectural Components

**1. Model Structure**
```c
typedef struct {
    int dim;           // transformer dimension
    int hidden_dim;    // for FFN (usually 4*dim)
    int n_layers;      // number of layers
    int n_heads;       // number of query heads
    int n_kv_heads;    // number of key/value heads (can be < n_heads)
    int vocab_size;    // vocabulary size
    int seq_len;       // max sequence length
} Config;
```

**Our Adaptation for COBOL:**
- Use single head (n_heads = 1)
- Simplified: n_kv_heads = n_heads
- Smaller dimensions: dim = 256
- Fewer layers: n_layers = 4

**2. Weight Storage**
```c
typedef struct {
    float* token_embedding_table;    // (vocab_size, dim)
    float* rms_att_weight;           // (layer, dim)
    float* wq, *wk, *wv, *wo;       // (layer, dim, dim)
    float* rms_ffn_weight;           // (layer, dim)
    float* w1, *w2, *w3;            // (layer, hidden_dim, dim)
    float* rms_final_weight;         // (dim,)
    float* wcls;                     // (vocab_size, dim)
} TransformerWeights;
```

**COBOL Equivalent:**
```cobol
01 MODEL-WEIGHTS.
   05 TOKEN-EMBEDDING.
      10 EMBED-ROW OCCURS 1000 TIMES.
         15 EMBED-VAL OCCURS 256 TIMES PIC S9(7)V9(4) COMP-3.
   05 LAYER-WEIGHTS OCCURS 4 TIMES.
      10 ATTN-WEIGHTS.
         15 WQ PIC ... 
         15 WK PIC ...
         15 WV PIC ...
         15 WO PIC ...
      10 FFN-WEIGHTS.
         15 W1 PIC ...
         15 W2 PIC ...
         15 W3 PIC ...
```

**3. Forward Pass Flow**
```
1. Token embedding lookup
2. For each layer:
   a. RMSNorm (attention norm)
   b. Self-attention (Q,K,V projections → attention → output projection)
   c. Residual connection
   d. RMSNorm (FFN norm)
   e. Feed-forward network (SwiGLU activation)
   f. Residual connection
3. Final RMSNorm
4. Classifier head → logits
5. Sample next token
```

### Binary Weight Format

**File Structure:**
```
[Config header: ints]
[Token embedding table: floats]
[Layer 0 weights: floats]
[Layer 1 weights: floats]
...
[Final weights: floats]
```

**Reading in C:**
```c
fread(&config, sizeof(Config), 1, file);
fread(weights->token_embedding_table, sizeof(float), 
      config.vocab_size * config.dim, file);
// ... continue reading sequentially
```

**COBOL Adaptation:**
- Sequential binary file reads
- Parse header for dimensions
- Read weight arrays in order
- Validate checksums

### Sampling Strategies

**Temperature Sampling:**
```c
for (int i = 0; i < vocab_size; i++) {
    logits[i] /= temperature;
}
softmax(logits, vocab_size);
float coin = random_f32();
int next = sample_mult(probabilities, vocab_size, coin);
```

**Top-P (Nucleus) Sampling:**
- Sort probabilities descending
- Keep tokens until cumulative prob >= p
- Renormalize and sample

**Our Implementation:**
- Start with temperature sampling
- Add top-k as enhancement if time permits

### Performance Insights

**Benchmark Results (from llama2.c):**
- 15M model on M1 MacBook: ~110 tokens/sec
- 42M model: ~80 tokens/sec (C with -O3)
- With OpenMP on 96 threads: higher throughput

**For COBOL:**
- Expect 10-100x slower than C
- Target: 0.2-1 tokens/sec (acceptable for demo)
- Optimize with gcobol -O3 flag

### Lessons for COBOL Implementation

1. **Simplicity wins**: Single-file, linear flow is understandable
2. **Binary I/O is key**: Text parsing would be nightmare in COBOL
3. **Pre-training is separate**: Focus COBOL on inference only
4. **Small models work**: 15M params can generate coherent text
5. **Layer-by-layer testing**: Compare outputs with Python at each step

---

## 2. COBOL Numerical Precision Research

### COBOL Data Types for Neural Networks

**Option 1: COMP-3 (Packed Decimal)**
```cobol
01 WEIGHT PIC S9(7)V9(4) COMP-3.
```
- **Pros:** Native COBOL, exact decimal representation
- **Cons:** Limited range, potential overflow
- **Range:** -9999999.9999 to +9999999.9999
- **Precision:** 4 decimal places

**Option 2: COMP-1 (Single Precision Float)**
```cobol
01 WEIGHT COMP-1.
```
- **Pros:** Standard IEEE 754 float, wider range
- **Cons:** Less COBOL-native, rounding errors
- **Range:** ~±1.4e-45 to ~±3.4e38
- **Precision:** ~7 decimal digits

**Option 3: COMP-2 (Double Precision Float)**
```cobol
01 WEIGHT COMP-2.
```
- **Pros:** High precision, wide range
- **Cons:** Memory intensive, slower in COBOL
- **Range:** ~±4.9e-324 to ~±1.8e308
- **Precision:** ~15 decimal digits

**Recommendation: COMP-3 with Scaling**

Strategy:
```cobol
* Store weights scaled by 10000
01 WEIGHT-SCALED PIC S9(7)V9(4) COMP-3.
* Actual value = WEIGHT-SCALED / 10000
```

**Advantages:**
- Exact arithmetic (no floating point errors)
- COBOL-native operations
- Predictable behavior
- Good for validation against Python

**Handling Overflow:**
```cobol
* Before multiplication:
IF ABS(A) * ABS(B) > 999999999999 THEN
    * Scale down temporarily
    COMPUTE TEMP-A = A / 100
    COMPUTE TEMP-B = B / 100
    COMPUTE RESULT = TEMP-A * TEMP-B
ELSE
    COMPUTE RESULT = A * B
END-IF
```

### Softmax Numerical Stability

**Problem:** exp(x) overflows for large x

**Solution (from llama2.c):**
```c
// find max value (for numerical stability)
float max_val = x[0];
for (int i = 1; i < size; i++) {
    if (x[i] > max_val) max_val = x[i];
}
// exp and sum
float sum = 0.0f;
for (int i = 0; i < size; i++) {
    x[i] = expf(x[i] - max_val);
    sum += x[i];
}
// normalize
for (int i = 0; i < size; i++) {
    x[i] /= sum;
}
```

**COBOL Implementation:**
```cobol
SOFTMAX SECTION.
    * Find maximum
    MOVE LOGITS(1) TO MAX-VAL.
    PERFORM VARYING I FROM 2 BY 1 UNTIL I > VOCAB-SIZE
        IF LOGITS(I) > MAX-VAL THEN
            MOVE LOGITS(I) TO MAX-VAL
        END-IF
    END-PERFORM.
    
    * Compute exp(x - max) and sum
    MOVE 0 TO SUM-EXP.
    PERFORM VARYING I FROM 1 BY 1 UNTIL I > VOCAB-SIZE
        COMPUTE TEMP = LOGITS(I) - MAX-VAL
        COMPUTE EXP-VAL(I) = FUNCTION EXP(TEMP)
        COMPUTE SUM-EXP = SUM-EXP + EXP-VAL(I)
    END-PERFORM.
    
    * Normalize
    PERFORM VARYING I FROM 1 BY 1 UNTIL I > VOCAB-SIZE
        COMPUTE PROBS(I) = EXP-VAL(I) / SUM-EXP
    END-PERFORM.
```

---

## 3. Public Domain Halloween Stories

### Sources Confirmed

**Project Gutenberg (www.gutenberg.org):**

1. **"The Legend of Sleepy Hollow" by Washington Irving**
   - eBook #41
   - ~86 KB (plain text)
   - Classic Halloween tale
   - Appropriate for all ages
   - Rich narrative style

2. **"The Tell-Tale Heart" by Edgar Allan Poe**
   - eBook #2147
   - ~4 KB (short story)
   - Gothic horror
   - Intense but not graphic
   - Excellent prose

3. **"The Fall of the House of Usher" by Poe**
   - eBook #932
   - ~23 KB
   - Atmospheric horror
   - Complex vocabulary
   - Great for training

4. **"Frankenstein" by Mary Shelley**
   - eBook #84
   - ~448 KB
   - Classic monster story
   - Suitable excerpts for children
   - Rich language

5. **"The Strange Case of Dr. Jekyll and Mr. Hyde"**
   - eBook #43
   - ~67 KB
   - Transformation theme
   - Halloween appropriate
   - Well-known story

### Corpus Statistics

**Estimated Total:**
- Combined size: ~600 KB text
- After preprocessing: ~400-500 KB
- Estimated tokens (word-level): ~75,000-100,000
- Unique words: ~8,000-12,000
- Target vocabulary (after filtering): 1,000-2,000

**Processing Strategy:**
1. Download plain text versions
2. Remove Project Gutenberg headers/footers
3. Clean formatting (excessive whitespace, special characters)
4. Split into sentences
5. Tokenize (word-level, lowercase)
6. Build vocabulary (most common words)
7. Create train/val splits (90/10)

### Children-Appropriate Filtering

**Content Guidelines:**
- Remove overly graphic descriptions
- Focus on atmospheric/suspenseful passages
- Include story beginnings and middles
- Emphasize Halloween themes: ghosts, darkness, mystery
- Filter out intense violence or adult themes

**Target Tone:**
- Spooky but not terrifying
- Suitable for ages 10+
- Focus on adventure and mystery
- Halloween party story vibes

---

## 4. Simplified Attention Mechanism

### Mathematical Foundation

**Full Multi-Head Attention:**
```
Q = X @ W_q  (query)
K = X @ W_k  (key)
V = X @ W_v  (value)

For each head h:
    Q_h, K_h, V_h = split(Q, K, V)
    Attention_h = softmax(Q_h @ K_h^T / sqrt(d_k)) @ V_h

Output = concat(Attention_1, ..., Attention_h) @ W_o
```

**Simplified Single-Head Attention:**
```
Q = X @ W_q
K = X @ W_k
V = X @ W_v

Attention = softmax(Q @ K^T / sqrt(d)) @ V
Output = Attention @ W_o
```

**Dimensions:**
- X: (seq_len, dim)
- W_q, W_k, W_v: (dim, dim)
- Q, K, V: (seq_len, dim)
- Attention scores: (seq_len, seq_len)
- Output: (seq_len, dim)

### COBOL Implementation Strategy

**Step 1: Linear Projections**
```cobol
* Q = X @ W_q (matrix-matrix multiply)
PERFORM VARYING I FROM 1 BY 1 UNTIL I > SEQ-LEN
    PERFORM VARYING J FROM 1 BY 1 UNTIL J > DIM
        COMPUTE Q(I, J) = 0
        PERFORM VARYING K FROM 1 BY 1 UNTIL K > DIM
            COMPUTE Q(I, J) = Q(I, J) + X(I, K) * WQ(K, J)
        END-PERFORM
    END-PERFORM
END-PERFORM
```

**Step 2: Attention Scores**
```cobol
* scores = Q @ K^T / sqrt(dim)
COMPUTE SCALE = FUNCTION SQRT(DIM).
PERFORM VARYING I FROM 1 BY 1 UNTIL I > SEQ-LEN
    PERFORM VARYING J FROM 1 BY 1 UNTIL J > SEQ-LEN
        COMPUTE SCORES(I, J) = 0
        PERFORM VARYING K FROM 1 BY 1 UNTIL K > DIM
            COMPUTE SCORES(I, J) = SCORES(I, J) + 
                Q(I, K) * K(J, K)  * Note: K transposed
        END-PERFORM
        COMPUTE SCORES(I, J) = SCORES(I, J) / SCALE
    END-PERFORM
END-PERFORM
```

**Step 3: Causal Masking**
```cobol
* Mask future positions (upper triangle)
PERFORM VARYING I FROM 1 BY 1 UNTIL I > SEQ-LEN
    PERFORM VARYING J FROM I + 1 BY 1 UNTIL J > SEQ-LEN
        MOVE -999999 TO SCORES(I, J)
    END-PERFORM
END-PERFORM
```

**Step 4: Softmax**
```cobol
* Apply softmax row-by-row
PERFORM VARYING I FROM 1 BY 1 UNTIL I > SEQ-LEN
    CALL 'SOFTMAX' USING SCORES(I, :) PROBS(I, :)
END-PERFORM
```

**Step 5: Apply to Values**
```cobol
* output = probs @ V
PERFORM VARYING I FROM 1 BY 1 UNTIL I > SEQ-LEN
    PERFORM VARYING J FROM 1 BY 1 UNTIL J > DIM
        COMPUTE OUTPUT(I, J) = 0
        PERFORM VARYING K FROM 1 BY 1 UNTIL K > SEQ-LEN
            COMPUTE OUTPUT(I, J) = OUTPUT(I, J) + 
                PROBS(I, K) * V(K, J)
        END-PERFORM
    END-PERFORM
END-PERFORM
```

### Optimization Opportunities

**1. Memory Reuse:**
- Reuse buffers for Q, K, V across layers
- Don't allocate new arrays each time

**2. Loop Order:**
- Optimize inner loop for cache locality
- Consider (i, k, j) order instead of (i, j, k)

**3. Early Exit:**
- For masked positions, skip computation

**4. Batch Processing:**
- Process multiple sequences if needed (future)

---

## 5. gcobol Compiler Research

**Source:** https://gcc.gnu.org/onlinedocs/gcobol/gcobol.html

### Key Features

**Compilation:**
```bash
gcobol -o program program.cob
```

**Optimization Flags:**
```bash
gcobol -O3 -march=native -o program program.cob
```
- `-O3`: Aggressive optimization
- `-march=native`: Use CPU-specific instructions
- `-ffast-math`: Faster floating point (use carefully)

**Debugging:**
```bash
gcobol -g -o program program.cob  # Include debug symbols
```

**Binary Output:**
```bash
gcobol -c program.cob  # Compile to object file
gcobol -o executable program.o  # Link
```

### Numeric Display Format

**From gcobol documentation:**
- COMP-1: 9 decimal digits displayed
- COMP-2: 17 decimal digits displayed
- Binary float values may show rounding

**Example:**
```cobol
01 COMP2VAR COMP-2.
MOVE 1.001 TO PICV999.
MOVE PICV999 TO COMP2VAR.
DISPLAY COMP2VAR.
* Output: 1.00099999999999989
```

**Implications:**
- Expect slight precision differences
- Use tolerance in comparisons
- Document expected precision

### Important Warnings

**Length Warnings:**
- Can be disabled with `-Wno-length-of`
- Check if data declarations exceed limits

**Level Warnings:**
- `-Wno-level-78` for 78-level items
- May be useful for constants

### Calling Conventions

**Calling C Functions from COBOL:**
```cobol
CALL "c_function" USING BY VALUE PARAM1 
                       BY REFERENCE PARAM2
    RETURNING RESULT.
```

**Note:** We're doing pure COBOL, but good to know for debugging

---

## 6. Interactive Storytelling Design

### Story Graph Structure

**Node-Based Design:**
```
Node {
    id: unique identifier
    text: generated story segment
    choices: [
        { text: "Option 1", next_node_id: 2 },
        { text: "Option 2", next_node_id: 3 }
    ]
}
```

**State Machine:**
```
START → NODE_1 → NODE_2 → NODE_5 → END
              ↘ NODE_3 → NODE_6 → END
                      ↘ NODE_4 → END
```

### COBOL Implementation

```cobol
01 STORY-GRAPH.
   05 NODES OCCURS 50 TIMES.
      10 NODE-ID           PIC 9(4).
      10 BASE-PROMPT       PIC X(500).
      10 NUM-CHOICES       PIC 9(1).
      10 CHOICES OCCURS 3 TIMES.
         15 CHOICE-TEXT    PIC X(100).
         15 NEXT-NODE      PIC 9(4).
         15 CONTEXT-KEY    PIC X(20).

01 GAME-STATE.
   05 CURRENT-NODE         PIC 9(4).
   05 HISTORY OCCURS 20 TIMES.
      10 NODE-VISITED      PIC 9(4).
      10 CHOICE-MADE       PIC 9(1).
   05 STORY-SO-FAR         PIC X(5000).
```

### Example Story Flow

**Opening:**
```
"On a dark Halloween night, you find yourself 
standing before an old mansion..."

Choices:
1. Enter through the front door
2. Investigate the strange sounds from the garden
3. Walk away (boring!)
```

**Branch 1 (Front Door):**
```
Generated: "You push open the creaking door. 
Inside, dust swirls in the moonlight..."

Choices:
1. Climb the grand staircase
2. Explore the ground floor
```

**Dynamic Generation:**
- Use choice text as prompt
- Append context from story history
- Generate 20-50 tokens
- Ensure coherence with previous segments

### Halloween Themes to Include

1. **Classic Horror:**
   - Haunted houses
   - Ghosts and spirits
   - Mysterious sounds

2. **Halloween Activities:**
   - Trick-or-treating
   - Costume parties
   - Jack-o'-lanterns

3. **Spooky Characters:**
   - Friendly ghosts
   - Mischievous witches
   - Black cats
   - Skeletons

4. **Atmosphere:**
   - Foggy nights
   - Creaking doors
   - Flickering candles
   - Shadows

---

## 7. Kiro Hooks Research

### Hook Types Available

**File Event Hooks:**
- `PostFileSave`: After saving a file
- `PostFileCreate`: After creating new file
- `PostFileDelete`: After deleting file

**Tool Event Hooks:**
- `PreToolUse`: Before tool execution (can block)
- `PostToolUse`: After tool execution

**Session Hooks:**
- `SessionStart`: When session begins
- `Stop`: When execution completes

**Prompt Hooks:**
- `UserPromptSubmit`: When user sends message

**Task Hooks:**
- `PreTaskExec`: Before task execution
- `PostTaskExec`: After task completion

### Hook Strategy for GPT1959

**1. Auto-Compile Hook (PostFileSave)**
```json
{
  "name": "Auto-compile COBOL",
  "trigger": "PostFileSave",
  "matcher": "\\.cob$",
  "action": {
    "type": "command",
    "command": "gcobol -O3 -o bin/$(basename $FILENAME .cob) $FILENAME"
  }
}
```

**2. Test Runner Hook (PostToolUse)**
```json
{
  "name": "Run tests after compile",
  "trigger": "PostToolUse",
  "matcher": "execute_pwsh",
  "action": {
    "type": "command",
    "command": "if [[ $COMMAND == *gcobol* ]]; then ./run_tests.sh; fi"
  }
}
```

**3. Data Processing Hook (PostFileCreate)**
```json
{
  "name": "Process new training data",
  "trigger": "PostFileCreate",
  "matcher": "data/raw/.*\\.txt$",
  "action": {
    "type": "command",
    "command": "python python/data_preparation.py"
  }
}
```

**4. Pre-Commit Hook**
```json
{
  "name": "Validate before commit",
  "trigger": "SessionStart",
  "action": {
    "type": "command",
    "command": "git diff --cached --name-only | xargs -I {} ./validate.sh {}"
  }
}
```

**Documentation Requirements:**
For each hook, document:
- Purpose and trigger
- When it fires
- What it does
- Time saved
- Workflow improvement

---

## 8. Performance Benchmarks

### Expected Performance (Estimates)

**Python (PyTorch) Training:**
- 15M model: ~10 min/epoch on GPU
- 50M model: ~30 min/epoch on GPU
- Target: 5-10 epochs for coherence

**COBOL Inference (Predicted):**
- Matrix multiply (100x100): ~10ms
- Attention layer (seq=32, dim=256): ~500ms
- Full forward pass: ~2-3 seconds
- Token generation: ~3-5 seconds/token

**Acceptable for Demo:**
- Generate 50 tokens: ~3 minutes (OK for recorded demo)
- Interactive play: User has time to read and choose

### Optimization Strategy

**Phase 1 (Get it working):**
- Focus on correctness
- Extensive logging
- No optimization

**Phase 2 (Make it fast):**
- Profile with gcobol
- Optimize inner loops
- Use compiler flags
- Consider precomputation

**Compiler Flags Progression:**
```bash
# Development
gcobol -g -o program program.cob

# Testing
gcobol -O2 -o program program.cob

# Production
gcobol -O3 -march=native -o program program.cob
```

---

## 9. Testing Strategy

### Unit Test Approach

**Test Each Component:**
1. Matrix operations
2. Softmax
3. Layer norm
4. Attention
5. FFN
6. Full forward pass

**Validation Method:**
```python
# Generate reference in Python
python test_reference.py --output=reference.txt

# Run COBOL test
./test_cobol > cobol_output.txt

# Compare
python compare.py reference.txt cobol_output.txt --tolerance=1e-4
```

### Integration Testing

**End-to-End:**
1. Load weights
2. Generate text with known seed
3. Compare with Python output
4. Must match exactly

**Interactive Story:**
1. Test all branches reachable
2. Verify choices affect outcome
3. No dead ends
4. Coherent story flow

---

## 10. Risk Mitigation

### Technical Risks and Mitigations

**Risk: COBOL too slow**
- Mitigation: Small model, optimized compilation, accept slower speed
- Contingency: Hybrid C/COBOL if absolutely necessary

**Risk: Numerical precision issues**
- Mitigation: Extensive testing, tolerance thresholds, COMP-3 with scaling
- Contingency: Use COMP-2 (double precision floats)

**Risk: gcobol doesn't work on Windows**
- Mitigation: Test early, have GnuCOBOL as backup
- Contingency: Use WSL or Linux VM

**Risk: Model doesn't generate coherent text**
- Mitigation: More training data, longer training, better prompts
- Contingency: Use bigram/trigram model, or pre-generated story pieces

---

## Conclusion

All research indicates the project is feasible:
- llama2.c provides excellent blueprint
- COBOL can handle required math operations
- Public domain content is plentiful
- gcobol is capable compiler
- Kiro hooks straightforward to implement

**Key Success Factors:**
1. Follow llama2.c architecture closely
2. Test incrementally at each layer
3. Start with smallest possible model
4. Use Python reference for validation
5. Document Kiro usage thoroughly

**Next Steps:**
1. Set up development environment
2. Implement basic COBOL math operations
3. Begin Python training pipeline
4. Proceed with task list from PROJECT_PLAN.md

---

**Document Version:** 1.0  
**Last Updated:** November 10, 2026  
**Status:** Research Complete, Ready for Implementation
