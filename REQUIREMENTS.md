# Requirements Gathering: GPT1959 Project

## Project Context
**Hackathon:** Kiroween 2026  
**Category:** Resurrection - Bring dead technology back to life  
**Theme:** Halloween  
**Deadline:** December 4, 2026 at 2:00 PM PST  

## Requirements Gathered Through Discussion

### User Goals (Priority: Balanced)
1. **Win hackathon** - Demonstrate impressive technical achievement
2. **Learning experience** - Deep understanding of GPT internals
3. **Strong Kiro integration** - Showcase automation and workflow improvements

### Technical Decisions

#### Implementation Scope
**Question:** What scope of GPT functionality?  
**Answer:** Word-level with simplified attention  
- Character-level too simple
- Full multi-head attention too complex for COBOL
- Single-head attention demonstrates concept while remaining manageable

#### Model Size and Training
**Question:** Target for model size?  
**Answer:** Balanced approach
- Small enough to train quickly (~15-50M parameters)
- Large enough to generate coherent text
- Inspired by llama2.c TinyStories models
- Target: dim=256, layers=4, vocab=500-2000

#### Training Data
**Question:** What training data to use?  
**Answer:** Public domain Halloween stories
- "The Legend of Sleepy Hollow" by Washington Irving
- "The Tell-Tale Heart" by Edgar Allan Poe
- Other classic ghost stories from Project Gutenberg
- Focus on children-appropriate content
- Target corpus: 100-500KB

#### Demo Format
**Question:** What should demo showcase?  
**Answer:** Interactive storytelling
- User makes choices at story decision points
- Model generates continuation based on choices
- 2-3 options presented at each choice point
- More engaging than simple text generation

#### Technical Architecture
**Question:** Where should components run?  
**Answer:** Pure COBOL
- Everything in COBOL (training inference, even if simpler training mode)
- Maximizes "Resurrection" theme impact
- More challenging but more impressive
- Training can be done in Python, weights exported

#### COBOL Compiler
**Question:** Which COBOL compiler?  
**Answer:** gcobol (GCC COBOL front-end)
- Native compilation through GCC
- Not transpiling to C like GnuCOBOL
- True integration with modern GCC toolchain
- Fits "Resurrection" theme perfectly
- Documentation: https://gcc.gnu.org/onlinedocs/gcobol/gcobol.html

#### Training Approach
**Question:** How to handle training?  
**Answer:** Both modes
- Pre-trained model for fast demo
- Training mode available for exploration
- Python for actual training (practical)
- COBOL can load different checkpoints

#### Kiro Integration Strategy
**Question:** How to maximize Kiro scoring?  
**Answer:** Comprehensive hooks for automation
- Auto-compile COBOL on file save
- Auto-run tests after compilation
- Auto-process new training data
- Monitor training progress
- Quick-launch demo mode
- Pre-commit validation

#### Interactive Mechanics
**Question:** How should users interact?  
**Answer:** Choice-based branching
- Present 2-3 written options
- User selects via number/letter
- Story continues based on choice
- Simpler than free-form prompts
- More game-like, engaging for demo

#### Project Completion Criteria
**Question:** What defines "done"?  
**Answer:** Interactive demo works
- Working text generation is baseline
- Interactive story experience is core
- Training demonstration optional but nice
- Full package needed for strong submission

### User Background

**GPT Experience:**
- New to GPT models
- Understands concepts but hasn't implemented from scratch
- Wants to learn transformer architecture deeply

**COBOL Experience:**
- Worked with COBOL 20 years ago
- Syntax mostly forgotten
- Needs refresher on fundamentals
- Comfortable with programming concepts

**Learning Needs:**
- GPT architecture fundamentals
- Transformer attention mechanism
- COBOL syntax and idioms
- Matrix operations in COBOL
- Binary file I/O in COBOL

### Inspiration and References

**Primary Inspiration:**
- llama2.c by Andrej Karpathy
- https://github.com/karpathy/llama2.c
- Simple, minimal C implementation
- ~700 lines for inference
- Train in PyTorch, export to C
- Perfect blueprint for COBOL adaptation

**Key Takeaways from llama2.c:**
- Separation of training (Python) and inference (C/COBOL)
- Binary weight format for efficiency
- Simple single-file implementation possible
- TinyStories approach: small domain → good results

## Hackathon-Specific Requirements

### Kiroween 2026 Rules Summary

**Category: Resurrection**
- Bring favorite dead technology back to life
- Reimagine obsolete tech with today's innovations
- Solving tomorrow's problems with yesterday's tools

**Required Submissions:**
1. **GitHub Repository (Public)**
   - All source code
   - Open source license (visible in About section)
   - `.kiro` directory at root (NOT in .gitignore!)
   - Complete setup instructions

2. **Working Demo**
   - Accessible URL or detailed video
   - Login credentials if needed (in submission form)

3. **Demo Video**
   - Under 3 minutes (hard limit)
   - Show project working end-to-end
   - Upload to YouTube (public)
   - No copyrighted music/content

4. **Kiro Usage Write-up**
   - How Kiro was used in development
   - Specific features leveraged (hooks, specs, steering, etc.)
   - Impact on development workflow
   - Before/after comparisons

5. **Text Description**
   - Features and functionality
   - Problem solved
   - Technical approach

### Judging Criteria

**1. Potential Impact (Most Important)**
- Solves real problem for real audience?
- Is solution useful, intuitive, accessible?
- Would someone actually use this?

**2. Technological Implementation**
- Thorough and skillful use of Kiro?
- Thoughtful AI development strategy?
- Variety of Kiro tools used impactfully?
- Deep understanding of Kiro features?

**3. Design**
- Complete, coherent product experience?
- Intuitive, polished, intentional design?
- Not just technical proof of concept?

**4. Innovation/Idea**
- Creative and novel concept?
- Differs from existing solutions?
- Unusual tech combination?

**5. Presentation**
- Video demonstrates project clearly?
- Pitch communicates problem/solution/audience?
- Easy to follow?
- Creative and memorable?

### Prizes

**Category Prize: Best Resurrection**
- $5,000 USD

**Overall Prizes:**
- 1st Place: $30,000
- 2nd Place: $20,000
- 3rd Place: $10,000

**Bonus Prizes (can win multiple):**
- Best Startup Project: $10,000
- Best Ghost of Kiroween Past: $2,000
- Best Kiro Crew App: $1,000
- Best Student Project (per category): $1,500 each
- Best Demo: $1,000
- Social Blitz Prize: 3-month Kiro Pro+ (5 winners)
- Bonus Blog Prize: 2,000 Kiro credits (100 winners)

## Technical Requirements

### Functional Requirements

**Core Features:**
1. **Model Loading**
   - Load pre-trained weights from binary files
   - Support multiple checkpoints
   - Validate weights on load

2. **Text Generation**
   - Autoregressive token generation
   - Temperature-based sampling
   - Configurable max length
   - Optional top-k/top-p sampling

3. **Interactive Storytelling**
   - Present story context
   - Show 2-3 choices
   - Accept user input
   - Generate continuation
   - Track story state
   - Multiple endings

4. **Training Mode (Optional)**
   - Load new checkpoints
   - Compare model versions
   - Run evaluation metrics
   - Display training progress

**Mathematical Operations:**
- Matrix-vector multiplication
- Dot product
- Softmax (with numerical stability)
- Layer normalization
- Element-wise operations
- Activation functions (ReLU/GELU)

**Data Structures:**
- Token embeddings (vocab_size × dim)
- Position embeddings (max_seq_len × dim)
- Attention weights (layers × dim × dim)
- FFN weights (layers × dim × 4*dim × dim)
- Output projection (dim × vocab_size)

### Non-Functional Requirements

**Performance:**
- < 5 seconds per token generation (target)
- Acceptable for interactive demo
- Optimize with compiler flags (-O3)

**Reliability:**
- Graceful error handling
- Input validation
- No crashes on invalid input
- Clear error messages

**Usability:**
- Clear prompts and instructions
- Formatted output
- Progress indicators
- Easy to navigate

**Maintainability:**
- Modular code structure
- Comprehensive comments
- Unit tests for components
- Documentation

**Portability:**
- Works on Windows (primary development)
- Can be compiled on other platforms
- Minimal dependencies

### Constraints

**Must Have:**
- Pure COBOL implementation (no C extensions)
- gcobol compiler compatible
- Public domain training data only
- Runs on Windows environment
- Complete in ~4 weeks

**Nice to Have:**
- Cross-platform support
- Web interface
- Multiple story branches
- Training in COBOL
- Visualization tools

**Out of Scope:**
- Multi-head attention (too complex)
- Large models (>100M params)
- Real-time training
- Distributed inference
- GPU acceleration

## Risk Assessment

### Technical Risks

**High Risk:**
- COBOL numerical precision for neural networks
  - Mitigation: Use COMP-3, careful scaling, extensive testing
- Matrix operations performance in COBOL
  - Mitigation: Optimize compiler flags, small model size
- gcobol compiler bugs or limitations
  - Mitigation: Spike risky features (binary I/O, COMP-2 math) early and stay within gcobol's supported features

**Medium Risk:**
- Model quality with small training data
  - Mitigation: Small domain (Halloween stories), fine-tuning
- COBOL file I/O for large weight files
  - Mitigation: Binary format, chunking if needed
- Time estimate too optimistic
  - Mitigation: MVP focus, stretch goals clearly marked

**Low Risk:**
- Public domain story availability
  - Many sources confirmed via Project Gutenberg
- Kiro hooks functionality
  - Well-documented, straightforward implementation

### Schedule Risks

**Critical Path:**
1. Environment setup → 2. COBOL math operations → 3. Model components → 4. Integration

**Buffers:**
- Week 1: Extra time for gcobol setup issues
- Week 2-3: Core implementation (tight)
- Week 4: Polish and documentation (flexible)

**Contingency Plans:**
- If full GPT too complex: Simplify to bigram/trigram model
- If COBOL too slow: Hybrid approach (critical path in C)
- If time runs short: Focus on MVP, cut stretch goals

## Success Metrics

### Development Milestones
- ☐ Week 1: Environment working, simple COBOL program compiles
- ☐ Week 2: Python model trained, COBOL loads weights
- ☐ Week 3: COBOL generates text, interactive story works
- ☐ Week 4: Demo ready, documentation complete

### Quality Metrics
- COBOL output matches Python reference (within 1e-4)
- All unit tests pass
- No crashes during demo
- Demo video under 3 minutes
- Code coverage > 80% for core functions

### Hackathon Metrics
- All required materials submitted
- Demo is impressive and memorable
- Kiro usage well-documented
- Strong "Resurrection" theme execution
- Professional presentation

## Stakeholders

**Primary User:** Hackathon judges  
**Secondary Users:** Other developers interested in COBOL/AI  
**Audience:** Kiroween participants, AI community, COBOL enthusiasts  

## Assumptions

1. gcobol is available and works on Windows
2. Public domain Halloween stories are sufficient for training
3. Small model (15-50M params) can generate coherent text
4. COBOL can handle required numerical precision
5. 4 weeks is sufficient for MVP implementation
6. Kiro hooks can be set up without major issues

## Dependencies

**External:**
- gcobol compiler
- Python/PyTorch (for training)
- Project Gutenberg (for data)
- Kiro IDE (for hooks and automation)

**Internal:**
- Learning GPT architecture (prerequisite)
- Refreshing COBOL syntax (prerequisite)
- Implementing math operations (critical path)

## Appendices

### Appendix A: Requirements Traceability

| Requirement | Source | Priority | Status |
|-------------|--------|----------|--------|
| Word-level GPT | User discussion | Must have | Planned |
| Simplified attention | User discussion | Must have | Planned |
| Public domain data | User discussion | Must have | Planned |
| Interactive storytelling | User discussion | Must have | Planned |
| Pure COBOL | User discussion | Must have | Planned |
| gcobol compiler | User discussion | Must have | Planned |
| Both training modes | User discussion | Nice to have | Planned |
| Kiro hooks | Hackathon rules | Must have | Planned |
| Demo video | Hackathon rules | Must have | Planned |
| Open source | Hackathon rules | Must have | Planned |

### Appendix B: Key Decisions Log

| Date | Decision | Rationale |
|------|----------|-----------|
| Nov 10, 2026 | Use word-level tokens | Balance between simplicity and authenticity |
| Nov 10, 2026 | Single-head attention | Manageable in COBOL, still demonstrates concept |
| Nov 10, 2026 | Pure COBOL implementation | Maximizes "Resurrection" theme impact |
| Nov 10, 2026 | gcobol compiler | Native GCC integration, true resurrection |
| Nov 10, 2026 | Interactive storytelling | More engaging demo than simple generation |
| Nov 10, 2026 | Comprehensive Kiro hooks | Critical for hackathon scoring |
| Nov 10, 2026 | Both training modes | Shows versatility, not just inference |

### Appendix C: Future Enhancements (Post-Hackathon)

- Multi-head attention implementation
- Larger model support
- Web interface (COBOL CGI)
- Real-time training in COBOL
- More story branches
- Save/load game functionality
- Character persistence across stories
- Multiple story worlds
- Voice narration
- ASCII art illustrations

---

**Document Version:** 1.0  
**Last Updated:** November 10, 2026  
**Status:** Approved for Implementation
