#!/usr/bin/env python3
"""Grab one frame from Qt's built-in VNC platform plugin and save it as a PNG.

Run the app with QT_QPA_PLATFORM=vnc:size=1280x800,port=5900, then:

    vnc-screenshot.py OUT.png [PORT] [SETTLE_SECONDS]

No GPU, compositor or extra packages are needed: Qt renders the window in
software and this script speaks just enough RFB (raw encoding, no password).
"""
import socket
import struct
import sys
import time
import zlib


def recv_exact(sock, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("VNC server closed the connection")
        buf.extend(chunk)
    return bytes(buf)


def write_png(path, width, height, rgb_rows):
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    raw = b"".join(b"\x00" + row for row in rgb_rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def grab(port, settle):
    sock = socket.create_connection(("127.0.0.1", port), timeout=30)
    version = recv_exact(sock, 12)
    sock.sendall(b"RFB 003.008\n" if version.startswith(b"RFB 003.008") else version)
    if version.startswith(b"RFB 003.008") or version.startswith(b"RFB 003.007"):
        count = recv_exact(sock, 1)[0]
        types = recv_exact(sock, count)
        if 1 not in types:
            raise RuntimeError(f"VNC server wants authentication (types {list(types)})")
        sock.sendall(b"\x01")
        if version.startswith(b"RFB 003.008"):
            if struct.unpack(">I", recv_exact(sock, 4))[0] != 0:
                raise RuntimeError("VNC security handshake failed")
    else:  # 3.3: the server picks the security type
        if struct.unpack(">I", recv_exact(sock, 4))[0] != 1:
            raise RuntimeError("VNC server wants authentication")
    sock.sendall(b"\x01")  # ClientInit: shared
    width, height = struct.unpack(">HH", recv_exact(sock, 4))
    recv_exact(sock, 16)  # server pixel format
    recv_exact(sock, struct.unpack(">I", recv_exact(sock, 4))[0])  # name

    # 32 bpp, depth 24, little-endian, BGRX in memory.
    sock.sendall(
        struct.pack(">BxxxBBBBHHHBBBxxx", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0)
    )
    sock.sendall(struct.pack(">BxHi", 2, 1, 0))  # SetEncodings: raw only

    framebuffer = bytearray(width * height * 4)
    deadline = time.time() + settle
    painted = False
    while time.time() < deadline or not painted:
        sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, width, height))
        msg_type = recv_exact(sock, 1)[0]
        if msg_type != 0:
            raise RuntimeError(f"unexpected VNC message {msg_type}")
        recv_exact(sock, 1)
        for _ in range(struct.unpack(">H", recv_exact(sock, 2))[0]):
            x, y, w, h, enc = struct.unpack(">HHHHi", recv_exact(sock, 12))
            if enc != 0:
                raise RuntimeError(f"unexpected encoding {enc}")
            data = recv_exact(sock, w * h * 4)
            for row in range(h):
                start = ((y + row) * width + x) * 4
                framebuffer[start : start + w * 4] = data[row * w * 4 : (row + 1) * w * 4]
            painted = True
        time.sleep(0.5)
    sock.close()

    rows = []
    for y in range(height):
        line = framebuffer[y * width * 4 : (y + 1) * width * 4]
        rgb = bytearray(width * 3)
        rgb[0::3] = line[2::4]
        rgb[1::3] = line[1::4]
        rgb[2::3] = line[0::4]
        rows.append(bytes(rgb))
    return width, height, rows


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 5900
    settle = float(sys.argv[3]) if len(sys.argv) > 3 else 3.0
    width, height, rows = grab(port, settle)
    write_png(out, width, height, rows)
    colors = {row[i : i + 3] for row in rows[::4] for i in range(0, len(row), 12)}
    print(f"wrote {out} ({width}x{height}, colors={len(colors)})")


if __name__ == "__main__":
    main()
