#!/usr/bin/env bash
# =====================================================================================================
# Canopy OS · bring back the menu photos (and the expense receipts) from the photo files (canopy-fotos-….tar.age, the
# backup's second part)
#   ops/backup/restore-fotos.sh [--hasta AAAA-MM-DD | --archivo canopy-fotos-….tar.age] <folder-with-the-files> <age-identity-file> [destination-folder]
#
# Each night's photo file holds only the photos that were new (or due for a fresh copy) and the MANIFEST of the whole
# copy: which file holds each photo and each private file (expense receipts), its size and its sha256. This script takes
# the newest photo file of the folder (searched in its subfolders too), checks each file's .sha256, decrypts it and every
# file its manifest names, and copies each photo and receipt into the destination after checking its sha256 against the
# manifest. A photo the copy missed that night is taken from the older file the manifest names, when that file is in the
# folder («versión anterior»).
#   --hasta AAAA-MM-DD   the copy as it was that day: the newest photo file made that day (UTC, the date in its name) or
#                        before. For photos deleted or replaced by mistake: restore the night before it happened.
#   --archivo NOMBRE     exactly that photo file's copy.
# Without either, a newest file that is damaged (or carries no manifest) is reported and the next older one is used.
# Nothing is uploaded and nothing is changed in the folder. The destination is NOT encrypted: delete it when the
# photos are back in Storage (docs/RESPALDOS.md, «Después de restaurar»).
# =====================================================================================================
set -euo pipefail
umask 077
USAGE="Uso: restore-fotos.sh [--hasta AAAA-MM-DD | --archivo canopy-fotos-….tar.age] <carpeta-con-los-archivos> <llave-age> [carpeta-destino]"
HASTA=""; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --hasta) HASTA="${2:-}"; shift 2 || { echo "$USAGE"; exit 1; }
             [[ "$HASTA" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "--hasta lleva una fecha AAAA-MM-DD (llegó: ${HASTA:0:20})"; exit 1; } ;;
    --archivo) ONLY="${2:-}"; shift 2 || { echo "$USAGE"; exit 1; }
               [[ "$ONLY" =~ ^canopy-fotos-[0-9]{8}-[0-9]{4}([0-9]{2})?Z\.tar\.age$ ]] || { echo "--archivo lleva el nombre de un archivo canopy-fotos-….tar.age"; exit 1; } ;;
    --) shift; break ;;
    -*) echo "$USAGE"; exit 1 ;;
    *) break ;;
  esac
done
[ -z "$HASTA" ] || [ -z "$ONLY" ] || { echo "Use --hasta o --archivo, no los dos"; exit 1; }
DIR="${1:?$USAGE}"
IDENTITY="${2:?Falta el archivo de la llave privada age}"
[ -d "$DIR" ] || { echo "No existe la carpeta $DIR"; exit 1; }
[ -f "$IDENTITY" ] || { echo "No existe el archivo de la llave $IDENTITY"; exit 1; }
DEST="${3:-$(cd "$DIR" && pwd)/fotos-restauradas-$(date -u +%Y%m%d-%H%M%SZ)}"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

open_file() {   # file name → decrypted into $WORK/x/<name>/ (0), not in the folder (1), damaged (2), the key does not open it (3)
  local f
  f="$(find "$DIR" -type f -name "$1" | head -1)"
  [ -n "$f" ] || return 1
  if [ -f "$f.sha256" ]; then
    [ "$(sha "$f")" = "$(cut -d' ' -f1 < "$f.sha256")" ] || { echo "   DAÑADO: $1 (la suma no coincide con su .sha256)"; return 2; }
  else echo "   aviso: $1 no tiene su .sha256 al lado: no se pudo comprobar la suma"; fi
  rm -rf "${WORK:?}/x/$1"; mkdir -p "$WORK/x/$1"
  if ! age -d -i "$IDENTITY" "$f" 2> "$WORK/age.err" | tar -C "$WORK/x/$1" --no-same-owner -xf - 2> "$WORK/tar.err"; then
    rm -rf "${WORK:?}/x/$1"
    if grep -q 'no identity matched' "$WORK/age.err"; then echo "   Esa llave no abre $1: no es una de las llaves con que se cifró"; return 3; fi
    echo "   DAÑADO: $1 no se pudo descifrar o desempaquetar completo (el archivo está cortado o alterado; la llave no es el problema)"
    return 2
  fi
}

# the photo files to start from: newest first, by the date and time in their names (only up to --hasta, or only --archivo)
find "$DIR" -type f -name 'canopy-fotos-*.tar.age' | awk -F/ '{ print $NF }' | LC_ALL=C sort -u -r \
  | grep -E '^canopy-fotos-[0-9]{8}-[0-9]{4}([0-9]{2})?Z\.tar\.age$' > "$WORK/candidates.txt" || true
if [ -n "$ONLY" ]; then
  grep -qxF "$ONLY" "$WORK/candidates.txt" || { echo "No está $ONLY en $DIR"; exit 1; }
  echo "$ONLY" > "$WORK/candidates.txt"
elif [ -n "$HASTA" ]; then
  LIMIT="canopy-fotos-${HASTA//-/}-9999"
  LC_ALL=C awk -v lim="$LIMIT" '$0 <= lim' "$WORK/candidates.txt" > "$WORK/c2.txt"; mv "$WORK/c2.txt" "$WORK/candidates.txt"
fi
[ -s "$WORK/candidates.txt" ] || { echo "No hay ningún archivo canopy-fotos-….tar.age en $DIR${HASTA:+ hecho el $HASTA o antes}"; exit 1; }

CHOSEN=""; SKIPPED=""
while IFS= read -r n; do
  if [ -z "$SKIPPED" ]; then echo "1/3 Archivo de fotos más nuevo${HASTA:+ hasta el $HASTA}: $n"; else echo "    se prueba el anterior: $n"; fi
  rc=0; open_file "$n" || rc=$?
  if [ "$rc" = 3 ]; then echo "La llave no abre los archivos de fotos: use la otra llave (la del gestor de contraseñas o la impresa)."; exit 1; fi
  if [ "$rc" = 0 ] && [ -n "$(find "$WORK/x/$n" -maxdepth 2 -name manifest.json | head -1)" ]; then CHOSEN="$n"; break; fi
  [ "$rc" != 0 ] || echo "   $n no trae la lista de la copia (manifest.json): no es un archivo de fotos de esta versión"
  SKIPPED="${SKIPPED:+$SKIPPED, }$n"
  if [ -n "$ONLY" ]; then echo "No se pudo usar $n: no se restauró nada."; exit 1; fi
done < "$WORK/candidates.txt"
[ -n "$CHOSEN" ] || { echo "Ningún archivo de fotos de la carpeta se pudo abrir con su lista: no se restauró nada."; exit 1; }
MANIFEST="$(find "$WORK/x/$CHOSEN" -maxdepth 2 -name manifest.json | head -1)"
NOTE=""
[ -z "$SKIPPED" ] || NOTE="ATENCIÓN: no se pudo usar el archivo más nuevo ($SKIPPED); esta es la copia anterior"
[ -z "$SKIPPED" ] || echo "   $NOTE"

echo "2/3 Abriendo los archivos que la lista nombra…"
python3 -I - "$MANIFEST" <<'PY' > "$WORK/needed.txt"
import json, sys
m = json.load(open(sys.argv[1], encoding='utf-8'))
names = {e['archivo'] for e in m.get('objetos', []) + m.get('privados', []) if isinstance(e, dict) and e.get('archivo')}
names |= {f['anterior']['archivo'] for f in m.get('faltan', []) if isinstance(f.get('anterior'), dict) and f['anterior'].get('archivo')}
print('\n'.join(sorted(names)))
PY
while IFS= read -r n; do
  [ -n "$n" ] || continue
  [ -d "$WORK/x/$n" ] && continue
  rc=0; open_file "$n" || rc=$?
  case "$rc" in 0) echo "   $n";; 1) echo "   FALTA el archivo $n en la carpeta";; esac
done < "$WORK/needed.txt"

# the check-and-copy, with the manifest of the chosen file; with «buscar», a photo still missing is also looked for in
# every other photo file already opened that is not newer than the chosen one (newest first), when its manifest has it
# with a sha256 to check
check_copy() {
python3 -I - "$MANIFEST" "$WORK/x" "$DEST" "$CHOSEN" "$NOTE" "${1:-}" <<'PY'
import glob, hashlib, json, os, shutil, sys
manifest, x, dest, chosen, note, search = sys.argv[1:7]
m = json.load(open(manifest, encoding='utf-8'))
def safe(name):
    return isinstance(name, str) and name and not name.startswith('/') and '\\' not in name \
        and not any(s in ('', '.', '..') for s in name.split('/'))
def take(e):   # the file from the photo file that holds it, only with its sha256
    if not isinstance(e, dict): return 'la copia nunca la tuvo'
    if not (safe(e.get('bucket')) and safe(e.get('nombre'))): return 'nombre no válido'
    a = e.get('archivo') or ''
    src = os.path.join(x, a, a[:-len('.tar.age')], 'storage', e['bucket'], *e['nombre'].split('/'))
    if not os.path.isfile(src): return f'no está en {a}' if os.path.isdir(os.path.join(x, a)) else f'falta el archivo {a}'
    body = open(src, 'rb').read()
    if hashlib.sha256(body).hexdigest() != e.get('sha256'): return f'en {a} no coincide con la lista (sha256)'
    out = os.path.join(dest, e['bucket'], *e['nombre'].split('/'))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    shutil.copyfile(src, out)
    return None
others = []   # the objects of the other manifests, newest file first, never newer than the chosen file
if search:
    for mf in sorted(glob.glob(os.path.join(x, '*', '*', 'manifest.json')), reverse=True):
        if os.path.samefile(mf, manifest) or os.path.basename(os.path.dirname(os.path.dirname(mf))) > chosen: continue
        try: others.append(json.load(open(mf, encoding='utf-8')).get('objetos', []))
        except ValueError: pass
def from_others(bucket, nombre):
    for objs in others:
        for e in objs:
            if e.get('bucket') == bucket and e.get('nombre') == nombre and take(e) is None:
                return e
    return None
objetos, faltan, privados = m.get('objetos', []), m.get('faltan', []), m.get('privados', [])
ok, bad, older, elsewhere, gone = 0, [], [], [], 0
for e in objetos:
    why = take(e)
    if why and from_others(e.get('bucket'), e.get('nombre')): elsewhere.append(f"{e.get('bucket')}/{e.get('nombre')}"); continue
    if why: bad.append(f"{e.get('bucket')}/{e.get('nombre')}: {why}")
    else: ok += 1
for f in faltan:
    why = take(f.get('anterior'))
    if why and from_others(f.get('bucket'), f.get('nombre')): elsewhere.append(f"{f.get('bucket')}/{f.get('nombre')}"); continue
    if why: bad.append(f"{f.get('bucket')}/{f.get('nombre')}: la copia de esa noche no la tenía ({f.get('motivo')}) y la versión anterior: {why}")
    else:
        older.append(f"{f.get('bucket')}/{f.get('nombre')}")
        gone += f.get('motivo') == 'ya no está en Storage'
bad_p = []
for e in privados:   # the expense receipts: each one from the file that holds it, with its sha256
    why = take(e)
    if why: bad_p.append(f"{e.get('bucket')}/{e.get('nombre')}: {why}")
total = len(objetos) + len(faltan)
if faltan:
    print(f"   La copia del {m.get('creado')} estaba incompleta: le faltaban {len(faltan)} de {total}.")
if gone:
    print(f"   {gone} de esas fotos ya no estaban en Storage esa noche: se restauran en su versión anterior.")
for o in older[:20]: print(f'   versión anterior: {o}')
for o in elsewhere[:20]: print(f'   de un archivo de fotos más viejo: {o}')
for b in bad[:20]: print(f'   FALTA {b}')
if len(bad) > 20: print(f'   … y {len(bad) - 20} más')
for b in bad_p[:20]: print(f'   FALTA la factura {b}')
if len(bad_p) > 20: print(f'   … y {len(bad_p) - 20} facturas más')
if not bad and not bad_p:
    extra = [f'{len(older)} en su versión anterior'] if older else []
    extra += [f'{len(elsewhere)} de un archivo más viejo'] if elsewhere else []
    extra += [f'además {len(privados)} facturas restauradas y comprobadas'] if privados else []
    extra += [note] if note else []
    print(f"OK: {total} de {total} fotos restauradas y comprobadas (copia del {m.get('creado')}" + ''.join('; ' + t for t in extra) + ')')
    sys.exit(0)
parts = ([f'{len(bad)} de {total} fotos'] if bad else []) + ([f'{len(bad_p)} de {len(privados)} facturas'] if bad_p else [])
print(f"FALTAN {' y '.join(parts)}: copie a la carpeta los archivos que se nombran arriba y repita.")
sys.exit(1)
PY
}
echo "3/3 Comprobando y copiando cada foto a: $DEST"
mkdir -p "$DEST"
rc=0
check_copy > "$WORK/resultado.txt" || rc=$?
if [ "$rc" != 0 ]; then
  # something is missing: open every other photo file of the folder (not newer than the chosen one) and look there too
  echo "   Falta algo: se buscan esas fotos en los demás archivos de fotos de la carpeta…"
  while IFS= read -r n; do
    [ -d "$WORK/x/$n" ] || open_file "$n" || true
  done < <(find "$DIR" -type f -name 'canopy-fotos-*.tar.age' | awk -F/ '{ print $NF }' | LC_ALL=C sort -u | LC_ALL=C awk -v c="$CHOSEN" '$0 <= c')
  rc=0
  check_copy buscar > "$WORK/resultado.txt" || rc=$?
fi
cat "$WORK/resultado.txt"
echo "   La carpeta $DEST NO está cifrada: bórrela cuando haya subido las fotos (docs/RESPALDOS.md, «Después de restaurar»)."
exit "$rc"
