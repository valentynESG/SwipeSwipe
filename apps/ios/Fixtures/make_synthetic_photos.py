"""Write synthetic PNG photos for simulator seeding. Standard library only; no personal media.

Usage: python3 -I make_synthetic_photos.py OUTPUT_DIR [COUNT]
Each image is a numbered colour gradient, 900x1200, so grid order and identity are visible.
"""
import colorsys
import struct
import sys
import zlib
from pathlib import Path

WIDTH, HEIGHT = 900, 1200
# 3x5 bitmap digits, rows top to bottom.
DIGITS = {
    "0": ["111", "101", "101", "101", "111"], "1": ["010", "110", "010", "010", "111"],
    "2": ["111", "001", "111", "100", "111"], "3": ["111", "001", "111", "001", "111"],
    "4": ["101", "101", "111", "001", "001"], "5": ["111", "100", "111", "001", "111"],
    "6": ["111", "100", "111", "101", "111"], "7": ["111", "001", "010", "010", "010"],
    "8": ["111", "101", "111", "101", "111"], "9": ["111", "101", "111", "001", "111"],
}
CELL = 40  # pixels per bitmap dot


def png(path: Path, rows: list) -> None:
    raw = b"".join(b"\x00" + row for row in rows)
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", WIDTH, HEIGHT, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def image(number: int) -> list:
    hue = (number * 37 % 360) / 360
    text = str(number)
    left = (WIDTH - len(text) * 4 * CELL) // 2
    top = (HEIGHT - 5 * CELL) // 2
    rows = []
    for y in range(HEIGHT):
        r, g, b = colorsys.hsv_to_rgb(hue, 0.75, 0.95 - 0.5 * y / HEIGHT)
        base = bytes((int(r * 255), int(g * 255), int(b * 255)))
        row = bytearray(base * WIDTH)
        dy = (y - top) // CELL
        if 0 <= y - top < 5 * CELL:
            for i, ch in enumerate(text):
                for dx, bit in enumerate(DIGITS[ch][dy]):
                    if bit == "1":
                        x0 = left + (i * 4 + dx) * CELL
                        row[x0 * 3:(x0 + CELL) * 3] = b"\xff" * (CELL * 3)
        rows.append(bytes(row))
    return rows


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    out.mkdir(parents=True, exist_ok=True)
    for n in range(1, count + 1):
        png(out / f"synthetic-{n:03}.png", image(n))
    print(f"Wrote {count} synthetic photos to {out}")


if __name__ == "__main__":
    main()
