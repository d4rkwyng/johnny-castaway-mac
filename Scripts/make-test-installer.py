#!/usr/bin/env python3
"""Writes Tests/JohnnyKitTests/MadeUpInstaller.swift: a made-up installer that
is packed like the re-released screensaver, for the import tests. Contains no
original bytes. Only needed again when the test data has to change."""
import base64, lzma, pathlib, struct, zlib


def program(names, waves):
    """A 16-bit Windows program with nothing but WAVE resources."""
    shift, first = 4, 0x200
    header = bytearray(b"MZ".ljust(0x3C, b"\0") + struct.pack("<I", 0x40))
    header += b"NE".ljust(0x24, b"\0") + struct.pack("<H", 0x40)
    header = header.ljust(0x80, b"\0")
    rows = b"".join(
        struct.pack("<HHH", 6 + 5 + len(n) + 1, 0xF005, 0x8001 + i) + b"WAVE\0" + n.encode() + b"\0"
        for i, n in enumerate(names)) + b"\0\0"
    blobs = [rows] + waves
    at, places = first, []
    for blob in blobs:
        size = -(-len(blob) >> shift)
        places.append((at >> shift, size))
        at += size << shift
    table = struct.pack("<H", shift)
    table += struct.pack("<HHI", 0x800F, 1, 0) + struct.pack("<HHHHI", *places[0], 0, 0x8001, 0)
    table += struct.pack("<HHI", 0xF005, len(waves), 0)
    for i, place in enumerate(places[1:]):
        table += struct.pack("<HHHHI", *place, 0, 0x8001 + i, 0)
    out = (bytes(header) + table + b"\0\0").ljust(first, b"\0")
    for blob, (_, size) in zip(blobs, places):
        out += blob.ljust(size << shift, b"\0")
    return out


def wave(seed):
    sound = bytes((seed * 7 + i * i // 9) % 256 for i in range(90 + seed))
    body = b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, 11025, 11025, 1, 8)
    body += b"data" + struct.pack("<I", len(sound)) + sound
    return b"RIFF" + struct.pack("<I", len(body)) + body


def game():
    offsets, volume = [], b""
    for i in range(12):
        body = bytes((i * 31 + j // 3) % 256 for j in range(40 + i * 55)) + b"island " * i
        offsets.append(len(volume))
        volume += f"PART{i}.TTM".encode().ljust(13, b"\0") + struct.pack("<I", len(body)) + body
    index = bytes(6) + b"RESOURCE.001\0" + struct.pack("<H", len(offsets))
    index += b"".join(struct.pack("<II", 0xABCD0000 + i, o) for i, o in enumerate(offsets))
    return index, volume


class Bits:
    """UPX's mix of whole bytes and groups of 32 bits."""
    def __init__(self):
        self.out, self.word, self.used, self.at = bytearray(), 0, 32, 0

    def bit(self, value):
        if self.used == 32:
            self.word, self.used, self.at = 0, 0, len(self.out)
            self.out += bytes(4)
        self.word |= value << (31 - self.used)
        self.used += 1
        self.out[self.at:self.at + 4] = struct.pack("<I", self.word)

    def byte(self, value):
        self.out.append(value)


def nrv2d(data):
    b, last, i = Bits(), 1, 0

    def high_part(value):
        # The reader's steps, undone from the last one back.
        steps = []
        while True:
            steps.append(value & 1)
            value >>= 1
            if value == 1:
                break
            steps.append(value & 1)
            value = (value >> 1) + 1
        steps.reverse()
        for n, step in enumerate(steps):
            if n and n % 2 == 1:
                b.bit(0)
            b.bit(step)
        b.bit(1)

    while i < len(data):
        best, distance = 0, 0
        for d in range(1, min(i, 6000) + 1):
            n = 0
            while i + n < len(data) and n < 400 and data[i + n] == data[i + n - d]:
                n += 1
            if n > best:
                best, distance = n, d
        extra = 2 if distance > 0x500 else 1
        if best < 4:
            b.bit(1)
            b.byte(data[i])
            i += 1
            continue
        count = best - extra
        # 1 to 3 fit in two bits; more is written behind two zero bits.
        top, low = (count >> 1, count & 1) if count < 4 else (0, 0)
        b.bit(0)
        if distance == last:
            high_part(2)
            b.bit(top)
        else:
            value = (distance - 1) << 1 | (1 - top)
            high_part((value >> 8) + 3)
            b.byte(value & 0xFF)
            last = distance
        b.bit(low)
        if count >= 4:
            digits = bin(count - 2)[3:]
            for n, digit in enumerate(digits):
                b.bit(int(digit))
                b.bit(1 if n == len(digits) - 1 else 0)
        i += best
    b.bit(0)
    high_part(0xFFFFFF + 3)
    b.byte(0xFF)
    return bytes(b.out)


def upx(image):
    packed = nrv2d(image)
    header = b"UPX!" + bytes([12, 9, 5, 7]) + struct.pack(
        "<6I", zlib.adler32(image), zlib.adler32(packed), len(image), len(packed), 0, 0)
    return b"MZ".ljust(992, b"\0") + header + packed


def installer(files):
    content = b"".join(struct.pack("<I", len(f)) + f for f in [b"made-up script"] + files)
    settings = dict(id=lzma.FILTER_LZMA1, lc=3, lp=0, pb=2, dict_size=1 << 23)
    packer = lzma.LZMACompressor(lzma.FORMAT_ALONE, filters=[settings])
    alone = packer.compress(content) + packer.flush()
    stream = alone[:5] + alone[13:]  # without the length, which NSIS leaves out
    header = struct.pack("<II", 0, 0xDEADBEEF) + b"NullsoftInst" + struct.pack("<II", 18, len(stream) + 28)
    return b"MZ".ljust(1024, b"\0") + header + stream + b"\1\2\3\4"


index, volume = game()
order = [25, 3, 10, 1]
sounds = program([f"WAVESFX{n}" for n in order], [wave(n) for n in order])
image = b"code " * 300 + volume + b"\0\0\0" + sounds + b"RESOURCE.001\0 not found" + index + b"end"
whole = installer([b"MZ, some helper", upx(image)])

text = base64.b64encode(whole).decode()
lines = "\n".join("        " + text[i:i + 100] for i in range(0, len(text), 100))
swift = f'''//
//  Written by Scripts/make-test-installer.py. A made-up installer packed like
//  the re-released screensaver. Contains no original bytes.
//

import Foundation

enum MadeUpInstaller {{
    /// Its sounds, in the order they are stored in. 25 becomes sound0.wav.
    static let soundNumbers = {order}
    static let indexLength = {len(index)}, indexChecksum = {zlib.adler32(index)}
    static let volumeLength = {len(volume)}, volumeChecksum = {zlib.adler32(volume)}
    static let programAlone = Data(base64Encoded: """
{chr(10).join("        " + t for t in [base64.b64encode(sounds).decode()[i:i + 100] for i in range(0, len(base64.b64encode(sounds)), 100)])}
        """, options: .ignoreUnknownCharacters)!
    static let installer = Data(base64Encoded: """
{lines}
        """, options: .ignoreUnknownCharacters)!
}}
'''
target = pathlib.Path(__file__).resolve().parent.parent / "Tests/JohnnyKitTests/MadeUpInstaller.swift"
target.write_text(swift)
