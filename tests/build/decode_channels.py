#!/usr/bin/env python3
"""Decode raw stream - hien thi chi tiet cac plugin channel."""
import sys, re

def vi(data, i=0):
    n = 0; sh = 0
    while True:
        x = data[i]; i += 1
        n |= (x & 0x7f) << sh
        if not x & 0x80: return n, i
        sh += 7

def readable(data, limit=200):
    txt = data.decode("utf-8", "ignore")
    txt = re.sub(r"[^\x20-\x7E\u00C0-\u024F\u1EA0-\u1EF9]", "·", txt)
    return re.sub(r"\s+", " ", txt).strip()[:limit]

def decode_file(path):
    data = open(path, "rb").read()
    print(f"\n=== {path} ({len(data)} bytes) ===")
    i = 0; idx = 0
    while i < len(data):
        try:
            ln, ni = vi(data, i)
        except Exception:
            break
        body_end = ni + ln
        if body_end > len(data):
            break
        body = data[ni:body_end]
        i = body_end
        # Parse payload: packet_id (varint), channel (string), data (rest)
        j = 0
        try:
            pid, j = vi(body, j)
        except:
            pid = -1
        try:
            clen, c = vi(body, j)
            channel = body[c:c+clen].decode("utf-8", "replace")
            c += clen
            data_part = body[c:]
        except:
            channel = ""
            data_part = body[j:]
        print(f"#{idx} pid=0x{pid:02X} channel={channel!r} data={data_part!r} data_hex={data_part.hex()}")
        idx += 1
    print(f"Total {idx} frames\n")

if __name__ == "__main__":
    decode_file(sys.argv[1])
