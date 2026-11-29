#!/usr/bin/env python3
"""Sinh bảng ánh xạ packet id -> tên từ source MCC.

MCC chọn palette theo protocol; với 1.21.11 (protocol 774) là PacketPalette1219.cs.
Script này đọc thẳng file palette đó rồi xuất ra JSON để relay/decode dùng lại,
nên tên packet luôn khớp với đúng phiên bản server mà bot đang nói chuyện.

    python3 tools/gen-packet-names.py

Kết quả: tools/packet-names-774.json
"""
import json
import re
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
PALETTE = PROJECT / "mcc-src/MinecraftClient/Protocol/Handlers/PacketPalettes/PacketPalette1219.cs"
OUTPUT = PROJECT / "tools/packet-names-774.json"

# Login state không nằm trong palette, MCC hardcode trong Protocol18.Resolve*PacketType.
LOGIN_IN = {
    "0x00": "Disconnect",
    "0x01": "EncryptionRequest",
    "0x02": "LoginSuccess",
    "0x03": "SetCompression",
    "0x04": "LoginPluginRequest",
    "0x05": "CookieRequest",
}
LOGIN_OUT = {
    "0x00": "LoginStart",
    "0x01": "EncryptionResponse",
    "0x02": "LoginPluginResponse",
    "0x03": "LoginAcknowledged",
    "0x04": "CookieResponse",
}
HANDSHAKE_OUT = {"0x00": "Handshake"}
STATUS = {"0x00": "StatusRequest/StatusResponse", "0x01": "Ping/Pong"}

ENTRY = re.compile(r"\{\s*0x([0-9A-Fa-f]{1,2})\s*,\s*(?:PacketTypesIn|PacketTypesOut|"
                   r"ConfigurationPacketTypesIn|ConfigurationPacketTypesOut)\.(\w+)\s*\}")

# Tên field trong PacketPalette1219.cs -> khoá trong JSON xuất ra
FIELDS = {
    "typeIn": "play_in",
    "typeOut": "play_out",
    "configurationTypesIn": "config_in",
    "configurationTypesOut": "config_out",
}


def parse_palette(text: str) -> dict[str, dict[str, str]]:
    """Cắt file palette thành các khối khai báo, mỗi khối là một dictionary."""
    result: dict[str, dict[str, str]] = {}
    # Tìm vị trí khai báo "private readonly Dictionary<int, ...> <field> = new()"
    decls = list(re.finditer(r"Dictionary<\s*int\s*,[^>]+>\s+(\w+)\s*=\s*new\s*\(\s*\)", text))
    for index, decl in enumerate(decls):
        field = decl.group(1)
        if field not in FIELDS:
            continue
        start = decl.end()
        end = decls[index + 1].start() if index + 1 < len(decls) else len(text)
        block = text[start:end]
        mapping = {}
        for packet_id, name in ENTRY.findall(block):
            mapping[f"0x{int(packet_id, 16):02X}"] = name
        if mapping:
            result[FIELDS[field]] = dict(sorted(mapping.items()))
    return result


def main() -> int:
    if not PALETTE.exists():
        print(f"không thấy palette: {PALETTE}", file=sys.stderr)
        return 1
    data = parse_palette(PALETTE.read_text(encoding="utf-8"))
    missing = [key for key in FIELDS.values() if key not in data]
    if missing:
        print(f"thiếu khối: {', '.join(missing)}", file=sys.stderr)
        return 1

    data["protocol"] = 774
    data["palette"] = PALETTE.stem
    data["handshake_out"] = HANDSHAKE_OUT
    data["login_in"] = LOGIN_IN
    data["login_out"] = LOGIN_OUT
    data["status"] = STATUS
    OUTPUT.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"đã ghi {OUTPUT} — play_in={len(data['play_in'])} play_out={len(data['play_out'])} "
          f"config_in={len(data['config_in'])} config_out={len(data['config_out'])}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
