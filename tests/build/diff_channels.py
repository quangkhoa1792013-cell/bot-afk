#!/usr/bin/env python3
"""Liệt kê các plugin channel từ gói tin C->S, diff giữa client thật và MCC."""
import sys, re, zlib

def vi(data, i=0):
    n = 0; sh = 0
    while True:
        x = data[i]; i += 1
        n |= (x & 0x7f) << sh
        if not x & 0x80: return n, i
        sh += 7

def decode_channels(path, is_mcc):
    data = open(path, "rb").read()
    channels = []
    i = 0; idx = 0
    comp = False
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
        payload = body
        compf = False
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
            clen, c = vi(rest)
            if clen < 200:
                channel = rest[c:c+clen].decode("utf-8", "replace")
                data_part = rest[c+clen:]
                channels.append((idx, pid, channel, data_part.hex() if data_part else ""))
        except Exception:
            pass
        idx += 1
        if is_mcc and idx == 2:
            comp = True
    return channels

if __name__ == "__main__":
    import sys
    real_path = "/home/khoablabla/geasf/.bot-sandbox-20261113/ban-dang-sua/scripts/proxy/conn1_client.bin"
    mcc_path = sys.argv[1] if len(sys.argv) > 1 else None
    if not mcc_path:
        print("Usage: python3 diff_channels.py <mcc_client.bin>")
        sys.exit(1)
    
    real = decode_channels(real_path, False)
    mcc = decode_channels(mcc_path, True)
    
    print("=== CLIENT THẬT (channels) ===")
    for idx, pid, channel, data_hex in real:
        print(f"  #{idx} pid=0x{pid:02X} channel={channel!r} data_hex={data_hex[:60]}")
    
    print(f"\n=== MCC (channels) ===")
    for idx, pid, channel, data_hex in mcc:
        print(f"  #{idx} pid=0x{pid:02X} channel={channel!r} data_hex={data_hex[:60]}")
    
    real_channels = {ch for _,_,ch,_ in real}
    mcc_channels = {ch for _,_,ch,_ in mcc}
    
    print(f"\n=== THIẾU TRONG MCC ===")
    for ch in real_channels:
        if ch not in mcc_channels:
            print(f"  MISSING: {ch!r}")
    
    print(f"\n=== THUA TRONG MCC ===")
    for ch in mcc_channels:
        if ch not in real_channels:
            print(f"  EXTRA: {ch!r}")
