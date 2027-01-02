#!/usr/bin/env bash
# Cópia de segurança do Odoo (base de dados + ficheiros anexos) num zip que o "Restore Database" do Odoo aceita
# (http://localhost:8069/web/database/manager). O backup do próprio browser não serve: usa um pg_dump mais novo
# do que o PostgreSQL 16 do projeto.
#
#   ./backup_odoo.sh              base indicada em ODOO_DB no src/backend/.env (drivenow na torre, DriveNow no portátil)
#   ./backup_odoo.sh NOME_DA_BASE
#
# Resultado: infra/odoo/backup/drivenow_<data>.zip (dump.sql + filestore/). Depois: git add infra/odoo/backup, commit, push.
set -euo pipefail
cd "$(dirname "$0")"

DB="${1:-}"
if [ -z "$DB" ] && [ -f src/backend/.env ]; then
  DB="$(grep -m1 '^ODOO_DB=' src/backend/.env | cut -d= -f2- | tr -d '\r' || true)"
fi
DB="${DB:-drivenow}"

docker compose ps --status running --services 2>/dev/null | grep -qx odoo-db \
  || { echo "O Odoo não está ligado: python3 app.py" >&2; exit 1; }

data="$(date +%Y-%m-%d_%H-%M)"
destino="infra/odoo/backup/drivenow_$data.zip"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp:-}"' EXIT

echo "1. Base de dados \"$DB\" (pg_dump do PostgreSQL 16 do projeto)..."
docker compose exec -T odoo-db pg_dump -U odoo --no-owner "$DB" > "$tmp/dump.sql"
[ -s "$tmp/dump.sql" ] || { echo "O pg_dump não devolveu nada (a base \"$DB\" existe?)." >&2; exit 1; }
echo "   $(du -h "$tmp/dump.sql" | cut -f1)"

echo "2. Ficheiros anexos (filestore)..."
if docker compose cp "odoo:/var/lib/odoo/filestore/$DB" "$tmp/filestore" > /dev/null 2>&1; then
  echo "   $(find "$tmp/filestore" -type f | wc -l) ficheiros"
else
  echo "   sem filestore para \"$DB\" (o zip leva só a base)"
  mkdir -p "$tmp/filestore"
fi

echo "3. A criar $destino..."
mkdir -p infra/odoo/backup
python3 - "$tmp" "$destino" <<'EOF'
import os, sys, zipfile
origem, destino = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(destino, "w", zipfile.ZIP_DEFLATED) as z:
    z.write(os.path.join(origem, "dump.sql"), "dump.sql")
    base = os.path.join(origem, "filestore")
    for pasta, _, ficheiros in os.walk(base):
        rel = os.path.relpath(pasta, origem)
        z.write(pasta, rel)
        for f in ficheiros:
            z.write(os.path.join(pasta, f), os.path.join(rel, f))
EOF
echo "   $(du -h "$destino" | cut -f1)"

echo
echo "Feito: $destino"
echo "Para o GitHub: git add infra/odoo/backup && git commit -m \"Backup do Odoo de $data\" && git push"
