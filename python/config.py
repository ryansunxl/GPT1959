"""Load a GPT1959 Model_Config from JSON and check it against the COBOL Max_Limits.

The COBOL engine declares every array once at fixed capacity (the Max_Limits), so any
config that exceeds a limit could never run in COBOL. We refuse it here, before training
starts, and name the offending value (Req 2.3).

Usage:
    from config import load_config, check_limits
    cfg = load_config("config/tiny.json")   # exits with a message if invalid
    cfg.dim, cfg.n_layers, cfg.vocab_size, cfg.seq_len, cfg.hidden_dim
    cfg.train["steps"], cfg.paths["checkpoint"]
"""

import json
import sys
from dataclasses import dataclass, field

# Fixed COBOL array capacities. Must match the OCCURS sizes in the COBOL source.
MAX_LIMITS = {
    "dim": 256,
    "n_layers": 4,
    "vocab_size": 2000,
    "seq_len": 128,
    "hidden_dim": 1024,
}

MODEL_FIELDS = tuple(MAX_LIMITS)


class ConfigError(ValueError):
    """Raised when a config file is missing a field or violates the Max_Limits."""


@dataclass
class Config:
    dim: int
    n_layers: int
    vocab_size: int
    seq_len: int
    hidden_dim: int
    name: str = "unnamed"
    train: dict = field(default_factory=dict)
    paths: dict = field(default_factory=dict)


def check_limits(raw: dict) -> list:
    """Return a list of error messages for the model fields of a config dict.

    An empty list means every field is present, an integer >= 1, and within its
    Max_Limits value. Each message names the offending field (Req 2.3).
    """
    errors = []
    for name in MODEL_FIELDS:
        if name not in raw:
            errors.append(f"missing required field '{name}'")
            continue
        value = raw[name]
        if not isinstance(value, int) or isinstance(value, bool):
            errors.append(f"field '{name}' must be an integer, got {value!r}")
        elif value < 1:
            errors.append(f"field '{name}' = {value} must be at least 1")
        elif value > MAX_LIMITS[name]:
            errors.append(
                f"field '{name}' = {value} exceeds Max_Limits value {MAX_LIMITS[name]}"
            )
    return errors


def validate(raw: dict) -> Config:
    """Check model fields in a parsed config dict; return a Config or raise ConfigError."""
    errors = check_limits(raw)
    if errors:
        raise ConfigError("; ".join(errors))
    values = {name: raw[name] for name in MODEL_FIELDS}
    return Config(
        name=str(raw.get("name", "unnamed")),
        train=dict(raw.get("train", {})),
        paths=dict(raw.get("paths", {})),
        **values,
    )


def load_config(path: str, exit_on_error: bool = True) -> Config:
    """Read and validate a config file.

    With exit_on_error (the default, used by train.py) an invalid config prints the
    problem to stderr and exits with status 2, so training never starts. Pass
    exit_on_error=False to get a ConfigError instead (useful in tests).
    """
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw = json.load(f)
        if not isinstance(raw, dict):
            raise ConfigError("top level must be a JSON object")
        return validate(raw)
    except (OSError, json.JSONDecodeError, ConfigError) as e:
        if not exit_on_error:
            if isinstance(e, ConfigError):
                raise
            raise ConfigError(str(e)) from e
        print(f"config error in {path}: {e}", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    # Quick check: python python/config.py config/tiny.json
    cfg = load_config(sys.argv[1] if len(sys.argv) > 1 else "config/tiny.json")
    print(cfg)
