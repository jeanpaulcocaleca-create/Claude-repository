#!/usr/bin/env python3
"""Canopy OS · copies every public photo into the site being published (version 3 «Fotos públicas fuera de la cuota de
las cajas», docs/ACTIVACION-FOTOS.md). pages.yml runs it at publish time, only by the owner's hand, from a release tag,
with --produccion; it can be run and tested locally against the test stand-in (tests/e2e/gateway.js; spec 445) with
--supabase and --clave. Without one of the two it refuses before any request (it never reads production by default).

What it copies: the menu photos (the large file each product points at and, for the version 2 names, its thumbnail), the
photos of the promotions TVs and of the menu TV's intercalated slides (pantalla_datos of each TV named with --tv: the
slides in force or starting within a day), and the brand media of website/ASSETS.md (already fetched into assets/ by the
step before). Only from the Supabase project's public Storage and from the hosts of ASSETS.md: no other address is ever
fetched, and a redirection to any other server is refused (that photo counts as not downloaded).

A download is accepted only whole: with a Content-Length, exactly that many bytes; without one, a file that ends the way
its format ends (JPEG FFD9, PNG IEND, GIF trailer, WebP RIFF length); a body cut short in any other way (chunked) is an
error. A photo that fails any of this counts as not downloaded.

What it writes into --sitio: fotos/<the first 20 hex of the SHA-256>.<jpg|png|webp|gif> (the name changes when the bytes
do), fotos/manifest.json and fotos-lista.js (window.HG_FOTOS_LISTA, read by website/fotos.js): for each original address
{"ruta": the copy's path in the site, "bytes", "sha256", and "modificada" (the server's Last-Modified) when it gave one},
with "v", "hecho", "version" and "origen".

Only new or changed photos are downloaded (D-083): a photo already in the site published now (--anterior: the gh-pages
branch unpacked) under the same address, its file there with the SHA-256 its list gives, and with the Last-Modified
Storage gave when it was copied ("modificada" in its entry), is asked for conditionally (If-Modified-Since): Storage
answers 304 with no body and that copy is published again. Uploaded again since (a newer Last-Modified), Storage sends the
new bytes and they are copied. A copy is never published again unconfirmed: one whose file is missing or does not match
its SHA-256, or listed without a Last-Modified (an older list, or a server that sends none), is downloaded whole again.
The summary says how many bytes of photos came from Supabase («Bytes de fotos bajados de Supabase en esta publicación»):
a second publish with nothing changed downloads none.

During an outage: if the menu cannot be read or comes back empty, it keeps the copies of the site published now
(--anterior), each checked against its SHA-256, says so in the run summary and writes the same list with "origen":
"reutilizado" (each entry keeps its "modificada"). A single photo that cannot be downloaded (or confirmed) keeps its
previous copy when it had one; otherwise it is left off the list (the pages then show it from Supabase, its thumbnail
first) and the summary names it.
A TV that cannot be read, or answers that it is off, keeps the previous copies of the TV photos (pantallas/), named.
It never writes an empty list: with nothing to list (a first publish during an outage) it writes nothing, leaves the
repository's fotos-lista.js (null: every photo from its own address, as in version 2) and says so in the summary in bold;
the publish goes on (a till fix must never wait for Supabase).

Read only: GET with the site's public key (the anon key of website/config.js, public by design); nothing is written to
Supabase. No secret is read or printed.

Usage: copiar-fotos.py --sitio website (--produccion | --supabase URL --clave KEY) [--anterior DIR] [--resumen FILE]
                       [--version TAG] [--tv promos-1,menu-1] [--assets-md FILE]
Exit codes: 0 written, or nothing to list (null list kept, said in the summary); 2 refused (bad arguments, nothing
written); 1 an unexpected error.
"""
import argparse
import datetime
import email.utils
import hashlib
import http.client
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

LIMITE = 15 * 1024 * 1024          # one photo: the heaviest of November weighed 2.73 MB
ESPERA = 30                        # seconds per request
RE_GRANDE = re.compile(r'^(.+/[^/?#]+-(\d{1,5})x(\d{1,5}))\.g\.(jpg|png)$')   # the same rule as website/fotos.js
RUTA_OK = re.compile(r'^(fotos|assets)/[A-Za-z0-9._-]+$')
# every way a download can fail: refused (HTTPError), no answer, cut short (IncompleteRead), not a photo
ERRORES = (urllib.error.URLError, OSError, ValueError, http.client.HTTPException)


class Rechazo(Exception):
    """nothing is written and the publish stops (exit code 2)"""


def miniatura(url):
    m = RE_GRANDE.match(url)
    return m.group(1) + '.t.' + m.group(4) if m else None


def clase(b):
    if b[:3] == b'\xff\xd8\xff':
        return 'jpg'
    if b[:8] == b'\x89PNG\r\n\x1a\n':
        return 'png'
    if b[:4] == b'RIFF' and b[8:12] == b'WEBP':
        return 'webp'
    if b[:4] == b'GIF8':
        return 'gif'
    return None


def entera(b, ext):
    """the file ends the way its format ends (used when the server gave no Content-Length to compare with)"""
    if ext == 'jpg':
        return b.rstrip(b'\x00').endswith(b'\xff\xd9')
    if ext == 'png':
        return b.endswith(b'IEND\xaeB`\x82')
    if ext == 'gif':
        return b.rstrip(b'\x00').endswith(b';')
    if ext == 'webp':
        return len(b) >= 12 and int.from_bytes(b[4:8], 'little') + 8 in (len(b), len(b) - 1)
    return False


def config_produccion(sitio):
    """the production address and public key, as website/config.js gives them to the pages"""
    with open(os.path.join(sitio, 'config.js'), encoding='utf-8') as f:
        txt = f.read()
    m = re.search(r"production:\s*\{\s*url:\s*'([^']+)',\s*key:\s*'([^']+)'", txt)
    if not m:
        raise Rechazo('config.js no tiene la dirección de producción')
    return m.group(1), m.group(2)


class SoloEstosServidores(urllib.request.HTTPRedirectHandler):
    """a redirection is followed only to the Supabase project or a host of ASSETS.md; any other is a failed download"""

    def __init__(self, permitidos):
        super().__init__()
        self.permitidos = set(permitidos)

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        p = urllib.parse.urlparse(newurl)
        if p.scheme not in ('https', 'http') or p.netloc not in self.permitidos:
            raise urllib.error.HTTPError(req.full_url, code, 'redirige a otro servidor (%s): no se sigue' % (p.netloc or newurl),
                                         headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


ABRIR = urllib.request.build_opener(SoloEstosServidores(()))


def leer_entera(r, limite, cuenta=None):
    """(body, whether a Content-Length vouched for it); a body cut short is an error. cuenta['bytes'] grows by every byte
    of body that came, whole or not (what the download cost)"""
    largo = r.headers.get('Content-Length')
    if largo is not None and largo.strip().isdigit() and int(largo) > limite:
        # too big by its own word: refused before its body is read (a photo over the limit costs no download)
        raise ValueError('más de %d bytes (%s)' % (limite, largo.strip()))
    try:
        cuerpo = r.read(limite + 1)          # cut short with chunked encoding: http.client raises IncompleteRead
    except http.client.IncompleteRead as e:
        if cuenta is not None:
            cuenta['bytes'] += len(e.partial or b'')
        raise
    if cuenta is not None:
        cuenta['bytes'] += len(cuerpo)
    if len(cuerpo) > limite:
        raise ValueError('más de %d bytes' % limite)
    if largo is not None:
        # cut short with a Content-Length: read() gives back what came, silently; compared here
        if not largo.strip().isdigit() or int(largo) != len(cuerpo):
            raise ValueError('llegó incompleta (%d de %s bytes)' % (len(cuerpo), largo.strip()))
    return cuerpo, largo is not None


def pedir(url, clave=None, limite=LIMITE):
    """(status, Content-Type, body, whether a Content-Length vouched for the body); a body cut short is an error"""
    req = urllib.request.Request(url, headers={'User-Agent': 'canopy-publicar-fotos/1'})
    if clave:
        req.add_header('apikey', clave)
        req.add_header('Authorization', 'Bearer ' + clave)
    with ABRIR.open(req, timeout=ESPERA) as r:
        cuerpo, con_largo = leer_entera(r, limite)
        return r.status, r.headers.get('Content-Type', ''), cuerpo, con_largo


class SinCambios(Exception):
    """the server answered 304 to If-Modified-Since: the copy published now is still the photo (nothing downloaded)"""


def marca(v):
    """a Last-Modified worth keeping and sending back: a short single line that reads as an HTTP date, not later than now
    (an hour of clock difference allowed). A bogus or future date, in a list altered on gh-pages or from a server, never
    pins a copy (a future If-Modified-Since would get 304 for every upload before it): the photo is downloaded whole"""
    if not (isinstance(v, str) and 0 < len(v) <= 200 and '\n' not in v and '\r' not in v):
        return None
    try:
        d = email.utils.parsedate_to_datetime(v)
    except (TypeError, ValueError, IndexError, OverflowError):
        return None
    if d is None:
        return None
    if d.tzinfo is None:
        d = d.replace(tzinfo=datetime.timezone.utc)
    return v if d <= datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1) else None


def pedir_foto(url, desde=None, cuenta=None):
    """a photo: (Content-Type, body, whether a Content-Length vouched for it, its Last-Modified or None). With desde (the
    Last-Modified of the copy published now) the request is conditional: not uploaded again since, the server answers 304
    and SinCambios is raised (no body comes)"""
    req = urllib.request.Request(url, headers={'User-Agent': 'canopy-publicar-fotos/1'})
    if desde:
        req.add_header('If-Modified-Since', desde)
    if cuenta is not None:
        cuenta['pedidas'] += 1
    try:
        r = ABRIR.open(req, timeout=ESPERA)
    except urllib.error.HTTPError as e:
        if e.code == 304 and desde:
            e.close()
            raise SinCambios(desde)
        raise
    with r:
        cuerpo, con_largo = leer_entera(r, LIMITE, cuenta)
        return r.headers.get('Content-Type', ''), cuerpo, con_largo, marca(r.headers.get('Last-Modified'))


def leer_json(url, clave):
    _, _, cuerpo, _ = pedir(url, clave, limite=20 * 1024 * 1024)
    return json.loads(cuerpo.decode('utf-8'))


def leer_productos(base, clave):
    """the menu's products (id, name, photo_url): from the table, as before; once the tables are closed to visitors (version
    7's contract, supabase/contrato/0048_sitio_contrato.sql) the same products from the fixed-shape function rpc/sitio_menu
    (migration 0047, docs/ACTIVACION-SITIO-PUBLICO.md)"""
    try:
        return leer_json(base + '/rest/v1/menu_items?select=id,name,photo_url', clave)
    except urllib.error.HTTPError as e:
        if e.code not in (401, 403):
            raise
    m = leer_json(base + '/rest/v1/rpc/sitio_menu', clave)
    cats = m.get('menu') if isinstance(m, dict) else None
    if not isinstance(cats, list):
        raise ValueError('sitio_menu no trae el menú')
    return [{'id': i.get('id'), 'name': i.get('name'), 'photo_url': i.get('photo_url')}
            for c in cats if isinstance(c, dict) for i in (c.get('menu_items') or []) if isinstance(i, dict)]


def fotos_de_tv(d):
    """the photos a TV shows: each slide's own photo, its product's, each zone's fallback and each entry's"""
    out = []
    for s in d.get('slides') or []:
        if not isinstance(s, dict):
            continue
        out.append(s.get('photo_url'))
        if isinstance(s.get('item'), dict):
            out.append(s['item'].get('photo_url'))
        for z in s.get('zones') or []:
            if not isinstance(z, dict):
                continue
            out.append(z.get('fallback'))
            for e in z.get('entries') or []:
                if isinstance(e, dict):
                    out.append(e.get('photo'))
                    if isinstance(e.get('item'), dict):
                        out.append(e['item'].get('photo_url'))
    return out


def filas_assets(ruta_md):
    """(path in the site, original address) of each row of ASSETS.md, read as pages.yml reads them"""
    try:
        with open(ruta_md, encoding='utf-8') as f:
            txt = f.read()
    except OSError:
        return []
    return re.findall(r'^\|\s*(assets/[\w.-]+)[^|]*\|\s*(https://\S+?)\s*\|', txt, re.M)


def sha(b):
    return hashlib.sha256(b).hexdigest()


def leer_anterior(anterior):
    """the list of the site published now, with only the entries whose file is there with its SHA-256"""
    if not anterior:
        return None, {}
    p = os.path.join(anterior, 'fotos', 'manifest.json')
    try:
        with open(p, encoding='utf-8') as f:
            m = json.load(f)
    except (OSError, ValueError):
        return None, {}
    buenas = {}
    for url, e in (m.get('fotos') or {}).items() if isinstance(m, dict) else []:
        if not isinstance(e, dict) or not RUTA_OK.match(str(e.get('ruta', ''))) or not str(e.get('ruta')).startswith('fotos/'):
            continue
        try:
            with open(os.path.join(anterior, e['ruta']), 'rb') as f:
                b = f.read()
        except OSError:
            continue
        if sha(b) == e.get('sha256'):
            buenas[url] = b
    return m, buenas


def causa(e):
    """what went wrong, in a few words: '402 Payment Required', 'timed out', 'IncompleteRead(…)', our own sentence"""
    code, reason = getattr(e, 'code', None), getattr(e, 'reason', None)
    return ('%s %s' % (code, reason or '')).strip() if code else (reason or e)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--sitio', required=True)
    ap.add_argument('--anterior')
    ap.add_argument('--resumen')
    ap.add_argument('--version', default=os.environ.get('GITHUB_REF_NAME', ''))
    ap.add_argument('--produccion', action='store_true', help='read the production project of config.js (pages.yml only)')
    ap.add_argument('--supabase')
    ap.add_argument('--clave')
    ap.add_argument('--tv', default='promos-1,menu-1')
    ap.add_argument('--assets-md')
    a = ap.parse_args()
    sitio = os.path.abspath(a.sitio)
    notas = []
    resumen = []

    def escribir_resumen(lineas):
        texto = '\n'.join(lineas) + '\n'
        print(texto)
        if a.resumen:
            with open(a.resumen, 'a', encoding='utf-8') as f:
                f.write(texto)

    try:
        # production only when asked for by name, and only inside the publish run (pages.yml)
        if a.supabase and a.produccion:
            raise Rechazo('--supabase y --produccion juntos')
        if a.supabase:
            base, clave = a.supabase.rstrip('/'), a.clave
        elif a.produccion:
            if os.environ.get('GITHUB_ACTIONS') != 'true':
                raise Rechazo('--produccion solo corre dentro de «Publish website» (pages.yml); para probar, --supabase y --clave de la base de prueba')
            base, clave = config_produccion(sitio)
        else:
            raise Rechazo('falta --supabase URL --clave KEY (pruebas) o --produccion (solo pages.yml)')
        if not clave:
            raise Rechazo('falta la clave pública')
        host_supabase = urllib.parse.urlparse(base).netloc
        publico = base + '/storage/v1/object/public/'
        assets = filas_assets(a.assets_md or os.path.join(sitio, 'ASSETS.md'))
        hosts_assets = {urllib.parse.urlparse(u).netloc for _, u in assets}
        global ABRIR
        ABRIR = urllib.request.build_opener(SoloEstosServidores({host_supabase} | hosts_assets))
        previa, copias_previas = leer_anterior(a.anterior)
        tvs = [x.strip() for x in a.tv.split(',') if x.strip()]

        # 1) the menu (and the TVs); a failed or empty read keeps the copies published now
        motivo = None
        try:
            items = leer_productos(base, clave)
            if not isinstance(items, list) or not items:
                motivo = 'el menú llegó vacío'
        except ERRORES as e:
            motivo = 'no se pudo leer el menú (%s)' % causa(e)
        lista = {}
        archivos = {}
        quedan = []          # Supabase photos the pages will still ask Supabase for
        tv_sin_leer = []
        # what the photos cost Supabase in this publish: requests, bytes of body that came, copies confirmed by a 304
        de_supabase = {'pedidas': 0, 'bytes': 0, 'sin_cambios': 0, 'bajadas': 0}
        de_otros = {'pedidas': 0, 'bytes': 0}
        fotos_previas = previa.get('fotos') if isinstance(previa, dict) else None
        fotos_previas = fotos_previas if isinstance(fotos_previas, dict) else {}

        def marca_previa(u):
            e = fotos_previas.get(u)
            return marca(e.get('modificada')) if isinstance(e, dict) else None

        def guardar(u, b, ext, modificada=None):
            h = sha(b)
            ruta = 'fotos/%s.%s' % (h[:20], ext)
            archivos[ruta] = b
            lista[u] = {'ruta': ruta, 'bytes': len(b), 'sha256': h}
            if marca(modificada):
                lista[u]['modificada'] = modificada

        if motivo:
            for url, b in copias_previas.items():
                guardar(url, b, clase(b) or 'jpg', marca_previa(url))
            origen = 'reutilizado'
            if copias_previas:
                resumen.append('**Fotos:** %s. Se reutilizan las %d copias de la publicación anterior (%s, hecha el %s), comprobadas una por una.'
                               % (motivo, len(copias_previas), (previa or {}).get('version') or 'sin versión', (previa or {}).get('hecho') or '?'))
        else:
            origen = 'menu'
            pedidas = []
            for it in items:
                u = (it or {}).get('photo_url') if isinstance(it, dict) else None
                if isinstance(u, str) and u.strip():
                    pedidas.append(u.strip())
                    t = miniatura(u.strip())
                    if t:
                        pedidas.append(t)
            for tv in tvs:
                try:
                    d = leer_json(base + '/rest/v1/rpc/pantalla_datos?p_tv=' + urllib.parse.quote(tv), clave)
                except ERRORES as e:
                    tv_sin_leer.append(tv)
                    notas.append('la TV %s no se pudo leer (%s)' % (tv, causa(e)))
                    continue
                if not isinstance(d, dict) or not d.get('ok'):
                    tv_sin_leer.append(tv)
                    notas.append('la TV %s no dio sus fotos (%s)' % (tv, (d.get('error') if isinstance(d, dict) else None) or 'respuesta ilegible'))
                    continue
                pedidas += [u.strip() for u in fotos_de_tv(d) if isinstance(u, str) and u.strip()]
            vistas = set()
            for u in pedidas:
                if u in vistas or u in lista:
                    continue
                vistas.add(u)
                p = urllib.parse.urlparse(u)
                desde_supabase = p.netloc == host_supabase and u.startswith(publico)
                if p.scheme not in ('https', 'http') or not (desde_supabase or p.netloc in hosts_assets):
                    notas.append('%s: no es del depósito de fotos ni de ASSETS.md; no se copia' % u)
                    continue
                # the copy published now, checked by its SHA-256 and with its Last-Modified: asked for only if it changed
                desde = marca_previa(u) if u in copias_previas else None
                cuenta = de_supabase if desde_supabase else de_otros
                try:
                    tipo, b, con_largo, modificada = pedir_foto(u, desde, cuenta)
                    ext = clase(b)
                    if not ext or not tipo.lower().startswith('image/'):
                        raise ValueError('no es una foto (%s)' % (tipo or 'sin tipo'))
                    if not con_largo and not entera(b, ext):
                        raise ValueError('llegó cortada: el archivo no termina como un %s' % ext.upper())
                    if desde_supabase:
                        de_supabase['bajadas'] += 1
                except SinCambios:
                    b, modificada = copias_previas[u], desde
                    ext = clase(b) or 'jpg'
                    if desde_supabase:
                        de_supabase['sin_cambios'] += 1
                except ERRORES as e:
                    if u in copias_previas:
                        b, modificada = copias_previas[u], marca_previa(u)
                        ext = clase(b) or 'jpg'
                        notas.append('%s: no se pudo bajar (%s); se reutiliza la copia anterior' % (u, causa(e)))
                    else:
                        notas.append('%s: no se pudo bajar (%s); queda en %s hasta la próxima publicación'
                                     % (u, causa(e), 'Supabase' if desde_supabase else 'su servidor'))
                        if desde_supabase:
                            quedan.append(u)
                        continue
                guardar(u, b, ext, modificada)
            # a TV not read (or off): the TV photos of the site published now stay listed, so the TV keeps them off Supabase
            arrastradas = 0
            if tv_sin_leer:
                for u, b in copias_previas.items():
                    if u.startswith(publico + 'menu-photos/pantallas/') and u not in lista:
                        guardar(u, b, clase(b) or 'jpg', marca_previa(u))
                        arrastradas += 1
                notas.append(('se conserva 1 copia anterior de una foto de las TV' if arrastradas == 1 else
                              'se conservan %d copias anteriores de fotos de las TV' % arrastradas) if arrastradas else
                             'no hay copias anteriores de fotos de las TV que conservar: las de la TV sin leer salen de Supabase hasta la próxima publicación')

        # 2) the brand media of ASSETS.md, already in the site (assets/): listed, not copied again
        for ruta, url in assets:
            try:
                with open(os.path.join(sitio, ruta), 'rb') as f:
                    b = f.read()
            except OSError:
                continue
            if RUTA_OK.match(ruta):
                lista.setdefault(url, {'ruta': ruta, 'bytes': len(b), 'sha256': sha(b)})

        # what this publish cost Supabase in photos (a second publish with nothing changed: 0 bytes)
        costo = ['Bytes de fotos bajados de Supabase en esta publicación: %d.' % de_supabase['bytes'],
                 'Fotos pedidas a Supabase: %d (%d bajadas enteras; %d sin cambios desde la publicación anterior: respondió 304, '
                 'nada bajado, y se publica otra vez la copia de antes, comprobada por su SHA-256).'
                 % (de_supabase['pedidas'], de_supabase['bajadas'], de_supabase['sin_cambios'])]

        if not lista:
            # a first publish during an outage (or nothing at all to list): no list is written, the repository's
            # fotos-lista.js (null) stays, and the publish goes on: the pages show every photo from its own address
            escribir_resumen(['**Fotos: SIN COPIAS EN ESTA PUBLICACIÓN.** %s y el sitio publicado no tiene copias que reutilizar. '
                              'No se escribió ninguna lista: las páginas y las TV siguen pidiendo las fotos a Supabase, como en la '
                              'versión 2, hasta la próxima publicación con Supabase en servicio.' % (motivo or 'No se pudo copiar ninguna foto')]
                             + costo + ([''] + ['Avisos:'] + ['- ' + x for x in notas] if notas else []))
            print('::warning::Fotos: sin copias en esta publicación; las fotos siguen saliendo de Supabase hasta la próxima.')
            return 0

        # 3) written: the copies, the list for the tools, the list for the pages (stale copies of an earlier run go)
        carpeta = os.path.join(sitio, 'fotos')
        os.makedirs(carpeta, exist_ok=True)
        for n in os.listdir(carpeta):
            if 'fotos/' + n not in archivos and n != 'manifest.json':
                os.remove(os.path.join(carpeta, n))
        for ruta, b in archivos.items():
            with open(os.path.join(sitio, ruta), 'wb') as f:
                f.write(b)
        hecho = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        m = {'v': 1, 'hecho': hecho, 'version': a.version or None, 'origen': origen,
             'fotos': {u: lista[u] for u in sorted(lista)}}
        with open(os.path.join(carpeta, 'manifest.json'), 'w', encoding='utf-8') as f:
            json.dump(m, f, ensure_ascii=False, indent=1, sort_keys=True)
            f.write('\n')
        with open(os.path.join(sitio, 'fotos-lista.js'), 'w', encoding='utf-8') as f:
            f.write('/* Canopy OS · the photos copied into this site at publish time (tools/fotos/copiar-fotos.py; docs/ACTIVACION-FOTOS.md).\n'
                    '   Written by pages.yml: do not edit. */\n')
            f.write('window.HG_FOTOS_LISTA = ' + json.dumps(m, ensure_ascii=False, sort_keys=True, separators=(',', ':')) + ';\n')

        # the headline says what happened, never more
        peso = sum(len(b) for b in archivos.values())
        n_assets = sum(1 for e in lista.values() if e['ruta'].startswith('assets/'))
        if origen == 'menu':
            cabeza = '**Fotos:** %d copiadas al sitio (%.1f MB) y %d de ASSETS.md en la lista' % (len(archivos), peso / 1e6, n_assets)
            if not archivos:
                cabeza += '. **Ninguna foto del menú ni de las TV se pudo copiar: siguen saliendo de Supabase** hasta la próxima publicación (ver los avisos).'
            elif quedan or tv_sin_leer:
                partes = []
                if quedan:
                    partes.append('**%d %s saliendo de Supabase** hasta la próxima publicación' % (len(quedan), 'foto sigue' if len(quedan) == 1 else 'fotos siguen'))
                if tv_sin_leer:
                    partes.append('**sin leer: TV %s** (%s)' % (', '.join(tv_sin_leer), 'se conservan sus copias anteriores; sus fotos nuevas salen de Supabase'
                                                                 if arrastradas else 'sin copias anteriores: sus fotos salen de Supabase'))
                cabeza += '. ' + '; '.join(partes) + ' (ver los avisos).'
            else:
                cabeza += '; las páginas públicas y las TV ya no las piden a Supabase.'
            resumen.insert(0, cabeza)
            resumen.append('TV leídas: %s. Las diapositivas de otra TV, o que empiezan en más de un día, se copian en una publicación posterior.'
                           % (', '.join(t for t in tvs if t not in tv_sin_leer) or 'ninguna'))
        resumen += costo
        if notas:
            resumen.append('')
            resumen.append('Avisos:')
            resumen += ['- ' + x for x in notas]
        escribir_resumen(resumen)
        return 0
    except Rechazo as e:
        escribir_resumen(['**Fotos: NO SE PUBLICÓ.** %s.' % e])
        print('::error::Fotos: %s. Nada se publicó.' % e)
        return 2


if __name__ == '__main__':
    sys.exit(main())
