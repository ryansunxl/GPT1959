# Learning Path: GPT & COBOL Mastery

## Overview
This guide provides a structured learning path for understanding GPT models and refreshing COBOL knowledge to successfully complete the GPT1959 project.

## Prerequisites
- Basic understanding of neural networks (nice to have, but we'll cover it)
- Programming experience (20 years ago COBOL counts!)
- Willingness to dive deep into both old and new technologies

---

## Part 1: Understanding GPT/Transformer Architecture

### Week 1: Transformer Fundamentals

#### Day 1-2: High-Level Understanding
**Watch (Priority 1):**
- Andrej Karpathy: "Let's build GPT: from scratch, in code, spelled out" (YouTube)
  - Link: https://www.youtube.com/watch?v=kCc8FmEb1nY
  - Duration: ~2.5 hours
  - Focus: Implementation details, not just theory

**Read:**
- "The Illustrated Transformer" by Jay Alammar
  - Link: https://jalammar.github.io/illustrated-transformer/
  - Visual explanations of attention mechanism
  - Easy to understand, comprehensive

**Goals:**
- Understand what attention mechanism does
- Grasp autoregressive generation concept
- Know the difference between encoder and decoder (we only need decoder)

#### Day 3-4: Deep Dive into llama2.c
**Study the Code:**
- Clone repository: https://github.com/karpathy/llama2.c
- Read `run.c` line by line (focus on inference, ~700 lines)
- Understand `train.py` structure
- Note how weights are exported/imported

**Key Files to Study:**
```
llama2.c/
├── run.c           # Pure C inference - THIS IS YOUR BLUEPRINT
├── train.py        # PyTorch training
├── export.py       # Weight serialization
└── tinystories.py  # Dataset handling
```

**Practice:**
- Download and run a tiny model
- Experiment with different temperatures
- Trace through one forward pass manually

**Goals:**
- Understand complete inference flow
- Know how weights are stored and loaded
- See how sampling works in practice

#### Day 5-7: Core Concepts Deep Dive

**Attention Mechanism:**
- Watch: "Attention is All You Need" paper explained (multiple YouTube options)
- Implement attention in Python (simple version):
  ```python
  def attention(Q, K, V):
      scores = Q @ K.T / sqrt(d_k)
      probs = softmax(scores)
      return probs @ V
  ```
- **Exercise:** Compute attention manually for a 3-token sequence

**Embeddings:**
- Understand token embeddings (lookup table)
- Learn positional encodings (absolute vs. RoPE)
- **Exercise:** Create embedding matrix and lookup tokens

**Layer Normalization:**
- Understand why normalization is needed
- Learn RMSNorm (simpler than LayerNorm)
- **Exercise:** Implement layer norm in Python

**Residual Connections:**
- Why: prevent vanishing gradients
- How: `output = input + transformation(input)`
- Simple but crucial for deep networks

**Autoregressive Generation:**
- Generate one token at a time
- Feed output back as input
- Causal masking prevents "cheating"
- **Exercise:** Implement greedy decoding

### Recommended Resources

**Videos:**
- Andrej Karpathy's "Neural Networks: Zero to Hero" series (especially makemore parts)
- 3Blue1Brown: "Attention in transformers, visually explained"
- StatQuest: "Transformer Neural Networks Explained"

**Reading:**
- "Attention is All You Need" paper (Vaswani et al., 2017) - just sections 3.1-3.3
- llama2.c README.md (excellent practical guide)
- "The Illustrated GPT-2" by Jay Alammar

**Practice Projects (Optional but Helpful):**
- Implement bigram model in Python
- Build simple character-level RNN
- Create tiny transformer (2 layers, small dimension)

---

## Part 2: COBOL Refresher

### Week 1-2: COBOL Syntax and Basics

#### Day 1-2: Structure and Syntax
**Review Materials:**
- "COBOL in 21 Days" - Days 1-5 (free online)
- gcobol documentation: https://gcc.gnu.org/onlinedocs/gcobol/gcobol.html

**Core Concepts to Review:**

**1. Division Structure:**
```cobol
IDENTIFICATION DIVISION.
PROGRAM-ID. EXAMPLE.

ENVIRONMENT DIVISION.
* File specifications

DATA DIVISION.
* Variable declarations

PROCEDURE DIVISION.
* Actual code
```

**2. Data Types:**
```cobol
01 SIMPLE-VAR        PIC 9(5).          * 5 digits
01 DECIMAL-VAR       PIC 9(3)V99.       * 3 digits, 2 decimal places
01 COMP3-VAR         PIC S9(7)V9(4) COMP-3.  * Packed decimal
01 STRING-VAR        PIC X(50).         * 50 characters
```

**3. Arrays (OCCURS):**
```cobol
01 MATRIX.
   05 ROW OCCURS 100 TIMES.
      10 COL OCCURS 100 TIMES PIC S9(7)V9(4) COMP-3.
```

**Practice Exercise:**
```cobol
* Create a 10x10 matrix and initialize all values to 1.0
```

#### Day 3-4: Loops and Control Flow

**PERFORM Statements:**
```cobol
* Simple loop
PERFORM 10 TIMES
    DISPLAY "Hello"
END-PERFORM.

* Loop with counter
PERFORM VARYING I FROM 1 BY 1 UNTIL I > 10
    DISPLAY "Iteration: " I
END-PERFORM.

* Nested loops (CRITICAL for matrix operations!)
PERFORM VARYING I FROM 1 BY 1 UNTIL I > ROWS
    PERFORM VARYING J FROM 1 BY 1 UNTIL J > COLS
        COMPUTE RESULT(I, J) = MATRIX-A(I, J) + MATRIX-B(I, J)
    END-PERFORM
END-PERFORM.
```

**IF Statements:**
```cobol
IF CONDITION-1
    PERFORM ACTION-1
ELSE IF CONDITION-2
    PERFORM ACTION-2
ELSE
    PERFORM ACTION-3
END-IF.
```

**EVALUATE (like switch/case):**
```cobol
EVALUATE USER-CHOICE
    WHEN 1
        PERFORM OPTION-ONE
    WHEN 2
        PERFORM OPTION-TWO
    WHEN OTHER
        DISPLAY "Invalid choice"
END-EVALUATE.
```

**Practice Exercise:**
```cobol
* Implement bubble sort on an array
```

#### Day 5-7: Advanced Topics

**1. File I/O:**
```cobol
* Sequential file
SELECT INPUT-FILE ASSIGN TO "data.txt"
    ORGANIZATION IS LINE SEQUENTIAL.

* Binary file (for weights!)
SELECT WEIGHT-FILE ASSIGN TO "weights.bin"
    ORGANIZATION IS SEQUENTIAL
    ACCESS MODE IS SEQUENTIAL.

PROCEDURE DIVISION.
    OPEN INPUT WEIGHT-FILE.
    READ WEIGHT-FILE INTO WEIGHT-BUFFER
        AT END MOVE 'Y' TO EOF-FLAG
    END-READ.
    CLOSE WEIGHT-FILE.
```

**2. Subprograms:**
```cobol
* Main program calls subprogram
CALL 'MATMUL' USING MATRIX-A MATRIX-B RESULT.

* Subprogram definition
IDENTIFICATION DIVISION.
PROGRAM-ID. MATMUL.

DATA DIVISION.
LINKAGE SECTION.
01 MATRIX-A.
   05 A-ROW OCCURS 100 TIMES.
      10 A-VAL OCCURS 100 TIMES PIC S9(7)V9(4) COMP-3.
01 MATRIX-B.
   * Similar structure
01 RESULT.
   * Similar structure

PROCEDURE DIVISION USING MATRIX-A MATRIX-B RESULT.
    * Matrix multiplication logic
    GOBACK.  * Return to caller
```

**3. Arithmetic Operations:**
```cobol
* COMPUTE statement (most flexible)
COMPUTE RESULT = (A + B) * C / D.

* Function calls
COMPUTE ROOT = FUNCTION SQRT(VALUE).
COMPUTE RANDOM-VAL = FUNCTION RANDOM.
COMPUTE MAX-VAL = FUNCTION MAX(A B C).
```

**Practice Exercises:**

**Exercise 1: Matrix Multiplication**
```cobol
* Implement C = A × B where A is MxN and B is NxP
* Result C should be MxP
* Test with known values
```

**Exercise 2: Dot Product**
```cobol
* Implement dot product of two vectors
* Result = sum(A[i] * B[i])
```

**Exercise 3: Softmax Function**
```cobol
* Implement softmax: exp(x[i]) / sum(exp(x[j]))
* Include numerical stability (subtract max first)
```

**Exercise 4: Binary File I/O**
```cobol
* Write floats to binary file
* Read them back and verify
```

### COBOL Resources

**Online Resources:**
- GnuCOBOL Programmer's Guide (free PDF)
- gcobol manual: https://gcc.gnu.org/onlinedocs/gcobol/gcobol.html
- TutorialsPoint COBOL guide
- COBOL Programming Course by Robert Britton

**Books:**
- "COBOL for the 21st Century" by Nancy Stern
- "Murach's Mainframe COBOL"
- "Beginning COBOL for Programmers" by Michael Coughlan

**Practice Platforms:**
- Local gcobol installation
- GnuCOBOL (if gcobol doesn't work)
- Mainframe access (if available)

---

## Part 3: Integrating Knowledge

### Week 2-3: Neural Networks in COBOL

**Goal:** Implement basic neural network operations in COBOL before starting the full GPT project.

#### Day 1-3: Simple Perceptron
```cobol
* Implement single-layer perceptron
* Input → Weights → Sum → Activation → Output
* Test with XOR problem
```

**What You'll Learn:**
- Matrix-vector multiplication in COBOL
- Activation functions (sigmoid, ReLU)
- Numerical precision handling
- Debugging COBOL calculations

#### Day 4-7: Multi-Layer Network
```cobol
* Implement 2-layer network
* Forward pass only (no training)
* Test with pre-computed weights
```

**What You'll Learn:**
- Chaining operations
- Intermediate result storage
- Performance considerations
- COBOL subprogram organization

### Week 3-4: Preparation for GPT Project

#### Checklist Before Starting

**GPT Understanding:**
- ☐ Can explain attention mechanism to someone
- ☐ Understand autoregressive generation
- ☐ Know what embeddings are
- ☐ Understand layer normalization purpose
- ☐ Can trace through llama2.c forward pass

**COBOL Skills:**
- ☐ Can write matrix multiplication in COBOL
- ☐ Comfortable with OCCURS clauses
- ☐ Know how to do binary file I/O
- ☐ Can use COMP-3 for fixed-point arithmetic
- ☐ Understand subprogram structure

**Tools:**
- ☐ gcobol installed and working
- ☐ Can compile and run simple COBOL program
- ☐ Python environment set up
- ☐ PyTorch installed

---

## Suggested 2-Week Intensive Plan

### Week 1: Fundamentals
- **Mon-Wed**: GPT architecture (videos + reading)
- **Thu-Fri**: llama2.c deep dive
- **Sat-Sun**: COBOL syntax refresher

### Week 2: Practice
- **Mon-Tue**: Implement attention in Python
- **Wed-Thu**: Matrix operations in COBOL
- **Fri**: Neural network in COBOL (simple)
- **Sat-Sun**: Review and prep for project start

---

## Quick Reference Guides

### GPT Architecture Cheat Sheet
```
Input: sequence of token IDs
↓
Token Embedding + Position Embedding
↓
[Transformer Block] × N layers
│ ├─ Layer Norm
│ ├─ Multi-Head Attention (we'll use single-head)
│ ├─ Residual Connection
│ ├─ Layer Norm
│ ├─ Feed-Forward Network (2-layer MLP)
│ └─ Residual Connection
↓
Layer Norm
↓
Output Projection (to vocabulary)
↓
Softmax + Sampling
↓
Output: next token ID
```

### COBOL Matrix Operations Template
```cobol
IDENTIFICATION DIVISION.
PROGRAM-ID. MATMUL.

DATA DIVISION.
WORKING-STORAGE SECTION.
01 ROWS           PIC 9(4) VALUE 100.
01 COLS           PIC 9(4) VALUE 100.
01 I              PIC 9(4).
01 J              PIC 9(4).
01 K              PIC 9(4).
01 SUM            PIC S9(7)V9(4) COMP-3.

LINKAGE SECTION.
01 MATRIX-A.
   05 A-ROW OCCURS 100 TIMES.
      10 A-VAL OCCURS 100 TIMES PIC S9(7)V9(4) COMP-3.
01 MATRIX-B.
   05 B-ROW OCCURS 100 TIMES.
      10 B-VAL OCCURS 100 TIMES PIC S9(7)V9(4) COMP-3.
01 RESULT.
   05 R-ROW OCCURS 100 TIMES.
      10 R-VAL OCCURS 100 TIMES PIC S9(7)V9(4) COMP-3.

PROCEDURE DIVISION USING MATRIX-A MATRIX-B RESULT.
    PERFORM VARYING I FROM 1 BY 1 UNTIL I > ROWS
        PERFORM VARYING J FROM 1 BY 1 UNTIL J > COLS
            COMPUTE SUM = 0
            PERFORM VARYING K FROM 1 BY 1 UNTIL K > COLS
                COMPUTE SUM = SUM + A-VAL(I, K) * B-VAL(K, J)
            END-PERFORM
            COMPUTE R-VAL(I, J) = SUM
        END-PERFORM
    END-PERFORM.
    GOBACK.
```

---

## Additional Tips

### For Understanding GPT:
- **Don't skip the basics**: Understand attention before trying to understand transformers
- **Implement small versions**: A 2-layer transformer with 64-dim embeddings teaches you everything
- **Use visualization**: Draw attention matrices, plot embeddings
- **Read code, don't just watch**: llama2.c is gold, read every line

### For COBOL:
- **Practice with real data**: Don't just learn syntax, implement algorithms
- **Think in terms of procedures**: COBOL is procedural, embrace it
- **Test incrementally**: Write small programs, test each operation
- **Use DISPLAY liberally**: Print intermediate values while debugging

### For This Project:
- **Start small**: Get one transformer block working before building the full model
- **Compare constantly**: Python reference implementation is your ground truth
- **Document as you go**: Future you will thank present you
- **Ask for help**: COBOL + GPT is unusual, but both communities are helpful

---

## When You're Ready

Once you've completed this learning path:
1. Review PROJECT_PLAN.md for the full implementation strategy
2. Start with Task 1: Environment Setup
3. Keep this guide handy as reference
4. Build something amazing! 🎃

Good luck with your COBOL GPT resurrection! 👻
