#!/usr/bin/env bash
# =====================================================================================================
# Canopy OS · bring back the menu photos from the photo files (canopy-fotos-….tar.age, the backup's second part)
#   ops/backup/restore-fotos.sh <folder-with-the-files> <age-identity-file> [destination-folder]
#
# Each night's photo file holds only the photos that were new (or due for a fresh copy) and the MANIFEST of the whole
# copy: which file holds each photo, its size and its sha256. This script takes the newest photo file of the folder
# (searched in its subfolders too), checks each file's .sha256, decrypts the newest and every file its manifest names,
# and copies each photo into the destination after checking its sha256 against the manifest. A photo the copy missed
# that night is taken from the older file the manifest names, when that file is in the folder («versión anterior»).
# Nothing is uploaded and nothing is changed in the folder. The destination is NOT encrypted: delete it when the
# photos are back in Storage (docs/RESPALDOS.md, «Después de restaurar»).
# =====================================================================================================
set -euo pipefail
umask 077
DIR="${1:?Uso: restore-fotos.sh <carpeta-con-los-archivos> <llave-age> [carpeta-destino]}"
IDENTITY="${2:?Falta el archivo de la llave privada age}"
DEST="${3:-$(cd "$DIR" && pwd)/fotos-restauradas-$(date -u +%Y%m%d-%H%M%SZ)}"
[ -d "$DIR" ] || { echo "No existe la carpeta $DIR"; exit 1; }
[ -f "$IDENTITY" ] || { echo "No existe el archivo de la llave $IDENTITY"; exit 1; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# the newest photo file, by the date and time in its name
NEWEST="$(find "$DIR" -type f -name 'canopy-fotos-*.tar.age' | awk -F/ '{ print $NF "\t" $0 }' | sort | tail -1 | cut -f2)"
[ -n "$NEWEST" ] || { echo "No hay ningún archivo canopy-fotos-….tar.age en $DIR"; exit 1; }
open_file() {   # file name → decrypted into $WORK/x/<name>/ (0), not in the folder (1), damaged (2)
  local f
  f="$(find "$DIR" -type f -name "$1" | head -1)"
  [ -n "$f" ] || return 1
  if [ -f "$f.sha256" ]; then
    [ "$(sha "$f")" = "$(cut -d' ' -f1 < "$f.sha256")" ] || { echo "   DAÑADO: $1 (la suma no coincide con su .sha256)"; return 2; }
  else echo "   aviso: $1 no tiene su .sha256 al lado: no se pudo comprobar la suma"; fi
  mkdir -p "$WORK/x/$1"
  age -d -i "$IDENTITY" "$f" | tar -C "$WORK/x/$1" --no-same-owner -xf - || { echo "   No se pudo abrir $1 con esa llave"; return 2; }
}
echo "1/3 Archivo de fotos más nuevo: $(basename "$NEWEST")"
open_file "$(basename "$NEWEST")" || { echo "No se pudo abrir el archivo más nuevo: no se restauró nada."; exit 1; }
MANIFEST="$(find "$WORK/x/$(basename "$NEWEST")" -maxdepth 2 -name manifest.json | head -1)"
[ -n "$MANIFEST" ] || { echo "El archivo más nuevo no trae la lista de la copia (manifest.json): no es un archivo de fotos de esta versión."; exit 1; }

echo "2/3 Abriendo los archivos que la lista nombra…"
python3 -I - "$MANIFEST" <<'PY' > "$WORK/needed.txt"
import json, sys
m = json.load(open(sys.argv[1], encoding='utf-8'))
names = {e['archivo'] for e in m.get('objetos', [])}
names |= {f['anterior']['archivo'] for f in m.get('faltan', []) if isinstance(f.get('anterior'), dict) and f['anterior'].get('archivo')}
print('\n'.join(sorted(names)))
PY
: > "$WORK/absent.txt"
while IFS= read -r n; do
  [ -n "$n" ] || continue
  [ -d "$WORK/x/$n" ] && continue
  rc=0; open_file "$n" || rc=$?
  case "$rc" in 0) echo "   $n";; 1) echo "   FALTA el archivo $n en la carpeta"; echo "$n" >> "$WORK/absent.txt";; *) echo "$n" >> "$WORK/absent.txt";; esac
done < "$WORK/needed.txt"

# the check-and-copy, with the manifest of the newest file; with «buscar», a photo still missing is also looked for in
# every other photo file already opened (newest first), when its manifest has it with a sha256 to check
check_copy() {
python3 -I - "$MANIFEST" "$WORK/x" "$DEST" "${1:-}" <<'PY'
import glob, hashlib, json, os, shutil, sys
manifest, x, dest, search = sys.argv[1:5]
m = json.load(open(manifest, encoding='utf-8'))
def safe(name):
    return isinstance(name, str) and name and not name.startswith('/') and '\\' not in name \
        and not any(s in ('', '.', '..') for s in name.split('/'))
def take(e):   # the photo from the file that holds it, only with its sha256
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
others = []   # (bucket, nombre) -> entries of the other manifests, newest file first
if search:
    for mf in sorted(glob.glob(os.path.join(x, '*', '*', 'manifest.json')), reverse=True):
        if os.path.samefile(mf, manifest): continue
        try: others.append(json.load(open(mf, encoding='utf-8')).get('objetos', []))
        except ValueError: pass
def from_others(bucket, nombre):
    for objs in others:
        for e in objs:
            if e.get('bucket') == bucket and e.get('nombre') == nombre and take(e) is None:
                return e
    return None
objetos, faltan = m.get('objetos', []), m.get('faltan', [])
ok, bad, older, elsewhere = 0, [], [], []
for e in objetos:
    why = take(e)
    if why and from_others(e.get('bucket'), e.get('nombre')): elsewhere.append(f"{e.get('bucket')}/{e.get('nombre')}"); continue
    if why: bad.append(f"{e.get('bucket')}/{e.get('nombre')}: {why}")
    else: ok += 1
for f in faltan:
    why = take(f.get('anterior'))
    if why and from_others(f.get('bucket'), f.get('nombre')): elsewhere.append(f"{f.get('bucket')}/{f.get('nombre')}"); continue
    if why: bad.append(f"{f.get('bucket')}/{f.get('nombre')}: la copia de esa noche no la tenía ({f.get('motivo')}) y la versión anterior: {why}")
    else: older.append(f"{f.get('bucket')}/{f.get('nombre')}")
total = len(objetos) + len(faltan)
if faltan:
    print(f"   La copia del {m.get('creado')} estaba incompleta: le faltaban {len(faltan)} de {total}.")
for o in older[:20]: print(f'   versión anterior: {o}')
for o in elsewhere[:20]: print(f'   de un archivo de fotos más viejo: {o}')
for b in bad[:20]: print(f'   FALTA {b}')
if len(bad) > 20: print(f'   … y {len(bad) - 20} más')
if not bad:
    extra = [f'{len(older)} en su versión anterior'] if older else []
    extra += [f'{len(elsewhere)} de un archivo más viejo'] if elsewhere else []
    print(f"OK: {total} de {total} fotos restauradas y comprobadas (copia del {m.get('creado')}" + ''.join('; ' + t for t in extra) + ')')
    sys.exit(0)
print(f"FALTAN {len(bad)} de {total} fotos: copie a la carpeta los archivos que se nombran arriba y repita.")
sys.exit(1)
PY
}
echo "3/3 Comprobando y copiando cada foto a: $DEST"
mkdir -p "$DEST"
rc=0
check_copy > "$WORK/resultado.txt" || rc=$?
if [ "$rc" != 0 ]; then
  # something is missing: open every other photo file of the folder and look there too
  echo "   Falta algo: se buscan esas fotos en los demás archivos de fotos de la carpeta…"
  while IFS= read -r f; do
    n="$(basename "$f")"; [ -d "$WORK/x/$n" ] || open_file "$n" || true
  done < <(find "$DIR" -type f -name 'canopy-fotos-*.tar.age')
  rc=0
  check_copy buscar > "$WORK/resultado.txt" || rc=$?
fi
cat "$WORK/resultado.txt"
echo "   La carpeta $DEST NO está cifrada: bórrela cuando haya subido las fotos (docs/RESPALDOS.md, «Después de restaurar»)."
exit "$rc"
