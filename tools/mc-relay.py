#!/usr/bin/env python3
"""Relay Minecraft TCP và ghi lại TỪNG packet (đã giải mã) của client thật / bot.

Khác với bản cũ (chỉ log khối TCP thô), bản này bóc frame → giải nén → đọc packet id
→ tra tên packet theo đúng palette của protocol 774, rồi ghi 2 file:

    <log>        dạng người đọc:  giờ [conn] hướng state id TênPacket len=.. hex=..
    <log>.jsonl  mỗi dòng một packet: {"t":..,"dir":..,"state":..,"id":..,"name":..,"hex":..}

Cách dùng để bắt packet của client thật (vanilla) rồi so với bot:

    1) python3 tools/mc-relay.py --log /tmp/that.log
    2) Trong Minecraft: Multiplayer -> Direct Connection -> 127.0.0.1:25565
       (handshake được viết lại thành kingmc.vn nên server vẫn nhận như địa chỉ chính thức)
    3) Vào được server thì đi lại / chat vài câu cho nó gửi packet, đứng ~60 giây
    4) python3 tools/mc-keep.py /tmp/that.log.jsonl

Bảng tên packet sinh bằng: python3 tools/gen-packet-names.py
"""
import argparse
import json
import socket
import sys
import threading
import time
import zlib
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
NAME_TABLE = PROJECT / "tools/packet-names-774.json"

BULK_IN = {
    # packet khối lượng lớn, gần như không bao giờ cần để phân tích anti-bot
    "ChunkData", "UpdateLight", "ChunksBiomes", "BlockChange", "MultiBlockChange",
    "EntityPosition", "EntityPositionAndRotation", "EntityRotation", "EntityTeleport",
    "EntityVelocity", "SetPassengers", "Particle", "BlockEntityData", "UnloadChunk",
    "BlockChangedAck", "SoundEffect", "EntitySoundEffect", "SpawnEntity",
}


def load_names() -> dict:
    if not NAME_TABLE.exists():
        print(f"thiếu {NAME_TABLE} — chạy: python3 tools/gen-packet-names.py", file=sys.stderr)
        raise SystemExit(1)
    return json.loads(NAME_TABLE.read_text(encoding="utf-8"))


def read_varint(buf: bytes | bytearray, pos: int = 0) -> tuple[int | None, int]:
    """Đọc varint từ buf[pos:]. Trả (value, new_pos); value=None nếu buffer chưa đủ."""
    value = 0
    shift = 0
    while True:
        if pos >= len(buf):
            return None, pos
        byte = buf[pos]
        pos += 1
        value |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return value, pos
        shift += 7
        if shift > 35:
            raise ValueError("varint quá dài")


def encode_varint(value: int) -> bytes:
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def printable_strings(data: bytes, min_len: int = 4) -> str:
    """Các chuỗi ASCII đọc được trong payload (tên server, lý do kick, brand...)."""
    out = []
    run = bytearray()
    for byte in data:
        if 32 <= byte < 127:
            run.append(byte)
        else:
            if len(run) >= min_len:
                out.append(run.decode("ascii"))
            run.clear()
    if len(run) >= min_len:
        out.append(run.decode("ascii"))
    return " | ".join(out)


def packet_name(names: dict, state: str, direction: str, packet_id: int) -> str:
    table = {
        ("handshake", "C->S"): names["handshake_out"],
        ("status", "C->S"): names["status"],
        ("status", "S->C"): names["status"],
        ("login", "C->S"): names["login_out"],
        ("login", "S->C"): names["login_in"],
        ("configuration", "C->S"): names["config_out"],
        ("configuration", "S->C"): names["config_in"],
        ("play", "C->S"): names["play_out"],
        ("play", "S->C"): names["play_in"],
    }.get((state, direction))
    if not table:
        return "?"
    return table.get(f"0x{packet_id:02X}", f"Unknown0x{packet_id:02X}")


def build_text(name: str, body: bytes) -> str:
    """Chuỗi đọc được trong payload (bỏ qua packet khối lượng lớn)."""
    if name in BULK_IN:
        return ""
    return printable_strings(body)


class Writer:
    """Ghi log dạng text + jsonl, an toàn giữa các thread."""

    def __init__(self, base: Path, max_hex: int):
        base.parent.mkdir(parents=True, exist_ok=True)
        self.text = open(base, "a", buffering=1, encoding="utf-8")
        self.jsonl = open(base.with_suffix(base.suffix + ".jsonl"), "a", buffering=1, encoding="utf-8")
        self.max_hex = max_hex
        self.lock = threading.Lock()
        self.counts: dict[str, int] = {}

    def header(self, line: str) -> None:
        with self.lock:
            self.text.write(line + "\n")
            self.jsonl.write(json.dumps({"header": line}, ensure_ascii=False) + "\n")

    def packet(self, record: dict) -> None:
        payload_hex = record.pop("_hex")
        shown = payload_hex if not self.max_hex else payload_hex[: self.max_hex * 2]
        truncated = len(shown) != len(payload_hex)
        record["hex"] = shown
        if truncated:
            record["truncated"] = True
        with self.lock:
            self.counts[record["name"]] = self.counts.get(record["name"], 0) + 1
            self.jsonl.write(json.dumps(record, ensure_ascii=False) + "\n")
            stamp = time.strftime("%H:%M:%S", time.localtime(record["t"]))
            millis = int(record["t"] * 1000) % 1000
            self.text.write(
                f"{stamp}.{millis:03d} [{record['conn']}] {record['dir']:<4} {record['state']:<11} "
                f"{record['id']} {record['name']:<28} len={record['len']:<7} hex={shown}"
                f"{'…' if truncated else ''}"
                f"{('  text=' + record['text']) if record.get('text') else ''}\n"
            )

    def close(self) -> None:
        with self.lock:
            self.text.close()
            self.jsonl.close()


class Decoder(threading.Thread):
    """Một luồng: nhận byte từ socket, bóc packet, ghi log, chuyển tiếp."""

    def __init__(self, src, dst, direction, names, writer, conn_id, host_map):
        super().__init__(daemon=True)
        self.src = src
        self.dst = dst
        self.direction = direction
        self.names = names
        self.writer = writer
        self.conn_id = conn_id
        self.host_map = host_map  # dùng chung giữa 2 luồng: state, threshold, ...
        self.buf = bytearray()
        self.started = time.time()

    # --- bóc frame -------------------------------------------------------
    def pop_frame(self) -> tuple[bytes, bytes] | None:
        """Trả (frame nguyên byte khi nhận, payload không gồm length) hoặc None."""
        length, pos = read_varint(self.buf)
        if length is None or len(self.buf) < pos + length:
            return None
        raw = bytes(self.buf[: pos + length])
        frame = bytes(self.buf[pos: pos + length])
        del self.buf[: pos + length]
        return raw, frame

    def decode_payload(self, frame: bytes) -> bytes:
        threshold = self.host_map["threshold"]
        if threshold < 0:
            return frame
        data_length, pos = read_varint(frame)
        if data_length is None:
            raise ValueError("frame nén thiếu data_length")
        body = frame[pos:]
        if data_length == 0:  # gói không nén
            return body
        payload = zlib.decompress(body)
        if len(payload) != data_length:
            raise ValueError(f"độ dài sau giải nén {len(payload)} != {data_length}")
        return payload

    def update_state(self, state: str, direction: str, packet_id: int, payload: bytes) -> None:
        """Cập nhật state nén / trạng thái kết nối theo các packet chuyển pha."""
        if state == "handshake" and direction == "C->S" and packet_id == 0x00:
            _, pos = read_varint(payload)                 # packet id
            protocol, pos = read_varint(payload, pos)     # protocol version
            addr_len, pos = read_varint(payload, pos)
            address = payload[pos: pos + addr_len].decode("utf-8", "replace")
            pos += addr_len
            port = int.from_bytes(payload[pos: pos + 2], "big")
            next_state, _ = read_varint(payload, pos + 2)
            self.host_map["protocol"] = protocol
            self.host_map["client_address"] = f"{address}:{port}"
            self.host_map["state"] = "status" if next_state == 1 else "login"
            print(f"[conn {self.conn_id}] handshake: protocol={protocol} "
                  f"address={address}:{port} next={self.host_map['state']}", flush=True)
            return
        if state == "login" and direction == "S->C":
            if packet_id == 0x03:  # SetCompression
                threshold, _ = read_varint(payload, 1)
                self.host_map["threshold"] = threshold if threshold is not None else -1
                print(f"[conn {self.conn_id}] SetCompression threshold={self.host_map['threshold']}",
                      flush=True)
            return
        if direction == "C->S" and packet_id == 0x03 and state == "login":
            self.host_map["state"] = "configuration"
            print(f"[conn {self.conn_id}] -> configuration", flush=True)
            return
        if direction == "C->S" and state == "configuration" and packet_id == 0x03:
            self.host_map["state"] = "play"
            print(f"[conn {self.conn_id}] -> play", flush=True)

    # --- vòng đọc --------------------------------------------------------
    def run(self) -> None:
        try:
            while True:
                data = self.src.recv(65536)
                if not data:
                    break
                self.buf.extend(data)
                while True:
                    popped = self.pop_frame()
                    if popped is None:
                        break
                    raw, frame = popped
                    try:
                        self.handle_frame(frame)
                    except Exception as error:  # giữ nguyên luồng, chỉ báo lỗi
                        self.writer.header(f"!! {self.conn_id} {self.direction} decode error: {error}")
                    self.dst.sendall(raw)
        except OSError:
            pass
        finally:
            for sock in (self.src, self.dst):
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def handle_frame(self, frame: bytes) -> None:
        payload = self.decode_payload(frame)
        packet_id, pos = read_varint(payload)
        if packet_id is None:
            raise ValueError("payload rỗng")
        with self.host_map["lock"]:
            state = self.host_map["state"]
            name = packet_name(self.names, state, self.direction, packet_id)
            self.update_state(state, self.direction, packet_id, payload)
        body = payload[pos:]
        record = {
            "conn": self.conn_id,
            "t": round(time.time(), 3),
            "rel": round(time.time() - self.started, 3),
            "dir": self.direction,
            "state": state,
            "id": f"0x{packet_id:02X}",
            "name": name,
            "len": len(payload),
            "_hex": payload.hex().upper(),
        }
        text = build_text(name, body)
        if text:
            record["text"] = text
        self.writer.packet(record)
        if name in ("Disconnect", "JoinGame", "Ping", "FinishConfiguration"):
            print(f"[conn {self.conn_id}] {self.direction} {state} {name} "
                  f"len={len(payload)}{(' text=' + record['text']) if record.get('text') else ''}",
                  flush=True)


def rewrite_handshake(packet: bytes, host: str, port: int) -> bytes:
    """packet = payload đã bóc length (id + protocol + address + port + next state)."""
    pos = 0

    def varint():
        nonlocal pos
        value = 0
        shift = 0
        while True:
            byte = packet[pos]
            pos += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                return value

    packet_id = varint()
    if packet_id != 0x00:
        return encode_varint(len(packet)) + packet
    protocol = varint()
    addr_len = varint()
    pos += addr_len
    pos += 2
    rest = packet[pos:]

    address = host.encode()
    payload = (encode_varint(0x00) + encode_varint(protocol) + encode_varint(len(address))
               + address + port.to_bytes(2, "big") + rest)
    return encode_varint(len(payload)) + payload


def read_frame(sock: socket.socket) -> bytes:
    """Đọc một frame (varint length + payload) từ socket."""
    length = 0
    shift = 0
    while True:
        byte = sock.recv(1)
        if not byte:
            raise ConnectionError("eof while reading frame length")
        length |= (byte[0] & 0x7F) << shift
        shift += 7
        if not byte[0] & 0x80:
            break
    data = bytearray()
    while len(data) < length:
        chunk = sock.recv(length - len(data))
        if not chunk:
            raise ConnectionError("eof inside frame")
        data.extend(chunk)
    return bytes(data)


class Session:
    def __init__(self, client, target, handshake_host, names, writer, conn_id):
        self.client = client
        self.target = target
        self.handshake_host = handshake_host
        self.names = names
        self.writer = writer
        self.conn_id = conn_id

    def run(self) -> None:
        server = None
        try:
            server = socket.create_connection(self.target, timeout=10)
            server.settimeout(None)
            self.client.settimeout(None)

            # --- handshake: ghi lại bản gốc rồi gửi bản đã viết lại địa chỉ ---
            payload = read_frame(self.client)
            packet_id, _ = read_varint(payload)
            self.writer.packet({
                "conn": self.conn_id,
                "t": round(time.time(), 3),
                "rel": 0.0,
                "dir": "C->S",
                "state": "handshake",
                "id": f"0x{packet_id:02X}",
                "name": packet_name(self.names, "handshake", "C->S", packet_id),
                "len": len(payload),
                "text": build_text(packet_name(self.names, "handshake", "C->S", packet_id), payload[1:]),
                "_hex": payload.hex().upper(),
            })
            rewritten = rewrite_handshake(payload, self.handshake_host, self.target[1])
            self.writer.header(f"== conn {self.conn_id} handshake gửi server: {rewritten.hex().upper()}")
            server.sendall(rewritten)

            shared = {"state": "login", "threshold": -1, "lock": threading.Lock(), "protocol": None}
            dec_c2s = Decoder(self.client, server, "C->S", self.names, self.writer, self.conn_id, shared)
            dec_s2c = Decoder(server, self.client, "S->C", self.names, self.writer, self.conn_id, shared)
            dec_c2s.start()
            dec_s2c.start()
            dec_c2s.join()
            dec_s2c.join()
        except (OSError, ConnectionError) as error:
            self.writer.header(f"== conn {self.conn_id} kết thúc: {error}")
        finally:
            for sock in (self.client, server):
                if sock is not None:
                    try:
                        sock.close()
                    except OSError:
                        pass
            print(f"[conn {self.conn_id}] đóng kết nối "
                  f"({sum(self.writer.counts.values())} packet đã ghi)", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--listen-host", default="127.0.0.1")
    parser.add_argument("--listen-port", type=int, default=25565)
    parser.add_argument("--target", default="java.kingmc.vn:25565")
    parser.add_argument("--handshake-host", default="kingmc.vn",
                        help="địa chỉ ghi vào handshake gửi server (mặc định kingmc.vn)")
    parser.add_argument("--log", default="/tmp/real-client.log")
    parser.add_argument("--max-hex", type=int, default=4096,
                        help="số byte hex tối đa mỗi packet, 0 = không giới hạn (mặc định 4096)")
    args = parser.parse_args()

    names = load_names()
    target_host, target_port = args.target.rsplit(":", 1)
    target = (target_host, int(target_port))
    writer = Writer(Path(args.log), args.max_hex)
    writer.header(f"\n===== {time.strftime('%Y-%m-%d %H:%M:%S')} relay "
                  f"{args.listen_host}:{args.listen_port} -> {args.target} "
                  f"handshake={args.handshake_host} palette={names['palette']} =====")

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((args.listen_host, args.listen_port))
    srv.listen(8)
    print(f"[relay] listening {args.listen_host}:{args.listen_port} -> {args.target} "
          f"(handshake host {args.handshake_host})")
    print(f"[relay] log packet: {args.log} và {args.log}.jsonl")
    print(f"[relay] Trong Minecraft: Multiplayer -> Direct Connection -> "
          f"{args.listen_host}:{args.listen_port}")
    sys.stdout.flush()

    conn_id = 0
    try:
        while True:
            client, addr = srv.accept()
            conn_id += 1
            print(f"[relay] kết nối #{conn_id} từ {addr[0]}:{addr[1]}", flush=True)
            threading.Thread(target=Session(client, target, args.handshake_host, names, writer, conn_id)
                             .run, daemon=True).start()
    except KeyboardInterrupt:
        pass
    finally:
        srv.close()
        writer.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
