# Requirements Document

## Introduction

GPT1959 is a word-level GPT language model for the Kiroween 2026 hackathon (Resurrection category, deadline December 4, 2026, 2:00 PM PST). A Python/PyTorch pipeline prepares public domain Halloween stories from Project Gutenberg, trains a small GPT-2 style model, and exports its weights to a binary file. A pure COBOL program (gcobol in the Ubuntu-26.04 WSL distribution) loads the weights, runs the forward pass in COMP-2 double precision, samples tokens with temperature, and drives an interactive choice-based Halloween story defined by a hand-authored story graph.

Delivery is staged. Stage 1 (Tiny_Config) is the must-have MVP and must work end to end. Stage 2 (Small_Config) is a follow-up that must be reachable by changing configuration only, with no rewrite of COBOL logic. Kiro hooks automate compilation, testing, data processing, training monitoring, and demo launch.

Out of scope: multi-head attention, training in COBOL, GPU acceleration, and any web UI.

## Glossary

- **Data_Pipeline**: Python scripts that download, clean, and tokenize the training corpus and build the vocabulary.
- **Corpus**: The cleaned concatenated text of public domain Halloween stories used for training.
- **Vocab_File**: A text file listing every vocabulary word with its integer token ID, produced by the Data_Pipeline and read by the COBOL_Engine.
- **Unknown_Token**: The reserved vocabulary entry `<unk>` that represents any word not present in the Vocab_File.
- **Trainer**: The Python/PyTorch program that defines and trains the GPT_Model.
- **GPT_Model**: The GPT-2 style decoder with token embeddings, learned absolute position embeddings, pre-attention and pre-MLP LayerNorm, single-head causal self-attention, a ReLU MLP with residual connections, a final LayerNorm, and an output projection to vocabulary logits.
- **Model_Config**: The set of hyperparameters: embedding dimension (dim), number of layers (n_layers), vocabulary size (vocab_size), context length (seq_len), and MLP hidden size (hidden_dim).
- **Tiny_Config**: The Stage 1 Model_Config with dim between 32 and 64, n_layers of 1 or 2, vocab_size between 200 and 999, and seq_len between 32 and 64.
- **Small_Config**: The Stage 2 Model_Config with dim of 256, n_layers of 4, vocab_size between 500 and 2000, and seq_len up to 128.
- **Max_Limits**: The fixed COBOL array capacities: dim 256, n_layers 4, vocab_size 2000, seq_len 128, and hidden_dim 1024.
- **Exporter**: The Python program that writes a trained GPT_Model to a Weights_File and writes a Reference_File.
- **Weights_File**: The binary file containing a Config_Header followed by all GPT_Model parameters as little-endian IEEE 754 64-bit floating point values in a documented fixed order.
- **Config_Header**: The leading section of the Weights_File holding a magic identifier, a format version number, and the Model_Config values.
- **Reference_File**: A file produced by the Exporter containing a fixed test token sequence and the Python-computed output logits for that sequence.
- **COBOL_Engine**: The pure COBOL inference program, consisting of the Loader, Tokenizer, Forward_Pass, and Sampler.
- **Loader**: The COBOL_Engine component that reads and validates the Config_Header and loads parameters from the Weights_File into COMP-2 arrays.
- **Tokenizer**: The COBOL_Engine component that converts text to token IDs and token IDs to text using the Vocab_File.
- **Forward_Pass**: The COBOL_Engine component that computes next-token logits for a token sequence using the GPT_Model math in COMP-2 arithmetic.
- **Sampler**: The COBOL_Engine component that selects the next token from logits using temperature sampling and a seeded pseudo-random number generator.
- **Story_Graph_File**: A hand-authored data file defining story nodes, the opening text of each node, 2 or 3 choices per non-ending node with the target node of each choice, and ending nodes.
- **Story_Runner**: The COBOL program that loads the Story_Graph_File, presents nodes and choices, accepts user selections, builds prompts, and displays generated continuations.
- **Prompt**: The token sequence given to the COBOL_Engine, built from recent story context plus the text of the chosen option.
- **Parity_Test**: The automated test that runs the Forward_Pass on the Reference_File token sequence and compares the logits with the Reference_File logits.
- **Build_Scripts**: Bash scripts that run inside the Ubuntu-26.04 WSL distribution to compile and run the COBOL programs with gcobol. The repository lives in that distribution's Linux filesystem.
- **Kiro_Hooks**: Hook definitions stored in the `.kiro/hooks/` directory of the repository.

## Requirements

### Requirement 1: Training data preparation

**User Story:** As a developer, I want a repeatable data pipeline over public domain Halloween stories, so that I can produce a clean corpus and vocabulary for training.

#### Acceptance Criteria

1. THE Data_Pipeline SHALL obtain source texts only from Project Gutenberg works that are in the public domain.
2. WHEN the Data_Pipeline processes a Project Gutenberg text, THE Data_Pipeline SHALL remove the Project Gutenberg license header and footer from the text.
3. THE Data_Pipeline SHALL record the title, author, and source URL of every text included in the Corpus in a sources manifest file.
4. WHEN the Data_Pipeline tokenizes the Corpus, THE Data_Pipeline SHALL lowercase all words and emit each punctuation mark as a separate token.
5. WHEN the Data_Pipeline builds the vocabulary, THE Data_Pipeline SHALL keep the most frequent words up to the vocab_size of the selected Model_Config, including the Unknown_Token.
6. WHEN the Data_Pipeline builds the vocabulary, THE Data_Pipeline SHALL write the Vocab_File with one word and its token ID per line.
7. WHEN the Data_Pipeline encodes the Corpus, THE Data_Pipeline SHALL map every word absent from the Vocab_File to the Unknown_Token.
8. WHEN the Data_Pipeline completes, THE Data_Pipeline SHALL report the Corpus size in bytes, the total token count, the vocabulary size, and the percentage of tokens mapped to the Unknown_Token.
9. WHEN the Data_Pipeline tokenizes text, THE Data_Pipeline SHALL first scan the UTF-8 bytes left to right and replace E2 80 98 and E2 80 99 with `'`, E2 80 9C and E2 80 9D with `"`, E2 80 93 and E2 80 94 with `-`, and E2 80 A6 with `...`, then lowercase only ASCII A–Z, and treat every other byte that is not an ASCII letter, digit, or supported punctuation mark as a separator.
10. WHEN the Data_Pipeline builds the vocabulary, THE Data_Pipeline SHALL assign the Unknown_Token ID 0, order IDs 1 to vocab_size-1 by descending token frequency with ties broken by ascending ASCII order, and exclude every token longer than 32 characters.

### Requirement 2: Model definition and training

**User Story:** As a developer new to GPT internals, I want a simple, readable GPT-2 style model in PyTorch, so that I can train it and reproduce the same math in COBOL.

#### Acceptance Criteria

1. THE Trainer SHALL implement the GPT_Model architecture as defined in the Glossary.
2. THE Trainer SHALL read the Model_Config from a configuration file, with one configuration file for the Tiny_Config and one for the Small_Config.
3. IF a Model_Config value exceeds the corresponding Max_Limits value, THEN THE Trainer SHALL stop before training and report which value exceeds the limit.
4. WHILE training is running, THE Trainer SHALL write the step number, training loss, and validation loss to a training log file at a configurable step interval.
5. WHEN training completes, THE Trainer SHALL save a PyTorch checkpoint of the GPT_Model.
6. WHEN the Trainer runs with the Tiny_Config on a CPU, THE Trainer SHALL complete training within 30 minutes.
7. THE Trainer SHALL include comments that explain the purpose of each GPT_Model layer for a reader new to transformers.

### Requirement 3: Weight export

**User Story:** As a developer, I want trained weights exported to a self-describing binary file, so that COBOL can load any supported configuration without code changes.

#### Acceptance Criteria

1. WHEN the Exporter receives a PyTorch checkpoint, THE Exporter SHALL write a Weights_File that begins with the Config_Header.
2. THE Exporter SHALL write the Config_Header fields as fixed-width little-endian integers in a documented order: magic identifier, format version, dim, n_layers, vocab_size, seq_len, hidden_dim.
3. THE Exporter SHALL write every GPT_Model parameter after the Config_Header as a little-endian IEEE 754 64-bit floating point value, in the parameter order and row-major layout documented in the format specification.
4. THE Exporter SHALL produce a format specification document that lists the byte offset rule, shape, and order of every parameter tensor.
5. WHEN the Exporter writes a Weights_File, THE Exporter SHALL also write a Reference_File containing a fixed token sequence of at least 8 tokens and the corresponding last-position logits computed by the PyTorch GPT_Model in 64-bit floating point.
6. WHEN the Exporter finishes, THE Exporter SHALL read the Weights_File back and confirm that every parameter value equals the checkpoint value.

### Requirement 4: COBOL weight loading

**User Story:** As a developer, I want COBOL to load and validate the weights file, so that inference starts from a known-good model.

#### Acceptance Criteria

1. THE Loader SHALL store all GPT_Model parameters and activations as COMP-2 values.
2. THE Loader SHALL declare all parameter and activation arrays with capacities equal to the Max_Limits.
3. WHEN the Loader opens a Weights_File, THE Loader SHALL read the Config_Header before reading any parameter.
4. IF the Config_Header magic identifier or format version does not match the expected values, THEN THE Loader SHALL display an error message naming the mismatched field and stop.
5. IF any Config_Header value exceeds the corresponding Max_Limits value, THEN THE Loader SHALL display an error message naming the field, the value read, and the limit, and stop.
6. IF the Weights_File ends before all parameters indicated by the Config_Header have been read, THEN THE Loader SHALL display an error message stating the expected and actual parameter counts and stop.
7. WHEN the Loader finishes, THE Loader SHALL display the Model_Config values and the total parameter count.
8. THE COBOL_Engine SHALL use the Config_Header values as loop bounds for every computation, so that switching from the Tiny_Config to the Small_Config requires only a different Weights_File and Vocab_File.

### Requirement 5: COBOL tokenization

**User Story:** As a player, I want my story text turned into tokens and generated tokens turned back into words, so that the model can read and write prose.

#### Acceptance Criteria

1. WHEN the COBOL_Engine starts, THE Tokenizer SHALL load the Vocab_File into a word table.
2. IF the number of Vocab_File entries differs from the Config_Header vocab_size, THEN THE Tokenizer SHALL display an error message stating both counts and stop.
3. WHEN the Tokenizer encodes text, THE Tokenizer SHALL apply the same lowercasing and punctuation splitting rules as the Data_Pipeline.
4. WHEN the Tokenizer encodes a word absent from the word table, THE Tokenizer SHALL emit the Unknown_Token ID.
5. WHEN the Tokenizer decodes token IDs, THE Tokenizer SHALL join words with single spaces and attach punctuation tokens to the preceding word without a space.
6. FOR ALL text composed only of vocabulary words and supported punctuation, THE Tokenizer SHALL produce the same token IDs as the Data_Pipeline encoder.

### Requirement 6: COBOL forward pass

**User Story:** As a developer, I want the COBOL forward pass to match the Python model, so that I can trust the COBOL output is a real GPT.

#### Acceptance Criteria

1. WHEN the Forward_Pass receives a token sequence of length 1 to seq_len, THE Forward_Pass SHALL compute logits for the next token over all vocab_size entries.
2. THE Forward_Pass SHALL compute token embedding plus position embedding, then for each layer LayerNorm, single-head causal self-attention, residual add, LayerNorm, ReLU MLP, and residual add, then final LayerNorm and output projection, matching the Trainer math.
3. THE Forward_Pass SHALL compute softmax by subtracting the maximum score before exponentiation.
4. THE Forward_Pass SHALL apply the causal mask so that each position attends only to itself and earlier positions.
5. WHEN the Parity_Test runs, THE Parity_Test SHALL pass only if every COBOL logit differs from the corresponding Reference_File logit by at most 1e-4 in absolute value.
6. WHEN the Parity_Test completes, THE Parity_Test SHALL report the maximum absolute difference and the token index where the maximum occurs.
7. IF a token sequence longer than seq_len is supplied, THEN THE Forward_Pass SHALL use only the most recent seq_len tokens.
8. THE COBOL_Engine SHALL provide unit tests for matrix-vector multiplication, LayerNorm, softmax, and ReLU, each compared against Python-computed expected values within 1e-4.

### Requirement 7: Sampling and text generation

**User Story:** As a player, I want the model to generate varied story text, so that each playthrough feels alive.

#### Acceptance Criteria

1. WHEN the Sampler receives logits and a temperature greater than 0, THE Sampler SHALL divide the logits by the temperature, apply softmax, and draw one token from the resulting distribution.
2. WHEN the Sampler receives a temperature of 0, THE Sampler SHALL select the token with the highest logit.
3. WHERE a random seed is configured, THE Sampler SHALL produce the same token sequence for the same Prompt, seed, and temperature on every run.
4. WHEN generation runs, THE COBOL_Engine SHALL append each sampled token to the sequence and repeat the Forward_Pass until the configured maximum number of new tokens is reached.
5. WHEN generation runs, THE COBOL_Engine SHALL display each generated word as soon as the word is sampled.
6. WHILE the Tiny_Config is loaded, THE COBOL_Engine SHALL generate each token within 1 second on the development machine.
7. WHILE the Small_Config is loaded, THE COBOL_Engine SHALL measure and report the average seconds per token after each generation.

### Requirement 8: Interactive story

**User Story:** As a player, I want to make choices in a spooky story and see the model write what happens next, so that the demo is an engaging game.

#### Acceptance Criteria

1. WHEN the Story_Runner starts, THE Story_Runner SHALL load the Story_Graph_File and display the opening text of the start node.
2. IF the Story_Graph_File references a node ID that is not defined, or a non-ending node has fewer than 2 or more than 3 choices, THEN THE Story_Runner SHALL display an error message naming the node and stop.
3. WHEN the Story_Runner displays a non-ending node, THE Story_Runner SHALL display the node's choices numbered from 1.
4. IF the player enters a value that is not one of the displayed choice numbers, THEN THE Story_Runner SHALL display a message listing the valid numbers and prompt again.
5. WHEN the player selects a valid choice, THE Story_Runner SHALL build a Prompt from the most recent story context and the chosen option text, truncated from the end to the context window, which is at most seq_len tokens.
6. WHEN the Prompt is built, THE Story_Runner SHALL display the continuation generated by the COBOL_Engine and then move to the target node of the chosen option.
7. WHEN the Story_Runner reaches an ending node, THE Story_Runner SHALL display the ending text and offer the player the option to restart or quit.
8. THE Story_Graph_File SHALL define at least 2 distinct endings reachable from the start node.
9. THE Story_Runner SHALL display a title banner and story text formatted to a maximum line width of 80 characters.
10. WHEN the Sampler selects the Unknown_Token during story generation, THE Story_Runner SHALL display `...` in the story output, while still appending the Unknown_Token ID to the context; the Parity_Test and the default Tokenizer decode SHALL keep the literal `<unk>`.

### Requirement 9: Build toolchain

**User Story:** As a developer working inside the Ubuntu-26.04 WSL distribution, I want one-command builds that use gcobol, so that compiling COBOL is quick and repeatable.

#### Acceptance Criteria

1. WHEN a developer runs the build script inside the Ubuntu-26.04 WSL distribution, THE Build_Scripts SHALL compile all COBOL programs with gcobol and report success or the compiler error output.
2. THE Build_Scripts SHALL compile with `gcobol -O3 -ffree-form -I cobol` and treat only a non-zero gcobol exit code as a build failure.
3. THE COBOL_Engine source SHALL use only language features supported by gcobol 15.2.0.
4. THE Build_Scripts SHALL provide separate commands to build, run the test suite, run the Parity_Test, and launch the Story_Runner.
5. THE project SHALL provide setup instructions covering installation of the Ubuntu-26.04 WSL distribution, cloning the repository into that distribution's Linux filesystem and opening it in Kiro, installation of gcobol from the distribution's apt packages, the Python environment inside that distribution, and the full sequence from data preparation to running the Story_Runner.

### Requirement 10: Kiro hooks

**User Story:** As a developer showcasing Kiro, I want hooks that automate my workflow, so that compile, test, data, training, and demo steps run without manual commands.

#### Acceptance Criteria

1. WHEN a COBOL source file is saved, THE Kiro_Hooks SHALL run the Build_Scripts compile command for the COBOL programs.
2. WHEN a COBOL compile triggered by the Kiro_Hooks succeeds, THE Kiro_Hooks SHALL run the COBOL test suite and report the pass and fail counts.
3. WHEN a new text file is added to the raw data directory, THE Kiro_Hooks SHALL run the Data_Pipeline.
4. WHEN the developer triggers the training log monitor hook, THE Kiro_Hooks SHALL report the latest step, training loss, and validation loss from the training log file.
5. WHEN the developer triggers the demo launcher hook, THE Kiro_Hooks SHALL build the COBOL programs and start the Story_Runner with the current Weights_File.
6. THE repository SHALL include the `.kiro/` directory and SHALL exclude `.kiro/` from every ignore rule in `.gitignore`.

### Requirement 11: Staged delivery

**User Story:** As a developer with one day left, I want a tiny model working end to end first, so that I have a complete submission before attempting the small model.

#### Acceptance Criteria

1. THE project SHALL complete Stage 1 with the Tiny_Config covering data preparation, training, export, COBOL loading, a passing Parity_Test, text generation, and the Story_Runner before any Stage 2 work begins.
2. WHEN Stage 2 is attempted, THE project SHALL switch from the Tiny_Config to the Small_Config by changing only the Trainer configuration file, the Weights_File, and the Vocab_File.
3. WHEN the Small_Config Weights_File is loaded, THE Parity_Test SHALL pass with the same 1e-4 tolerance used for the Tiny_Config.
