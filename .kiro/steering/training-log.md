---
inclusion: manual
---

# Training log monitor (Req 10.4)

Run this single command in the terminal and report the latest step, train loss, and validation loss it prints. Use `logs/tiny_train.log` unless the user names another log (for example `logs/small_train.log`).

```
wsl -d Ubuntu-26.04 --cd ~/GPT1959 -- bash -c "~/gpt1959-venv/bin/python python/log_tail.py logs/tiny_train.log"
```

Do not change any files.
