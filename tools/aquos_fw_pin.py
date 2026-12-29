#!/usr/bin/env python3
"""AQUOS firmware pin service: DNS spoof + HTTP server for HD30 134 XML/RVP/SIG."""
import http.server
import os
import socket
import struct
import threading
import time

LISTEN_IP = "192.168.1.80"
DNS_PORT = 53
HTTP_PORT = 80
UPSTREAM = ("192.168.1.254", 53)
SPOOF_NAME = "www.sharp.co.jp"
SPOOF_IP = "192.168.1.80"
WWW_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "www")


def parse_qname(data, off=12):
    labels = []
    while True:
        l = data[off]
        if l == 0:
            off += 1
            break
        off += 1
        labels.append(data[off:off + l].decode("ascii", "replace"))
        off += l
    return ".".join(labels), off


def build_a_response(query, qname_end, qtype, qclass):
    tid = query[:2]
    flags = b"\x81\x80"
    question = query[12:qname_end + 4]
    answer = b"\xc0\x0c" + struct.pack("!HHIH", qtype, qclass, 60, 4) + socket.inet_aton(SPOOF_IP)
    return tid + flags + b"\x00\x01\x00\x01\x00\x00\x00\x00" + question + answer


def build_nodata_response(query, qname_end):
    tid = query[:2]
    flags = b"\x81\x80"
    question = query[12:qname_end + 4]
    return tid + flags + b"\x00\x01\x00\x00\x00\x00\x00\x00" + question


def dns_handle(data, addr, sock):
    try:
        qname, off = parse_qname(data)
        qtype, qclass = struct.unpack("!HH", data[off:off + 4])
        name = qname.lower().rstrip(".")
        if name == SPOOF_NAME:
            if qtype == 1:
                sock.sendto(build_a_response(data, off, qtype, qclass), addr)
                print(f"DNS SPOOF {addr[0]} {qname} A -> {SPOOF_IP}", flush=True)
                return
            if qtype == 28:
                sock.sendto(build_nodata_response(data, off), addr)
                print(f"DNS SPOOF {addr[0]} {qname} AAAA -> NODATA", flush=True)
                return
        up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        up.settimeout(2.0)
        up.sendto(data, UPSTREAM)
        try:
            resp, _ = up.recvfrom(4096)
            sock.sendto(resp, addr)
        except socket.timeout:
            pass
        finally:
            up.close()
        print(f"DNS FWD {addr[0]} {qname} type={qtype}", flush=True)
    except Exception as e:
        print(f"DNS ERR {addr} {e}", flush=True)


def dns_loop():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((LISTEN_IP, DNS_PORT))
    print(f"DNS listening on {LISTEN_IP}:{DNS_PORT}", flush=True)
    while True:
        data, addr = sock.recvfrom(4096)
        threading.Thread(target=dns_handle, args=(data, addr, sock), daemon=True).start()


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=WWW_DIR, **kwargs)

    def log_message(self, fmt, *args):
        print(f"HTTP {self.address_string()} {fmt % args}", flush=True)


def http_loop():
    httpd = http.server.ThreadingHTTPServer(("0.0.0.0", HTTP_PORT), Handler)
    print(f"HTTP listening on 0.0.0.0:{HTTP_PORT} dir={WWW_DIR}", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    t = threading.Thread(target=dns_loop, daemon=True)
    t.start()
    http_loop()

