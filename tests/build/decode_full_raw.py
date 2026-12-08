#!/usr/bin/env python3
"""Decode raw stream và hiển thị đầy đủ các gói tin C->S."""
import sys, re, zlib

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

def decode_frames(path):
    data = open(path, "rb").read()
    frames = []
    i = 0; idx = 0
    comp = False
    state = "login"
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
            except:
                payload = body
        try:
            pid, k = vi(payload)
            rest = payload[k:]
        except:
            pid = -1; rest = payload
        
        # Read channel if plugin message
        channel = None
        channel_data = None
        try:
            clen, c = vi(rest)
            if clen < 200:
                channel = rest[c:c+clen].decode("utf-8", "replace")
                channel_data = rest[c+clen:]
        except:
            pass
        
        # Track state
        if state == "login":
            if pid == 0x02:
                state = "config"
        elif state == "config":
            if pid == 0x03:
                state = "play"
        
        frames.append({
            'idx': idx, 'state': state, 'pid': pid,
            'channel': channel, 'data': channel_data,
            'payload_len': len(payload), 'compf': compf,
        })
        idx += 1
        if state == "login" and idx == 2:
            comp = True  # Client starts compression after LoginStart
    return frames

if __name__ == "__main__":
    import sys
    path = sys.argv[1]
    frames = decode_frames(path)
    print(f"=== {path} ({len(frames)} frames) ===")
    for f in frames:
        ch_str = f"channel={f['channel']!r}" if f['channel'] else "(no channel)"
        data_str = f" data={f['data']!r}" if f['data'] and len(f['data']) < 100 else ""
        print(f"  #{f['idx']} [{f['state']}] pid=0x{f['pid']:02X} len={f['payload_len']} comp={f['compf']} {ch_str}{data_str}")
