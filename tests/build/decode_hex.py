#!/usr/bin/env python3
"""Decode chi tiết từng frame, hiển thị hex + nội dung."""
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
        except Exception as e:
            print(f"#{idx} LỖI varint tại offset {i}: {e}")
            break
        body_start = ni
        body_end = ni + ln
        if body_end > len(data):
            print(f"#{idx} frame thiếu (cần {ln}, có {len(data)-ni}) — dừng tại {idx}")
            break
        body = data[body_start:body_end]
        print(f"\n#{idx} off={i} frameLen={ln}")
        print(f"  Raw hex: {body.hex()}")
        print(f"  Raw text: {readable(body, 200)}")
        # Parse payload: packet_id (varint), then rest
        j = 0
        try:
            pid, j = vi(body, j)
            print(f"  Packet ID: 0x{pid:02X}")
            rest = body[j:]
            # Try to read channel string
            try:
                clen, c = vi(rest)
                if clen < 100:
                    channel = rest[c:c+clen].decode("utf-8", "replace")
                    rest2 = rest[c+clen:]
                    print(f"  Channel: {channel!r}")
                    print(f"  Data ({len(rest2)} bytes): {rest2!r}")
                    print(f"  Data hex: {rest2.hex()}")
            except Exception as e:
                print(f"  Rest ({len(rest)} bytes): {rest!r}")
                print(f"  Rest hex: {rest.hex()}")
        except Exception as e:
            print(f"  LỖI parse: {e}")
        i = body_end
        idx += 1
    print(f"\nTổng {idx} frames")

if __name__ == "__main__":
    decode_file(sys.argv[1])
