# COBOL GPT: Halloween Story Generator - Implementation Plan

## Project Overview
Build a modern GPT-style language model implemented entirely in COBOL for the Kiroween 2026 "Resurrection" category. The model will be trained on public domain Halloween children's stories and provide an interactive storytelling experience where users make choices that guide the narrative.

## Problem Statement
This project resurrects legacy COBOL by bringing it into the modern AI era while demonstrating deep understanding of both transformer architectures and vintage programming languages. We're targeting the "Resurrection" category: bringing dead technology (COBOL) back to life with modern AI concepts (GPT).

## Requirements Summary

### Functional Requirements
- Word-level GPT with simplified attention mechanism
- Train on public domain Halloween stories (Legend of Sleepy Hollow, etc.)
- Interactive choice-based storytelling (user selects from 2-3 options)
- Both training and inference modes (pre-trained for demo, training mode available)
- Pure COBOL implementation compiled with gcobol (GCC COBOL front-end)

### Hackathon Requirements (Kiroween 2026)
- Public GitHub repository with `.kiro` directory visible (NOT in .gitignore)
- Open source license (must be visible in repo About section)
- Comprehensive Kiro hooks for automation (compile, test, data processing, training monitoring)
- Working demo with URL
- Demo video under 3 minutes
- Write-up explaining Kiro usage (specs, hooks, steering)
- Submission deadline: December 4, 2026 at 2:00 PM PST

### Learning Goals
- Understand GPT model architecture from first principles
- Re-learn COBOL fundamentals (20-year gap)
- Gain experience with transformer attention mechanisms

## Background Research

### 1. llama2.c Architecture (Primary Inspiration)
From Andrej Karpathy's llama2.c project (https://github.com/karpathy/llama2.c):

**Key Insights:**
- Simple, minimal implementation: ~700 lines in C for inference
- Training approach: Train in high-level language (Python/PyTorch), export weights for C inference
- TinyStories dataset approach: Small domain = strong performance with tiny models
- Our adaptation: Small Halloween domain = coherent spooky stories with <50M params

**Architecture Components to Adapt:**
- Token embeddings
- Positional embeddings (RoPE - Rotary Position Embedding, or simplified absolute positions)
- Transformer blocks with attention + FFN (Feed-Forward Network)
- Layer normalization (RMSNorm)
- Output projection to vocabulary
- Temperature-based sampling

**Training Strategy:**
- Train in Python/PyTorch (familiar, fast iteration)
- Export weights to binary format
- Load weights in COBOL for inference
- Target model size: 15M-50M parameters (similar to llama2.c's TinyStories models)

### 2. COBOL Implementation Strategy

**Compiler: gcobol (GCC COBOL Front-end)**
- Documentation: https://gcc.gnu.org/onlinedocs/gcobol/gcobol.html
- Native compilation through GCC (not transpiling to C like GnuCOBOL)
- True resurrection: bringing COBOL into modern GCC ecosystem

**Matrix Operations in COBOL:**
- Use `OCCURS` clauses for multi-dimensional arrays
- Nested `PERFORM VARYING` loops for matrix multiplication
- Fixed-point arithmetic (`COMP-3` packed decimal) for reasonable precision
- Scaling factors to avoid overflow (multiply by 10000, store as integers)

**File I/O:**
- Sequential files for training data
- Indexed files for vocabulary lookup
- Binary files for model weights (efficient storage)

**Memory Management:**
- Working-Storage for model parameters
- Linkage Section if we need to break into smaller programs
- COBOL subprograms for modularity

**Numerical Precision Strategy:**
- Use `COMP-3` (packed decimal) for weights: good precision, COBOL-native
- Scale factors: multiply by 10000, store as integers, divide for computation
- Careful overflow management in matrix multiplications
- Compare outputs with Python reference at each layer

### 3. Public Domain Halloween Stories

**Available Sources:**
- "The Legend of Sleepy Hollow" by Washington Irving (Project Gutenberg #41)
- "The Tell-Tale Heart" by Edgar Allan Poe
- Classic Ghost Stories - Various authors on Project Gutenberg
- Halloween poetry and folklore - Public domain collections

**Target Corpus:**
- ~100-500KB of text for small model training
- Focus on children-appropriate Halloween content
- Mix of narrative styles for diverse generation

### 4. Simplified Attention Mechanism

**Implementation Approach:**
Instead of full multi-head attention, implement:
- **Single-head attention** (simpler math, still demonstrates the concept)
- **Query, Key, Value projections** (linear transformations)
- **Scaled dot-product attention**: Attention(Q,K,V) = softmax(QK^T/√d)V
- **Causal masking** (prevent looking at future tokens)

This is mathematically equivalent to GPT but computationally simpler for COBOL.

## Proposed Solution

### Architecture: Minimal GPT in COBOL

```
Model Components:
1. Tokenizer (word-level, ~500-2000 vocab size)
2. Embedding Layer (token + position)
3. N Transformer Blocks (start with N=4)
   - Simplified single-head attention
   - Feed-forward network (2-layer MLP)
   - Layer normalization
4. Output projection (to vocabulary logits)
5. Sampling (temperature-based, top-k)
```

**Target Model Size:**
- Embedding dimension: 256
- Number of layers: 4
- Vocabulary size: 500-2000 tokens
- Total parameters: ~15-50M

### Two-Phase Development Approach

**Phase 1: Training (Python)**
- Download and prepare Halloween stories
- Train tiny GPT model (parameters: dim=256, layers=4, vocab=1000)
- Export weights to COBOL-readable binary format
- Generate test outputs for validation

**Phase 2: Inference (COBOL)**
- Load pre-trained weights from binary files
- Implement forward pass in pure COBOL
- Interactive storytelling interface
- Choice-based branching logic

### Kiro Hooks Strategy (Key for Hackathon Scoring)

**Comprehensive Automation:**
1. **Pre-commit hook**: Compile COBOL, run syntax checks
2. **On-save hook**: Auto-compile changed `.cob` files
3. **Test hook**: Run unit tests after compilation
4. **Data pipeline hook**: Auto-process new training data
5. **Training monitor hook**: Track metrics during training
6. **Demo hook**: Quick launch of interactive storytelling

**Documentation Required:**
- Detailed explanation of each hook's purpose
- How hooks improved development workflow
- Examples of automation in action

## Technical Specifications

### Performance Expectations
- Target: < 5 seconds per token generation for 50M parameter model
- Compilation with `-O3` optimization via gcobol
- Pure COBOL will be slower than C, but educational value is priority

### Debugging Strategy
- Compare COBOL outputs with Python reference at each layer
- Tolerance thresholds: within 1e-4 for floating-point comparisons
- Extensive logging during development
- Unit tests at each component level

### File Structure (Final)
```
GPT1959/
├── .kiro/
│   ├── hooks/
│   │   ├── on-save-cobol.sh
│   │   ├── pre-commit.sh
│   │   ├── process-data.sh
│   │   ├── monitor-training.sh
│   │   ├── run-tests.sh
│   │   └── quick-demo.sh
│   └── steering/
│       └── cobol-expert.md
├── cobol/
│   ├── MAIN.cob
│   ├── EMBEDDING.cob
│   ├── ATTENTION.cob
│   ├── FFN.cob
│   ├── TRANSFORMER-BLOCK.cob
│   ├── GENERATE.cob
│   ├── STORY-ENGINE.cob
│   ├── MATH-OPS.cob
│   ├── LOAD-WEIGHTS.cob
│   └── TRAIN.cob
├── python/
│   ├── train_gpt.py
│   ├── export_weights.py
│   ├── data_preparation.py
│   └── test_reference.py
├── tests/
│   ├── TEST-MATH.cob
│   ├── TEST-EMBEDDING.cob
│   ├── TEST-ATTENTION.cob
│   ├── TEST-FFN.cob
│   ├── TEST-TRANSFORMER.cob
│   └── TEST-GENERATION.cob
├── data/
│   ├── raw/
│   │   └── halloween_stories.txt
│   ├── processed/
│   │   ├── train.txt
│   │   └── val.txt
│   ├── vocab.txt
│   └── vocab.bin
├── weights/
│   ├── checkpoint_0001.bin
│   ├── checkpoint_0002.bin
│   └── final_model.bin
├── docs/
│   ├── PROJECT_PLAN.md (this file)
│   ├── REQUIREMENTS.md
│   ├── LEARNING_PATH.md
│   ├── RESEARCH_NOTES.md
│   ├── KIRO_USAGE.md
│   └── ARCHITECTURE.md
├── README.md
├── LICENSE
├── .gitignore
└── Makefile (or build.sh)
```

## Success Criteria

### Minimum Viable Product (MVP)
- ☐ COBOL model loads pre-trained weights
- ☐ Generates coherent Halloween-themed text
- ☐ Interactive story with at least 3 choice points
- ☐ Kiro hooks demonstrate automation
- ☐ Complete documentation
- ☐ Demo video under 3 minutes

### Stretch Goals
- ☐ Training mode in COBOL (even if simplified)
- ☐ Multiple model checkpoints with comparison
- ☐ Web interface (COBOL CGI? 😈)
- ☐ Blog post for bonus prize
- ☐ Social media post for blitz prize

## Timeline Estimate
- Week 1: Tasks 1-6 (setup, data, COBOL basics)
- Week 2: Tasks 7-10 (core model implementation)
- Week 3: Tasks 11-12 (interactive storytelling)
- Week 4: Tasks 13-14 (polish and submission)

**Total:** ~4 weeks for complete implementation

---

## Next Steps

See TASKS.md for detailed task breakdown and implementation guide.
See LEARNING_PATH.md for curated resources and study plan.
See REQUIREMENTS.md for complete requirements gathering notes.
