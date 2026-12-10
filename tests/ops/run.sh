#!/usr/bin/env bash
# Canopy OS · the operations tests (version 4 of the November outage plan):
#   the outage watch, ops/vigia/vigia.gs, under node with stand-ins for Google Apps Script (no network, no Google account);
#   the usage reading job, ops/backup/repositorio-respaldos/consumo.sh, with a stand-in for psql and on a local test
#   database (CANOPY_OPS_TEST_SUFFIX, optional, is added to the database it builds);
#   the publisher of the public site (version 7), ops/publicador/publicar.py, against a stand-in for Supabase in-process;
#   the photo copy of the site's publish, tools/fotos/copiar-fotos.py: only new or changed photos downloaded (D-083).
# Run by tests/run.sh (all, or: tests/run.sh ops) and by CI.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
status=0
echo "  outage watch (ops/vigia/vigia.gs)"
node "$HERE/test-vigia.js" || status=1
echo "  usage reading job (ops/backup/repositorio-respaldos/consumo.sh)"
bash "$HERE/test-consumo.sh" || status=1
echo "  publisher of the public site (ops/publicador/publicar.py, version 7)"
python3 "$HERE/test-publicador.py" || status=1
echo "  photo copy of the site's publish (tools/fotos/copiar-fotos.py: only new or changed photos)"
python3 "$HERE/test-copiar-fotos.py" || status=1
exit "$status"
