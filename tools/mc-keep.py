#!/usr/bin/env python3
"""Lọc log packet của tools/mc-relay.py, chỉ giữ packet thực sự cần phân tích.

Bỏ: packet khối lượng lớn (chunk, ánh sáng, di chuyển entity...) và mọi packet S->C
không nằm trong danh sách cần. Giữ: toàn bộ handshake/login/configuration, toàn bộ
C->S (đây là phía bot khác client thật), và các packet S->C quan trọng (JoinGame,
PluginMessage, Ping/KeepAlive, Disconnect, chat...).

Packet lặp y hệt nhau (ví dụ ClientTickEnd mỗi tick) được gộp thành 1 dòng kèm số lần.

    python3 tools/mc-keep.py /tmp/that.log.jsonl
    python3 tools/mc-keep.py /tmp/that.log.jsonl --out /tmp/that.keep.txt

Cuối file có bảng thống kê: packet nào bị bỏ, bao nhiêu lần — không giấu gì.
"""
import argparse
import json
import sys
from pathlib import Path

# S->C ở play: chỉ những packet này là đáng đọc khi tìm check anti-bot
KEEP_S2C = {
    "JoinGame",
    "PluginMessage",
    "Ping",
    "KeepAlive",
    "Disconnect",
    "ChangeGameState",
    "ServerData",
    "DeclareCommands",
    "CookieRequest",
    "ResourcePack",
    "AddResourcePack",
    "RemoveResourcePack",
    "ResetChat",
    "UpdateTags",
    "RegistryData",
    "KnownDataPacks",
    "FeatureFlags",
    "SystemChat",
    "SystemChatMessage",
    "PlayerChat",
    "PlayerChatMessage",
    "PlayDisconnect",
    "StartConfiguration",
    "Transfer",
    "ServerLinks",
}


def keep(record: dict) -> bool:
    if record["state"] in ("handshake", "login", "configuration"):
        return True
    if record["dir"] == "C->S":
        return True
    return record["name"] in KEEP_S2C


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", help="file .jsonl do tools/mc-relay.py ghi ra")
    parser.add_argument("--out", help="file kết quả (mặc định: <source>.keep.txt)")
    args = parser.parse_args()

    source = Path(args.source)
    if not source.exists():
        print(f"không thấy {source}", file=sys.stderr)
        return 1

    records = []
    headers = []
    for line in source.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        item = json.loads(line)
        if "header" in item:
            headers.append(item["header"])
            continue
        records.append(item)

    kept: list[dict] = []
    dropped: dict[str, dict[str, int]] = {}
    for record in records:
        if keep(record):
            kept.append(record)
        else:
            counter = dropped.setdefault(record["dir"], {})
            counter[record["name"]] = counter.get(record["name"], 0) + 1

    # gộp các packet C->S giống hệt nhau liên tiếp (tick, vị trí...)
    merged: list[dict] = []
    for record in kept:
        previous = merged[-1] if merged else None
        if (previous is not None
                and record["dir"] == "C->S"
                and previous["dir"] == record["dir"]
                and previous["name"] == record["name"]
                and previous["state"] == record["state"]
                and previous["hex"] == record["hex"]):
            previous["count"] += 1
            previous["last_t"] = record["t"]
        else:
            merged.append({**record, "count": 1, "last_t": record["t"]})

    out = Path(args.out) if args.out else source.with_suffix(".keep.txt")
    start = merged[0]["t"] if merged else 0.0
    lines = []
    for header in headers:
        lines.append(header)
    lines.append("")
    for record in merged:
        hex_part = record["hex"] or "(rỗng)"
        if len(hex_part) > 600:
            hex_part = hex_part[:600] + "…"
        repeat = f" x{record['count']} (+{record['last_t'] - record['t']:.1f}s)" if record["count"] > 1 else ""
        text = f"  text={record['text']}" if record.get("text") else ""
        lines.append(f"+{record['t'] - start:>7.3f}s [{record['conn']}] {record['dir']:<4} "
                     f"{record['state']:<13} {record['id']} {record['name']:<26} "
                     f"len={record['len']:<6}{repeat} hex={hex_part}{text}")

    lines.append("")
    lines.append(f"=== giữ {len(kept)} packet ({len(merged)} dòng sau khi gộp) "
                 f"/ tổng {len(records)} ===")
    for direction, counter in sorted(dropped.items()):
        total = sum(counter.values())
        detail = ", ".join(f"{name}×{count}" for name, count in sorted(counter.items(),
                                                                      key=lambda item: -item[1])[:12])
        lines.append(f"bỏ {direction}: {total} packet  ({detail}{'…' if len(counter) > 12 else ''})")

    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines[-len(dropped) - 1:]))
    print(f"\nđã ghi {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
