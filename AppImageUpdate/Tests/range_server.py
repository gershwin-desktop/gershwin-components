#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# A web server for the tests that answers Range requests, which zsync needs
# and python's own server does not do. Prints its port on standard output.
#
# What is below /release/ is redirected as GitHub does it: to an address signed
# for the method of the request, which refuses every other method.
import http.server, os, re, sys

ROOT = sys.argv[1]

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def answer(self, status, header=None, value=None):
        self.send_response(status)
        if header:
            self.send_header(header, value)
        self.send_header('Content-Length', '0')
        self.end_headers()

    def send(self, body_wanted):
        name = os.path.basename(self.path)
        if self.path.startswith('/release/'):
            self.answer(302, 'Location', '/signed-for-%s/%s' % (self.command, name))
            return
        if self.path.startswith('/signed-for-') and self.path != '/signed-for-%s/%s' % (self.command, name):
            self.answer(401)
            return
        path = os.path.join(ROOT, os.path.basename(self.path.split('?')[0]))
        if not os.path.isfile(path):
            self.answer(404)
            return
        data = open(path, 'rb').read()
        match = re.match(r'bytes=(\d+)-(\d*)', self.headers.get('Range', ''))
        if match:
            start = int(match.group(1))
            end = int(match.group(2)) if match.group(2) else len(data) - 1
            end = min(end, len(data) - 1)
            part = data[start:end + 1]
            self.send_response(206)
            self.send_header('Content-Range', 'bytes %d-%d/%d' % (start, end, len(data)))
        else:
            part = data
            self.send_response(200)
        self.send_header('Content-Length', str(len(part)))
        self.end_headers()
        if body_wanted:
            self.wfile.write(part)

    def do_GET(self):
        self.send(True)

    def do_HEAD(self):
        self.send(False)

server = http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[2]) if len(sys.argv) > 2 else 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
