#!/usr/bin/env bash
# Troca a empresa Moloni que o backend da DriveNow usa.
#
#   ./moloni.sh demo      Empresa Demonstração (company_id 5): faturas finalizadas, com PDF
#   ./moloni.sh empresa   empresa DriveNow (company_id 404033): faturas em rascunho
#                         (a série desta empresa não está comunicada à AT, por isso não se pode finalizar)
#   ./moloni.sh           mostra a empresa que está configurada agora
#
# O script altera MOLONI_COMPANY_ID e MOLONI_FECHAR_DOCUMENTOS no src/backend/.env, limpa a ligação
# dos utilizadores aos clientes da outra empresa (utilizador.moloni_cliente_id) e reinicia o backend.
# Na empresa escolhida têm de existir os artigos DN-TAXA, DN-MIN, DN-KM e DN-DANO (Postman, pasta 2.3).
set -euo pipefail

EMPRESA_DRIVENOW="${MOLONI_EMPRESA_DRIVENOW:-404033}"
EMPRESA_DEMO=5

cd "$(dirname "$0")/src/backend"
if [ ! -f .env ]; then
  echo "Falta o ficheiro src/backend/.env (copiar de .env.example e preencher)." >&2
  exit 1
fi

valor() { grep -m1 "^$1=" .env | cut -d= -f2- | tr -d '\r' || true; }

mostrar() {
  local id fechar nome
  id="$(valor MOLONI_COMPANY_ID)"
  fechar="$(valor MOLONI_FECHAR_DOCUMENTOS)"
  case "$id" in
    "$EMPRESA_DEMO") nome="Empresa Demonstração" ;;
    "$EMPRESA_DRIVENOW") nome="empresa DriveNow" ;;
    "") nome="não definida (o backend usa a primeira empresa da conta)" ;;
    *) nome="outra empresa" ;;
  esac
  echo "Moloni: company_id ${id:-?} ($nome)"
  if [ "$fechar" = "true" ]; then
    echo "Faturas: finalizadas, com PDF"
  else
    echo "Faturas: em rascunho"
  fi
}

definir() {
  local k="$1" v="$2"
  if grep -q "^$k=" .env; then
    sed -i "s|^$k=.*|$k=$v|" .env
  else
    # garante que a última linha do ficheiro termina antes de acrescentar
    if [ -n "$(tail -c1 .env)" ]; then echo >> .env; fi
    echo "$k=$v" >> .env
  fi
}

case "${1:-}" in
  demo)    novo_id="$EMPRESA_DEMO";     fechar=true ;;
  empresa) novo_id="$EMPRESA_DRIVENOW"; fechar=false ;;
  ""|estado) mostrar; exit 0 ;;
  *)
    echo "Uso: ./moloni.sh demo | empresa" >&2
    exit 1 ;;
esac

antigo_id="$(valor MOLONI_COMPANY_ID)"
definir MOLONI_COMPANY_ID "$novo_id"
definir MOLONI_FECHAR_DOCUMENTOS "$fechar"
mostrar

if [ "$antigo_id" != "$novo_id" ]; then
  echo "A limpar a ligação dos utilizadores aos clientes da empresa anterior..."
  docker compose up -d db >/dev/null
  for _ in $(seq 1 20); do
    docker compose exec -T db pg_isready -U drivenow -d drivenow >/dev/null 2>&1 && break
    sleep 1
  done
  if docker compose exec -T db psql -U drivenow -d drivenow -qtAc \
      "UPDATE utilizador SET moloni_cliente_id = NULL;" >/dev/null 2>&1; then
    echo "Feito: cada cliente volta a ser criado na nova empresa na primeira fatura."
  else
    echo "Aviso: não consegui limpar utilizador.moloni_cliente_id (a base do backend ainda não tem utilizadores?)."
  fi
fi

echo "A reiniciar o backend..."
docker compose up -d --force-recreate api >/dev/null
echo "Pronto. Espera uns 20 segundos e atualiza a app (F5)."
