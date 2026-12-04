# GPT1959

COBOL first appeared in 1959. GPT1959 brings it back from the dead: a GPT-style transformer, trained in PyTorch and run entirely in COBOL, that tells interactive Halloween horror stories.

## Inspiration

COBOL still runs banks and governments, but most developers treat it as a dead language. For the Kiroween "Resurrection" category we wanted to put the oldest business language we could find to work on the newest kind of program. Andrej Karpathy's [llama2.c](https://github.com/karpathy/llama2.c) showed that a small transformer needs only a few hundred lines of C to run inference. We wanted to know whether COBOL could do the same with nothing but `PERFORM` loops and `COMPUTE` statements.

## What it does

GPT1959 is a choose-your-own-adventure horror story. You stand before an iron gate on the night of the dead and pick numbered choices: open the door, go into the garden, look into the mirror, open the coffin. After each choice, a transformer running in COBOL writes a short continuation of the story in the style of the Gothic classics before you move to the next scene.

- **The model:** a decoder-only GPT with learned token and position embeddings, LayerNorm, causal self-attention, a ReLU feed-forward block, and an output projection tied to the token embeddings.
- **Two sizes:** Tiny (dim 64, 2 layers, 999-word vocabulary, about 168K parameters) for fast play, and Small (dim 256, 4 layers, 2,000-word vocabulary, 3.7M parameters).
- **Training data:** eight public domain books from Project Gutenberg, including *Dracula*, *Frankenstein*, *Carmilla*, *The Turn of the Screw*, *Ghost Stories of an Antiquary*, *Jekyll and Hyde*, *The Legend of Sleepy Hollow*, and a volume of Poe.
- **The story:** a branching graph in a plain-text `.story` file with `NODE`, `TEXT`, and `CHOICE` lines. COBOL loads it and checks it for missing targets and dead ends before play starts.

## How we built it

**Training in Python.** PyTorch handles the corpus cleanup, word-level tokenization, and training. An exporter writes the weights to a flat binary file: a 56-byte header of seven int64 values (including the magic number `19591959`), followed by every parameter as a little-endian float64 in a documented order. The exporter also generates `docs/FORMAT_SPEC.md`, so the COBOL side always has an exact byte-offset table.

**Inference in COBOL.** Everything from file loading to sampling is COBOL compiled with `gcobol`, the GCC COBOL front end, under WSL Ubuntu. The code is split into copybooks: a loader, a tokenizer, shared math primitives (matrix-vector product, LayerNorm, softmax, ReLU), the forward pass, a temperature sampler with a fixed seed (1959, of course), and the story runner. All activations and weights are `COMP-2` doubles.

**Proving it matches.** Python writes reference logits for a fixed prompt, and `scripts/parity.sh` runs the COBOL forward pass on the same input. The test passes only if every logit is within 1e-4 of PyTorch's value. Separate checks cover the loader, the tokenizer, the math primitives, and generation.

**Building with Kiro.** We wrote the requirements, design, and task list as a Kiro spec and worked through it task by task. Kiro hooks recompile and test COBOL on every save and rerun the data pipeline when a new book lands in `data/raw/`. Steering files keep the training log and demo conventions consistent across sessions.

## Challenges we ran into

- **A compiler bug in subtraction.** In gcobol 15.2, the binary minus operator gives wrong answers when `COMP-2` operands are involved (`1.5 - 3` came out as `0`). Every transformer layer subtracts something, whether it's the mean in LayerNorm or the max in softmax. We tracked the bug down with small spike programs and rewrote all of our math to avoid `-` in floating-point expressions.
- **No arrays, pointers, or libraries.** COBOL has fixed-size `OCCURS` tables and 1-based subscripts. We load all 3.7 million parameters into one big table and address each tensor by computed offset, which made the generated offset table essential.
- **Binary I/O.** COBOL expects fixed-format records, not a stream of IEEE 754 doubles. Reading the header and float64 body reliably took its own spike program before anything else could work.
- **Speed.** Triple-nested `PERFORM` loops are slow. We capped the story context at 32 tokens and 16 new tokens per choice, so the Tiny model stays under one second per token. Small still takes several seconds per token.
- **A small vocabulary.** With only 999 to 2,000 words, uncommon words become `<unk>`. We banned `<unk>` from sampling and rewrote the story text in plain words the model knows.
- **Overfitting.** On the Small model, validation loss bottomed out near 4.29 while training loss kept falling to 2.77. With only eight books, more steps don't help much.

## Accomplishments that we're proud of

- A real transformer forward pass written in COBOL that matches PyTorch to within 1e-4 on every logit.
- An end-to-end playable game: train in Python, export, then load and play it in a language from 1959.
- Finding a real gcobol floating-point bug and working around it.
- A documented, versioned weight format with generated offset tables, so the two languages agree on every byte.
- About 3,500 lines of readable COBOL, split into reusable copybooks that someone can read to learn how attention works.
