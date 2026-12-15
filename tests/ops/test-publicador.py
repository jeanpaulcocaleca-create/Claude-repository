#!/usr/bin/env python3
"""Canopy OS · the publisher of the public site (ops/publicador/publicar.py, version 7 «Sitio público separado»), against a
small stand-in for Supabase in this process (no network, no account): what it writes and in which order, that it writes
nothing when nothing changed (but a heartbeat), that it fails closed (a bad shape, wrong counts, a sudden drop, an older
read, an error: nothing written, the last good copy kept, exit 3), Supabase not answering with a copy published (D-083,
on a simulated clock: red only when the outage starts, when the copy passes 8 hours and once a day; green in between,
saying the copy is kept; its own failures red every time), the photos (whole, only from the project's
public Storage, the previous copy kept when one fails, a refused one remembered and not asked for again before its time,
one too big by its Content-Length never downloaded), the tiny question before the read (rpc/sitio_vivo with the stamp of
the last publication: unchanged, the read is skipped), the key (never a secret one), and the GitHub workflow file.
    python3 tests/ops/test-publicador.py
The same script against the real database functions (rpc/sitio_publicacion of migration 0047) and the pages reading what
it wrote: browser spec tests/e2e/specs/480_sitio_publico.spec.js."""
import base64
import contextlib
import copy
import datetime
import hashlib
import importlib.util
import io
import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import socket
import ssl
import tempfile
import threading
import time
import http.client
import urllib.error
import urllib.parse

RAIZ = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SCRIPT = os.path.join(RAIZ, 'ops', 'publicador', 'publicar.py')
PASS = FAIL = 0


def ok(cond, label, detail=None):
    global PASS, FAIL
    if cond:
        PASS += 1
    else:
        FAIL += 1
        print('  FAIL  %s%s' % (label, ('\n        ' + str(detail)) if detail is not None else ''))


def eq(got, want, label):
    ok(got == want, label, 'got %r, want %r' % (got, want))


def b64u(o):
    return base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip('=')


def jwt(payload):
    return b64u({'alg': 'HS256', 'typ': 'JWT'}) + '.' + b64u(payload) + '.c2lnbmF0dXJlLWRlLXBydWViYQ'


ANON = jwt({'iss': 'canopy-local-tests', 'role': 'anon'})
PNG = b'\x89PNG\r\n\x1a\n' + b'\x00' * 40 + b'IEND\xaeB`\x82'


def png(n):
    return b'\x89PNG\r\n\x1a\n' + bytes([n % 256]) * 64 + b'IEND\xaeB`\x82'


# ---------------------------------------------------------------- the stand-in
class Estado:
    publicacion = None        # the answer of rpc/sitio_publicacion (dict), or an int (that status), or 'cuelga' (no answer
                              # within the client's time), or 'basura' (200 with a page that is not JSON), or
                              # ('estado', status, body) (that status with that body: PostgREST's JSON error with its code)
    vivo = None               # the answer of rpc/sitio_vivo?p_pagina=publicador: None = as the database would give it (from
                              # publicacion), or an int (that status), or 'cuelga' / 'basura' as above
    fotos = {}                # '/storage/v1/object/public/<bucket>/<path>' -> bytes, or an int (that status), or ('redirige', url),
                              # or ('tipo', Content-Type, bytes), or ('largo', Content-Length it claims)
    pedidos = []
    servidas = []             # each photo answer: (path, status, the If-Modified-Since it came with); Storage's ETag (of the
                              # bytes) and Last-Modified (of the upload: subir() moves it on) are sent, and an If-Modified-Since
                              # not older than the upload answered 304 with no body, as Storage does
    subidas = {}              # path -> how many times it was uploaded again (its Last-Modified)
    con_etag = True           # False: a server that sends no ETag nor Last-Modified (and so never answers 304)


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

    def especial(self, p):
        """an int (that status), 'cuelga' (silent past the client's time) or 'basura' (200, not JSON): answered here"""
        if p == 'cuelga':
            time.sleep(2.5)
            try:
                self.responder(503, b'{}')
            except OSError:
                pass
            return True
        if p == 'basura':
            self.responder(200, b'<html>no es la base</html>', 'text/html')
            return True
        if isinstance(p, int):
            self.responder(p, b'{"message":"falla de prueba"}')
            return True
        if isinstance(p, tuple) and p[0] == 'estado':
            self.responder(p[1], p[2])
            return True
        return False

    def do_GET(self):
        Estado.pedidos.append((self.path, self.headers.get('apikey')))
        if self.path.startswith('/rest/v1/rpc/sitio_publicacion'):
            p = Estado.publicacion
            if self.especial(p):
                return
            return self.responder(200, json.dumps(p).encode())
        if self.path.startswith('/rest/v1/rpc/sitio_vivo'):
            q = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
            p = Estado.vivo if Estado.vivo is not None else Estado.publicacion
            if self.especial(p):
                return
            if q.get('p_pagina') != ['publicador']:
                return self.responder(400, b'{"message":"pagina"}')
            if q.get('p_h') == [p['sello']]:
                return self.responder(200, json.dumps({'v': 1, 'now': p['now'], 'igual': True}).encode())
            return self.responder(200, json.dumps({'v': 1, 'now': p['now'], 'igual': False, 'h': p['sello']}).encode())
        f = Estado.fotos.get(self.path)
        if f is None:
            return self.responder(400, b'{"error":"not_found"}')
        if isinstance(f, int):
            return self.responder(f, b'{}')
        cuerpo = f[2] if isinstance(f, tuple) and f[0] == 'tipo' else f if isinstance(f, bytes) else None
        etag = '"%s"' % hashlib.sha256(cuerpo).hexdigest()[:20] if cuerpo is not None else '"largo-%s"' % f[1] if f[0] == 'largo' else None
        subida = 'Wed, %02d Dec 2026 12:00:00 GMT' % (9 + Estado.subidas.get(self.path, 0))
        marcas = {'ETag': etag, 'Last-Modified': subida} if etag and Estado.con_etag else {}
        ims = self.headers.get('If-Modified-Since')
        if marcas and ims and ims[5:7] >= subida[5:7]:
            Estado.servidas.append((self.path, 304, ims))
            self.send_response(304)
            for k, v in marcas.items():
                self.send_header(k, v)
            self.end_headers()
            return
        if cuerpo is not None or (isinstance(f, tuple) and f[0] == 'largo'):
            Estado.servidas.append((self.path, 200, ims))
        if isinstance(f, tuple) and f[0] == 'tipo':
            try:
                return self.responder(200, f[2], f[1], marcas)
            except OSError:
                return                      # the publisher stopped reading (a refusal by its headers or first bytes)
        if isinstance(f, tuple) and f[0] == 'largo':
            # a body far bigger than a photo may be, by its own Content-Length: only its first bytes are ever sent
            self.send_response(200)
            self.send_header('Content-Type', 'image/png')
            self.send_header('Content-Length', str(f[1]))
            for k, v in marcas.items():
                self.send_header(k, v)
            self.end_headers()
            try:
                self.wfile.write(png(1))
            except OSError:
                pass
            return
        if isinstance(f, tuple):
            return self.responder(302, b'', extra={'Location': f[1]})
        return self.responder(200, f, 'image/png', marcas)


SRV = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Manejador)
threading.Thread(target=SRV.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:%d' % SRV.server_address[1]
PUB = BASE + '/storage/v1/object/public/menu-photos/'


# ---------------------------------------------------------------- a read as rpc/sitio_publicacion gives it
def uid(n):
    return '00000000-0000-4000-8000-%012d' % n


def texto(o):
    """a part as the database gives it: its exact text (jsonb::text there; any JSON text here)"""
    return json.dumps(o, ensure_ascii=False)


def sello(t):
    """its stamp: the SHA-256 of that text (what every page checks before using a part)"""
    return hashlib.sha256(t.encode('utf-8')).hexdigest()


def parte(o, **extra):
    t = texto(o)
    return dict({'sello': sello(t), 'texto': t}, **extra)


def lectura(productos=10, ahora='2026-12-09T15:00:00.000000+00:00', precio=2500, agotados=(), foto_de=None):
    cats = []
    for c in range(3):
        items = []
        for i in range(productos):
            if i % 3 != c:
                continue
            items.append({'id': uid(100 + i), 'name': 'Producto %d' % i, 'name_es': None, 'description': 'Rico', 'description_es': None,
                          'price_crc': precio + i, 'photo_url': (foto_de(i) if foto_de else (PUB + 'p%d.png' % i if i < 6 else None)),
                          'available': i not in agotados, 'featured': i == 0, 'sort': i})
        cats.append({'id': uid(c + 1), 'name': 'Categoría %d' % c, 'sort': c, 'menu_items': items})
    tv = {'ok': True, 'tv': {'id': 'promos-1', 'kind': 'promos'}, 'slides': [{'id': 1, 'kind': 'marca', 'photo_url': PUB + 'pantallas/marca.png'}]}
    todos = [i for c in cats for i in c['menu_items']]
    menu_sin = [dict(c, menu_items=[{k: v for k, v in i.items() if k != 'available'} for i in c['menu_items']]) for c in cats]
    return sellar({'v': 1, 'now': ahora,
            'menu': parte(menu_sin, agotados=sorted(i['id'] for i in todos if not i['available'])),
            'tablero': parte({'ajustes': {'mode': 'cycle', 'rotation': 'auto', 'menu_seconds': 25, 'slide_seconds': 8,
                                          'tagline': 'café', 'theme': 'auto'}, 'grupos': []}),
            'pantallas': {'promos-1': parte(tv)},
            'cuentas': {'categorias': len(cats), 'productos': len(todos), 'disponibles': sum(1 for i in todos if i['available']),
                        'con_foto': sum(1 for i in todos if i['photo_url']), 'grupos': 0, 'pantallas': 1}})


def resumen_de(lec):
    """the stamp of the whole publication, as canopy._sitio_resumen gives it: the parts' stamps and the sold-out list"""
    return sello(json.dumps({'agotados': lec['menu']['agotados'], 'menu': lec['menu']['sello'], 'tablero': lec['tablero']['sello'],
                             'pantallas': {tv: pt['sello'] for tv, pt in lec['pantallas'].items()}}, sort_keys=True))


def sellar(lec):
    lec['sello'] = resumen_de(lec)
    return lec


def cambiar(lec, que, f):
    """a read with one part's content changed (its text and stamp follow, as the database would give them)"""
    d = json.loads(lec[que]['texto'])
    f(d)
    lec[que] = dict(lec[que], **parte(d))
    return sellar(lec)


def subir(fotos, ruta, valor):
    """the owner uploads a photo again at the same address (the Storage dashboard): a new Last-Modified"""
    fotos[ruta] = valor
    Estado.subidas[ruta] = Estado.subidas.get(ruta, 0) + 1


def fotos_pedidas_a_supabase():
    return [p for p, _ in Estado.pedidos if p.startswith('/storage/')]


def fotos_base():
    d = {'/storage/v1/object/public/menu-photos/p%d.png' % i: png(i) for i in range(6)}
    d['/storage/v1/object/public/menu-photos/pantallas/marca.png'] = png(99)
    return d


def correr(salida, *extra, clave=ANON, origen=True):
    args = [sys.executable, SCRIPT, '--salida', salida, '--resumen', os.path.join(salida, '..', 'resumen.md')]
    if origen:
        o = os.path.join(salida, '..', 'origen.json')
        with open(o, 'w') as f:
            json.dump({'url': BASE, 'clave': clave}, f)
        args += ['--origen', o]
    r = subprocess.run(args + list(extra), capture_output=True, text=True, env=dict(os.environ, CANOPY_COPIAR_FOTOS=''))
    return r.returncode, r.stdout + r.stderr


def leer(salida, ruta):
    with open(os.path.join(salida, ruta), 'rb') as f:
        return f.read()


def man(salida):
    return json.loads(leer(salida, 'manifiesto.json'))


def foto_de_copia(salida, m):
    return json.loads(leer(salida, m['archivos']['fotos']))['fotos']


def todo(salida):
    """every file with its bytes: to see that a refusal wrote nothing"""
    out = {}
    for d, _, fs in os.walk(salida):
        for f in fs:
            p = os.path.join(d, f)
            out[os.path.relpath(p, salida)] = (open(p, 'rb').read(), os.stat(p).st_mtime_ns)
    return out


def nuevo():
    d = tempfile.mkdtemp(prefix='canopy-publicador-')
    s = os.path.join(d, 'publico')
    os.makedirs(s)
    return s


try:
    # P1 the first publish ------------------------------------------------------------------------------------------
    Estado.publicacion, Estado.fotos = lectura(), fotos_base()
    s = nuevo()
    Estado.pedidos = []
    code, out = correr(s)
    eq(code, 0, 'P1 the first publish: exit 0')
    ok('**Publicado:**' in out, 'P1 the summary says what was published', out)
    m = man(s)
    eq(sorted(m), ['archivos', 'cuentas', 'hecho_en', 'historial', 'leido_en', 'origen', 'publicador', 'sello', 'sellos', 'v'], 'P1 the manifest\'s keys')
    eq(m['sello'], Estado.publicacion['sello'], 'P1 the manifest keeps the stamp of the whole publication (the next run\'s tiny question)')
    ok('Fotos pedidas a Supabase en esta vuelta: 7' in out, 'P1 the summary says how many photos were asked of Supabase', out)
    eq(m['leido_en'], '2026-12-09T15:00:00.000000+00:00', 'P1 the manifest says when the database was read (its own clock)')
    eq(m['sellos']['menu'], Estado.publicacion['menu']['sello'], 'P1 the menu\'s stamp as the database gave it')
    eq(m['cuentas'], Estado.publicacion['cuentas'], 'P1 the counts')
    ok(all(re.match(r'^datos/(menu|tablero|fotos)-[0-9a-f]{16}\.json$', m['archivos'][k]) for k in ('menu', 'tablero', 'fotos')),
       'P1 each part in a file named by its content', m['archivos'])
    ok(re.match(r'^datos/pantalla-promos-1-[0-9a-f]{16}\.json$', m['archivos']['pantallas']['promos-1']), 'P1 each TV in its own file')
    menu = json.loads(leer(s, m['archivos']['menu']))
    eq((menu['v'], menu['sello'], menu['texto'], menu['agotados']), (1, m['sellos']['menu'], Estado.publicacion['menu']['texto'], []),
       'P1 the menu file: exactly the text the database stamped, unchanged')
    eq(hashlib.sha256(menu['texto'].encode('utf-8')).hexdigest(), menu['sello'], 'P1 … so a page can check it: SHA-256(texto) = sello')
    pt = json.loads(leer(s, m['archivos']['pantallas']['promos-1']))
    eq((pt['texto'], pt['sello']), (Estado.publicacion['pantallas']['promos-1']['texto'], Estado.publicacion['pantallas']['promos-1']['sello']),
       'P1 the TV\'s file: its pantalla_datos text and stamp')
    eq(len(fotos_pedidas_a_supabase()), 7, 'P1 the first run fetches each photo once')
    fl = foto_de_copia(s, m)
    eq(len(fl), 7, 'P1 seven photos listed (six products, one TV photo)')
    e = fl[PUB + 'p0.png']
    eq((e['bytes'], e['sha256'], leer(s, e['ruta'])), (len(png(0)), hashlib.sha256(png(0)).hexdigest(), png(0)), 'P1 a photo copied whole, by its SHA-256')
    ok(re.match(r'^fotos/[0-9a-f]{20}\.png$', e['ruta']), 'P1 the photo named by its content', e['ruta'])
    ok(os.path.isfile(os.path.join(s, '.nojekyll')), 'P1 .nojekyll (GitHub Pages serves the files as they are)')
    ok('Cache-Control: no-store' in leer(s, '_headers').decode() and 'Access-Control-Allow-Origin: *' in leer(s, '_headers').decode(),
       'P1 _headers (Cloudflare Pages: the manifest never cached, any origin may read)')
    ok(all(k == ANON for p, k in Estado.pedidos if p.startswith('/rest/')), 'P1 the database read with the public key only')
    ok(not any(k for p, k in Estado.pedidos if p.startswith('/storage/')), 'P1 the photos fetched without any key')
    t1 = os.stat(os.path.join(s, 'manifiesto.json')).st_mtime_ns
    ok(all(os.stat(os.path.join(s, r)).st_mtime_ns <= t1 for r in [m['archivos']['menu'], m['archivos']['fotos'], e['ruta']]),
       'P1 the manifest written last (the switch to the new copy)')

    # P2 nothing changed: nothing written --------------------------------------------------------------------------
    antes = todo(s)
    Estado.publicacion = lectura(ahora='2026-12-09T15:10:00.000000+00:00')
    Estado.pedidos = []
    code, out = correr(s)
    eq(code, 0, 'P2 nothing changed: exit 0')
    ok('**Sin cambios:**' in out, 'P2 says so', out)
    eq(todo(s), antes, 'P2 not one file written (no commit, no deploy)')
    eq(fotos_pedidas_a_supabase(), [], 'P2 not one photo asked of Supabase again (no egress for photos already copied)')
    ok('Fotos pedidas a Supabase en esta vuelta: 0' in out, 'P2 «Sin cambios» also says how many photos were asked for (review 2026-12-10)', out)
    eq([p.split('?')[0] for p, _ in Estado.pedidos], ['/rest/v1/rpc/sitio_vivo'],
       'P2 only the tiny question was asked (rpc/sitio_vivo with the last stamp): the whole read is skipped')
    ok(any('p_h=' + m['sello'] in p for p, _ in Estado.pedidos), 'P2 … with the stamp the manifest keeps')
    Estado.pedidos = []
    correr(s)
    eq(fotos_pedidas_a_supabase(), [], 'P2 … nor on the run after')

    # P3 the heartbeat: the manifest again, with the new reading time ---------------------------------------------
    Estado.publicacion = lectura(ahora='2026-12-09T21:30:00.000000+00:00')
    code, out = correr(s, '--latido', '6')
    eq(code, 0, 'P3 the heartbeat: exit 0')
    ok('**Latido:**' in out, 'P3 says so', out)
    m3 = man(s)
    eq((m3['leido_en'], m3['archivos']), ('2026-12-09T21:30:00.000000+00:00', m['archivos']), 'P3 the same files, the new reading time')

    # P4 a change: a new file, the previous one kept, the one before goes --------------------------------------------
    Estado.publicacion = lectura(ahora='2026-12-09T21:40:00.000000+00:00', precio=2600)
    Estado.pedidos = []
    code, out = correr(s)
    m4 = man(s)
    eq(fotos_pedidas_a_supabase(), [], 'P4 a price changed: the photos are not asked for again')
    ok('Fotos pedidas a Supabase en esta vuelta: 0' in out, 'P4 the summary says how many photos were asked for', out)
    ok(code == 0 and m4['archivos']['menu'] != m['archivos']['menu'], 'P4 a price changed: a new menu file', out)
    ok(os.path.isfile(os.path.join(s, m['archivos']['menu'])), 'P4 the previous menu file stays (a page that read the previous manifest finds it)')
    Estado.publicacion = lectura(ahora='2026-12-09T21:50:00.000000+00:00', precio=2700)
    code, out = correr(s)
    m5 = man(s)
    ok(not os.path.isfile(os.path.join(s, m['archivos']['menu'])) and os.path.isfile(os.path.join(s, m4['archivos']['menu'])),
       'P4 another change: the file two generations back goes, the previous one stays')
    ok(os.path.isfile(os.path.join(s, e['ruta'])), 'P4 the photos still listed stay')

    # P5..P13 fail closed: exit 3, not one file written, the last good copy kept and named -----------------------------
    def rechazo(label, pub, patron, *extra, fotos=None):
        Estado.publicacion = pub
        if fotos is not None:
            Estado.fotos = fotos
        antes = todo(s)
        code, out = correr(s, *extra)
        eq(code, 3, label + ': exit 3')
        ok('**NO se publicó:**' in out and re.search(patron, out) and 'Se mantiene la copia publicada de 2026-12-09T21:50:00' in out,
           label + ': says why, and that the last good copy stays', out)
        eq(todo(s), antes, label + ': not one file written')
        Estado.fotos = fotos_base()

    bad = cambiar(lectura(ahora='2026-12-09T22:00:00+00:00'), 'menu', lambda d: d[0]['menu_items'][0].update(cost=900))
    rechazo('P5 an unknown column in a product (an internal one leaking)', bad, r'sobran: cost')
    bad = cambiar(lectura(ahora='2026-12-09T22:00:00+00:00'), 'tablero', lambda d: d['ajustes'].pop('theme'))
    rechazo('P5 a key missing', bad, r'faltan: theme')
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['cuentas']['productos'] = 11
    rechazo('P6 counts that do not match what came', bad, r'conteos no coinciden')
    bad = cambiar(lectura(ahora='2026-12-09T22:00:00+00:00'), 'menu', lambda d: d.clear())
    bad['cuentas'].update(categorias=0, productos=0, disponibles=0, con_foto=0)
    rechazo('P7 an empty menu', bad, r'menú llegó vacío')
    bad = lectura(productos=0, ahora='2026-12-09T22:00:00+00:00')
    rechazo('P7 categories without one product', bad, r'trae 0 productos')
    rechazo('P7 a sudden drop (10 products to 6)', lectura(productos=6, ahora='2026-12-09T22:00:00+00:00'), r'baja repentina.*productos: 10 → 6')
    rechazo('P8 everything sold out at once', lectura(ahora='2026-12-09T22:00:00+00:00', agotados=range(10)), r'todo agotado a la vez')
    rechazo('P9 a read older than the published one', lectura(ahora='2026-12-09T20:00:00+00:00'), r'más vieja que la publicada')
    # (P10, the database not answering, is no longer «exit 3 every run»: see P24, Supabase silent, on a simulated clock)
    rechazo('P10 the database answers 404 to the tiny question (its function missing: not an outage)', 404,
            r'no se pudo preguntar a la base si algo cambió \(404')
    Estado.vivo = {'v': 1, 'now': '2026-12-09T22:00:00+00:00', 'sello': '0' * 64}
    rechazo('P10 … or 401 only to the whole read (the key refused: not an outage)', 401, r'no se pudo leer la publicación \(401')
    rechazo('P10 … or 200 with a page that is not JSON', 'basura', r'no se pudo leer la publicación')
    Estado.vivo = None
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['pantallas']['promos-1'] = parte(dict(json.loads(bad['pantallas']['promos-1']['texto']), now='2026-12-09T22:00:00+00:00'))
    rechazo('P11 a TV\'s data with its clock (its stamp would never match)', bad, r'TV promos-1 trae datos inválidos')
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['menu']['sello'] = 'no-es-un-sello'
    rechazo('P11 a stamp not well formed', bad, r'sello de el menú no es válido')
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['menu']['texto'] = bad['menu']['texto'].replace('2500', '1')
    rechazo('P11 a text that is not what its stamp says (changed on the way)', bad, r'no corresponde a su contenido')
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['tablero']['sello'] = sello('otra cosa')
    rechazo('P11 … the board\'s too', bad, r'sello de el tablero no corresponde')
    bad = lectura(ahora='2026-12-09T22:00:00+00:00')
    bad['menu']['agotados'] = [uid(999)]
    rechazo('P11 a sold-out list with a product not on the menu', bad, r'agotados no es de productos')

    # P12 a real drop, accepted once by hand ----------------------------------------------------------------------------
    Estado.publicacion = lectura(productos=6, ahora='2026-12-09T22:10:00+00:00')
    code, out = correr(s, '--aceptar-baja')
    ok(code == 0 and 'Baja aceptada a mano: productos: 10 → 6' in out and man(s)['cuentas']['productos'] == 6,
       'P12 a real drop published with --aceptar-baja, and said', out)

    # P13 photos: those already copied are never asked for again (an address never changes its content); a NEW one that
    #     fails is left out (the pages show it from Supabase) and tried again next run; none from outside Storage; no
    #     redirect elsewhere --------------------------------------------------------------------------------------------
    f = fotos_base()
    f['/storage/v1/object/public/menu-photos/p1.png'] = 500                    # copied before: not even asked for
    f['/storage/v1/object/public/menu-photos/n7.png'] = 500
    f['/storage/v1/object/public/menu-photos/n8.png'] = ('redirige', 'http://otro.invalid/n8.png')
    f['/storage/v1/object/public/menu-photos/n9.png'] = png(9)
    Estado.fotos = f
    nuevas = {7: 'n7.png', 8: 'n8.png', 9: 'n9.png'}
    Estado.publicacion = lectura(productos=10, ahora='2026-12-09T22:20:00+00:00', precio=3000,
                                 foto_de=lambda i: 'https://otro.invalid/x.png' if i == 5 else PUB + (nuevas.get(i) or 'p%d.png' % i) if i != 6 else None)
    Estado.pedidos = []
    code, out = correr(s, '--aceptar-baja')
    fl = foto_de_copia(s, man(s))
    pedidas = fotos_pedidas_a_supabase()
    ok(code == 0 and PUB + 'p1.png' in fl and leer(s, fl[PUB + 'p1.png']['ruta']) == png(1), 'P13 a photo copied before stays, from its previous copy', out)
    eq(sorted(pedidas), sorted('/storage/v1/object/public/menu-photos/' + n for n in nuevas.values()), 'P13 only the NEW photos are asked of Supabase')
    ok(PUB + 'n7.png' not in fl and 'n7.png: no se pudo bajar (500' in out and 'no se pide otra vez antes de 2026-12-09T22:30:00+00:00' in out,
       'P13 a new photo that fails is left out (Supabase shows it), the summary names it and when it is tried again (10 min)', out)
    fa = json.loads(leer(s, man(s)['archivos']['fotos']))['fallidas']
    eq(sorted((u.rsplit('/', 1)[1], e['veces'], e['otra_vez']) for u, e in fa.items()),
       [('n7.png', 1, '2026-12-09T22:30:00+00:00'), ('n8.png', 1, '2026-12-10T22:20:00+00:00')],
       'P13 the failures remembered in the photo list: a 500 in 10 minutes, a redirection elsewhere in a day')
    ok(PUB + 'n8.png' not in fl and 'redirige a otro servidor' in out, 'P13 a redirection to another server is not followed', out)
    ok(PUB + 'n9.png' in fl and leer(s, fl[PUB + 'n9.png']['ruta']) == png(9), 'P13 a new photo that answers is copied whole')
    ok('https://otro.invalid/x.png' not in fl and 'no es del depósito público del proyecto' in out, 'P13 a photo outside the project\'s Storage is not copied')
    f['/storage/v1/object/public/menu-photos/n7.png'] = png(7)
    Estado.pedidos = []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-09T22:25:00+00:00')
    code, out = correr(s)
    eq((code, fotos_pedidas_a_supabase(), [p.split('?')[0] for p, _ in Estado.pedidos]), (0, [], ['/rest/v1/rpc/sitio_vivo']),
       'P13 five minutes later: nothing asked for (the failed photos wait their turn; nothing changed)')
    Estado.pedidos = []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-09T22:31:00+00:00')
    code, out = correr(s)
    eq(fotos_pedidas_a_supabase(), ['/storage/v1/object/public/menu-photos/n7.png'],
       'P13 eleven minutes later: only the photo whose turn came is asked for again (the redirected one waits its day)')
    ok(PUB + 'n7.png' in foto_de_copia(s, man(s)), 'P13 … and the one that answers now is copied (a new photo list published)', out)
    Estado.fotos = fotos_base()

    # P17 the photo budget: at most --fotos-max new photos a run, none past --fotos-segundos; the data always published ----
    s3 = nuevo()
    Estado.publicacion, Estado.fotos, Estado.pedidos = lectura(), fotos_base(), []
    code, out = correr(s3, '--fotos-max', '3')
    ok(code == 0 and len(fotos_pedidas_a_supabase()) == 3 and len(foto_de_copia(s3, man(s3))) == 3 and '4 fotos nuevas quedan para las próximas vueltas' in out,
       'P17 three new photos at most this run; the other four said to wait (the pages show them from Supabase)', out)
    eq(man(s3)['sellos']['menu'], Estado.publicacion['menu']['sello'], 'P17 … the data published all the same')
    Estado.pedidos = []
    Estado.publicacion = lectura(ahora='2026-12-09T15:10:00.000000+00:00')
    code, out = correr(s3, '--fotos-segundos', '0')
    ok(code == 0 and fotos_pedidas_a_supabase() == [] and '4 fotos nuevas quedan' in out and '**Sin cambios:**' in out,
       'P17 no time left: no photo asked for, nothing else changed so nothing written', out)
    ok('Fotos pedidas a Supabase en esta vuelta: 0.' in out and 'Bytes de fotos bajados de Supabase en esta vuelta: 0.' in out
       and [p.split('?')[0] for p, _ in Estado.pedidos] == ['/rest/v1/rpc/sitio_vivo', '/rest/v1/rpc/sitio_publicacion'],
       'P17 … the whole read (photos waiting) that finds nothing changed says how many photos and bytes it asked for too', out)
    Estado.pedidos = []
    code, out = correr(s3)
    ok(code == 0 and len(fotos_pedidas_a_supabase()) == 4 and len(foto_de_copia(s3, man(s3))) == 7, 'P17 the next run copies the four left', out)
    Estado.pedidos = []
    code, out = correr(s3)
    eq((code, [p.split('?')[0] for p, _ in Estado.pedidos]), (0, ['/rest/v1/rpc/sitio_vivo']), 'P17 … and then nothing is left: the tiny question only')
    shutil.rmtree(os.path.dirname(s3), ignore_errors=True)

    # P19 a photo the publisher refuses for its content (review 2026-12-10, B1): remembered, not downloaded again on every run ----
    s5 = nuevo()
    AVIF = b'\x00\x00\x00\x1cftypavif' + b'\x00' * 2000
    f = fotos_base()
    f['/storage/v1/object/public/menu-photos/p1.png'] = ('tipo', 'application/octet-stream', png(1))   # an old upload with no type
    f['/storage/v1/object/public/menu-photos/p2.avif'] = ('tipo', 'image/avif', AVIF)                  # a format the pages cannot be sure of
    f['/storage/v1/object/public/menu-photos/p3.png'] = ('largo', 16 * 1024 * 1024 + 1)                # over 15 MB by its own word
    Estado.fotos = f
    foto19 = lambda i: PUB + ('p2.avif' if i == 2 else 'p%d.png' % i) if i < 6 else None
    Estado.publicacion, Estado.pedidos = lectura(ahora='2026-12-10T15:00:00+00:00', foto_de=foto19), []
    code, out = correr(s5)
    fa = json.loads(leer(s5, man(s5)['archivos']['fotos']))['fallidas']
    ok(code == 0 and len(fotos_pedidas_a_supabase()) == 7 and 'Fotos pedidas a Supabase en esta vuelta: 7' in out,
       'P19 first run: each photo asked for once (the refused ones counted too)', out)
    eq(sorted((u.rsplit('/', 1)[1], e['veces'], e['otra_vez']) for u, e in fa.items()),
       [('p1.png', 1, '2026-12-11T15:00:00+00:00'), ('p2.avif', 1, '2026-12-11T15:00:00+00:00'), ('p3.png', 1, '2026-12-11T15:00:00+00:00')],
       'P19 the three refused photos remembered, each tried again in a day')
    ok('no es una foto (application/octet-stream)' in fa[PUB + 'p1.png']['motivo'] and 'formato' in fa[PUB + 'p2.avif']['motivo'],
       'P19 … each with why', fa)
    ok(fa[PUB + 'p3.png']['motivo'] == 'más de 15728640 bytes (16777217)',
       'P19 a photo over 15 MB by its Content-Length is refused before its body is read (not cut short: never downloaded)', fa)
    for n, hora in enumerate(['15:10', '15:20', '15:30']):
        Estado.pedidos = []
        Estado.publicacion = dict(Estado.publicacion, now='2026-12-10T%s:00+00:00' % hora)
        code, out = correr(s5)
        ok(code == 0 and fotos_pedidas_a_supabase() == [] and '**Sin cambios:**' in out and 'Fotos pedidas a Supabase en esta vuelta: 0' in out,
           'P19 run %d (%s): not one photo asked of Supabase again, and said' % (n + 2, hora), out)
    Estado.pedidos = []
    Estado.publicacion = lectura(ahora='2026-12-10T15:40:00+00:00', foto_de=foto19, precio=2600)
    code, out = correr(s5)
    ok(code == 0 and fotos_pedidas_a_supabase() == [] and '**Publicado:**' in out and '3 fotos que fallaron antes no se pidieron' in out,
       'P19 a price change publishes the data; the refused photos are still not asked for, and the summary says so', out)
    subir(f, '/storage/v1/object/public/menu-photos/p1.png', png(1))           # the owner uploads it again, as a photo
    Estado.pedidos = []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-11T15:01:00+00:00')
    code, out = correr(s5)
    fl, fa = foto_de_copia(s5, man(s5)), json.loads(leer(s5, man(s5)['archivos']['fotos']))['fallidas']
    ok(code == 0 and len(fotos_pedidas_a_supabase()) == 3 and PUB + 'p1.png' in fl and sorted(fa) == [PUB + 'p2.avif', PUB + 'p3.png']
       and fa[PUB + 'p2.avif']['veces'] == 2 and fa[PUB + 'p2.avif']['otra_vez'] == '2026-12-12T15:01:00+00:00',
       'P19 a day later: the three asked for once more; the one fixed is copied and forgotten, the others wait another day', (out, fa))
    shutil.rmtree(os.path.dirname(s5), ignore_errors=True)

    # P20 a photo that fails on the way (5xx, no answer): 10 minutes, then twice as long each time, at most a day -----------
    s6 = nuevo()
    f = fotos_base()
    f['/storage/v1/object/public/menu-photos/p4.png'] = 503
    Estado.fotos = f
    Estado.publicacion = lectura(ahora='2026-12-10T15:00:00+00:00')
    veces = []
    for hora in ['15:00', '15:11', '15:22', '15:43', '16:04', '16:30']:
        Estado.pedidos = []
        Estado.publicacion = dict(Estado.publicacion, now='2026-12-10T%s:00+00:00' % hora)
        correr(s6)
        e = json.loads(leer(s6, man(s6)['archivos']['fotos']))['fallidas'].get(PUB + 'p4.png') or {}
        veces.append((hora, PUB + 'p4.png' in [BASE + p for p in fotos_pedidas_a_supabase()], e.get('veces'), (e.get('otra_vez') or '')[11:16]))
    eq(veces, [('15:00', True, 1, '15:10'), ('15:11', True, 2, '15:31'), ('15:22', False, 2, '15:31'), ('15:43', True, 3, '16:23'),
               ('16:04', False, 3, '16:23'), ('16:30', True, 4, '17:50')],
       'P20 asked again after 10, 20, 40, 80 minutes (each failure doubles the wait), not in between')
    shutil.rmtree(os.path.dirname(s6), ignore_errors=True)

    # P22 a refused photo costs no download again (second review, 2026-12-10: a 5 MB photo stored without an image type was
    #     downloaded whole every day): refused by its headers (not an image) or its first 16 bytes (a format the pages cannot
    #     be sure of), never its whole body; a day later asked conditionally, Storage answers 304, no body at all; a server
    #     that never answers 304 still costs only the headers and 16 bytes; fixed at the same address, it is copied --------
    s8 = nuevo()
    GRANDE = png(7)[:8] + b'\x07' * (5 * 1024 * 1024)                  # 5 MB, stored as application/octet-stream
    AVIF2 = b'\x00\x00\x00\x1cftypavif' + b'\x00' * (2 * 1024 * 1024)
    f = fotos_base()
    f['/storage/v1/object/public/menu-photos/p1.png'] = ('tipo', 'application/octet-stream', GRANDE)
    f['/storage/v1/object/public/menu-photos/p2.avif'] = ('tipo', 'image/avif', AVIF2)
    Estado.fotos, Estado.servidas, Estado.subidas = f, [], {}
    otras = sum(len(f['/storage/v1/object/public/menu-photos/p%d.png' % i]) for i in (0, 3, 4, 5)) + len(f['/storage/v1/object/public/menu-photos/pantallas/marca.png'])
    bytes_de = lambda o: int((re.search(r'Bytes de fotos bajados de Supabase en esta vuelta: (\d+)\.', o) or [None, -1])[1])
    Estado.publicacion, Estado.pedidos = lectura(ahora='2026-12-10T15:00:00+00:00', foto_de=foto19), []
    code, out = correr(s8)
    fa = json.loads(leer(s8, man(s8)['archivos']['fotos']))['fallidas']
    ok(code == 0 and bytes_de(out) == otras + 16 and sorted(fa) == [PUB + 'p1.png', PUB + 'p2.avif'],
       'P22 day 1: the 5 MB «octet-stream» refused by its headers (0 bytes read) and the 2 MB AVIF by its first 16 bytes', (out, otras))
    ok(all(fa[u].get('etag') and fa[u].get('modificada') for u in fa), 'P22 … each remembered with its ETag and Last-Modified', fa)
    dias = []
    for dia in ('11', '12', '13'):
        Estado.pedidos, Estado.servidas = [], []
        Estado.publicacion = dict(Estado.publicacion, now='2026-12-%sT15:01:00+00:00' % dia)
        code, out = correr(s8)
        fa = json.loads(leer(s8, man(s8)['archivos']['fotos']))['fallidas']
        dias.append((code, bytes_de(out), sorted((x[0].rsplit('/', 1)[1], x[1], bool(x[2])) for x in Estado.servidas),
                     fa[PUB + 'p1.png']['veces'], fa[PUB + 'p1.png']['otra_vez'][:10], 'no es una foto' in fa[PUB + 'p1.png']['motivo']))
    eq(dias, [(0, 0, [('p1.png', 304, True), ('p2.avif', 304, True)], 2, '2026-12-12', True),
              (0, 0, [('p1.png', 304, True), ('p2.avif', 304, True)], 3, '2026-12-13', True),
              (0, 0, [('p1.png', 304, True), ('p2.avif', 304, True)], 4, '2026-12-14', True)],
       'P22 days 2, 3 and 4: each asked once, conditionally (If-Modified-Since): 304, not one byte of body (5.24 MB a day before the review)')
    Estado.con_etag, Estado.pedidos = False, []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-14T15:02:00+00:00')
    code, out = correr(s8)
    Estado.con_etag = True
    ok(code == 0 and bytes_de(out) == 16, 'P22 a server that never answers 304: still only the headers and 16 bytes', out)
    subir(f, '/storage/v1/object/public/menu-photos/p1.png', png(1))   # the owner uploads it again at the same address
    Estado.pedidos = []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-15T15:03:00+00:00')
    code, out = correr(s8)
    fl, fa = foto_de_copia(s8, man(s8)), json.loads(leer(s8, man(s8)['archivos']['fotos']))['fallidas']
    ok(code == 0 and PUB + 'p1.png' in fl and leer(s8, fl[PUB + 'p1.png']['ruta']) == png(1) and sorted(fa) == [PUB + 'p2.avif'],
       'P22 fixed at the same address (its ETag changed): copied on its next turn', (out, fa))
    shutil.rmtree(os.path.dirname(s8), ignore_errors=True)

    # P23 401, 402 (the incident's restriction) and 403 say nothing of the photo: tried again in 10 minutes, not a day ---------
    s9 = nuevo()
    f = fotos_base()
    for i, st in ((1, 401), (2, 402), (3, 403), (4, 404)):
        f['/storage/v1/object/public/menu-photos/p%d.png' % i] = st
    Estado.fotos, Estado.pedidos = f, []
    Estado.publicacion = lectura(ahora='2026-12-10T15:00:00+00:00')
    correr(s9)
    fa = json.loads(leer(s9, man(s9)['archivos']['fotos']))['fallidas']
    eq(sorted((u.rsplit('/', 1)[1], e['otra_vez'][11:16]) for u, e in fa.items()),
       [('p1.png', '15:10'), ('p2.png', '15:10'), ('p3.png', '15:10'), ('p4.png', '15:00')],
       'P23 401, 402 and 403 in 10 minutes; a 404 (the photo is not there) in a day')
    eq(fa[PUB + 'p4.png']['otra_vez'][:10], '2026-12-11', 'P23 … the 404 the next day')
    shutil.rmtree(os.path.dirname(s9), ignore_errors=True)
    Estado.fotos = fotos_base()

    # P21 the tiny question: a copy written by an older publisher (no «sello») is read whole once; a change is read whole --
    s7 = nuevo()
    Estado.fotos, Estado.publicacion = fotos_base(), lectura()
    correr(s7)
    mm = man(s7)
    mm.pop('sello')
    with open(os.path.join(s7, 'manifiesto.json'), 'w', encoding='utf-8') as fh:
        json.dump(mm, fh)
    Estado.pedidos = []
    Estado.publicacion = lectura(ahora='2026-12-09T15:10:00.000000+00:00')
    code, out = correr(s7)
    ok(code == 0 and [p.split('?')[0] for p, _ in Estado.pedidos] == ['/rest/v1/rpc/sitio_publicacion'] and man(s7).get('sello') == Estado.publicacion['sello'],
       'P21 a manifest without its stamp: no tiny question, the whole read, and the manifest gets its stamp', (out, Estado.pedidos))
    Estado.pedidos = []
    Estado.publicacion = lectura(ahora='2026-12-09T15:20:00.000000+00:00', agotados=[3])
    code, out = correr(s7)
    ok(code == 0 and [p.split('?')[0] for p, _ in Estado.pedidos] == ['/rest/v1/rpc/sitio_vivo', '/rest/v1/rpc/sitio_publicacion']
       and man(s7)['sello'] == Estado.publicacion['sello'] and '**Publicado:**' in out,
       'P21 a product sold out: the tiny question says so, the whole read follows and is published', (out, Estado.pedidos))
    Estado.pedidos = []
    Estado.vivo = {'v': 1, 'now': '2026-12-09T15:15:00.000000+00:00', 'sello': man(s7)['sello'], 'igual': True}
    code, out = correr(s7)
    ok(code == 0 and [p.split('?')[0] for p, _ in Estado.pedidos] == ['/rest/v1/rpc/sitio_vivo', '/rest/v1/rpc/sitio_publicacion'],
       'P21 an «igual» whose clock is before the published read (a database restored, a clock gone back): not trusted, the whole read follows',
       (out, Estado.pedidos))
    Estado.pedidos = []
    Estado.publicacion = dict(Estado.publicacion, now='2026-12-09T15:30:00.000000+00:00')
    Estado.vivo = {'v': 1, 'now': '2026-12-09T15:30:00.000000+00:00', 'sello': man(s7)['sello'], 'igual': True}
    antes = todo(s7)
    code, out = correr(s7)
    Estado.vivo = None
    ok(code == 0 and todo(s7) == antes and '**Sin cambios:**' in out, 'P21 unchanged: nothing written', out)
    shutil.rmtree(os.path.dirname(s7), ignore_errors=True)

    # P18 an empty or near-empty menu is never published, not even the first time; a drop spread over several runs adds up
    s4 = nuevo()
    Estado.publicacion = lectura(productos=0)
    code, out = correr(s4)
    ok(code == 3 and 'trae 0 productos' in out and not os.path.exists(os.path.join(s4, 'manifiesto.json')),
       'P18 a first read with categories and no product: refused, nothing written', out)
    Estado.publicacion = lectura(productos=2)
    code, out = correr(s4)
    ok(code == 3 and 'trae 2 productos (al menos 3)' in out, 'P18 a first read with 2 products: refused (--minimo 3)', out)
    pasos = []
    for i, n in enumerate([10, 8, 7, 6]):
        Estado.publicacion = lectura(productos=n, ahora='2026-12-09T15:%02d:00+00:00' % (10 + 10 * i))
        pasos.append(correr(s4)[0])
    eq(pasos, [0, 0, 0, 3], 'P18 10 → 8 → 7 → 6 products: the third step down is refused (6 < 70 % of the 10 published two runs before)')
    ok(man(s4)['cuentas']['productos'] == 7 and [h['cuentas']['productos'] for h in man(s4)['historial']] == [8, 10],
       'P18 the manifest keeps the counts of the copies before (newest first)', man(s4).get('historial'))
    Estado.publicacion = lectura(productos=6, ahora='2026-12-09T16:00:00+00:00')
    code, out = correr(s4, '--aceptar-baja')
    ok(code == 0 and man(s4)['historial'] == [], 'P18 accepted once by hand: published, and the counts before are forgotten', out)
    shutil.rmtree(os.path.dirname(s4), ignore_errors=True)

    # P14 the key: only the public one, refused before any request -------------------------------------------------------
    salidas = []
    for label, k, patron in [('a secret key', 'sb_secret_abcdefghijklmnopqrstuv', 'SECRETA'),
                             ('a service_role JWT (its role only inside the base64url part)', jwt({'iss': 'supabase', 'role': 'service_role'}), 'SECRETA'),
                             ('a key that is not a JWT', 'abc', 'no es la pública'),
                             ('no key', '', 'falta la llave pública')]:
        Estado.pedidos = []
        antes = todo(s)
        code, out = correr(s, clave=k)
        salidas.append(out)
        ok(code == 2 and patron in out and not Estado.pedidos and todo(s) == antes, 'P14 ' + label + ': refused (exit 2), no request, nothing written', out)
    ok(not any('sb_secret_abcdefghijklmnopqrstuv' in o for o in salidas), 'P14 a key is never printed')
    code, out = correr(s, origen=False)
    eq(code, 2, 'P14 no origin given: refused (it never reads anything by default)')

    # P15 no copy yet and the database silent: nothing written, said in bold ------------------------------------------------
    s2 = nuevo()
    Estado.publicacion = 503
    code, out = correr(s2)
    ok(code == 3 and 'Todavía no hay ninguna copia publicada' in out and not os.path.exists(os.path.join(s2, 'manifiesto.json')),
       'P15 a first run during an outage writes nothing and says there is no copy yet', out)
    shutil.rmtree(os.path.dirname(s2), ignore_errors=True)

    # P24 Supabase silent with a copy published (D-083), on a simulated clock: the publisher runs in this process with its
    #     clock (ahora_utc) set by the test, every 10 minutes as the schedule runs it. Red (exit 4) only when the outage
    #     starts, when the copy passes 8 hours and once a day; green (exit 0) in between, saying the copy is kept; its own
    #     failures red every time; the memory only in manifiesto.json, with the same reading time and files -------------
    spec = importlib.util.spec_from_file_location('publicar_con_reloj', SCRIPT)
    PUBR = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(PUBR)
    RELOJ = [None]
    PUBR.ahora_utc = lambda: RELOJ[0]
    _cargar = PUBR.cargar_copiar_fotos

    def _cf_rapido():
        m = _cargar()
        m.ESPERA = 1                       # «cuelga» answers after 2.5 s: a timeout here, as 30 s would be in a real run
        return m
    PUBR.cargar_copiar_fotos = _cf_rapido

    def t(x):
        return datetime.datetime.fromisoformat(x)

    def vuelta(salida, cuando, *extra, origen='origen.json'):
        """one run of the schedule at that moment (UTC): (exit code, its summary)"""
        RELOJ[0] = cuando if isinstance(cuando, datetime.datetime) else t(cuando)
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            try:
                code = PUBR.main(['--origen', os.path.join(salida, '..', origen), '--salida', salida, '--latido', '6'] + list(extra))
            except SystemExit as e:                # argparse
                code = e.code
        return code, out.getvalue()

    def cada_10(salida, desde, hasta, *extra):
        """every run of the schedule from desde to hasta (both included): [(moment, exit code, summary)]"""
        out, x = [], t(desde)
        while x <= t(hasta):
            code, txt = vuelta(salida, x, *extra)
            out.append((x, code, txt))
            x += datetime.timedelta(minutes=10)
        return out

    def sin_corte(m):
        return {k: v for k, v in m.items() if k != 'corte'}

    s9 = nuevo()
    Estado.publicacion, Estado.vivo, Estado.fotos = lectura(ahora='2026-12-10T14:00:00+00:00'), None, fotos_base()
    code, out = correr(s9)
    eq(code, 0, 'P24 a copy published (read at 14:00 UTC, 08:00 in Costa Rica)')
    m0 = man(s9)
    COPIA = 'se mantiene la copia publicada de jueves 10 de diciembre de 2026, 08:00 (hora de Costa Rica)'

    # the outage starts: the database answers 503 to the tiny question
    Estado.publicacion = 503
    antes = todo(s9)
    code, out = vuelta(s9, '2026-12-10T14:10:00+00:00')
    eq(code, 4, 'P24 the first run of the outage is red (exit 4: one GitHub e-mail)')
    ok('**Supabase no responde:**' in out and '503' in out and 'Esta vuelta queda en rojo' in out
       and 'jueves 10 de diciembre de 2026, 08:00 (hora de Costa Rica)' in out and 'pase de 8 horas' in out,
       'P24 … says why, that the copy of 08:00 stays, and when the next red runs come', out)
    m1 = man(s9)
    eq(sin_corte(m1), m0, 'P24 the manifest keeps the same reading time, files and stamps (the pages and the watch see the same copy)')
    eq((m1.get('corte') or {}).get('desde'), '2026-12-10T14:10:00+00:00', 'P24 … and remembers since when Supabase is silent')
    eq((m1.get('corte') or {}).get('avisado'), '2026-12-10T14:10:00+00:00', 'P24 … and the red run')
    ok('503' in str((m1.get('corte') or {}).get('motivo')), 'P24 … and why', m1.get('corte'))
    despues = todo(s9)
    eq(sorted(k for k in despues if despues[k] != antes.get(k)), ['manifiesto.json'], 'P24 only manifiesto.json written')

    # every 10 minutes until the copy is 8 hours old: green, nothing written
    antes = todo(s9)
    corrida = cada_10(s9, '2026-12-10T14:20:00+00:00', '2026-12-10T21:50:00+00:00')
    eq([c for _, c, _ in corrida], [0] * 46, 'P24 the 46 runs until the copy passes 8 hours are green (no e-mail every 10 minutes)')
    ok(all(('**Supabase no responde:** ' + COPIA + '.') in x for _, _, x in corrida),
       'P24 … each says «Supabase no responde: se mantiene la copia publicada de <hora>»', corrida[0][2])
    ok('viernes' not in corrida[0][2] and 'jueves 10 de diciembre de 2026, 16:00 (hora de Costa Rica)' in corrida[0][2],
       'P24 … and when the next red run comes (when the copy passes 8 hours: 16:00 in Costa Rica)', corrida[0][2])
    eq(todo(s9), antes, 'P24 … and writes nothing (no commit, no deploy)')

    # the copy passes 8 hours (the outage watch's rule): one more red run
    code, out = vuelta(s9, '2026-12-10T22:00:00+00:00')
    eq(code, 4, 'P24 the run when the copy passes 8 hours is red')
    ok('ya pasó de 8 horas' in out and 'Sin respuesta desde jueves 10 de diciembre de 2026, 08:10' in out, 'P24 … and says so', out)
    eq((man(s9).get('corte') or {}).get('desde'), '2026-12-10T14:10:00+00:00', 'P24 … the outage keeps its start')
    eq((man(s9).get('corte') or {}).get('avisado'), '2026-12-10T22:00:00+00:00', 'P24 … and remembers this red run')

    # a day of green runs, then one red run a day
    corrida = cada_10(s9, '2026-12-10T22:10:00+00:00', '2026-12-11T21:50:00+00:00')
    eq(sorted(set(c for _, c, _ in corrida)), [0], 'P24 the next %d runs (a day) are green' % len(corrida))
    code, out = vuelta(s9, '2026-12-11T22:00:00+00:00')
    ok(code == 4 and '**Supabase sigue sin responder:**' in out and 'Aviso de cada día' in out, 'P24 a day after the last red run: one more', out)

    # every way Supabase may not answer is the same (green now: already warned today)
    falto = socket.socket()
    falto.bind(('127.0.0.1', 0))
    puerto = falto.getsockname()[1]
    falto.close()
    with open(os.path.join(s9, '..', 'origen-caido.json'), 'w') as f:
        json.dump({'url': 'http://127.0.0.1:%d' % puerto, 'clave': ANON}, f)
    casos = [('402 (the incident\'s restriction)', 402, None), ('429', 429, None), ('500 with no PostgREST code (Supabase\'s front door)', 500, None),
             ('504', 504, None), ('500 with PostgREST\'s code of a lost connection (08006)', ('estado', 500, b'{"code":"08006","message":"x"}'), None),
             ('503 PGRST002 (no schema cache: the database unreachable)', ('estado', 503, b'{"code":"PGRST002","message":"x"}'), None),
             ('500 57014 (a statement timeout: Supabase overloaded)',
              ('estado', 500, b'{"code":"57014","message":"canceling statement due to statement timeout"}'), None),
             ('500 58030 (an input/output error of the database)', ('estado', 500, b'{"code":"58030","message":"could not read block"}'), None),
             ('no answer in time', 'cuelga', None), ('503 only to the whole read', 503, {'v': 1, 'now': '2026-12-11T22:00:00+00:00', 'sello': '0' * 64})]
    antes = todo(s9)
    for i, (label, pub, vivo) in enumerate(casos):
        Estado.publicacion, Estado.vivo = pub, vivo
        code, out = vuelta(s9, t('2026-12-11T22:10:00+00:00') + datetime.timedelta(minutes=10 * i))
        ok(code == 0 and '**Supabase no responde:** ' + COPIA in out, 'P24 Supabase silent, ' + label + ': green, the copy kept', out)
    Estado.vivo = None
    code, out = vuelta(s9, '2026-12-11T23:20:00+00:00', origen='origen-caido.json')
    ok(code == 0 and '**Supabase no responde:** ' + COPIA in out, 'P24 Supabase silent, no connection at all: green, the copy kept', out)
    eq(todo(s9), antes, 'P24 … none of them wrote anything')

    # the publisher's OWN failures stay red on every run, outage or not, and write nothing: also a 5xx that carries the
    # code of an error raised inside the café's own function (amendment to D-083: before it, «500» was always an outage)
    for label, pub, vivo, patron in [
            ('a 404 (its function missing)', 404, None, r'\(404'),
            ('a 401 (the key refused)', 401, None, r'\(401'),
            ('a 500 from the café\'s own function (XX000)', ('estado', 500, b'{"code":"XX000","message":"x"}'), None, r'\(500'),
            ('a 500 from the café\'s own function (P0002)', ('estado', 500, b'{"code":"P0002","message":"x"}'), None, r'\(500'),
            ('a 500 of PostgREST misconfigured (PGRST300)', ('estado', 500, b'{"code":"PGRST300","message":"x"}'), None, r'\(500'),
            ('an answer that is not JSON', 'basura', {'v': 1, 'now': '2026-12-11T23:30:00+00:00', 'sello': '0' * 64}, r'no se pudo leer la publicación'),
            ('a forged answer (a text that is not what its stamp says)', 'forjada', None, r'no corresponde a su contenido')]:
        if pub == 'forjada':
            pub = lectura(ahora='2026-12-11T23:30:00+00:00', precio=2600)
            pub['menu']['texto'] = pub['menu']['texto'].replace('2600', '1')
        Estado.publicacion, Estado.vivo = pub, vivo
        for k in range(2):
            code, out = vuelta(s9, t('2026-12-11T23:30:00+00:00') + datetime.timedelta(minutes=10 * k))
            ok(code == 3 and '**NO se publicó:**' in out and re.search(patron, out), 'P24 %s: red (exit 3), run %d' % (label, k + 1), out)
        eq(todo(s9), antes, 'P24 %s: nothing written' % label)
    Estado.vivo = None
    Estado.publicacion = lectura(ahora='2026-12-11T23:40:00+00:00')
    falla = PUBR.validar

    def rota(*x):
        raise RuntimeError('un error inesperado de prueba')
    PUBR.validar = rota
    try:
        vuelta(s9, '2026-12-11T23:40:00+00:00')
        ok(False, 'P24 an unexpected error is never taken for an outage (exit 1, red)')
    except RuntimeError:
        ok(True, 'P24 an unexpected error is never taken for an outage (exit 1, red)')
    PUBR.validar = falla
    eq(todo(s9), antes, 'P24 … nothing written')

    # Supabase answers again with the same menu: the tiny question says «igual», but the manifest is written to close it
    Estado.publicacion = lectura(ahora='2026-12-11T23:50:00+00:00')
    code, out = vuelta(s9, '2026-12-11T23:50:00+00:00')
    m2 = man(s9)
    ok(code == 0 and '**Supabase volvió a responder**' in out and 'jueves 10 de diciembre de 2026, 08:10' in out,
       'P24 Supabase answers again: green, said so', out)
    eq((m2['leido_en'], m2['archivos']), ('2026-12-11T23:50:00+00:00', m0['archivos']), 'P24 … the copy is current again (new reading time, same files)')
    eq(m2.get('corte'), {'desde': '2026-12-10T14:10:00+00:00', 'avisado': '2026-12-11T22:00:00+00:00',
                         'motivo': (m1.get('corte') or {}).get('motivo'), 'hasta': '2026-12-11T23:50:00+00:00'},
       'P24 … the outage closed, kept while its last red run is less than a day old')
    code, out = vuelta(s9, '2026-12-12T00:00:00+00:00')
    ok(code == 0 and '**Sin cambios:**' in out and 'No se escribió nada' in out, 'P24 … and the next run is a plain «Sin cambios» again', out)

    # it fails again within the day (an outage that comes and goes): no new e-mail, until the copy passes 8 hours
    Estado.publicacion = 503
    corrida = cada_10(s9, '2026-12-12T00:10:00+00:00', '2026-12-12T07:40:00+00:00')
    eq(sorted(set(c for _, c, _ in corrida)), [0], 'P24 Supabase silent again within a day of the last red run: green')
    code, out = vuelta(s9, '2026-12-12T07:50:00+00:00')
    ok(code == 4 and 'ya pasó de 8 horas' in out, 'P24 … red once the copy (read 23:50) passes 8 hours', out)
    ok('Sin respuesta desde algún momento después del viernes 11 de diciembre de 2026, 17:50 (hora de Costa Rica), cuando todavía respondía' in out
       and 'hace poco' not in out, 'P24 … saying it began some time after Supabase last answered (never «hace poco»)', out)
    eq((man(s9).get('corte') or {}).get('desde'), '2026-12-12T07:50:00+00:00', 'P24 … a new outage, from this run on')
    eq((man(s9).get('corte') or {}).get('tras'), '2026-12-11T23:50:00+00:00', 'P24 … begun after the previous one ended')

    # back with a change: published, the outage closed; forgotten once its last red run is more than a day old
    Estado.publicacion = lectura(ahora='2026-12-12T08:00:00+00:00', precio=2700)
    code, out = vuelta(s9, '2026-12-12T08:00:00+00:00')
    ok(code == 0 and '**Supabase volvió a responder**' in out and '**Publicado:**' in out, 'P24 back with a change: published', out)
    eq((man(s9).get('corte') or {}).get('hasta'), '2026-12-12T08:00:00+00:00', 'P24 … the outage closed')
    Estado.publicacion = lectura(ahora='2026-12-13T09:00:00+00:00', precio=2800)
    code, out = vuelta(s9, '2026-12-13T09:00:00+00:00')
    ok(code == 0 and 'corte' not in man(s9), 'P24 more than a day after its red run, the closed outage is forgotten', man(s9).get('corte'))

    # with Cloudflare (--latido 12) the copy's warning comes at 14 hours, as the outage watch's PUBLICADO_HORAS there
    Estado.publicacion = 503
    code, out = vuelta(s9, '2026-12-13T09:10:00+00:00', '--latido', '12')
    eq(code, 4, 'P24 --latido 12: the first run of the outage is red')
    corrida = cada_10(s9, '2026-12-13T09:20:00+00:00', '2026-12-13T22:50:00+00:00', '--latido', '12')
    eq(sorted(set(c for _, c, _ in corrida)), [0], 'P24 --latido 12: green past 8 hours (the copy is rewritten every 12)')
    code, out = vuelta(s9, '2026-12-13T23:00:00+00:00', '--latido', '12')
    ok(code == 4 and 'ya pasó de 14 horas' in out, 'P24 --latido 12: red when the copy passes 14 hours', out)
    shutil.rmtree(os.path.dirname(s9), ignore_errors=True)

    # P24 (round D-083's review) a SHORT outage, shorter than --latido: the first read that works closes it, with the same
    # menu (the tiny question says «igual» and the heartbeat is not due: the manifest is written all the same)
    s10 = nuevo()
    Estado.publicacion, Estado.vivo, Estado.fotos = lectura(ahora='2026-12-14T14:00:00+00:00'), None, fotos_base()
    code, out = correr(s10)
    Estado.publicacion = 503
    code, out = vuelta(s10, '2026-12-14T14:10:00+00:00')
    eq(code, 4, 'P24 short outage: the first run is red')
    Estado.publicacion = lectura(ahora='2026-12-14T14:30:00+00:00')
    code, out = vuelta(s10, '2026-12-14T14:30:00+00:00')
    ok(code == 0 and '**Supabase volvió a responder** (no respondía desde lunes 14 de diciembre de 2026, 08:10' in out,
       'P24 short outage: back after 20 minutes with the same menu, said so', out)
    eq((man(s10).get('corte') or {}).get('hasta'), '2026-12-14T14:30:00+00:00', 'P24 short outage: … and closed in the manifest')
    eq(man(s10).get('leido_en'), '2026-12-14T14:30:00+00:00', 'P24 short outage: … with the new reading time')
    # hourly runs with the same menu (a heartbeat every 6 hours keeps the closed outage while its red run is under a day
    # old), then a NEW outage a day and 10 minutes after that red run: a new outage, never «more than a day» old
    x = t('2026-12-14T15:30:00+00:00')
    while x <= t('2026-12-15T13:30:00+00:00'):
        Estado.publicacion = lectura(ahora=x.isoformat())
        vuelta(s10, x)
        x += datetime.timedelta(hours=1)
    ok((man(s10).get('corte') or {}).get('hasta') == '2026-12-14T14:30:00+00:00', 'P24 fixture: the closed outage still in the manifest', man(s10).get('corte'))
    Estado.publicacion = 503
    code, out = vuelta(s10, '2026-12-15T14:20:00+00:00')
    ok(code == 4 and '**Supabase no responde:**' in out and 'Esta vuelta queda en rojo para avisar' in out and 'hace más de un día' not in out
       and 'Aviso de cada día' not in out, 'P24 a new outage a day after the last red run of a closed one: «no responde», never «more than a day»', out)
    ok('algún momento' not in out, 'P24 … and the closed outage, forgotten, says nothing of its start (review: no «tras»)', out)
    eq({k: (man(s10).get('corte') or {}).get(k) for k in ('desde', 'tras', 'avisado')},
       {'desde': '2026-12-15T14:20:00+00:00', 'tras': None, 'avisado': '2026-12-15T14:20:00+00:00'},
       'P24 … the new outage remembered from this run, afresh (no «tras»)')
    code, out = vuelta(s10, '2026-12-15T14:30:00+00:00')
    ok(code == 0 and 'Sin respuesta desde martes 15 de diciembre de 2026, 08:20 (hora de Costa Rica).' in out and 'algún momento' not in out,
       'P24 … the next green run gives its exact start', out)
    shutil.rmtree(os.path.dirname(s10), ignore_errors=True)

    # P24 (review of the amendment) an outage that comes back within the day, after the copy was rewritten since Supabase
    # answered again: its start is after the copy's reading time (Supabase answered then too), not after the closed
    # outage's end
    s11 = nuevo()
    Estado.publicacion, Estado.vivo, Estado.fotos = lectura(ahora='2026-12-16T14:00:00+00:00'), None, fotos_base()
    code, out = correr(s11)
    Estado.publicacion = 503
    code, out = vuelta(s11, '2026-12-16T14:10:00+00:00')
    eq(code, 4, 'P24 back soon, copy rewritten: the first run is red')
    Estado.publicacion = lectura(ahora='2026-12-16T14:30:00+00:00')
    code, out = vuelta(s11, '2026-12-16T14:30:00+00:00')
    ok(code == 0 and '**Supabase volvió a responder**' in out and (man(s11).get('corte') or {}).get('hasta') == '2026-12-16T14:30:00+00:00',
       'P24 back soon, copy rewritten: Supabase answers again at 14:30 (08:30 in Costa Rica), the outage closed', out)
    Estado.publicacion = lectura(ahora='2026-12-16T15:00:00+00:00', precio=2700)
    code, out = vuelta(s11, '2026-12-16T15:00:00+00:00')
    ok(code == 0 and '**Publicado:**' in out and man(s11).get('leido_en') == '2026-12-16T15:00:00+00:00'
       and (man(s11).get('corte') or {}).get('hasta') == '2026-12-16T14:30:00+00:00',
       'P24 … a change published at 15:00 (09:00 in Costa Rica), the closed outage still remembered', out)
    Estado.publicacion = 503
    code, out = vuelta(s11, '2026-12-16T15:10:00+00:00')
    ok(code == 0 and 'Sin respuesta desde algún momento después del miércoles 16 de diciembre de 2026, 09:00 (hora de Costa Rica), cuando todavía respondía' in out,
       'P24 … silent again at 15:10: green, and its start is after the copy\'s reading time (09:00), not after 08:30', out)
    code, out = vuelta(s11, '2026-12-16T23:00:00+00:00')
    ok(code == 4 and 'ya pasó de 8 horas' in out
       and 'Sin respuesta desde algún momento después del miércoles 16 de diciembre de 2026, 09:00 (hora de Costa Rica), cuando todavía respondía' in out,
       'P24 … red when the copy passes 8 hours, with the same start', out)
    eq({k: (man(s11).get('corte') or {}).get(k) for k in ('desde', 'tras', 'avisado')},
       {'desde': '2026-12-16T23:00:00+00:00', 'tras': '2026-12-16T15:00:00+00:00', 'avisado': '2026-12-16T23:00:00+00:00'},
       'P24 … remembered as begun after the copy\'s reading time')
    shutil.rmtree(os.path.dirname(s11), ignore_errors=True)

    # P24 what counts as Supabase not answering (es_caida), on the errors themselves
    def http_err(code, body):
        return urllib.error.HTTPError('http://x/rest/v1/rpc/sitio_publicacion', code, 'x', {}, io.BytesIO(body))
    for label, e, want in [
            ('500 XX000 (an error inside the café\'s function)', http_err(500, b'{"code":"XX000","message":"x"}'), False),
            ('500 P0002', http_err(500, b'{"code":"P0002","message":"x"}'), False),
            ('500 54000', http_err(500, b'{"code":"54000","message":"x"}'), False),
            ('500 57014 (a statement timeout: Supabase overloaded)', http_err(500, b'{"code":"57014","message":"x"}'), True),
            ('500 58030 (an input/output error)', http_err(500, b'{"code":"58030","message":"x"}'), True),
            ('500 58000 (a system error)', http_err(500, b'{"code":"58000","message":"x"}'), True),
            ('500 58P01 (a file of the database missing)', http_err(500, b'{"code":"58P01","message":"x"}'), True),
            ('500 PGRST300 (PostgREST misconfigured)', http_err(500, b'{"code":"PGRST300","message":"x"}'), False),
            ('500 08006 (connection lost)', http_err(500, b'{"code":"08006","message":"x"}'), True),
            ('500 53300 (too many connections)', http_err(500, b'{"code":"53300","message":"x"}'), True),
            ('500 57P01 (the database shutting down)', http_err(500, b'{"code":"57P01","message":"x"}'), True),
            ('503 PGRST001', http_err(503, b'{"code":"PGRST001","message":"x"}'), True),
            ('504 PGRST003', http_err(504, b'{"code":"PGRST003","message":"x"}'), True),
            ('500 with no code (the front door)', http_err(500, b'{"message":"x"}'), True),
            ('500 with a page that is not JSON', http_err(500, b'<html>error</html>'), True),
            ('502', http_err(502, b''), True), ('521 (Cloudflare: the origin is down)', http_err(521, b''), True),
            ('402', http_err(402, b''), True), ('429', http_err(429, b''), True),
            ('404', http_err(404, b'{"code":"PGRST202"}'), False), ('401', http_err(401, b''), False),
            ('a host that does not exist (a mistyped origen.json)', urllib.error.URLError(socket.gaierror(socket.EAI_NONAME, 'Name or service not known')), False),
            ('a name that does not resolve for now', urllib.error.URLError(socket.gaierror(socket.EAI_AGAIN, 'Temporary failure in name resolution')), True),
            ('a bad certificate', urllib.error.URLError(ssl.SSLCertVerificationError(1, 'certificate verify failed')), False),
            ('TLS cut mid-handshake (wrapped)', urllib.error.URLError(ssl.SSLEOFError(8, 'EOF occurred in violation of protocol')), True),
            ('TLS cut while reading', ssl.SSLEOFError(8, 'EOF occurred in violation of protocol'), True),
            ('a body cut short with its Content-Length', ValueError('llegó incompleta (10 de 1000 bytes)'), True),
            ('a chunked body cut short', http.client.IncompleteRead(b'x'), True),
            ('an answer that is not JSON', json.JSONDecodeError('x', 'doc', 0), False),
            ('connection refused', urllib.error.URLError(ConnectionRefusedError(111, 'Connection refused')), True),
            ('connection reset', ConnectionResetError(104, 'reset'), True), ('timed out', TimeoutError('timed out'), True)]:
        eq(PUBR.es_caida(e), want, 'P24 es_caida: ' + label + (' is an outage' if want else ' is the café\'s own failure (red every run)'))

    # P16 the GitHub workflow file: every 10 minutes, the public key only, fails visibly, never in the café's repository ----
    yml = open(os.path.join(RAIZ, 'ops', 'publicador', 'github', 'publicar.yml'), encoding='utf-8').read()
    ok(re.search(r"cron: '4,14,24,34,44,54 \* \* \* \*'", yml), 'P16 scheduled every 10 minutes')
    ok('secrets.' not in yml, 'P16 no stored secret used (only the run\'s own token, to push its branch)')
    ok('aceptar_baja' in yml and 'workflow_dispatch' in yml and '--aceptar-baja' in yml, 'P16 run by hand with «aceptar baja»')
    ok('if [ -d website ]' in yml, 'P16 refuses to run in the café\'s own repository')
    ok(not os.path.exists(os.path.join(RAIZ, '.github', 'workflows', 'publicar.yml')), 'P16 and is not a workflow of this repository')
    ok('contents: write' in yml and 'pages: write' not in yml and 'publish_dir: ./publico' in yml and 'force_orphan: true' in yml,
       'P16 publishes the folder on the gh-pages branch (one commit: no growing history), nothing else')
    ok('cmp -s /tmp/antes.json publico/manifiesto.json' in yml, 'P16 publishes only when the manifest changed')
    ok('--since=\'7 days ago\'' in yml, 'P16 a weekly commit keeps the schedule on (60 days without activity)')
    ok(re.search(r"Latido semanal[^\n]*\n(?:\s*#[^\n]*\n)*\s*if: \$\{\{ !cancelled\(\) && steps\.guardia\.outcome == 'success' \}\}", yml),
       'P16 … also after a refused read, never where the guard stopped the job')
    ok('git ls-remote --exit-code --heads origin gh-pages' in yml and 'if [ "$rc" -ne 2 ]' in yml and '2>/dev/null; then git archive' not in yml,
       'P16 a copy that exists but cannot be read stops the run (never taken for «no copy yet», which skips the drop check)')
    ok(re.search(r"- name: Leer, revisar y escribir \(falla cerrado\)\n\s*id: leer\n", yml) and 'set +e' in yml
       and 'echo "codigo=$codigo" >> "$GITHUB_OUTPUT"' in yml and 'if [ "$codigo" -ne 0 ] && [ "$codigo" -ne 4 ]; then exit "$codigo"; fi' in yml,
       'P16 the read: exit 4 (Supabase silent, time to warn) lets the outage\'s memory be published; any other failure stops the run red there')
    ok('--latido 6 \\\n' in yml and '--aviso-horas' not in yml,
       'P16 one more warning when the copy passes --latido + 2 hours (8; 14 with --latido 12: the outage watch\'s rule)')
    pasos = re.findall(r'\n      - (?:name|uses): ([^\n]+)', yml)
    aviso = [i for i, x in enumerate(pasos) if x.startswith("'Aviso: Supabase no responde")]
    publica = [i for i, x in enumerate(pasos) if x.startswith('Publicar en la rama gh-pages')]
    ok(aviso and publica and aviso[0] > publica[0], 'P16 the red warning comes after the publish step (the memory is published first)', pasos)
    ok(re.search(r"'Aviso: Supabase no responde[^\n]*\n(?:\s*#[^\n]*\n)*\s*if: steps\.leer\.outputs\.codigo == '4'\n\s*run: \|\n\s*echo \"::error::[^\n]*\n\s*exit 1\n", yml),
       'P16 … and turns the run red only on exit 4')
    for u in re.findall(r'uses: (\S+)', yml):
        ok(re.search(r'@[0-9a-f]{40}$', u), 'P16 each action pinned to a commit: ' + u)
finally:
    SRV.shutdown()

print('Publisher tests: %d passed, %d failed' % (PASS, FAIL))
sys.exit(1 if FAIL else 0)
