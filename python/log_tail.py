"""Report the latest step, train loss, and validation loss from a training log.

Usage: python python/log_tail.py [LOG_PATH]   (default: logs/tiny_train.log)

The Trainer (python/train.py) appends one line per log interval in the form
    step=N train_loss=X val_loss=Y elapsed_s=T
Used by the training-log-monitor Kiro hook (Req 10.4).
"""
import sys


def parse_line(line):
    """Return a dict of key=value fields from one log line, or None."""
    fields = {}
    for part in line.split():
        if "=" in part:
            key, _, value = part.partition("=")
            fields[key] = value
    if "step" in fields and "train_loss" in fields and "val_loss" in fields:
        return fields
    return None


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    path = argv[0] if argv else "logs/tiny_train.log"
    try:
        with open(path, encoding="utf-8") as f:
            entries = [e for e in (parse_line(l) for l in f) if e]
    except FileNotFoundError:
        print(f"training log not found: {path}")
        return 1
    if not entries:
        print(f"no training entries yet in {path}")
        return 0
    last = entries[-1]
    print(f"log: {path} ({len(entries)} entries)")
    print(f"latest step: {last['step']}")
    print(f"train loss : {last['train_loss']}")
    print(f"val loss   : {last['val_loss']}")
    if "elapsed_s" in last:
        print(f"elapsed    : {last['elapsed_s']} s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
