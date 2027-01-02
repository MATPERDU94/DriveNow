#!/usr/bin/env bash
# Passa a DriveNow para um só projeto Docker, "drivenow" (docker-compose.yml na raiz). Corre-se UMA vez por PC.
#
#   ./docker_migrar.sh          PC que já tinha a DriveNow (mantém os dados)
#   ./docker_migrar.sh criar    PC novo, sem dados: cria os volumes vazios (depois restaurar o backup do Odoo)
#
# 1. Confirma que os volumes com os dados já existem (Odoo, n8n, backend). Se faltar algum, pára sem mexer em nada.
# 2. Apaga os contentores antigos dos projetos "odoo", "backend" e "n8n" (os volumes, com os dados, ficam).
# 3. Liga tudo no projeto novo: docker compose up -d --build (a primeira vez compila a app, 1 a 3 minutos).
set -euo pipefail
cd "$(dirname "$0")"

docker info > /dev/null 2>&1 || { echo "O Docker não está a correr: abra o Docker Desktop e repita." >&2; exit 1; }

if [ "${1:-}" = criar ]; then
  for v in odoo_odoo-db odoo_odoo-data n8n_n8n_data backend_backend-db; do
    docker volume inspect "$v" > /dev/null 2>&1 || { docker volume create "$v" > /dev/null; echo "Volume criado (vazio): $v"; }
  done
fi

echo "1. Volumes com os dados:"
falta=0
for v in odoo_odoo-db odoo_odoo-data n8n_n8n_data backend_backend-db; do
  if docker volume inspect "$v" > /dev/null 2>&1; then
    echo "   $v: existe"
  else
    echo "   $v: NÃO EXISTE"; falta=1
  fi
done
if [ "$falta" = 1 ]; then
  echo
  echo "Parei sem mexer em nada. Volumes que existem neste PC:" >&2
  docker volume ls >&2
  echo "Mande esta lista ao Claude para acertar os nomes no docker-compose.yml." >&2
  exit 1
fi

echo "2. A apagar os contentores antigos (os dados ficam nos volumes):"
for p in odoo backend n8n; do
  ids="$(docker ps -aq --filter "label=com.docker.compose.project=$p")"
  if [ -n "$ids" ]; then
    # shellcheck disable=SC2086
    docker rm -f $ids > /dev/null
    echo "   projeto $p: contentores apagados"
  else
    echo "   projeto $p: sem contentores"
  fi
  docker network rm "${p}_default" > /dev/null 2>&1 || true
done

echo "3. A ligar o projeto drivenow (a primeira vez compila a app e o backend: 1 a 3 minutos)..."
docker compose up -d --build

echo
docker compose ps --format 'table {{.Service}}\t{{.State}}\t{{.Ports}}'
echo
echo "Feito. A partir de agora: python3 app.py (liga tudo), python3 app.py parar, python3 app.py estado."
