#!/usr/bin/env python3
"""Canopy OS · the publisher of the public site (ops/publicador/publicar.py, version 7 «Sitio público separado»), against a
small stand-in for Supabase in this process (no network, no account): what it writes and in which order, that it writes
nothing when nothing changed (but a heartbeat), that it fails closed (a bad shape, wrong counts, a sudden drop, an older
read, an error, no answer: nothing written, the last good copy kept, exit 3), the photos (whole, only from the project's
public Storage, the previous copy kept when one fails), the key (never a secret one), and the GitHub workflow file.
    python3 tests/ops/test-publicador.py
The same script against the real database functions (rpc/sitio_publicacion of migration 0047) and the pages reading what
it wrote: browser spec tests/e2e/specs/480_sitio_publico.spec.js."""
import base64
import copy
import hashlib
import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading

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
    publicacion = None        # the answer of rpc/sitio_publicacion (dict), or an int (that status), or 'cuelga'
    fotos = {}                # '/storage/v1/object/public/<bucket>/<path>' -> bytes, or an int (that status), or ('redirige', url)
    pedidos = []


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
        Estado.pedidos.append((self.path, self.headers.get('apikey')))
        if self.path.startswith('/rest/v1/rpc/sitio_publicacion'):
            p = Estado.publicacion
            if isinstance(p, int):
                return self.responder(p, b'{"message":"falla de prueba"}')
            return self.responder(200, json.dumps(p).encode())
        f = Estado.fotos.get(self.path)
        if f is None:
            return self.responder(400, b'{"error":"not_found"}')
        if isinstance(f, int):
            return self.responder(f, b'{}')
        if isinstance(f, tuple):
            return self.responder(302, b'', extra={'Location': f[1]})
        return self.responder(200, f, 'image/png')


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
    return {'v': 1, 'now': ahora,
            'menu': parte(menu_sin, agotados=sorted(i['id'] for i in todos if not i['available'])),
            'tablero': parte({'ajustes': {'mode': 'cycle', 'rotation': 'auto', 'menu_seconds': 25, 'slide_seconds': 8,
                                          'tagline': 'café', 'theme': 'auto'}, 'grupos': []}),
            'pantallas': {'promos-1': parte(tv)},
            'cuentas': {'categorias': len(cats), 'productos': len(todos), 'disponibles': sum(1 for i in todos if i['available']),
                        'con_foto': sum(1 for i in todos if i['photo_url']), 'grupos': 0, 'pantallas': 1}}


def cambiar(lec, que, f):
    """a read with one part's content changed (its text and stamp follow, as the database would give them)"""
    d = json.loads(lec[que]['texto'])
    f(d)
    lec[que] = dict(lec[que], **parte(d))
    return lec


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
    eq(sorted(m), ['archivos', 'cuentas', 'hecho_en', 'historial', 'leido_en', 'origen', 'publicador', 'sellos', 'v'], 'P1 the manifest\'s keys')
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
    rechazo('P10 the database answers 503', 503, r'no se pudo leer la publicación \(503')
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
    ok(PUB + 'n7.png' not in fl and 'n7.png: no se pudo bajar' in out and 'se intenta otra vez' in out,
       'P13 a new photo that fails is left out (Supabase shows it) and the summary names it', out)
    ok(PUB + 'n8.png' not in fl and 'redirige a otro servidor' in out, 'P13 a redirection to another server is not followed', out)
    ok(PUB + 'n9.png' in fl and leer(s, fl[PUB + 'n9.png']['ruta']) == png(9), 'P13 a new photo that answers is copied whole')
    ok('https://otro.invalid/x.png' not in fl and 'no es del depósito público del proyecto' in out, 'P13 a photo outside the project\'s Storage is not copied')
    f['/storage/v1/object/public/menu-photos/n7.png'] = png(7)
    Estado.pedidos = []
    code, out = correr(s)
    eq(fotos_pedidas_a_supabase(), ['/storage/v1/object/public/menu-photos/n7.png', '/storage/v1/object/public/menu-photos/n8.png'],
       'P13 next run: only the photos still missing are asked for again')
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
    Estado.pedidos = []
    code, out = correr(s3)
    ok(code == 0 and len(fotos_pedidas_a_supabase()) == 4 and len(foto_de_copia(s3, man(s3))) == 7, 'P17 the next run copies the four left', out)
    shutil.rmtree(os.path.dirname(s3), ignore_errors=True)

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
    for u in re.findall(r'uses: (\S+)', yml):
        ok(re.search(r'@[0-9a-f]{40}$', u), 'P16 each action pinned to a commit: ' + u)
finally:
    SRV.shutdown()

print('Publisher tests: %d passed, %d failed' % (PASS, FAIL))
sys.exit(1 if FAIL else 0)
