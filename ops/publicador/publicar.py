#!/usr/bin/env python3
"""Canopy OS · the publisher of the public site's data and photos (version 7 «Sitio público separado»,
docs/ACTIVACION-SITIO-PUBLICO.md). It runs every 10 minutes in a SEPARATE place the owner creates (a public GitHub
repository of its own, recommended, or Cloudflare Pages), never from the café's repository. It publishes only data and
photos that are already public (what the public pages and the TVs show), never pages or code.

What it does, each run:
  0. A tiny question first (review 2026-12-10): GET rpc/sitio_vivo?p_pagina=publicador with the stamp of the whole
     publication it published last («sello» in the manifest). While nothing changed the answer is {v, now, igual: true}
     (about 60 bytes) and the run ends there, writing nothing, unless the heartbeat is due or a photo is waiting for
     its turn (below). Otherwise:
  1. ONE read, with the public key only (the anon key of website/config.js, public by design; no secret):
     GET rpc/sitio_publicacion (migration 0047): the menu, the old board, each active TV's data, their stamps, counts and
     the stamp of the whole, all from one consistent snapshot of the database.
  2. Checks the read before anything is written (fail closed): its exact shape (no unknown key at any level), each
     part's stamp equal to the SHA-256 of its text (the same check every page makes before using a part), at least
     --minimo products (never an empty or near-empty menu, not even the first time), the counts it states equal to what
     it carries, the read not older than the published one, and a sudden drop against the largest counts of the copies
     published in the last 14 days (products or categories down by more than 30 %, photos by more than half, every
     product sold out at once: also a drop spread over several runs) refused unless the owner runs it once by hand with
     --aceptar-baja.
  3. Copies the photos the pages show (each product's photo and its thumbnail, every TV's photos), only from the
     project's public Storage, each accepted only whole (the same rules and code as tools/fotos/copiar-fotos.py, version
     3). A photo already in the previous copy (checked by its SHA-256) is NOT asked for again: a photo's address never
     changes its content (the Menu Manager and Pantallas upload with upsert off, a new name each time), so after the first
     run only new photos cost Supabase egress. New photos are fetched within a budget (--fotos-max per run, --fotos-segundos
     in all, 15 s each); one not fetched in time is left out (the pages show it from Supabase) and tried on the next
     run. One that FAILS is remembered in the photo list («fallidas»: why, how many times, when it is tried again) and
     not asked for again before then: after a refusal of its content (not a photo, a format the pages cannot be sure
     of, over 15 MB), a 404 or another 4xx, or a redirection to another server, once a day; after a network error, a 5xx,
     401, 402 (the incident's restriction), 403, 408 or 429, 10 minutes, then twice as long each time, at most a day.
     A refusal costs as little as it can (second review, 2026-12-10: a refused photo was downloaded whole again every
     day): over 15 MB by its Content-Length or not an image by its Content-Type, the body is never read; a format the
     pages cannot be sure of, only its first 16 bytes; and a photo refused before is asked again conditionally (its
     Last-Modified, kept in «fallidas» with its ETag): not uploaded again since, Storage answers 304 with no body. The
     data part is always published.
  4. Writes, into --salida: datos/<part>-<hash>.json (the menu, the old board, each TV: the exact text the database
     stamped, unchanged; the photo list; the name changes when the content does, so a browser's or a CDN's cache never
     serves an old one), fotos/<sha256[:20]>.<ext>, and LAST manifiesto.json (what is published, its stamps, when the
     database was read, the counts and those of the copies before), which the pages fetch without cache. Files of the
     previous generation stay (a page that read the previous manifest still finds them).
  When nothing changed it writes nothing (no commit, no deploy), except a «heartbeat» every --latido hours: the manifest
  again with the new reading time, so an unchanged copy never looks stopped and the repository has activity (GitHub
  disables a scheduled workflow after 60 days without any). Every run says how many photos it asked Supabase for
  («Fotos pedidas a Supabase en esta vuelta», failed attempts included) and how many bytes of photos it downloaded
  («Bytes de fotos bajados de Supabase en esta vuelta»).
  A failed or suspicious read publishes NOTHING: the last good files stay as they are, and the run says so (exit 3: the
  workflow turns red and GitHub e-mails the owner). The pages compare the published stamps with the live ones
  (rpc/sitio_menu with the stamp they have, rpc/sitio_vivo on the TVs) on every read, so a stopped publisher never shows
  an old price as current: they read the database instead, in the same single question.
  Supabase NOT ANSWERING (no connection, a name that does not resolve for now, timed out, an answer cut short, 402, 408,
  429, 502–504 and 520–530, a 5xx of Supabase's front door with no PostgREST code, PostgREST's own «cannot reach the
  database» answers: PGRST000–PGRST003, SQLSTATE classes 08 and 53 and 57P0x, or an overloaded Supabase: 57014, a
  statement cancelled by its timeout, and the SQLSTATE class 58, system errors such as input/output) is not the
  publisher's own failure, and a red run every 10 minutes would flood the owner's mail (D-083). A 5xx that carries
  another PostgREST code (an error raised inside the café's own rpc/sitio_publicacion, e.g. XX000, P0002, 54000,
  PGRST300) is the café's own failure, as is a host name that does not exist (a mistyped origen.json) or a bad
  certificate: red on every run (amendment to D-083; 57014 and class 58 moved to the outage in the review of it).
  With a copy published, the last good copy stays and the run is red (exit 4) only when the outage starts, when the
  copy passes --aviso-horas (by default --latido + 2: 8 hours, or 14 with Cloudflare, the outage watch's rule for a
  copy that stopped moving) and once a day after the last red one; in between it is green (exit 0) and its summary says «Supabase no responde: se mantiene la copia publicada de <hora>».
  An outage that ends and comes back within a day of the last red run is no new e-mail (its start is then only known to
  be after the last time Supabase is known to have answered: «tras», the later of when it answered again and the copy's
  reading time); one that comes back later starts afresh, from its first run, with no «tras». The memory of the outage
  («corte»: since when, the last red run, why) is kept where the publisher keeps the rest of its memory: in
  manifiesto.json, written only on a red run, with the same reading time and files (the pages and the outage watch see
  the same copy, as old as it is). The first read that works again rewrites the manifest and closes it. Every OWN failure
  stays red on every run: a bad, forged or inconsistent answer (exit 3), bad arguments (2), an unexpected error (1), a
  failed push (the workflow).

Usage: publicar.py (--origen origen.json | --supabase URL --clave KEY) --salida DIR [--resumen FILE] [--latido HORAS]
                   [--aceptar-baja] [--minimo N] [--fotos-max N] [--fotos-segundos S] [--aviso-horas HORAS]
       origen.json: {"url": "https://<project>.supabase.co", "clave": "<the public anon key of website/config.js>"}
Exit codes: 0 published, or nothing changed, or Supabase still silent and already warned (last copy kept); 4 Supabase
silent and time to warn (only the outage's memory written into manifiesto.json: the workflow publishes it, then turns
red); 3 refused (suspicious or failed read: nothing written, last copy kept); 2 bad arguments (nothing written); 1 an
unexpected error (nothing written after the check: the manifest goes last).
"""
import argparse
import base64
import datetime
import hashlib
import http.client
import importlib.util
import json
import os
import re
import socket
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = 1
HEX64 = re.compile(r'^[0-9a-f]{64}$')
UUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
TV_OK = re.compile(r'^[A-Za-z0-9_-]{1,64}$')
ARCHIVO_OK = re.compile(r'^(datos|fotos)/[A-Za-z0-9._-]+$')
CLAVES = {
    'raiz': {'v', 'now', 'sello', 'menu', 'tablero', 'pantallas', 'cuentas'},
    'menu': {'sello', 'texto', 'agotados'},
    'categoria': {'id', 'name', 'sort', 'menu_items'},
    'producto': {'id', 'name', 'name_es', 'description', 'description_es', 'price_crc', 'photo_url', 'featured', 'sort'},
    'tablero': {'sello', 'texto'},
    'tablero_texto': {'ajustes', 'grupos'},
    'ajustes': {'mode', 'rotation', 'menu_seconds', 'slide_seconds', 'tagline', 'theme'},
    'grupo': {'id', 'kicker', 'title', 'item_ids', 'sort'},
    'pantalla': {'sello', 'texto'},
    'cuentas': {'categorias', 'productos', 'disponibles', 'con_foto', 'grupos', 'pantallas'},
}
HISTORIAL_DIAS = 14          # the copies whose counts a new read is compared with
HISTORIAL_MAX = 30
FALLA_DEFINITIVA = 86400     # a photo refused for its content (or a 4xx): tried again once a day
FALLA_PRIMERA = 600          # a photo that failed on the way: 10 minutes, then twice as long each time (at most a day)
AVISO_CADA = 86400           # Supabase silent: a red run (a GitHub e-mail) once a day after the last one, at most


class Rechazo(Exception):
    """a suspicious or failed read: nothing is written, the last good copy stays (exit 3)"""


class Caida(Rechazo):
    """Supabase does not answer (no connection, timed out, cut short, 402, 408, 429, its front door's 5xx, PostgREST's
    «cannot reach the database», a statement timeout or a system error of an overloaded Supabase): not the publisher's own
    failure. With a copy published, the run is red (exit 4) only
    when the outage starts, when the copy passes --aviso-horas and once a day; green (exit 0) in between (D-083)"""


# PostgREST's answers that say the database cannot be reached (https://postgrest.org/en/stable/references/errors.html):
# its own PGRST000–PGRST003 and the SQLSTATE classes 08 (connection), 53 (insufficient resources) and 57P0x (shutting
# down, cannot connect now); and those of an overloaded Supabase (review of the amendment to D-083): 57014, a statement
# cancelled (the anon role's short statement timeout, e.g. with the disk-IO budget used up), and the class 58 (system
# errors: input/output, a file missing). Any other code in a 5xx (XX000, P0002, 54000, PGRST300…) is an error inside
# the café's own function or PostgREST's configuration: its own failure, red on every run.
CAIDA_CODIGO = re.compile(r'^(PGRST00[0-3]|08[0-9A-Z]{3}|53[0-9A-Z]{3}|57P0[0-9A-Z]|57014|58[0-9A-Z]{3})$')
SIN_NOMBRE = {x for x in (getattr(socket, 'EAI_NONAME', None), getattr(socket, 'EAI_NODATA', None)) if x is not None}


def codigo_postgrest(e):
    """the «code» of PostgREST's JSON error body (a SQLSTATE or PGRSTnnn), or None for any other body or none; read once
    and kept on the error"""
    if not hasattr(e, 'canopy_codigo'):
        c = None
        try:
            o = json.loads((e.read(65536) or b'').decode('utf-8'))
            c = o.get('code') if isinstance(o, dict) and isinstance(o.get('code'), str) and o.get('code') else None
        except Exception:
            c = None
        e.canopy_codigo = c
    return e.canopy_codigo


def es_caida(e):
    """whether a failed request means Supabase is not answering (never a bad answer, an error of the café's own function,
    a host that does not exist, a bad certificate or our own error)"""
    if isinstance(e, urllib.error.HTTPError):
        if e.code in (402, 408, 429) or 502 <= e.code <= 504 or 520 <= e.code <= 530:
            return True
        if 500 <= e.code <= 599:
            c = codigo_postgrest(e)
            return c is None or bool(CAIDA_CODIGO.match(c))      # no code: Supabase's front door, not the function
        return False
    if isinstance(e, urllib.error.URLError):
        r = e.reason
        if isinstance(r, ssl.SSLError):
            return isinstance(r, ssl.SSLEOFError)               # the connection dropped mid-handshake; never a bad certificate
        if isinstance(r, socket.gaierror) and r.errno in SIN_NOMBRE:
            return False                                         # the configured host does not exist: a mistyped origen.json
        return True
    if isinstance(e, ssl.SSLError):
        return isinstance(e, ssl.SSLEOFError)
    if isinstance(e, ValueError):
        return str(e).startswith('llegó incompleta')             # an answer cut short with its Content-Length
    return isinstance(e, (TimeoutError, ConnectionError, http.client.HTTPException))


DIAS = ('lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo')
MESES = ('enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre')


def hora_cr(d):
    """a moment as the owner reads it: «miércoles 9 de diciembre de 2026, 15:50 (hora de Costa Rica)»"""
    t = d.astimezone(datetime.timezone(datetime.timedelta(hours=-6)))
    return '%s %d de %s de %d, %02d:%02d (hora de Costa Rica)' % (DIAS[t.weekday()], t.day, MESES[t.month - 1], t.year, t.hour, t.minute)


def decidir_corte(previo, ahora, aviso_horas):
    """Supabase silent and a copy published: whether this run is red, and why. From the manifest's «corte» (desde: since
    when; avisado: the last red run; hasta: when Supabase answered again, once it did) and its reading time.
    Returns (red, why: 'empieza' | 'vieja' | 'dia' | None, since when (or None), the last red run (or None), when the copy
    passes aviso_horas (or None))"""
    c = previo.get('corte') if isinstance(previo.get('corte'), dict) else {}

    def valida(x):
        f = fecha(x)
        return f if f and f <= ahora + datetime.timedelta(minutes=5) else None     # never a date in the future
    avisado = valida(c.get('avisado'))
    if c.get('hasta') and avisado and (ahora - avisado).total_seconds() >= AVISO_CADA:
        avisado = None              # a closed outage warned a day ago or more: this is a new one (amendment to D-083)
    desde = valida(c.get('desde')) if not c.get('hasta') else None
    ant = fecha(previo.get('leido_en'))
    cruce = ant + datetime.timedelta(hours=aviso_horas) if ant else None
    if not avisado:
        return True, 'empieza', desde, None, cruce
    if cruce and ahora >= cruce and avisado < cruce:
        return True, 'vieja', desde, avisado, cruce
    if (ahora - avisado).total_seconds() >= AVISO_CADA:
        return True, 'dia', desde, avisado, cruce
    return False, None, desde, avisado, cruce


class MalUso(Exception):
    """bad arguments: nothing is read or written (exit 2)"""


class FotoMala(ValueError):
    """a photo whose content is refused (not a photo, an unknown format): asking again soon would give the same"""


class SinCambios(ValueError):
    """a photo refused before that answers 304 to the conditional request: the same content, still refused (no body)"""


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


def parte(p, clave, donde):
    """a part as the database stamped it: {sello, texto, …}; its stamp must be the SHA-256 of its text (what every page
    checks before using it), and the text is parsed here; returns the parsed value"""
    exactas(p, clave, donde)
    if not isinstance(p['sello'], str) or not HEX64.match(p['sello']):
        raise Rechazo('el sello de %s no es válido' % donde)
    if not isinstance(p['texto'], str) or hashlib.sha256(p['texto'].encode('utf-8')).hexdigest() != p['sello']:
        raise Rechazo('el sello de %s no corresponde a su contenido' % donde)
    try:
        return json.loads(p['texto'])
    except ValueError:
        raise Rechazo('%s no trae un texto JSON' % donde)


def validar(r, minimo=1):
    """the read, checked whole; returns its parts parsed {menu, agotados, tablero, pantallas}, raises Rechazo with the
    reason"""
    exactas(r, 'raiz', 'la respuesta')
    if r.get('v') != 1:
        raise Rechazo('versión de respuesta desconocida (%r)' % r.get('v'))
    if not fecha(r.get('now')):
        raise Rechazo('la respuesta no trae la hora del servidor')
    if not isinstance(r.get('sello'), str) or not HEX64.match(r['sello']):
        raise Rechazo('el sello de la publicación no es válido')
    cats = parte(r['menu'], 'menu', 'el menú')
    if not isinstance(cats, list) or not cats:
        raise Rechazo('el menú llegó vacío')
    productos = con_foto = 0
    ids = set()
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
            if i['featured'] not in (True, False, None):
                raise Rechazo('el producto %r trae una marca inválida' % i['name'])
            productos += 1
            ids.add(i['id'])
            con_foto += 1 if (i['photo_url'] or '').strip() else 0
    if productos < max(1, minimo):
        raise Rechazo('el menú trae %d productos (al menos %d): una lectura vacía o a medias no se publica nunca' % (productos, max(1, minimo)))
    ag = r['menu']['agotados']
    if not isinstance(ag, list) or not all(isinstance(x, str) and x in ids for x in ag) or len(set(ag)) != len(ag):
        raise Rechazo('la lista de agotados no es de productos del menú')
    t = parte(r['tablero'], 'tablero', 'el tablero')
    exactas(t, 'tablero_texto', 'el tablero')
    if t['ajustes'] is not None:
        exactas(t['ajustes'], 'ajustes', 'los ajustes del tablero')
    if not isinstance(t['grupos'], list):
        raise Rechazo('el tablero no trae su lista de diapositivas')
    for g in t['grupos']:
        exactas(g, 'grupo', 'una diapositiva del tablero')
    if not isinstance(r['pantallas'], dict):
        raise Rechazo('las pantallas no vienen como lista por nombre')
    pantallas = {}
    for tv, p in r['pantallas'].items():
        if not TV_OK.match(tv):
            raise Rechazo('nombre de TV inválido (%r)' % tv)
        d = parte(p, 'pantalla', 'la TV %s' % tv)
        if not isinstance(d, dict) or 'now' in d:
            raise Rechazo('la TV %s trae datos inválidos' % tv)
        if not isinstance(d.get('ok'), bool):
            raise Rechazo('la TV %s no dice si está bien (ok)' % tv)
        pantallas[tv] = d
    k = r['cuentas']
    exactas(k, 'cuentas', 'los conteos')
    if not all(entero(k[x]) and k[x] >= 0 for x in CLAVES['cuentas']):
        raise Rechazo('los conteos no son números')
    contado = {'categorias': len(cats), 'productos': productos, 'disponibles': productos - len(ag), 'con_foto': con_foto,
               'grupos': len(t['grupos']), 'pantallas': len(pantallas)}
    for x, v in contado.items():
        if k[x] != v:
            raise Rechazo('los conteos no coinciden con lo que llegó (%s: dice %d, trae %d)' % (x, k[x], v))
    return {'menu': cats, 'agotados': ag, 'tablero': t, 'pantallas': pantallas}


def historial(previo, ahora):
    """the counts of the copies published in the last HISTORIAL_DIAS days (the previous one included), newest first"""
    if not previo:
        return []
    out = []
    for h in [{'leido_en': previo.get('leido_en'), 'cuentas': previo.get('cuentas')}] + list(previo.get('historial') or []):
        f = fecha(h.get('leido_en')) if isinstance(h, dict) else None
        if f and isinstance(h.get('cuentas'), dict) and (ahora - f).total_seconds() <= HISTORIAL_DIAS * 86400 \
                and not any(x['leido_en'] == h['leido_en'] for x in out):
            out.append({'leido_en': h['leido_en'], 'cuentas': {x: v for x, v in h['cuentas'].items() if x in CLAVES['cuentas'] and entero(v)}})
    return out[:HISTORIAL_MAX]


def comparar(r, previo, aceptar_baja):
    """a sudden drop against the largest counts published in the last 14 days is refused (a half-empty read published
    would hide the menu; several smaller drops in a row add up); returns (the drops accepted by hand, the history to keep)"""
    ahora = fecha(r['now'])
    ant = fecha((previo or {}).get('leido_en'))
    if ant and ahora < ant:
        raise Rechazo('la lectura (%s) es más vieja que la publicada (%s)' % (r['now'], previo.get('leido_en')))
    hist = historial(previo, ahora)
    k = r['cuentas']
    bajas = []

    def n(x):
        return max([h['cuentas'].get(x, 0) for h in hist] or [0])
    if n('productos') >= 5 and k['productos'] < 0.7 * n('productos'):
        bajas.append('productos: %d → %d' % (n('productos'), k['productos']))
    if n('categorias') >= 3 and k['categorias'] < 0.7 * n('categorias'):
        bajas.append('categorías: %d → %d' % (n('categorias'), k['categorias']))
    if n('con_foto') >= 5 and k['con_foto'] < 0.5 * n('con_foto'):
        bajas.append('productos con foto: %d → %d' % (n('con_foto'), k['con_foto']))
    if n('disponibles') >= 5 and k['disponibles'] == 0:
        bajas.append('disponibles: %d → 0 (todo agotado a la vez)' % n('disponibles'))
    if bajas and not aceptar_baja:
        raise Rechazo('baja repentina contra las copias publicadas en los últimos %d días (%s). Si es real (un cambio grande '
                      'del menú), corra el publicador una vez a mano con «aceptar baja»' % (HISTORIAL_DIAS, '; '.join(bajas)))
    return bajas, ([] if bajas else hist)


def fotos_pedidas(leido, publico):
    """every photo the pages and the TVs show, only from the project's public Storage"""
    out, fuera = [], []
    for c in leido['menu']:
        for i in c['menu_items']:
            u = (i.get('photo_url') or '').strip()
            if u:
                out.append(u)
                t = CF.miniatura(u)
                if t:
                    out.append(t)
    for d in leido['pantallas'].values():
        out += [u.strip() for u in CF.fotos_de_tv(d) if isinstance(u, str) and u.strip()]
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


def lista_previa(salida, previo):
    """the previous photo list file, whole ({fotos, fallidas, pendientes}), or {}"""
    ruta = ((previo or {}).get('archivos') or {}).get('fotos')
    if not isinstance(ruta, str) or not ARCHIVO_OK.match(ruta):
        return {}
    try:
        with open(os.path.join(salida, ruta), encoding='utf-8') as f:
            o = json.load(f)
        return o if isinstance(o, dict) else {}
    except (OSError, ValueError):
        return {}


def fallidas_previas(salida, previo):
    """the photos that failed before: {url: {motivo, veces, desde, otra_vez}} (a bad entry is forgotten: asked again)"""
    out = {}
    for u, e in (lista_previa(salida, previo).get('fallidas') or {}).items():
        if isinstance(u, str) and isinstance(e, dict) and fecha(e.get('otra_vez')) and isinstance(e.get('veces'), int) and e['veces'] >= 1:
            out[u] = {'motivo': str(e.get('motivo') or '')[:200], 'veces': e['veces'], 'desde': e.get('desde'), 'otra_vez': e['otra_vez']}
            out[u].update(marcas_de(e))
    return out


def marcas_de(e):
    """the ETag and Last-Modified a refused photo answered with (what the conditional request sends back), when sane"""
    return {k: e[k] for k in ('etag', 'modificada') if isinstance(e.get(k), str) and 0 < len(e[k]) <= 200 and '\n' not in e[k] and '\r' not in e[k]}


def pedir_foto(u, antes):
    """one photo from Storage, each refusal as early and as cheap as it can be (second review, 2026-12-10): over the limit
    by its Content-Length, or not an image by its Content-Type, the request ends before its body is read; a format the
    pages cannot be sure of, after its first 16 bytes. A photo refused before for its content is asked conditionally
    (If-Modified-Since with the Last-Modified it answered then; not If-None-Match: the same bytes uploaded again with
    the right type keep their ETag, and that fix must be seen): not uploaded again since, Storage answers 304 and no body
    comes.
    Returns (Content-Type, body, whether a Content-Length vouched for it, marks, bytes read); a failure raises with
    .marcas and .bajados set (SinCambios for a 304)"""
    req = urllib.request.Request(u, headers={'User-Agent': 'canopy-publicar-fotos/1'})
    m0 = marcas_de(antes or {})
    if m0.get('modificada'):
        req.add_header('If-Modified-Since', m0['modificada'])
    marcas, bajados = {}, 0
    try:
        try:
            r = CF.ABRIR.open(req, timeout=CF.ESPERA)
        except urllib.error.HTTPError as e:
            if e.code == 304 and m0.get('modificada'):
                marcas = m0
                raise SinCambios(str((antes or {}).get('motivo') or 'rechazada')[:200])
            raise
        with r:
            marcas = marcas_de({'etag': r.headers.get('ETag'), 'modificada': r.headers.get('Last-Modified')})
            tipo, largo = r.headers.get('Content-Type', ''), r.headers.get('Content-Length')
            if largo is not None and largo.strip().isdigit() and int(largo) > CF.LIMITE:
                raise ValueError('más de %d bytes (%s)' % (CF.LIMITE, largo.strip()))
            if not tipo.lower().startswith('image/'):
                raise FotoMala('no es una foto (%s)' % (tipo or 'sin tipo'))
            cuerpo = r.read(16)
            bajados = len(cuerpo)
            if not CF.clase(cuerpo):
                raise FotoMala('un formato que las páginas no pueden asegurar (%s)' % tipo)
            cuerpo += r.read(CF.LIMITE + 1 - len(cuerpo))     # cut short with chunked encoding: http.client raises IncompleteRead
            bajados = len(cuerpo)
            if len(cuerpo) > CF.LIMITE:
                raise ValueError('más de %d bytes' % CF.LIMITE)
            if largo is not None and (not largo.strip().isdigit() or int(largo) != len(cuerpo)):
                raise ValueError('llegó incompleta (%d de %s bytes)' % (len(cuerpo), largo.strip()))
            return tipo, cuerpo, largo is not None, marcas, bajados
    except CF.ERRORES as e:
        try:
            e.marcas, e.bajados = marcas, bajados
        except AttributeError:
            pass
        raise


def trabajo_de_fotos(salida, previo, ahora):
    """whether the previous run left photos for later (over its budget) or a failed one whose time has come"""
    lp = lista_previa(salida, previo)
    if isinstance(lp.get('pendientes'), int) and lp['pendientes'] > 0:
        return True
    return any(fecha(e['otra_vez']) <= ahora for e in fallidas_previas(salida, previo).values())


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
    ap.add_argument('--minimo', type=int, default=3, help='fewest products a menu may have to be published (never fewer than 1)')
    ap.add_argument('--fotos-max', type=int, default=40, help='new photos fetched at most per run (the rest on the next runs)')
    ap.add_argument('--fotos-segundos', type=float, default=120.0, help='time for all the new photos of a run')
    ap.add_argument('--aviso-horas', type=float, default=None,
                    help='Supabase silent: one more red run when the copy passes this age; by default --latido + 2 (8 with '
                         'GitHub Pages, 14 with Cloudflare: the outage watch\'s PUBLICADO_HORAS)')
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

        # an outage the previous runs saw and Supabase answers now: the manifest is written again, which closes it
        corte_previo = (previo or {}).get('corte') if isinstance((previo or {}).get('corte'), dict) else None
        volvio = bool(corte_previo) and not corte_previo.get('hasta')

        # 0) the tiny question: has anything the publisher writes changed since the last publication?
        sello_previo = (previo or {}).get('sello')
        if isinstance(sello_previo, str) and HEX64.match(sello_previo):
            try:
                v = CF.leer_json(base + '/rest/v1/rpc/sitio_vivo?' + urllib.parse.urlencode({'p_pagina': 'publicador', 'p_h': sello_previo}), clave)
            except CF.ERRORES as e:
                raise (Caida if es_caida(e) else Rechazo)('no se pudo preguntar a la base si algo cambió (%s)' % CF.causa(e))
            ahora_v, ant = fecha(v.get('now')) if isinstance(v, dict) else None, fecha(previo.get('leido_en'))
            if isinstance(v, dict) and v.get('v') == 1 and v.get('igual') is True and ahora_v and ant and ahora_v >= ant and not volvio \
                    and (ahora_v - ant).total_seconds() < a.latido * 3600 and not trabajo_de_fotos(salida, previo, ahora_v):
                resumen('**Sin cambios:** lo publicado (%s) sigue siendo lo que tiene la base (%s). No se escribió nada.' % (previo.get('leido_en'), v['now']))
                resumen('Fotos pedidas a Supabase en esta vuelta: 0.')
                resumen('Bytes de fotos bajados de Supabase en esta vuelta: 0.')
                return fin(0)

        # 1) one read; 2) checked whole before anything is written
        try:
            r = CF.leer_json(base + '/rest/v1/rpc/sitio_publicacion', clave)
        except CF.ERRORES as e:
            raise (Caida if es_caida(e) else Rechazo)('no se pudo leer la publicación (%s)' % CF.causa(e))
        leido = validar(r, a.minimo)
        bajas, hist = comparar(r, previo, a.aceptar_baja)

        # 3) the photos: those already copied are never asked for again (an address never changes its content); the new
        #    ones within this run's budget, each whole
        pedidas, fuera = fotos_pedidas(leido, publico)
        previas = fotos_previas(salida, previo)
        antes_fallidas = fallidas_previas(salida, previo)
        ahora_r = fecha(r['now'])
        lista, archivos, notas, fallidas = {}, {}, [], {}
        for u in fuera:
            notas.append('%s: no es del depósito público del proyecto; no se copia' % u)
        CF.ESPERA = min(CF.ESPERA, 15)
        inicio, nuevas, pendientes, esperan, bajados = time.monotonic(), 0, 0, [], 0
        for u in pedidas:
            if u in previas:
                b = previas[u]
                ext = CF.clase(b) or 'jpg'
            elif u in antes_fallidas and fecha(antes_fallidas[u]['otra_vez']) > ahora_r:
                fallidas[u] = antes_fallidas[u]                 # not its time yet: not asked, not counted in the budget
                esperan.append(antes_fallidas[u]['otra_vez'])
                continue
            elif nuevas >= a.fotos_max or time.monotonic() - inicio >= a.fotos_segundos:
                pendientes += 1
                if u in antes_fallidas:
                    fallidas[u] = antes_fallidas[u]
                continue
            else:
                nuevas += 1
                try:
                    tipo, b, con_largo, _, n = pedir_foto(u, antes_fallidas.get(u))
                    bajados += n
                    ext = CF.clase(b)
                    if not con_largo and not CF.entera(b, ext):
                        raise ValueError('llegó cortada')
                except CF.ERRORES as e:
                    bajados += getattr(e, 'bajados', 0) or 0
                    veces = antes_fallidas[u]['veces'] + 1 if u in antes_fallidas else 1
                    # 401, 402 (the incident's restriction) and 403 say nothing of the photo: tried again soon, as a 5xx
                    definitiva = isinstance(e, (FotoMala, SinCambios)) \
                        or (isinstance(e, urllib.error.HTTPError) and 300 <= e.code < 500 and e.code not in (401, 402, 403, 408, 429)) \
                        or (isinstance(e, ValueError) and str(e).startswith('más de'))
                    espera = FALLA_DEFINITIVA if definitiva else min(FALLA_DEFINITIVA, FALLA_PRIMERA * 2 ** (veces - 1))
                    otra = (ahora_r + datetime.timedelta(seconds=espera)).isoformat(timespec='seconds')
                    fallidas[u] = {'motivo': str(e if isinstance(e, SinCambios) else CF.causa(e))[:200], 'veces': veces,
                                   'desde': antes_fallidas[u]['desde'] if u in antes_fallidas else r['now'], 'otra_vez': otra}
                    if definitiva:
                        fallidas[u].update(marcas_de(getattr(e, 'marcas', None) or {}))
                    notas.append('%s: no se pudo bajar (%s; %s vez); las páginas la muestran desde Supabase y no se pide otra vez '
                                 'antes de %s' % (u, ('%s; sin cambios desde entonces: 304, nada bajado' % e) if isinstance(e, SinCambios)
                                                  else CF.causa(e), '1.ª' if veces == 1 else '%d.ª' % veces, otra))
                    continue
            h = CF.sha(b)
            ruta = 'fotos/%s.%s' % (h[:20], ext)
            archivos[ruta] = b
            lista[u] = {'ruta': ruta, 'bytes': len(b), 'sha256': h}
        if pendientes:
            notas.append('%d fotos nuevas quedan para las próximas vueltas (máximo %d por vuelta, %d s en total): mientras tanto '
                         'las páginas las muestran desde Supabase' % (pendientes, a.fotos_max, a.fotos_segundos))
        if esperan:
            notas.append('%d fotos que fallaron antes no se pidieron en esta vuelta (la próxima, a partir de %s): las páginas las '
                         'muestran desde Supabase' % (len(esperan), min(esperan)))

        # 4) the files: each part's text exactly as the database stamped it, named by their content
        partes = {'menu': {'v': 1, 'sello': r['menu']['sello'], 'texto': r['menu']['texto'], 'agotados': r['menu']['agotados']},
                  'tablero': {'v': 1, 'sello': r['tablero']['sello'], 'texto': r['tablero']['texto']},
                  'fotos': {'v': 1, 'fotos': lista, 'fallidas': fallidas, 'pendientes': pendientes}}
        rutas = {}
        for k, o in partes.items():
            b = json_bytes(o)
            rutas[k] = 'datos/%s-%s.json' % (k, hashlib.sha256(b).hexdigest()[:16])
            archivos[rutas[k]] = b
        rutas['pantallas'] = {}
        for tv, pt in sorted(r['pantallas'].items()):
            b = json_bytes({'v': 1, 'tv': tv, 'sello': pt['sello'], 'texto': pt['texto']})
            rutas['pantallas'][tv] = 'datos/pantalla-%s-%s.json' % (tv, hashlib.sha256(b).hexdigest()[:16])
            archivos[rutas['pantallas'][tv]] = b
        sellos = {'menu': r['menu']['sello'], 'tablero': r['tablero']['sello'],
                  'pantallas': {tv: pt['sello'] for tv, pt in sorted(r['pantallas'].items())}}
        igual = bool(previo) and previo.get('archivos') == rutas and previo.get('sellos') == sellos and previo.get('sello') == r['sello']
        ant = fecha((previo or {}).get('leido_en'))
        latido = igual and ant and (fecha(r['now']) - ant).total_seconds() >= a.latido * 3600
        if igual and not latido and not volvio:
            resumen('**Sin cambios:** lo publicado (%s) sigue siendo lo que tiene la base (%s). No se escribió nada.' % (previo.get('leido_en'), r['now']))
            resumen('Fotos pedidas a Supabase en esta vuelta: %d.' % nuevas)
            resumen('Bytes de fotos bajados de Supabase en esta vuelta: %d.' % bajados)
            for n in notas:
                resumen('- ' + n)
            return fin(0)
        manifiesto = {'v': 1, 'publicador': VERSION, 'leido_en': r['now'], 'hecho_en': ahora_utc().isoformat(timespec='seconds'),
                      'origen': p.netloc, 'sello': r['sello'], 'sellos': sellos, 'archivos': rutas, 'cuentas': r['cuentas'],
                      'historial': hist if not igual else list((previo or {}).get('historial') or [])}
        # the last outage, closed, stays in memory while its red run is less than a day old: Supabase failing again soon
        # (an outage that comes and goes) is not one more e-mail
        avisado = fecha((corte_previo or {}).get('avisado'))
        if avisado and (ahora_utc() - avisado).total_seconds() < AVISO_CADA:
            manifiesto['corte'] = {k: str(corte_previo[k])[:200] for k in ('desde', 'tras', 'avisado', 'motivo', 'hasta') if corte_previo.get(k)}
            manifiesto['corte'].setdefault('hasta', r['now'])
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
        if volvio:
            resumen('**Supabase volvió a responder** (no respondía desde %s): la copia publicada vuelve a seguir a la base.'
                    % sin_respuesta(fecha(corte_previo.get('desde')), fecha(corte_previo.get('tras')), 'antes'))
        if igual:
            resumen('**%s:** sin cambios desde %s; el manifiesto se vuelve a escribir con la lectura de %s.'
                    % ('Latido' if latido else 'Sin cambios', previo.get('leido_en'), r['now']))
        else:
            resumen('**Publicado:** la lectura de %s — %d categorías, %d productos (%d disponibles), %d diapositivas del tablero, %d TV, %d fotos.'
                    % (r['now'], r['cuentas']['categorias'], r['cuentas']['productos'], r['cuentas']['disponibles'],
                       r['cuentas']['grupos'], r['cuentas']['pantallas'], len(lista)))
        resumen('Fotos pedidas a Supabase en esta vuelta: %d (las demás ya estaban copiadas o esperan su turno).' % nuevas)
        resumen('Bytes de fotos bajados de Supabase en esta vuelta: %d.' % bajados)
        if bajas:
            resumen('Baja aceptada a mano: ' + '; '.join(bajas) + '.')
        for n in notas:
            resumen('- ' + n)
        return fin(0)
    except MalUso as e:
        resumen('**Publicador mal configurado:** %s. No se leyó ni se escribió nada.' % e)
        return fin(2)
    except Caida as e:
        if not previo:
            resumen('**NO se publicó:** %s. %s.' % (e, publicada))
            return fin(3)
        return fin(corte(a, salida, previo, e, resumen))
    except Rechazo as e:
        resumen('**NO se publicó:** %s. %s (las páginas comparan la copia con la base en cada lectura y, si no '
                'coincide, leen la base como hoy).' % (e, publicada))
        return fin(3)


def sin_respuesta(desde, tras, defecto):
    """since when Supabase is silent, as the owner reads it: its start, or, for an outage that began while the previous
    one was still remembered (no red run then, nothing written), «some moment after <tras>, when it still answered»"""
    if tras:
        return 'algún momento después del %s, cuando todavía respondía' % hora_cr(tras)
    return hora_cr(desde) if desde else defecto


def corte(a, salida, previo, e, resumen):
    """Supabase silent, a copy published: it stays. Red (4) when the outage starts, when the copy passes --aviso-horas and
    once a day, writing only the outage's memory into the manifest (the same reading time and files); green (0) between"""
    ahora = ahora_utc()
    horas = a.aviso_horas if a.aviso_horas is not None else a.latido + 2
    rojo, por_que, desde, avisado, cruce = decidir_corte(previo, ahora, horas)
    ant = fecha(previo.get('leido_en'))
    copia = hora_cr(ant) if ant else str(previo.get('leido_en'))
    # an outage that began while the previous one (closed) was still remembered started at some moment after Supabase
    # last answered: no run wrote when (amendment to D-083). That is the later of when it answered again («hasta») and the
    # copy's reading time (it answered then too: a heartbeat or a change may have rewritten the copy after it came back).
    # Kept as «tras» while this outage lasts. A closed outage that decidir_corte forgot (its last red run a day old or
    # more: avisado reset) leaves no «tras»: the new outage starts afresh, from this run (review of the amendment)
    cp = previo.get('corte') if isinstance(previo.get('corte'), dict) else {}
    limite = ahora + datetime.timedelta(minutes=5)
    tras = fecha(cp.get('hasta') if cp.get('hasta') else cp.get('tras'))
    if tras and tras > limite:
        tras = None
    if tras and ant and tras < ant <= limite:
        tras = ant
    if cp.get('hasta') and avisado is None:
        tras = None
    if not rojo:
        proximo = [avisado + datetime.timedelta(seconds=AVISO_CADA)]
        if cruce and avisado < cruce:
            proximo.append(cruce)
        cuando = sin_respuesta(desde, tras, None)
        resumen('**Supabase no responde:** se mantiene la copia publicada de %s.' % copia)
        resumen('%s. %sYa se avisó en rojo el %s: esta vuelta queda en verde para no mandar un correo cada 10 minutos. '
                'Si sigue igual, el próximo aviso en rojo: %s. No se escribió nada.'
                % (str(e)[:1].upper() + str(e)[1:], ('Sin respuesta desde %s. ' % cuando) if cuando else '',
                   hora_cr(avisado), hora_cr(min(proximo))))
        return 0
    c = cp if not cp.get('hasta') else {}
    m = dict(previo)
    m['corte'] = {'desde': str(c['desde'])[:40] if desde else ahora.isoformat(timespec='seconds'),
                  'avisado': ahora.isoformat(timespec='seconds'), 'motivo': str(e)[:200]}
    if tras:
        m['corte']['tras'] = tras.isoformat(timespec='seconds')
    escribir(os.path.join(salida, 'manifiesto.json'), json_bytes(m))
    if por_que == 'empieza':
        resumen('**Supabase no responde:** %s. Se mantiene la copia publicada de %s.%s Esta vuelta queda en rojo para avisar '
                '(GitHub manda un correo). Mientras siga así, las vueltas siguientes quedan en verde y lo dicen aquí; otra en '
                'rojo cuando la copia pase de %g horas%s y después una por día.'
                % (e, copia, (' Sin respuesta desde %s.' % sin_respuesta(None, tras, None)) if tras else '',
                   horas, (' (%s)' % hora_cr(cruce)) if cruce and cruce > ahora else ''))
    elif por_que == 'vieja':
        resumen('**Supabase no responde y la copia publicada ya pasó de %g horas:** %s. Se mantiene la copia publicada de %s. '
                'Sin respuesta desde %s. Esta vuelta queda en rojo para avisar; la próxima en rojo, en un día si sigue igual.'
                % (horas, e, copia, sin_respuesta(desde, tras, 'hace poco')))
    else:
        resumen('**Supabase sigue sin responder:** %s. Se mantiene la copia publicada de %s. Sin respuesta desde %s. '
                'Aviso de cada día: esta vuelta queda en rojo; las demás, en verde.'
                % (e, copia, sin_respuesta(desde, tras, 'hace más de un día')))
    resumen('Solo se escribió la memoria del corte en manifiesto.json (la misma copia, la misma hora de lectura): el flujo '
            'la publica y después queda en rojo.')
    return 4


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
