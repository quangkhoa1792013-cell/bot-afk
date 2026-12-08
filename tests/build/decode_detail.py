#!/usr/bin/env python3
"""Decode raw stream và hiển thị các gói tin C->S chi tiết."""
import zlib, sys, re

def vi(data, i=0):
    n = 0; sh = 0
    while True:
        x = data[i]; i += 1
        n |= (x & 0x7f) << sh
        if not x & 0x80: return n, i
        sh += 7
        if sh > 35: raise ValueError("varint")

def readable(data, limit=200):
    txt = data.decode("utf-8", "ignore")
    txt = re.sub(r"[^\x20-\x7E\u00C0-\u024F\u1EA0-\u1EF9]", "·", txt)
    return re.sub(r"\s+", " ", txt).strip()[:limit]

def decode_file(path, side):
    data = open(path, "rb").read()
    print(f"\n=== {path} ({side.upper()}, {len(data)} bytes) ===")
    i = 0; idx = 0; comp = False; state = "login"
    frames = []
    while i < len(data):
        try:
            ln, hl = vi(data, i)
        except Exception:
            print(f"#{idx} decode hết an toàn tại {i}")
            break
        if hl + ln > len(data) - i:
            print(f"#{idx} (cuối) frame len={ln} chưa đủ, dừng ở {idx}")
            break
        body = data[i+hl:i+hl+ln]
        i += hl + ln
        payload = body; compf = False
        if comp:
            try:
                dl, j = vi(body)
                if dl:
                    payload = zlib.decompress(body[j:]); compf = True
                else:
                    payload = body[j:]
            except Exception:
                payload = body
        try:
            pid, k = vi(payload)
            rest = payload[k:]
        except Exception:
            pid = -1; rest = payload
        extra = ""
        if pid in (0x01, 0x02, 0x15, 0x18) and ("Plugin" in readable(rest) or "Brand" in readable(rest)):
            try:
                cln, c = vi(rest)
                chan = rest[c:c+cln].decode("utf-8", "replace")
                extra = f" chan={chan!r} data={rest[c+cln:c+cln+80]!r}"
            except Exception:
                pass
        if side == "c" and idx == 2:
            comp = True
        frames.append((idx, state, pid, len(payload), extra, readable(rest, 120)))
        idx += 1
        if compf or idx < 30:
            print(f"#{idx-1} [{state}] pid=0x{pid:02X} len={len(payload)}{extra}")
    print(f"Tổng {idx} frames\n")
    return frames

if __name__ == "__main__":
    import sys
    if len(sys.argv) < 3:
        print("Usage: python3 decode_detail.py <file> <side:c|s>")
        sys.exit(1)
    decode_file(sys.argv[1], sys.argv[2])
