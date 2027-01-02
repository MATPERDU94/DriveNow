#!/usr/bin/env bash
# Troca a empresa e o tipo de documento que o backend da DriveNow usa no Moloni.
#
#   ./moloni.sh empresa   empresa DriveNow (company_id 404033): documento interno finalizado, com PDF
#                         com os dados da DriveNow. A série desta empresa não está comunicada à AT, por isso
#                         o Moloni recusa faturas-recibo (mesmo em rascunho); o documento interno não tem
#                         valor fiscal e é aceite.
#   ./moloni.sh demo      Empresa Demonstração (company_id 5): fatura-recibo finalizada, com PDF.
#                         Empresa partilhada por todos os utilizadores da API: usar só dados fictícios.
#   ./moloni.sh limpar    não muda nada no .env; volta a criar os clientes no Moloni e reinicia o backend
#                         (útil se a Empresa Demonstração tiver sido limpa)
#   ./moloni.sh           mostra a configuração atual
#
# O script altera no src/backend/.env: MOLONI_COMPANY_ID, MOLONI_TIPO_DOCUMENTO, MOLONI_FECHAR_DOCUMENTOS e
# MOLONI_SERIE_ID (fica vazio = primeira série da empresa). Quando a empresa muda, limpa a ligação dos
# utilizadores aos clientes da outra empresa (utilizador.moloni_cliente_id). No fim reinicia o backend.
# Na empresa escolhida têm de existir os artigos DN-TAXA, DN-MIN, DN-KM e DN-DANO (Postman, pasta 2.3).
set -euo pipefail

EMPRESA_DRIVENOW="${MOLONI_EMPRESA_DRIVENOW:-404033}"
EMPRESA_DEMO=5

cd "$(dirname "$0")/src/backend"
# docker compose na raiz (docker-compose.yml com todos os contentores, projeto drivenow)
dcr() { (cd ../.. && docker compose "$@"); }
if [ ! -f .env ]; then
  echo "Falta o ficheiro src/backend/.env (copiar de .env.example e preencher)." >&2
  exit 1
fi

valor() { grep -m1 "^$1=" .env | cut -d= -f2- | tr -d '\r' || true; }

mostrar() {
  local id tipo fechar serie nome
  id="$(valor MOLONI_COMPANY_ID)"
  tipo="$(valor MOLONI_TIPO_DOCUMENTO)"
  fechar="$(valor MOLONI_FECHAR_DOCUMENTOS)"
  serie="$(valor MOLONI_SERIE_ID)"
  case "$id" in
    "$EMPRESA_DEMO") nome="Empresa Demonstração" ;;
    "$EMPRESA_DRIVENOW") nome="empresa DriveNow" ;;
    "") nome="não definida (o backend usa a primeira empresa da conta)" ;;
    *) nome="outra empresa" ;;
  esac
  echo "Moloni: company_id ${id:-?} ($nome)"
  echo "Documento: ${tipo:-fatura-recibo}, $([ "$fechar" = "true" ] && echo "finalizado, com PDF" || echo "em rascunho")"
  echo "Série: ${serie:-a primeira da empresa}"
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

limpar_clientes() {
  echo "A limpar a ligação dos utilizadores aos clientes do Moloni..."
  dcr up -d backend-db >/dev/null
  for _ in $(seq 1 20); do
    dcr exec -T backend-db pg_isready -U drivenow -d drivenow >/dev/null 2>&1 && break
    sleep 1
  done
  if dcr exec -T backend-db psql -U drivenow -d drivenow -qtAc \
      "UPDATE utilizador SET moloni_cliente_id = NULL;" >/dev/null 2>&1; then
    echo "Feito: cada cliente volta a ser criado no Moloni no próximo documento."
  else
    echo "Aviso: não consegui limpar utilizador.moloni_cliente_id (a base do backend ainda não tem utilizadores?)."
  fi
}

reiniciar() {
  echo "A reiniciar o backend..."
  dcr up -d --force-recreate api >/dev/null
  echo "Pronto. Espera uns 20 segundos e atualiza a app (F5)."
}

case "${1:-}" in
  empresa) novo_id="$EMPRESA_DRIVENOW"; tipo=documento-interno ;;
  demo)    novo_id="$EMPRESA_DEMO";     tipo=fatura-recibo ;;
  limpar)  mostrar; limpar_clientes; reiniciar; exit 0 ;;
  ""|estado) mostrar; exit 0 ;;
  *)
    echo "Uso: ./moloni.sh empresa | demo | limpar" >&2
    exit 1 ;;
esac

antigo_id="$(valor MOLONI_COMPANY_ID)"
definir MOLONI_COMPANY_ID "$novo_id"
definir MOLONI_TIPO_DOCUMENTO "$tipo"
definir MOLONI_FECHAR_DOCUMENTOS true
if [ "$antigo_id" != "$novo_id" ]; then
  definir MOLONI_SERIE_ID ""
fi
mostrar

if [ "$antigo_id" != "$novo_id" ]; then
  limpar_clientes
fi
reiniciar
