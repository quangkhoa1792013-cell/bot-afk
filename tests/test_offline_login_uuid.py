#!/usr/bin/env python3
"""Check that an offline MCC login sends the same UUID as vanilla Minecraft."""

import hashlib
from pathlib import Path
import socket
import subprocess
import sys
import tempfile


def read_exact(sock, count):
    result = bytearray()
    while len(result) < count:
        part = sock.recv(count - len(result))
        if not part:
            raise EOFError("connection ended during packet")
        result.extend(part)
    return bytes(result)


def read_varint(data, offset=0):
    value = 0
    for shift in range(0, 35, 7):
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, offset
    raise ValueError("VarInt too long")


def read_frame(sock):
    prefix = bytearray()
    while True:
        prefix.extend(read_exact(sock, 1))
        if prefix[-1] < 0x80:
            break
        if len(prefix) >= 5:
            raise ValueError("frame length too long")
    length, _ = read_varint(prefix)
    return read_exact(sock, length)


def expected_offline_uuid(name):
    digest = bytearray(hashlib.md5(b"OfflinePlayer:" + name.encode()).digest())
    digest[6] = (digest[6] & 0x0F) | 0x30
    digest[8] = (digest[8] & 0x3F) | 0x80
    return bytes(digest)


def main(binary):
    name = "TestPlayer"
    with tempfile.TemporaryDirectory(prefix="mcc-offline-uuid-") as work_dir:
        work = Path(work_dir)
        config = work / "test.ini"
        config.write_text(
            '[Main.General]\n'
            f'Account = {{ Login = "{name}", Password = "-" }}\n'
            'EnableSentry = false\n'
            '[Main.Advanced]\n'
            'MinecraftVersion = "1.21.11"\n'
            'SessionCache = "none"\n'
            'ProfileKeyCache = "none"\n'
            'ExitOnFailure = true\n'
            'ResolveSrvRecords = "no"\n'
        )
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            listener.settimeout(15)
            port = listener.getsockname()[1]
            process = subprocess.Popen(
                [str(Path(binary).resolve()), str(config), name, "-", f"127.0.0.1:{port}", "BasicIO"],
                cwd=work,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                peer, _ = listener.accept()
                with peer:
                    peer.settimeout(5)
                    read_frame(peer)  # Handshake
                    login_start = read_frame(peer)
            finally:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()

    packet_id, offset = read_varint(login_start)
    assert packet_id == 0, f"expected Login Start, got {packet_id}"
    name_length, offset = read_varint(login_start, offset)
    username = login_start[offset:offset + name_length]
    assert username == name.encode(), "Login Start username differs from config"
    actual_uuid = login_start[offset + name_length:]
    assert actual_uuid == expected_offline_uuid(name), (
        "offline Login Start UUID differs from vanilla's deterministic UUID"
    )
    print("PASS: offline Login Start UUID matches vanilla Minecraft")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} /path/to/MinecraftClient")
    main(sys.argv[1])
