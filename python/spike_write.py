"""Spike (task 1.2): write two 8-byte little-endian slots for COBOL to read back.

Slot 0: int64   19591959            (same width/encoding as Config_Header ints)
Slot 1: float64 3.141592653589793   (same width/encoding as model parameters)

Usage: python python/spike_write.py [output_path]   (default weights/spike.bin)
"""
import struct
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SPIKE_INT = 19591959
SPIKE_DBL = 3.141592653589793


def main() -> None:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else REPO_ROOT / "weights" / "spike.bin"
    out.parent.mkdir(parents=True, exist_ok=True)
    # "<q" = little-endian signed int64, "<d" = little-endian IEEE 754 float64.
    data = struct.pack("<q", SPIKE_INT) + struct.pack("<d", SPIKE_DBL)
    out.write_bytes(data)
    print(f"wrote {len(data)} bytes to {out}: int64={SPIKE_INT} float64={SPIKE_DBL!r}")


if __name__ == "__main__":
    main()
