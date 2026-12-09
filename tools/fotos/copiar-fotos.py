#!/usr/bin/env python3
"""Canopy OS · copies every public photo into the site being published (version 3 «Fotos públicas fuera de la cuota de
las cajas», docs/ACTIVACION-FOTOS.md). pages.yml runs it at publish time, only by the owner's hand, from a release tag;
it can be run and tested locally against the test stand-in (tests/e2e/gateway.js; spec 445).

What it copies: the menu photos (the large file each product points at and, for the version 2 names, its thumbnail), the
photos of the promotions TVs and of the menu TV's intercalated slides (pantalla_datos of each TV named), and the brand
media of website/ASSETS.md (already fetched into assets/ by the step before). Only from the Supabase project's public
Storage and from the hosts of ASSETS.md: no other address is ever fetched.

What it writes into --sitio: fotos/<the first 20 hex of the SHA-256>.<jpg|png|webp|gif> (the name changes when the bytes
do), fotos/manifest.json and fotos-lista.js (window.HG_FOTOS_LISTA, read by website/fotos.js): for each original address
{"ruta": the copy's path in the site, "bytes", "sha256"}, with "v", "hecho", "version" and "origen".

During an outage: if the menu cannot be read or comes back empty, it keeps the copies of the site published now
(--anterior: the gh-pages branch unpacked), each checked against its SHA-256, says so in the run summary and writes the
same list with "origen": "reutilizado". A single photo that cannot be downloaded keeps its previous copy when it had one;
otherwise it is left off the list (the pages then show it from Supabase, its thumbnail first) and the summary names it.
It never writes an empty list: with nothing to list it stops with exit code 2 and writes nothing, and the publish stops.

Read only: GET with the site's public key (the anon key of website/config.js, public by design); nothing is written to
Supabase. No secret is read or printed.

Usage: copiar-fotos.py --sitio website [--anterior DIR] [--resumen FILE] [--version TAG]
                       [--supabase URL --clave KEY] [--tv promos-1,menu-1] [--assets-md FILE]
Exit codes: 0 written; 2 refused (nothing written); 1 an unexpected error.
"""
import argparse
import datetime
import hashlib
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


def config_produccion(sitio):
    """the production address and public key, as website/config.js gives them to the pages"""
    with open(os.path.join(sitio, 'config.js'), encoding='utf-8') as f:
        txt = f.read()
    m = re.search(r"production:\s*\{\s*url:\s*'([^']+)',\s*key:\s*'([^']+)'", txt)
    if not m:
        raise Rechazo('config.js no tiene la dirección de producción')
    return m.group(1), m.group(2)


def pedir(url, clave=None, limite=LIMITE):
    req = urllib.request.Request(url, headers={'User-Agent': 'canopy-publicar-fotos/1'})
    if clave:
        req.add_header('apikey', clave)
        req.add_header('Authorization', 'Bearer ' + clave)
    with urllib.request.urlopen(req, timeout=ESPERA) as r:
        cuerpo = r.read(limite + 1)
        if len(cuerpo) > limite:
            raise ValueError('más de %d bytes' % limite)
        return r.status, r.headers.get('Content-Type', ''), cuerpo


def leer_json(url, clave):
    _, _, cuerpo = pedir(url, clave, limite=20 * 1024 * 1024)
    return json.loads(cuerpo.decode('utf-8'))


def fotos_de_tv(base, clave, tv):
    """the photos a TV shows: each slide's own photo, its product's, each zone's fallback and each entry's"""
    d = leer_json(base + '/rest/v1/rpc/pantalla_datos?p_tv=' + urllib.parse.quote(tv), clave)
    out = []
    if not isinstance(d, dict) or not d.get('ok'):
        return out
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


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--sitio', required=True)
    ap.add_argument('--anterior')
    ap.add_argument('--resumen')
    ap.add_argument('--version', default=os.environ.get('GITHUB_REF_NAME', ''))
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
        base, clave = (a.supabase.rstrip('/'), a.clave) if a.supabase else config_produccion(sitio)
        if not clave:
            raise Rechazo('falta la clave pública')
        host_supabase = urllib.parse.urlparse(base).netloc
        publico = base + '/storage/v1/object/public/'
        assets = filas_assets(a.assets_md or os.path.join(sitio, 'ASSETS.md'))
        hosts_assets = {urllib.parse.urlparse(u).netloc for _, u in assets}
        previa, copias_previas = leer_anterior(a.anterior)

        # 1) the menu (and the TVs); a failed or empty read keeps the copies published now
        motivo = None
        try:
            items = leer_json(base + '/rest/v1/menu_items?select=id,name,photo_url', clave)
            if not isinstance(items, list) or not items:
                motivo = 'el menú llegó vacío'
        except (urllib.error.URLError, OSError, ValueError) as e:
            motivo = 'no se pudo leer el menú (%s)' % (getattr(e, 'code', None) or getattr(e, 'reason', None) or e)
        lista = {}
        archivos = {}
        if motivo:
            if not copias_previas:
                raise Rechazo(motivo + ' y el sitio publicado no tiene copias que reutilizar: no se publica una lista vacía')
            for url, b in copias_previas.items():
                h = sha(b)
                ruta = 'fotos/%s.%s' % (h[:20], clase(b) or 'jpg')
                archivos[ruta] = b
                lista[url] = {'ruta': ruta, 'bytes': len(b), 'sha256': h}
            origen = 'reutilizado'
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
            for tv in [x.strip() for x in a.tv.split(',') if x.strip()]:
                try:
                    pedidas += [u.strip() for u in fotos_de_tv(base, clave, tv) if isinstance(u, str) and u.strip()]
                except (urllib.error.URLError, OSError, ValueError) as e:
                    notas.append('la TV %s no se pudo leer (%s): sus fotos que no estén en el menú quedan en Supabase' % (tv, e))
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
                try:
                    _, tipo, b = pedir(u)
                    ext = clase(b)
                    if not ext or not tipo.lower().startswith('image/'):
                        raise ValueError('no es una foto (%s)' % (tipo or 'sin tipo'))
                except (urllib.error.URLError, OSError, ValueError) as e:
                    if u in copias_previas:
                        b = copias_previas[u]
                        ext = clase(b) or 'jpg'
                        notas.append('%s: no se pudo bajar (%s); se reutiliza la copia anterior' % (u, getattr(e, 'code', None) or e))
                    else:
                        notas.append('%s: no se pudo bajar (%s); queda en %s hasta la próxima publicación'
                                     % (u, getattr(e, 'code', None) or e, 'Supabase' if desde_supabase else 'su servidor'))
                        continue
                h = sha(b)
                ruta = 'fotos/%s.%s' % (h[:20], ext)
                archivos[ruta] = b
                lista[u] = {'ruta': ruta, 'bytes': len(b), 'sha256': h}

        # 2) the brand media of ASSETS.md, already in the site (assets/): listed, not copied again
        for ruta, url in assets:
            try:
                with open(os.path.join(sitio, ruta), 'rb') as f:
                    b = f.read()
            except OSError:
                continue
            if RUTA_OK.match(ruta):
                lista.setdefault(url, {'ruta': ruta, 'bytes': len(b), 'sha256': sha(b)})

        if not lista:
            raise Rechazo('no hay ninguna foto que listar: no se publica una lista vacía')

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

        peso = sum(len(b) for b in archivos.values())
        if origen == 'menu':
            resumen.insert(0, '**Fotos:** %d copiadas al sitio (%.1f MB) y %d de ASSETS.md en la lista; las páginas públicas y las TV ya no las piden a Supabase.'
                           % (len(archivos), peso / 1e6, sum(1 for e in lista.values() if e['ruta'].startswith('assets/'))))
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
