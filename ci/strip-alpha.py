#!/usr/bin/env python3
"""Rewrites an app icon as an opaque RGB PNG, keeping every pixel.

App Store Connect refuses an icon that carries an alpha channel (ITMS-90717),
and the icon generator writes one. pngcrush relabels the colour type instead
of rewriting the rows, so the channels shift along each row and the icon comes
back washed out and streaked; this decodes the pixels, drops the alpha and
writes the colour unchanged, laid over black where a pixel was transparent
(the art covers the square, so there is none).

    python3 ci/strip-alpha.py "SIGIL Catch/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
"""
import struct
import sys
import zlib

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read(path):
    data = open(path, "rb").read()
    if data[:8] != PNG_SIGNATURE:
        sys.exit(f"{path} is not a PNG")
    width = height = depth = color = interlace = 0
    compressed = b""
    offset = 8
    while offset < len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        kind = data[offset + 4:offset + 8]
        body = data[offset + 8:offset + 8 + length]
        if kind == b"IHDR":
            width, height, depth, color, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            compressed += body
        offset += 12 + length
    if depth != 8 or interlace != 0 or color not in (2, 6):
        sys.exit(f"{path} is depth {depth}, colour type {color}, interlace {interlace}: "
                 "only an 8-bit, non-interlaced RGB or RGBA PNG is rewritten")
    return width, height, color, zlib.decompress(compressed)


def unfilter(raw, width, height, channels):
    """The rows as stored, with each row's filter undone."""
    stride = width * channels
    rows = []
    previous = bytearray(stride)
    offset = 0
    for _ in range(height):
        kind = raw[offset]
        offset += 1
        row = bytearray(raw[offset:offset + stride])
        offset += stride
        if kind == 1:
            for x in range(channels, stride):
                row[x] = (row[x] + row[x - channels]) & 255
        elif kind == 2:
            for x in range(stride):
                row[x] = (row[x] + previous[x]) & 255
        elif kind == 3:
            for x in range(stride):
                left = row[x - channels] if x >= channels else 0
                row[x] = (row[x] + ((left + previous[x]) >> 1)) & 255
        elif kind == 4:
            for x in range(stride):
                left = row[x - channels] if x >= channels else 0
                up = previous[x]
                corner = previous[x - channels] if x >= channels else 0
                estimate = left + up - corner
                to_left = abs(estimate - left)
                to_up = abs(estimate - up)
                to_corner = abs(estimate - corner)
                if to_left <= to_up and to_left <= to_corner:
                    nearest = left
                elif to_up <= to_corner:
                    nearest = up
                else:
                    nearest = corner
                row[x] = (row[x] + nearest) & 255
        elif kind != 0:
            sys.exit(f"Row filter {kind} is not one of the five PNG filters")
        rows.append(row)
        previous = row
    return rows


def write(path, width, height, rows, hadAlpha):
    """The rows as a colour-type-2 PNG, with no filter and nothing else."""
    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)

    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF))

    png = (PNG_SIGNATURE + chunk(b"IHDR", header)
           + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    open(path, "wb").write(png)
    return len(raw), hadAlpha


def main(path):
    width, height, color, raw = read(path)
    channels = 4 if color == 6 else 3
    rows = unfilter(raw, width, height, channels)
    if channels == 4:
        opaque = []
        for row in rows:
            flat = bytearray(width * 3)
            for x in range(width):
                red, green, blue, alpha = row[x * 4:x * 4 + 4]
                if alpha != 255:
                    red = red * alpha // 255
                    green = green * alpha // 255
                    blue = blue * alpha // 255
                flat[x * 3] = red
                flat[x * 3 + 1] = green
                flat[x * 3 + 2] = blue
            opaque.append(flat)
        rows = opaque
    write(path, width, height, rows, channels == 4)
    print(f"{path}: {width}x{height}, colour type 2 (no alpha), {channels == 4 and 'alpha dropped' or 'already opaque'}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
