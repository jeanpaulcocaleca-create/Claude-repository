#!/usr/bin/env python3
"""Canopy OS · the photo copy of the site's publish (tools/fotos/copiar-fotos.py, version 3; D-083), against a small
stand-in for Supabase in this process (no network, no account): only new or changed photos are downloaded. A photo whose
copy is in the site published now (--anterior), checked by its SHA-256 and listed with the Last-Modified Storage gave, is
asked for with If-Modified-Since; Storage answers 304 with no body and the copy is published again. A second publish with
nothing changed downloads 0 bytes of photos, and the summary says how many bytes came from Supabase. A copy is never
published again unconfirmed: a file that does not match its SHA-256, an entry without a Last-Modified, or a server that
sends none is downloaded whole. The outage (menu unreadable: copies kept) and a single failed photo (its copy kept) still
work, and keep the Last-Modified for the next publish.
    python3 tests/ops/test-copiar-fotos.py
The same script against the local gateway and the pages: browser spec tests/e2e/specs/445_fotos_publicas.spec.js."""
import datetime
import email.utils
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading

RAIZ = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SCRIPT = os.path.join(RAIZ, 'tools', 'fotos', 'copiar-fotos.py')
PASS = FAIL = 0
LINEA = 'Bytes de fotos bajados de Supabase en esta publicación: '


def ok(cond, label, detail=None):
    global PASS, FAIL
    if cond:
        PASS += 1
    else:
        FAIL += 1
        print('  FAIL  %s%s' % (label, ('\n        ' + str(detail)) if detail is not None else ''))


def eq(got, want, label):
    ok(got == want, label, 'got %r, want %r' % (got, want))


def jpg(n, largo=900):
    return b'\xff\xd8\xff\xe0' + bytes([n % 256]) * largo + b'\xff\xd9'


# the uploads' Last-Modified: three days before the test runs, on the hour (a date later than now is never kept: F8)
BASE_FECHA = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=3)).replace(minute=0, second=0, microsecond=0)
PUB = '/storage/v1/object/public/menu-photos/'


# ---------------------------------------------------------------- the stand-in
class Estado:
    menu = []                 # the answer of rest/v1/menu_items (a list), or an int (that status)
    tvs = {}                  # tv -> the answer of rpc/pantalla_datos
    fotos = {}                # '/storage/v1/object/public/menu-photos/<path>' -> bytes, or an int (that status)
    subida = {}               # path -> how many hours after BASE_FECHA it was uploaded (its Last-Modified)
    con_fecha = True          # False: a server that sends no Last-Modified (and so never answers 304)
    servidas = []             # each photo answer: (path, status, the If-Modified-Since it came with, bytes of body sent)


def fecha(path):
    return email.utils.format_datetime(BASE_FECHA + datetime.timedelta(hours=Estado.subida.get(path, 0)), usegmt=True)


class Manejador(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def responder(self, status, cuerpo=b'', tipo='application/json', extra=None):
        self.send_response(status)
        self.send_header('Content-Type', tipo)
        self.send_header('Content-Length', str(len(cuerpo)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(cuerpo)

    def do_GET(self):
        if self.path.startswith('/rest/v1/menu_items'):
            m = Estado.menu
            return self.responder(m, b'{"message":"falla de prueba"}') if isinstance(m, int) else self.responder(200, json.dumps(m).encode())
        if self.path.startswith('/rest/v1/rpc/pantalla_datos'):
            tv = self.path.split('p_tv=', 1)[1]
            return self.responder(200, json.dumps(Estado.tvs.get(tv) or {'ok': False, 'error': 'apagada'}).encode())
        f = Estado.fotos.get(self.path)
        ims = self.headers.get('If-Modified-Since')
        if f is None:
            Estado.servidas.append((self.path, 400, ims, 0))
            return self.responder(400, b'{"error":"not_found"}')
        if isinstance(f, int):
            Estado.servidas.append((self.path, f, ims, 0))
            return self.responder(f, b'{}')
        marcas = {'Last-Modified': fecha(self.path)} if Estado.con_fecha else {}
        if marcas and ims:
            try:
                igual = email.utils.parsedate_to_datetime(ims) >= email.utils.parsedate_to_datetime(marcas['Last-Modified'])
            except (TypeError, ValueError):
                igual = False
            if igual:
                Estado.servidas.append((self.path, 304, ims, 0))
                self.send_response(304)
                for k, v in marcas.items():
                    self.send_header(k, v)
                self.end_headers()
                return
        Estado.servidas.append((self.path, 200, ims, len(f)))
        self.responder(200, f, 'image/jpeg', marcas)


SERVIDOR = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Manejador)
threading.Thread(target=SERVIDOR.serve_forever, daemon=True).start()
URL = 'http://127.0.0.1:%d' % SERVIDOR.server_address[1]
TMP = tempfile.mkdtemp(prefix='canopy-copiar-fotos-')


def u(p):
    return URL + PUB + p


def correr(nombre, anterior=None):
    """one publish into a new site folder: (exit code, summary text, the list it wrote or None, the folder)"""
    sitio = os.path.join(TMP, nombre)
    os.makedirs(sitio)
    resumen = os.path.join(TMP, nombre + '.md')
    Estado.servidas = []
    cmd = [sys.executable, SCRIPT, '--sitio', sitio, '--supabase', URL, '--clave', 'clave-publica-de-prueba',
           '--resumen', resumen, '--version', 'v-prueba', '--tv', 'promos-1']
    if anterior:
        cmd += ['--anterior', os.path.join(TMP, anterior)]
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    try:
        with open(resumen, encoding='utf-8') as f:
            txt = f.read()
    except OSError:
        txt = ''
    try:
        with open(os.path.join(sitio, 'fotos', 'manifest.json'), encoding='utf-8') as f:
            m = json.load(f)
    except (OSError, ValueError):
        m = None
    if p.returncode != 0:
        print('        (exit %d) %s' % (p.returncode, (p.stderr or p.stdout)[-800:]))
    return p.returncode, txt, m, sitio


def bajados(txt):
    """the number the summary line gives, or None when there is no such line"""
    for linea in txt.splitlines():
        if linea.startswith(LINEA):
            try:
                return int(linea[len(LINEA):].rstrip('.'))
            except ValueError:
                return None
    return None


def fotos_de(servidas):
    return [s for s in servidas if s[0].startswith(PUB)]


def bytes_servidos():
    return sum(s[3] for s in Estado.servidas)


# ---------------------------------------------------------------- the café's photos
LATTE, MOCHA, SLIDE = 'latte-800x600.g.jpg', 'mocha-800x600.g.jpg', 'pantallas/5b1f.jpg'
GRANDES = {LATTE: jpg(1, 2400), 'latte-800x600.t.jpg': jpg(2, 300), MOCHA: jpg(3, 2600), 'mocha-800x600.t.jpg': jpg(4, 320),
           SLIDE: jpg(5, 3000)}
Estado.fotos = {PUB + k: v for k, v in GRANDES.items()}
Estado.menu = [{'id': 1, 'name': 'Latte', 'photo_url': u(LATTE)}, {'id': 2, 'name': 'Mocha', 'photo_url': u(MOCHA)},
               {'id': 3, 'name': 'Agua', 'photo_url': None}]
Estado.tvs = {'promos-1': {'ok': True, 'slides': [{'photo_url': u(SLIDE)}]}}
TODAS = sorted(u(k) for k in GRANDES)
PESO = sum(len(v) for v in GRANDES.values())

try:
    # F1 · the first publish: every photo downloaded whole, each listed with the Last-Modified Storage gave
    c, txt, m1, s1 = correr('s1')
    eq(c, 0, 'F1 the first publish writes its list')
    eq(sorted((m1 or {}).get('fotos') or {}), TODAS, 'F1 every photo of the menu (large and thumbnail) and of the TV is listed')
    eq(sorted(s[1] for s in fotos_de(Estado.servidas)), [200] * 5, 'F1 each photo downloaded once, whole')
    eq([s[2] for s in fotos_de(Estado.servidas)], [None] * 5, 'F1 nothing to compare with: no If-Modified-Since sent')
    eq({k: e.get('modificada') for k, e in ((m1 or {}).get('fotos') or {}).items()},
       {u(k): fecha(PUB + k) for k in GRANDES}, 'F1 each entry keeps the Last-Modified Storage gave («modificada»)')
    eq(bajados(txt), PESO, 'F1 the summary says how many bytes of photos came from Supabase: all of them')
    eq(bytes_servidos(), PESO, 'F1 (the stand-in served exactly that many bytes of photos)')
    ok('Fotos pedidas a Supabase: 5 (5 bajadas enteras; 0 sin cambios' in txt, 'F1 the summary counts 5 asked, 5 downloaded', txt)

    # F2 · a second publish with nothing changed: every photo asked conditionally, 304, NOTHING downloaded
    c, txt, m2, s2 = correr('s2', 's1')
    eq(c, 0, 'F2 the second publish writes its list')
    eq(sorted((s[0][len(PUB):], s[1], s[2]) for s in fotos_de(Estado.servidas)),
       sorted((k, 304, fecha(PUB + k)) for k in GRANDES),
       'F2 each photo asked once with If-Modified-Since (its Last-Modified) and Storage answered 304')
    eq(bytes_servidos(), 0, 'F2 a second publish with nothing changed downloads 0 bytes of photos')
    eq(bajados(txt), 0, 'F2 the summary says 0 bytes came from Supabase')
    ok('Fotos pedidas a Supabase: 5 (0 bajadas enteras; 5 sin cambios' in txt, 'F2 the summary counts 5 unchanged (304)', txt)
    eq((m2 or {}).get('fotos'), (m1 or {}).get('fotos'), 'F2 the same list: the same copies, SHA-256 and Last-Modified')
    eq((m2 or {}).get('origen'), 'menu', 'F2 a normal publish (not an outage)')
    for k, e in ((m2 or {}).get('fotos') or {}).items():
        with open(os.path.join(s2, e['ruta']), 'rb') as f:
            eq(f.read(), Estado.fotos[k[len(URL):]], 'F2 the copy published again is the photo: ' + k[len(URL + PUB):])
    ok('Avisos' not in txt, 'F2 no warning: nothing failed', txt)

    # F3 · Mocha's photo uploaded again at the same address (a newer Last-Modified) and a new product: only those two download
    CHAI = 'chai-800x600.g.jpg'
    mocha_antes = fecha(PUB + MOCHA)
    Estado.fotos[PUB + MOCHA] = jpg(33, 2700)
    Estado.subida[PUB + MOCHA] = 30
    Estado.fotos[PUB + CHAI] = jpg(6, 2100)
    Estado.fotos[PUB + 'chai-800x600.t.jpg'] = jpg(7, 250)
    Estado.menu = Estado.menu + [{'id': 4, 'name': 'Chai', 'photo_url': u(CHAI)}]
    c, txt, m3, s3 = correr('s3', 's2')
    eq(c, 0, 'F3 the publish writes its list')
    servidas = {s[0][len(PUB):]: (s[1], s[2]) for s in fotos_de(Estado.servidas)}
    eq(servidas.get(MOCHA), (200, mocha_antes), 'F3 Mocha asked conditionally; uploaded again since: Storage sent the new bytes')
    eq((servidas.get(CHAI), servidas.get('chai-800x600.t.jpg')), ((200, None), (200, None)), 'F3 the new photo and its thumbnail downloaded whole')
    eq(sorted(k for k, v in servidas.items() if v[0] == 304), sorted([LATTE, 'latte-800x600.t.jpg', 'mocha-800x600.t.jpg', SLIDE]),
       'F3 the unchanged photos: 304, nothing downloaded')
    eq(bajados(txt), 2700 + 6 + 2100 + 6 + 250 + 6, 'F3 the bytes downloaded are those of the changed and the new photos only')
    e = ((m3 or {}).get('fotos') or {}).get(u(MOCHA)) or {}
    eq((e.get('modificada'), e.get('bytes')), (fecha(PUB + MOCHA), 2706), 'F3 Mocha listed with its new bytes and Last-Modified')
    with open(os.path.join(s3, e.get('ruta', 'x')), 'rb') as f:
        eq(f.read(), Estado.fotos[PUB + MOCHA], 'F3 the copy of Mocha is the new photo, never the old one')
    viejo = ((m2 or {}).get('fotos') or {}).get(u(MOCHA), {}).get('ruta')
    ok(viejo and not os.path.exists(os.path.join(s3, viejo)), 'F3 the old copy of Mocha is not in the new site')

    # F4 · a copy that does not match its SHA-256, and an entry listed without a Last-Modified: both downloaded whole
    shutil.copytree(s3, os.path.join(TMP, 's3b'))
    mb = json.load(open(os.path.join(TMP, 's3b', 'fotos', 'manifest.json'), encoding='utf-8'))
    with open(os.path.join(TMP, 's3b', mb['fotos'][u(LATTE)]['ruta']), 'ab') as f:
        f.write(b'\x00')                                   # the published file damaged
    mb['fotos'][u(SLIDE)].pop('modificada', None)          # an older list, without the date
    with open(os.path.join(TMP, 's3b', 'fotos', 'manifest.json'), 'w', encoding='utf-8') as f:
        json.dump(mb, f)
    c, txt, m4, s4 = correr('s4', 's3b')
    servidas = {s[0][len(PUB):]: (s[1], s[2]) for s in fotos_de(Estado.servidas)}
    eq(servidas.get(LATTE), (200, None), 'F4 a copy that does not match its SHA-256 is never published again: downloaded whole')
    eq(servidas.get(SLIDE), (200, None), 'F4 a copy listed without a Last-Modified is never published again unconfirmed: downloaded whole')
    eq(bajados(txt), len(GRANDES[LATTE]) + len(GRANDES[SLIDE]), 'F4 only those two cost bytes')
    for k in (LATTE, SLIDE):
        e = ((m4 or {}).get('fotos') or {}).get(u(k)) or {}
        with open(os.path.join(s4, e.get('ruta', 'x')), 'rb') as f:
            eq(f.read(), Estado.fotos[PUB + k], 'F4 the copy of %s is the photo as Storage has it' % k)
        eq(e.get('modificada'), fecha(PUB + k), 'F4 %s listed again with its Last-Modified' % k)

    # F5 · one photo fails (503) with a good copy: the copy is kept with its Last-Modified; the next publish asks with it
    Estado.fotos[PUB + LATTE] = 503
    c, txt, m5, s5 = correr('s5', 's4')
    eq(c, 0, 'F5 the publish goes on')
    ok('no se pudo bajar (503' in txt and 'se reutiliza la copia anterior' in txt, 'F5 the summary names the photo kept from before', txt)
    eq((((m5 or {}).get('fotos') or {}).get(u(LATTE)) or {}).get('modificada'), fecha(PUB + LATTE), 'F5 the kept copy keeps its Last-Modified')
    Estado.fotos[PUB + LATTE] = GRANDES[LATTE]
    c, txt, m6, s6 = correr('s6', 's5')
    eq([(s[1], s[2]) for s in fotos_de(Estado.servidas) if s[0] == PUB + LATTE], [(304, fecha(PUB + LATTE))],
       'F5 back in service: asked with the Last-Modified it kept, 304')
    eq(bajados(txt), 0, 'F5 nothing changed since: 0 bytes')

    # F6 · an outage (the menu cannot be read): every copy kept with its Last-Modified, nothing asked; then 304s again
    Estado.menu, menu = 503, Estado.menu
    c, txt, m7, s7 = correr('s7', 's6')
    eq(((m7 or {}).get('origen'), c), ('reutilizado', 0), 'F6 the outage keeps the copies published now')
    eq(fotos_de(Estado.servidas), [], 'F6 no photo asked for during the outage')
    eq(bajados(txt), 0, 'F6 the summary says 0 bytes')
    eq({k: e.get('modificada') for k, e in ((m7 or {}).get('fotos') or {}).items()},
       {k: e.get('modificada') for k, e in ((m6 or {}).get('fotos') or {}).items()}, 'F6 each copy kept keeps its Last-Modified')
    Estado.menu = menu
    c, txt, m8, s8 = correr('s8', 's7')
    eq(sorted(set(s[1] for s in fotos_de(Estado.servidas))), [304], 'F6 the publish after the outage: every photo 304')
    eq(bajados(txt), 0, 'F6 the publish after the outage downloads 0 bytes')
    eq((m8 or {}).get('fotos'), (m6 or {}).get('fotos'), 'F6 the same list as before the outage')

    # F7 · a server that sends no Last-Modified: nothing can be confirmed, so every photo is downloaded whole each time
    Estado.con_fecha = False
    c, txt, m9, s9 = correr('s9', 's8')
    eq(sorted(set(s[1] for s in fotos_de(Estado.servidas))), [200], 'F7 a server that never answers 304: every photo downloaded whole')
    ok(all('modificada' not in e for e in ((m9 or {}).get('fotos') or {}).values()), 'F7 no Last-Modified to keep')
    c, txt, m10, s10 = correr('s10', 's9')
    eq([(s[1], s[2]) for s in fotos_de(Estado.servidas)], [(200, None)] * 7, 'F7 the next publish downloads each photo whole again: no blind reuse')
    eq(bajados(txt), bytes_servidos(), 'F7 and the summary says how many bytes that cost')

    # F8 · a list altered on gh-pages (amendment to D-083): an entry whose «modificada» is not an HTTP date, or is a date
    #      in the future, never pins its copy (Storage would answer 304 to it): no If-Modified-Since is sent and the photo
    #      is downloaded whole, listed again with Storage's own Last-Modified. A server's Last-Modified in the future is
    #      not kept either
    Estado.con_fecha = True
    c, txt, m11, s11 = correr('s11', 's10')
    eq(sorted(set(s[1] for s in fotos_de(Estado.servidas))), [200], 'F8 fixture: dates again, every photo downloaded and listed with its date')
    shutil.copytree(s11, os.path.join(TMP, 's11b'))
    mb = json.load(open(os.path.join(TMP, 's11b', 'fotos', 'manifest.json'), encoding='utf-8'))
    mb['fotos'][u(LATTE)]['modificada'] = 'no es una fecha'
    mb['fotos'][u(SLIDE)]['modificada'] = 'Fri, 01 Jan 2100 00:00:00 GMT'
    with open(os.path.join(TMP, 's11b', 'fotos', 'manifest.json'), 'w', encoding='utf-8') as f:
        json.dump(mb, f)
    antes_t = fecha(PUB + 'mocha-800x600.t.jpg')
    Estado.subida[PUB + 'mocha-800x600.t.jpg'] = 24 * 400          # its server says it was uploaded in the future
    c, txt, m12, s12 = correr('s12', 's11b')
    servidas = {s[0][len(PUB):]: (s[1], s[2]) for s in fotos_de(Estado.servidas)}
    eq(servidas.get(LATTE), (200, None), 'F8 an entry whose «modificada» is not a date: no If-Modified-Since, downloaded whole')
    eq(servidas.get(SLIDE), (200, None), 'F8 an entry dated in the future (2100): no If-Modified-Since, downloaded whole')
    eq(servidas.get('mocha-800x600.t.jpg'), (200, antes_t), 'F8 (a photo «uploaded again» since its copy: asked with the date it had, downloaded)')
    otras = sorted(set(v[0] for k, v in servidas.items() if k not in (LATTE, SLIDE, 'mocha-800x600.t.jpg')))
    eq(otras, [304], 'F8 the others: 304, as always')
    for k in (LATTE, SLIDE):
        e = ((m12 or {}).get('fotos') or {}).get(u(k)) or {}
        eq(e.get('modificada'), fecha(PUB + k), 'F8 %s listed again with Storage\'s Last-Modified' % k)
    ok('modificada' not in (((m12 or {}).get('fotos') or {}).get(u('mocha-800x600.t.jpg')) or {}),
       'F8 a Last-Modified in the future from the server is not kept (the next publish downloads it whole)')
finally:
    SERVIDOR.shutdown()
    shutil.rmtree(TMP, ignore_errors=True)

print('  %d passed, %d failed' % (PASS, FAIL))
sys.exit(1 if FAIL else 0)
