#!/usr/bin/env python3
"""Proxy chi tiết để bắt gói tin C<->S từ MCC, lưu riêng từng hướng."""
import argparse
import os
import socket
import threading
import time
from pathlib import Path


def varint(value):
    encoded = bytearray()
    while value > 0x7f:
        encoded.append((value & 0x7f) | 0x80)
        value >>= 7
    encoded.append(value)
    return bytes(encoded)


def read_varint(data, offset=0):
    value = 0
    for shift in range(0, 35, 7):
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7f) << shift
        if not byte & 0x80:
            return value, offset
    raise ValueError("VarInt too long")


def first_handshake(client, destination, output, server_name):
    length_bytes = bytearray()
    while True:
        byte = client.recv(1)
        if not byte:
            raise ConnectionError("Client closed before handshake")
        length_bytes += byte
        if not byte[0] & 0x80:
            break
        if len(length_bytes) > 5:
            raise ValueError("Handshake frame length is invalid")
    length, _ = read_varint(length_bytes)
    if length > 32767:
        raise ValueError("Handshake frame is too large")
    payload = bytearray()
    while len(payload) < length:
        chunk = client.recv(length - len(payload))
        if not chunk:
            raise ConnectionError("Client closed during handshake")
        payload.extend(chunk)
    output.write(length_bytes + payload)
    output.flush()
    packet_id, pos = read_varint(payload)
    if packet_id != 0:
        raise ValueError("First packet is not Handshake")
    _, pos = read_varint(payload, pos)  # protocol version
    host_len, host_pos = read_varint(payload, pos)
    host_end = host_pos + host_len
    if host_end + 2 > len(payload):
        raise ValueError("Handshake host is incomplete")
    rewritten = (payload[:pos] + varint(len(server_name)) + server_name.encode()
                 + (25565).to_bytes(2, "big") + payload[host_end + 2:])
    destination.sendall(varint(len(rewritten)) + rewritten)


def forward(source, destination, output, label):
    try:
        while data := source.recv(65536):
            output.write(data)
            output.flush()
            destination.sendall(data)
    except (OSError, ConnectionError) as error:
        print(f"{label}: {error}", flush=True)
    finally:
        try:
            destination.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def client_stream(source, destination, output, server_name):
    try:
        first_handshake(source, destination, output, server_name)
        forward(source, destination, output, "client")
    except (OSError, ConnectionError, ValueError) as error:
        print(f"client: {error}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen", type=int, default=25570)
    parser.add_argument("--upstream", default="java.kingmc.vn")
    parser.add_argument("--port", type=int, default=25565)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    args.output.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(args.output, 0o700)
    with socket.socket() as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(("127.0.0.1", args.listen))
        listener.listen()
        print(f"Listening on 127.0.0.1:{args.listen}", flush=True)
        connection = 0
        while True:
            client, _ = listener.accept()
            connection += 1
            try:
                server = socket.create_connection((args.upstream, args.port), timeout=10)
                server.settimeout(None)
            except OSError as error:
                print(f"Connection {connection}: upstream unavailable: {error}", flush=True)
                client.close()
                continue
            prefix = args.output / f"{int(time.time())}-conn{connection}"
            with client, server, prefix.with_suffix(".client.bin").open("wb") as outgoing, \
                    prefix.with_suffix(".server.bin").open("wb") as incoming:
                client_to_server = threading.Thread(target=client_stream, args=(client, server, outgoing, "kingmc.vn"), daemon=True)
                client_to_server.start()
                forward(server, client, incoming, "server")
                client_to_server.join(timeout=3)
            print(f"Connection {connection} captured: {prefix}", flush=True)


if __name__ == "__main__":
    main()
