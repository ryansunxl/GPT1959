---
inclusion: manual
---

# Demo launcher (Req 10.5)

The story is interactive, so do not run it yourself. Tell the user to run this command in their own terminal. It builds first, then starts the story:

```
wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "scripts/run.sh"
```

For the Stage 2 model, add `--weights weights/small_weights.bin --vocab data/small_vocab.txt` after `scripts/run.sh`.
