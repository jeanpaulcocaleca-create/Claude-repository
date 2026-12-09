#!/usr/bin/env python3
"""Canopy OS · the publisher of the public site's data and photos (version 7 «Sitio público separado»,
docs/ACTIVACION-SITIO-PUBLICO.md). It runs every 10 minutes in a SEPARATE place the owner creates (a public GitHub
repository of its own, recommended, or Cloudflare Pages), never from the café's repository. It publishes only data and
photos that are already public (what the public pages and the TVs show), never pages or code.

What it does, each run:
  1. ONE read, with the public key only (the anon key of website/config.js, public by design; no secret):
     GET rpc/sitio_publicacion (migration 0047): the menu, the old board, each active TV's data, their stamps and counts,
     all from one consistent snapshot of the database.
  2. Checks the read before anything is written (fail closed): its exact shape (no unknown key at any level), non-empty,
     the counts it states equal to what it carries, the stamps well formed, the read not older than the published one,
     and a sudden drop against the previous copy (products or categories down by more than 30 %, photos by more than
     half, every product sold out at once) refused unless the owner runs it once by hand with --aceptar-baja.
  3. Copies the photos the pages show (each product's photo and its thumbnail, every TV's photos), only from the
     project's public Storage, each accepted only whole (the same rules and code as tools/fotos/copiar-fotos.py, version
     3); a photo that cannot be downloaded keeps its previous copy, or is left out (the pages show it from Supabase).
  4. Writes, into --salida: datos/<part>-<hash>.json (the menu, the old board, each TV, the photo list; the name changes
     when the content does, so a browser's or a CDN's cache never serves an old one), fotos/<sha256[:20]>.<ext>, and LAST
     manifiesto.json (what is published, its stamps, when the database was read, the counts), which the pages fetch
     without cache. Files of the previous generation stay (a page that read the previous manifest still finds them).
  When nothing changed it writes nothing (no commit, no deploy), except a «heartbeat» every --latido hours: the manifest
  again with the new reading time, so an unchanged copy never looks stopped and the repository has activity (GitHub
  disables a scheduled workflow after 60 days without any).
  A failed or suspicious read publishes NOTHING: the last good files stay as they are, and the run says so (exit 3: the
  workflow turns red and GitHub e-mails the owner). The pages compare the published stamps with the live ones
  (rpc/sitio_vivo) on every read, so a stopped publisher never shows an old price as current: they read the database
  instead, as today.

Usage: publicar.py (--origen origen.json | --supabase URL --clave KEY) --salida DIR [--resumen FILE] [--latido HORAS]
                   [--aceptar-baja]
       origen.json: {"url": "https://<project>.supabase.co", "clave": "<the public anon key of website/config.js>"}
Exit codes: 0 published, or nothing changed; 3 refused (suspicious or failed read: nothing written, last copy kept);
2 bad arguments (nothing written); 1 an unexpected error (nothing written after the check: the manifest goes last).
"""
import argparse
import base64
import datetime
import hashlib
import importlib.util
import json
import os
import re
import sys
import urllib.parse
import urllib.request

VERSION = 1
HEX32 = re.compile(r'^[0-9a-f]{32}$')
UUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
TV_OK = re.compile(r'^[A-Za-z0-9_-]{1,64}$')
ARCHIVO_OK = re.compile(r'^(datos|fotos)/[A-Za-z0-9._-]+$')
CLAVES = {
    'raiz': {'v', 'now', 'menu', 'tablero', 'pantallas', 'cuentas'},
    'menu': {'sello', 'menu'},
    'categoria': {'id', 'name', 'sort', 'menu_items'},
    'producto': {'id', 'name', 'name_es', 'description', 'description_es', 'price_crc', 'photo_url', 'available', 'featured', 'sort'},
    'tablero': {'sello', 'ajustes', 'grupos'},
    'ajustes': {'mode', 'rotation', 'menu_seconds', 'slide_seconds', 'tagline', 'theme'},
    'grupo': {'id', 'kicker', 'title', 'item_ids', 'sort'},
    'pantalla': {'sello', 'datos'},
    'cuentas': {'categorias', 'productos', 'disponibles', 'con_foto', 'grupos', 'pantallas'},
}


class Rechazo(Exception):
    """a suspicious or failed read: nothing is written, the last good copy stays (exit 3)"""


class MalUso(Exception):
    """bad arguments: nothing is read or written (exit 2)"""


def cargar_copiar_fotos():
    """version 3's photo code (whole downloads, formats, redirect guard): copiar-fotos.py next to this file (as the owner
    copies both into the new place) or, in the café's repository, tools/fotos/copiar-fotos.py"""
    aqui = os.path.dirname(os.path.abspath(__file__))
    for p in (os.environ.get('CANOPY_COPIAR_FOTOS'), os.path.join(aqui, 'copiar-fotos.py'),
              os.path.join(aqui, '..', '..', 'tools', 'fotos', 'copiar-fotos.py')):
        if p and os.path.isfile(p):
            spec = importlib.util.spec_from_file_location('copiar_fotos', p)
            m = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(m)
            return m
    raise MalUso('falta copiar-fotos.py junto a publicar.py (cópielo de tools/fotos/ del repositorio del café)')


CF = None


def ahora_utc():
    return datetime.datetime.now(datetime.timezone.utc)


def fecha(s):
    """an ISO date from PostgreSQL or from this script, or None"""
    if not isinstance(s, str):
        return None
    t = s.strip().replace('Z', '+00:00')
    t = re.sub(r'\.(\d{1,6})\d*', lambda m: '.' + m.group(1).ljust(6, '0'), t)
    t = re.sub(r'([+-]\d\d)$', r'\1:00', t)
    try:
        d = datetime.datetime.fromisoformat(t)
    except ValueError:
        return None
    return d if d.tzinfo else None


def json_bytes(o):
    return json.dumps(o, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')


def exactas(o, clave, donde):
    if not isinstance(o, dict):
        raise Rechazo('%s no es un objeto' % donde)
    faltan, sobran = CLAVES[clave] - set(o), set(o) - CLAVES[clave]
    if faltan or sobran:
        raise Rechazo('%s no tiene la forma esperada (faltan: %s; sobran: %s)' % (donde, ', '.join(sorted(faltan)) or '-', ', '.join(sorted(sobran)) or '-'))


def entero(v):
    return isinstance(v, int) and not isinstance(v, bool)


def texto_o_nada(v):
    return v is None or isinstance(v, str)


def llave_publica(clave, host):
    """None when `clave` is a public key (the anon JWT of website/config.js, or a publishable key), else why not. A
    secret key is refused by name, also a service_role JWT, whose role is only inside its base64url middle part"""
    clave = (clave or '').strip()
    if not clave:
        return 'falta la llave pública: copie «key» de website/config.js'
    if clave.startswith('sb_secret_'):
        return 'esa es una llave SECRETA: aquí va solo la pública (anon) de website/config.js'
    if clave.startswith('sb_publishable_'):
        return None
    partes = clave.split('.')
    if len(partes) != 3:
        return 'la llave no es la pública de website/config.js'
    try:
        datos = json.loads(base64.urlsafe_b64decode(partes[1] + '=' * (-len(partes[1]) % 4)).decode('utf-8'))
    except (ValueError, UnicodeDecodeError):
        return 'la llave no es la pública de website/config.js'
    rol = datos.get('role') if isinstance(datos, dict) else None
    if rol == 'service_role':
        return 'esa es una llave SECRETA (service_role): aquí va solo la pública (anon) de website/config.js'
    if rol != 'anon':
        return 'la llave no es la pública (anon) de website/config.js'
    ref = datos.get('ref')
    if isinstance(ref, str) and host.endswith('.supabase.co') and host.split('.')[0] != ref:
        return 'la llave es de otro proyecto de Supabase que la dirección'
    return None


def validar(r):
    """the read, checked whole; returns nothing, raises Rechazo with the reason"""
    exactas(r, 'raiz', 'la respuesta')
    if r.get('v') != 1:
        raise Rechazo('versión de respuesta desconocida (%r)' % r.get('v'))
    if not fecha(r.get('now')):
        raise Rechazo('la respuesta no trae la hora del servidor')
    exactas(r['menu'], 'menu', 'el menú')
    if not HEX32.match(str(r['menu']['sello'])):
        raise Rechazo('el sello del menú no es válido')
    cats = r['menu']['menu']
    if not isinstance(cats, list) or not cats:
        raise Rechazo('el menú llegó vacío')
    productos = disponibles = con_foto = 0
    for c in cats:
        exactas(c, 'categoria', 'una categoría')
        if not UUID.match(str(c['id'])) or not isinstance(c['name'], str) or not c['name'].strip() or not (c['sort'] is None or entero(c['sort'])):
            raise Rechazo('una categoría trae datos inválidos (%r)' % c.get('name'))
        if not isinstance(c['menu_items'], list):
            raise Rechazo('la categoría %r no trae su lista de productos' % c['name'])
        for i in c['menu_items']:
            exactas(i, 'producto', 'un producto de %r' % c['name'])
            if not UUID.match(str(i['id'])) or not isinstance(i['name'], str) or not i['name'].strip():
                raise Rechazo('un producto de %r trae datos inválidos' % c['name'])
            if not entero(i['price_crc']) or not (i['sort'] is None or entero(i['sort'])):
                raise Rechazo('el producto %r trae un precio u orden inválido' % i['name'])
            if not all(texto_o_nada(i[k]) for k in ('name_es', 'description', 'description_es', 'photo_url')):
                raise Rechazo('el producto %r trae un texto inválido' % i['name'])
            if i['available'] not in (True, False, None) or i['featured'] not in (True, False, None):
                raise Rechazo('el producto %r trae una marca inválida' % i['name'])
            productos += 1
            disponibles += 1 if i['available'] is True else 0
            con_foto += 1 if (i['photo_url'] or '').strip() else 0
    exactas(r['tablero'], 'tablero', 'el tablero')
    if not HEX32.match(str(r['tablero']['sello'])):
        raise Rechazo('el sello del tablero no es válido')
    if r['tablero']['ajustes'] is not None:
        exactas(r['tablero']['ajustes'], 'ajustes', 'los ajustes del tablero')
    if not isinstance(r['tablero']['grupos'], list):
        raise Rechazo('el tablero no trae su lista de diapositivas')
    for g in r['tablero']['grupos']:
        exactas(g, 'grupo', 'una diapositiva del tablero')
    if not isinstance(r['pantallas'], dict):
        raise Rechazo('las pantallas no vienen como lista por nombre')
    for tv, p in r['pantallas'].items():
        if not TV_OK.match(tv):
            raise Rechazo('nombre de TV inválido (%r)' % tv)
        exactas(p, 'pantalla', 'la TV %s' % tv)
        if not HEX32.match(str(p['sello'])) or not isinstance(p['datos'], dict) or 'now' in p['datos']:
            raise Rechazo('la TV %s trae datos inválidos' % tv)
        if not isinstance(p['datos'].get('ok'), bool):
            raise Rechazo('la TV %s no dice si está bien (ok)' % tv)
    k = r['cuentas']
    exactas(k, 'cuentas', 'los conteos')
    if not all(entero(k[x]) and k[x] >= 0 for x in CLAVES['cuentas']):
        raise Rechazo('los conteos no son números')
    contado = {'categorias': len(cats), 'productos': productos, 'disponibles': disponibles, 'con_foto': con_foto,
               'grupos': len(r['tablero']['grupos']), 'pantallas': len(r['pantallas'])}
    for x, v in contado.items():
        if k[x] != v:
            raise Rechazo('los conteos no coinciden con lo que llegó (%s: dice %d, trae %d)' % (x, k[x], v))


def comparar(r, previo, aceptar_baja):
    """a sudden drop against the copy published now is refused (a half-empty read published would hide the menu)"""
    if not previo:
        return []
    p = previo.get('cuentas') if isinstance(previo.get('cuentas'), dict) else {}
    k = r['cuentas']
    bajas = []

    def n(x):
        v = p.get(x)
        return v if entero(v) else 0
    if n('productos') >= 5 and k['productos'] < 0.7 * n('productos'):
        bajas.append('productos: %d → %d' % (n('productos'), k['productos']))
    if n('categorias') >= 3 and k['categorias'] < 0.7 * n('categorias'):
        bajas.append('categorías: %d → %d' % (n('categorias'), k['categorias']))
    if n('con_foto') >= 5 and k['con_foto'] < 0.5 * n('con_foto'):
        bajas.append('productos con foto: %d → %d' % (n('con_foto'), k['con_foto']))
    if n('disponibles') >= 5 and k['disponibles'] == 0:
        bajas.append('disponibles: %d → 0 (todo agotado a la vez)' % n('disponibles'))
    if bajas and not aceptar_baja:
        raise Rechazo('baja repentina contra la copia publicada (%s). Si es real (un cambio grande del menú), corra el '
                      'publicador una vez a mano con «aceptar baja»' % '; '.join(bajas))
    ant = fecha(previo.get('leido_en'))
    if ant and fecha(r['now']) < ant:
        raise Rechazo('la lectura (%s) es más vieja que la publicada (%s)' % (r['now'], previo.get('leido_en')))
    return bajas


def fotos_pedidas(r, publico):
    """every photo the pages and the TVs show, only from the project's public Storage"""
    out, fuera = [], []
    for c in r['menu']['menu']:
        for i in c['menu_items']:
            u = (i.get('photo_url') or '').strip()
            if u:
                out.append(u)
                t = CF.miniatura(u)
                if t:
                    out.append(t)
    for p in r['pantallas'].values():
        out += [u.strip() for u in CF.fotos_de_tv(p['datos']) if isinstance(u, str) and u.strip()]
    vistas, buenas = set(), []
    for u in out:
        if u in vistas:
            continue
        vistas.add(u)
        (buenas if u.startswith(publico) else fuera).append(u)
    return buenas, fuera


def leer_previo(salida):
    try:
        with open(os.path.join(salida, 'manifiesto.json'), encoding='utf-8') as f:
            m = json.load(f)
        return m if isinstance(m, dict) and m.get('v') == 1 else None
    except (OSError, ValueError):
        return None


def fotos_previas(salida, previo):
    """the previous photo copies, each checked against its SHA-256"""
    buenas = {}
    ruta = ((previo or {}).get('archivos') or {}).get('fotos')
    if not isinstance(ruta, str) or not ARCHIVO_OK.match(ruta):
        return buenas
    try:
        with open(os.path.join(salida, ruta), encoding='utf-8') as f:
            lista = json.load(f).get('fotos') or {}
    except (OSError, ValueError, AttributeError):
        return buenas
    for url, e in lista.items():
        if not isinstance(e, dict) or not ARCHIVO_OK.match(str(e.get('ruta', ''))):
            continue
        try:
            with open(os.path.join(salida, e['ruta']), 'rb') as f:
                b = f.read()
        except OSError:
            continue
        if CF.sha(b) == e.get('sha256'):
            buenas[url] = b
    return buenas


def escribir(ruta, b):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + '.tmp'
    with open(tmp, 'wb') as f:
        f.write(b)
    os.replace(tmp, ruta)


def main(argv=None):
    global CF
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--origen')
    ap.add_argument('--supabase')
    ap.add_argument('--clave')
    ap.add_argument('--salida', required=True)
    ap.add_argument('--resumen')
    ap.add_argument('--latido', type=float, default=6.0, help='hours between heartbeats when nothing changes')
    ap.add_argument('--aceptar-baja', action='store_true')
    a = ap.parse_args(argv)
    salida = os.path.abspath(a.salida)
    lineas = []

    def resumen(texto):
        lineas.append(texto)

    def fin(codigo):
        texto = '\n'.join(lineas) + '\n'
        print(texto)
        if a.resumen:
            with open(a.resumen, 'a', encoding='utf-8') as f:
                f.write(texto)
        return codigo

    previo = leer_previo(salida)
    publicada = ('Se mantiene la copia publicada de %s' % previo.get('leido_en')) if previo else 'Todavía no hay ninguna copia publicada'
    try:
        CF = cargar_copiar_fotos()
        if a.origen and a.supabase:
            raise MalUso('--origen y --supabase juntos')
        if a.origen:
            try:
                with open(a.origen, encoding='utf-8') as f:
                    o = json.load(f)
            except (OSError, ValueError) as e:
                raise MalUso('no se pudo leer %s (%s)' % (a.origen, e))
            base, clave = str(o.get('url') or '').rstrip('/'), str(o.get('clave') or '')
        elif a.supabase:
            base, clave = a.supabase.rstrip('/'), a.clave or ''
        else:
            raise MalUso('falta --origen origen.json (o --supabase URL --clave KEY para probar)')
        p = urllib.parse.urlparse(base)
        if p.scheme not in ('https', 'http') or not p.netloc or p.path:
            raise MalUso('la dirección de Supabase no es válida: copie «url» de website/config.js')
        problema = llave_publica(clave, p.netloc)
        if problema:
            raise MalUso(problema)
        CF.ABRIR = urllib.request.build_opener(CF.SoloEstosServidores({p.netloc}))
        publico = base + '/storage/v1/object/public/'

        # 1) one read; 2) checked whole before anything is written
        try:
            r = CF.leer_json(base + '/rest/v1/rpc/sitio_publicacion', clave)
        except CF.ERRORES as e:
            raise Rechazo('no se pudo leer la publicación (%s)' % CF.causa(e))
        validar(r)
        bajas = comparar(r, previo, a.aceptar_baja)

        # 3) the photos
        pedidas, fuera = fotos_pedidas(r, publico)
        previas = fotos_previas(salida, previo)
        lista, archivos, notas = {}, {}, []
        for u in fuera:
            notas.append('%s: no es del depósito público del proyecto; no se copia' % u)
        for u in pedidas:
            try:
                _, tipo, b, con_largo = CF.pedir(u)
                ext = CF.clase(b)
                if not ext or not tipo.lower().startswith('image/'):
                    raise ValueError('no es una foto (%s)' % (tipo or 'sin tipo'))
                if not con_largo and not CF.entera(b, ext):
                    raise ValueError('llegó cortada')
            except CF.ERRORES as e:
                if u in previas:
                    b, ext = previas[u], CF.clase(previas[u]) or 'jpg'
                    notas.append('%s: no se pudo bajar (%s); queda la copia anterior' % (u, CF.causa(e)))
                else:
                    notas.append('%s: no se pudo bajar (%s); las páginas la muestran desde Supabase' % (u, CF.causa(e)))
                    continue
            h = CF.sha(b)
            ruta = 'fotos/%s.%s' % (h[:20], ext)
            archivos[ruta] = b
            lista[u] = {'ruta': ruta, 'bytes': len(b), 'sha256': h}

        # 4) the files: named by their content
        partes = {'menu': {'v': 1, 'sello': r['menu']['sello'], 'menu': r['menu']['menu']},
                  'tablero': {'v': 1, 'sello': r['tablero']['sello'], 'ajustes': r['tablero']['ajustes'], 'grupos': r['tablero']['grupos']},
                  'fotos': {'v': 1, 'fotos': lista}}
        rutas = {}
        for k, o in partes.items():
            b = json_bytes(o)
            rutas[k] = 'datos/%s-%s.json' % (k, hashlib.sha256(b).hexdigest()[:16])
            archivos[rutas[k]] = b
        rutas['pantallas'] = {}
        for tv, pt in sorted(r['pantallas'].items()):
            b = json_bytes({'v': 1, 'tv': tv, 'sello': pt['sello'], 'datos': pt['datos']})
            rutas['pantallas'][tv] = 'datos/pantalla-%s-%s.json' % (tv, hashlib.sha256(b).hexdigest()[:16])
            archivos[rutas['pantallas'][tv]] = b
        sellos = {'menu': r['menu']['sello'], 'tablero': r['tablero']['sello'],
                  'pantallas': {tv: pt['sello'] for tv, pt in sorted(r['pantallas'].items())}}
        igual = bool(previo) and previo.get('archivos') == rutas and previo.get('sellos') == sellos
        ant = fecha((previo or {}).get('leido_en'))
        latido = igual and ant and (fecha(r['now']) - ant).total_seconds() >= a.latido * 3600
        if igual and not latido:
            resumen('**Sin cambios:** lo publicado (%s) sigue siendo lo que tiene la base (%s). No se escribió nada.' % (previo.get('leido_en'), r['now']))
            return fin(0)
        manifiesto = {'v': 1, 'publicador': VERSION, 'leido_en': r['now'], 'hecho_en': ahora_utc().isoformat(timespec='seconds'),
                      'origen': p.netloc, 'sellos': sellos, 'archivos': rutas, 'cuentas': r['cuentas']}
        for ruta, b in sorted(archivos.items()):
            destino = os.path.join(salida, ruta)
            if not (os.path.isfile(destino) and open(destino, 'rb').read() == b):
                escribir(destino, b)
        escribir(os.path.join(salida, '.nojekyll'), b'')
        escribir(os.path.join(salida, '_headers'), HEADERS.encode())
        escribir(os.path.join(salida, 'manifiesto.json'), json_bytes(manifiesto))   # LAST: the switch to the new copy
        # files of neither this generation nor the previous one go
        guardar = set(archivos)
        for x in ((previo or {}).get('archivos') or {}).values():
            for y in (x.values() if isinstance(x, dict) else [x]):
                if isinstance(y, str):
                    guardar.add(y)
        guardar |= {e['ruta'] for e in _lista_previa(salida, previo).values()}
        for d in ('datos', 'fotos'):
            for nombre in sorted(os.listdir(os.path.join(salida, d))) if os.path.isdir(os.path.join(salida, d)) else []:
                if '%s/%s' % (d, nombre) not in guardar:
                    os.remove(os.path.join(salida, d, nombre))
        if latido:
            resumen('**Latido:** sin cambios desde %s; el manifiesto se vuelve a escribir con la lectura de %s.' % (previo.get('leido_en'), r['now']))
        else:
            resumen('**Publicado:** la lectura de %s — %d categorías, %d productos (%d disponibles), %d diapositivas del tablero, %d TV, %d fotos.'
                    % (r['now'], r['cuentas']['categorias'], r['cuentas']['productos'], r['cuentas']['disponibles'],
                       r['cuentas']['grupos'], r['cuentas']['pantallas'], len(lista)))
        if bajas:
            resumen('Baja aceptada a mano: ' + '; '.join(bajas) + '.')
        for n in notas:
            resumen('- ' + n)
        return fin(0)
    except MalUso as e:
        resumen('**Publicador mal configurado:** %s. No se leyó ni se escribió nada.' % e)
        return fin(2)
    except Rechazo as e:
        resumen('**NO se publicó:** %s. %s (las páginas comparan la copia con la base en cada lectura y, si no '
                'coincide, leen la base como hoy).' % (e, publicada))
        return fin(3)


def _lista_previa(salida, previo):
    ruta = ((previo or {}).get('archivos') or {}).get('fotos')
    try:
        with open(os.path.join(salida, ruta), encoding='utf-8') as f:
            lista = json.load(f).get('fotos') or {}
        return {u: e for u, e in lista.items() if isinstance(e, dict) and ARCHIVO_OK.match(str(e.get('ruta', '')))}
    except (OSError, ValueError, AttributeError, TypeError):
        return {}


# Cloudflare Pages reads this file (GitHub Pages ignores it and already sends «Access-Control-Allow-Origin: *»): the pages
# of the café's site read these files from another address, and the manifest must never be cached
HEADERS = """/manifiesto.json
  Access-Control-Allow-Origin: *
  Cache-Control: no-store
/datos/*
  Access-Control-Allow-Origin: *
  Cache-Control: public, max-age=31536000, immutable
/fotos/*
  Access-Control-Allow-Origin: *
  Cache-Control: public, max-age=31536000, immutable
"""

if __name__ == '__main__':
    sys.exit(main())
