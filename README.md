# GPT1959 🎃👻

## COBOL Halloween Story Generator
*Kiroween 2026 - Resurrection Category*

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Kiroween 2026](https://img.shields.io/badge/Kiroween-2026-orange)](https://kiroween.devpost.com/)

> "Bringing COBOL back from the dead with the power of modern AI"

---

## Project Status: Planning Phase

This repository contains the planning and documentation for GPT1959, a project that implements a modern GPT-style language model entirely in COBOL for the Kiroween 2026 hackathon.

## What is GPT1959?

GPT1959 resurrects legacy COBOL (first appeared in 1959) by bringing it into the modern AI era. We're building a working GPT model that:
- ✨ Generates Halloween-themed stories
- 🎮 Provides interactive choice-based storytelling
- 🧙 Trained on classic public domain Halloween tales
- 💀 Implemented entirely in COBOL (compiled with gcobol)
- 🤖 Demonstrates transformer attention mechanisms in vintage tech

## Why?

**For the Kiroween "Resurrection" Theme:**
- Bringing "dead" COBOL back to life with cutting-edge AI
- Proving old languages can do new tricks
- Educational: Understanding both GPT and COBOL fundamentals
- Impressive: Neural networks in a 65-year-old language!

## Architecture Overview

```
┌─────────────────────────────────────────────────────┐
│                   GPT1959 SYSTEM                    │
├─────────────────────────────────────────────────────┤
│                                                     │
│  TRAINING (Python/PyTorch)    INFERENCE (COBOL)   │
│  ─────────────────────────    ─────────────────   │
│  📚 Halloween Stories     →   🎃 Load Weights     │
│  🧠 Train GPT Model       →   💭 Forward Pass     │
│  💾 Export Weights        →   🎲 Sample Tokens    │
│                                🎭 Interactive      │
│                                   Story            │
└─────────────────────────────────────────────────────┘
```

### Model Specifications
- **Architecture:** Simplified GPT (single-head attention)
- **Size:** 15-50M parameters
- **Embedding Dimension:** 256
- **Layers:** 4 transformer blocks
- **Vocabulary:** 500-2000 tokens (word-level)
- **Training Data:** Public domain Halloween stories
- **Compiler:** gcobol (GCC COBOL front-end)

## Project Documentation

This repository currently contains comprehensive planning documents:

- **[PROJECT_PLAN.md](PROJECT_PLAN.md)** - Complete implementation plan with 14 detailed tasks
- **[REQUIREMENTS.md](REQUIREMENTS.md)** - Requirements gathering and analysis
- **[LEARNING_PATH.md](LEARNING_PATH.md)** - Curated resources for learning GPT and COBOL
- **[RESEARCH_NOTES.md](RESEARCH_NOTES.md)** - Technical research and findings

## Quick Start (Coming Soon)

```bash
# Clone the repository
git clone https://github.com/yourusername/GPT1959.git
cd GPT1959

# Install dependencies
# (Instructions will be added during implementation)

# Run the interactive story
# (Coming soon)
```

## Learning Path

New to GPT models or rusty on COBOL? Check out our [LEARNING_PATH.md](LEARNING_PATH.md) for:
- 📺 Video tutorials on transformer architecture
- 📖 COBOL refresher materials
- 🛠️ Practice exercises for matrix operations
- 📚 Curated reading list

## Development Roadmap

### Phase 1: Setup & Basics (Week 1)
- [ ] Environment setup with gcobol
- [ ] Project structure and Kiro hooks
- [ ] Data collection and preprocessing
- [ ] COBOL data structures and file I/O
- [ ] Core math operations in COBOL

### Phase 2: Core Model (Week 2)
- [ ] Python training pipeline
- [ ] COBOL embedding layer
- [ ] COBOL attention mechanism
- [ ] COBOL feed-forward network
- [ ] Transformer block integration

### Phase 3: Interactive Story (Week 3)
- [ ] Output layer and sampling
- [ ] Interactive storytelling engine
- [ ] Training mode implementation
- [ ] Story branching logic

### Phase 4: Polish & Submit (Week 4)
- [ ] Integration and testing
- [ ] Demo video creation
- [ ] Kiro documentation
- [ ] Hackathon submission

## Technology Stack

**Training:**
- Python 3.8+
- PyTorch
- NumPy
- Project Gutenberg API

**Inference:**
- COBOL (gcobol compiler)
- Pure COBOL implementation
- Binary file I/O

**Development Tools:**
- Kiro IDE (with comprehensive hooks)
- Git/GitHub
- Windows environment

**Inspiration:**
- [llama2.c](https://github.com/karpathy/llama2.c) by Andrej Karpathy

## Kiro Integration

This project extensively uses Kiro features:

### Hooks Implemented
- 🔧 Auto-compile on save
- ✅ Automated testing
- 📊 Training monitoring
- 📦 Data processing pipeline
- 🚀 Quick demo launcher

See [.kiro/hooks/](.kiro/hooks/) for detailed hook configurations.

## Contributing

This is a hackathon project with a tight timeline. Contributions welcome after the initial submission!

## License

MIT License - See [LICENSE](LICENSE) file for details.

## Hackathon Information

- **Event:** Kiroween 2026
- **Category:** Resurrection
- **Deadline:** December 4, 2026 at 2:00 PM PST
- **Website:** https://kiroween.devpost.com/

## Acknowledgments

- Andrej Karpathy for llama2.c inspiration
- Project Gutenberg for public domain stories
- Kiro team for an amazing development environment
- The COBOL community keeping the flame alive

## Contact

*Contact information will be added upon implementation*

---

*Built with 💀 for Kiroween 2026*

**Status:** 📋 Planning Phase  
**Last Updated:** November 10, 2026
