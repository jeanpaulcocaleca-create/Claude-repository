#!/usr/bin/env python3
"""Canopy OS tests · a stand-in for Supabase Storage's public addresses (GET /storage/v1/object/public/<bucket>/<name>).

Serves the files under ROOT/<bucket>/<name> with an ETag (the md5 of the bytes served, like S3 for a single upload) and
writes every request's path to LOG, one per line, so a test can count downloads. A file in CONTROL changes the answers:
  CONTROL/todo       a number (e.g. 402): every request gets that status and a JSON error, like a restricted project
  CONTROL/sin-etag   (any content) the answers carry no ETag header
  CONTROL/etag/<bucket>/<name>   the ETag header sent for that file (in quotes), whatever bytes are served
  CONTROL/lento      a number of seconds every answer waits before it is sent
A missing file is a 404. Listens on 127.0.0.1 only.
Usage: storage-stub.py ROOT PORT CONTROL LOG
"""
import hashlib
import http.server
import json
import os
import sys
import time
import urllib.parse

ROOT, PORT, CONTROL, LOG = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
PREFIX = '/storage/v1/object/public/'


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):   # quiet: the test reads LOG instead
        pass

    def answer(self, code, body, ctype='application/json', etag=None):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        if etag:
            self.send_header('ETag', etag)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        with open(LOG, 'a', encoding='utf-8') as fh:
            fh.write(urllib.parse.unquote(path) + '\n')
        slow = os.path.join(CONTROL, 'lento')
        if os.path.isfile(slow):
            time.sleep(float(open(slow).read().strip() or '1'))
        forced = os.path.join(CONTROL, 'todo')
        if os.path.isfile(forced):
            code = int(open(forced).read().strip() or '402')
            err = {'statusCode': str(code), 'error': 'exceed_cached_egress_quota' if code == 402 else 'refused',
                   'message': 'test stand-in refusal'}
            return self.answer(code, json.dumps(err).encode())
        if not path.startswith(PREFIX):
            return self.answer(400, b'{"error":"bad path"}')
        rel = urllib.parse.unquote(path[len(PREFIX):])
        full = os.path.realpath(os.path.join(ROOT, rel))
        if not full.startswith(os.path.realpath(ROOT) + os.sep) or not os.path.isfile(full):
            return self.answer(404, b'{"statusCode":"404","error":"not_found","message":"Object not found"}')
        body = open(full, 'rb').read()
        etag = None if os.path.exists(os.path.join(CONTROL, 'sin-etag')) else '"%s"' % hashlib.md5(body).hexdigest()
        fixed = os.path.join(CONTROL, 'etag', *rel.split('/'))
        if os.path.isfile(fixed):
            etag = '"%s"' % open(fixed).read().strip()
        return self.answer(200, body, 'image/png' if full.endswith('.png') else 'image/jpeg', etag)


http.server.ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
