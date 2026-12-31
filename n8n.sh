#!/usr/bin/env bash
# Liga o n8n da DriveNow aos outros sistemas (SAP e Odoo) e ao backend.
#
#   ./n8n.sh importar   importa os fluxos de infra/n8n/workflows, liga-os às credenciais e ativa-os:
#                         - "SAP s20" (Basic Auth): criada à mão no n8n, com o utilizador e a password do SAP;
#                         - "Odoo DriveNow" (Header Auth): criada por este script com a chave ODOO_API_KEY do
#                           src/backend/.env (a chave não aparece no ecrã nem fica em ficheiros).
#                       Também acerta a base do Odoo nos fluxos (ODOO_DB do .env) e põe N8N_URL no .env do
#                       backend, que é reiniciado. Pode correr-se outra vez sem duplicar nada (por exemplo,
#                       depois de criar uma chave nova do Odoo).
#   ./n8n.sh sap UTILIZADOR
#                       cria (ou atualiza) a credencial "SAP s20" com esse utilizador e com a password que estiver
#                       copiada na área de transferência do Windows (copiar a password antes; não aparece no ecrã e
#                       a área de transferência é limpa no fim). Depois faz o mesmo que "importar".
#   ./n8n.sh ativar     só ativa (publica) os fluxos já importados e reinicia o n8n
#   ./n8n.sh            mostra o estado: n8n a correr, fluxos ativos e N8N_URL do backend
#
# Antes da primeira vez: cd infra/n8n && docker compose up -d, abrir http://localhost:5678, criar a conta de
# dono e a credencial "SAP s20". Sem o n8n, o backend fala diretamente com o Odoo (o SAP fica de fora).
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")" && pwd)"
N8N_DIR="$RAIZ/infra/n8n"
ENV="$RAIZ/src/backend/.env"
URL_BACKEND="http://host.docker.internal:5678"
ID_ODOO="DriveNowOdoo0001"

dc() { (cd "$N8N_DIR" && docker compose "$@"); }
n8n_cli() { dc exec -T n8n n8n "$@"; }
valor() { grep -m1 "^$1=" "$ENV" | cut -d= -f2- | tr -d '\r' || true; }
pronto() { [ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost:5678/healthz)" = 200 ]; }

# Liga o n8n se estiver desligado e espera que responda (demora uns 10 a 30 segundos a arrancar).
garantir_n8n() {
  pronto && return 0
  echo "A ligar o n8n e a esperar que responda..."
  dc up -d > /dev/null 2>&1 || { echo "Não consegui ligar o n8n: cd infra/n8n && docker compose up -d" >&2; exit 1; }
  esperar
}

esperar() {
  for _ in $(seq 1 40); do
    pronto && return 0
    sleep 3
  done
  echo "O n8n não respondeu em http://localhost:5678 (veja: cd infra/n8n && docker compose logs --tail=40 n8n)." >&2
  exit 1
}

# Ids fixos com que o "importar" grava os fluxos.
IDS="DriveNowCliente1 DriveNowClienteA DriveNowClienteX DriveNowDano0001 DriveNowDocs0001 DriveNowStock001 DriveNowViagem01"

# n8n 2.x: publish:workflow, um fluxo de cada vez (o update:workflow --all deixou de ativar);
# n8n 1.x: update:workflow --active=true. O n8n só carrega os fluxos ativos depois de reiniciar.
ativar() {
  garantir_n8n
  local ok=0
  for id in $IDS; do
    if n8n_cli publish:workflow --id="$id" > /dev/null 2>&1 \
        || n8n_cli update:workflow --id="$id" --active=true > /dev/null 2>&1; then
      ok=$((ok + 1))
    else
      echo "AVISO: não consegui ativar o fluxo $id (já foi importado? ./n8n.sh importar)"
    fi
  done
  dc restart n8n > /dev/null 2>&1
  esperar
  echo "Fluxos ativados: $ok de $(echo $IDS | wc -w)."
}

estado() {
  if pronto; then
    echo "n8n: a correr em http://localhost:5678"
    # Um webhook ativo para POST responde a um GET com "Did you mean to make a POST request?";
    # um inativo responde "is not registered". Assim vê-se o estado sem disparar o fluxo.
    for w in cliente-registado cliente-atualizado cliente-apagado viagem-terminada dano-reportado; do
      if curl -s "http://localhost:5678/webhook/$w" | grep -qi "did you mean"; then
        echo "  fluxo $w: ativo"
      else
        echo "  fluxo $w: INATIVO"
      fi
    done
  else
    echo "n8n: desligado (cd infra/n8n && docker compose up -d)"
  fi
  echo "N8N_URL do backend: $(valor N8N_URL)"
}

importar() {
  [ -f "$ENV" ] || { echo "Falta o ficheiro src/backend/.env." >&2; exit 1; }
  garantir_n8n
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp:-}"' EXIT

  # 1. Credenciais que já existem (vêm cifradas: só se usam o id, o nome e o tipo).
  dc exec -T n8n sh -c 'n8n export:credentials --all --output=/tmp/dn_cred.json >/dev/null 2>&1; cat /tmp/dn_cred.json 2>/dev/null; rm -f /tmp/dn_cred.json' \
    > "$tmp/cred.json" || true

  # 2. Credencial do Odoo, a partir da chave do .env.
  python3 - "$ENV" "$tmp" "$ID_ODOO" <<'EOF'
import json, sys
env, tmp, id_odoo = sys.argv[1:4]
chave = ""
for linha in open(env, encoding="utf-8"):
    if linha.startswith("ODOO_API_KEY="):
        chave = linha.split("=", 1)[1].strip()
if not chave:
    sys.exit("Falta ODOO_API_KEY no src/backend/.env")
cred = [{"id": id_odoo, "name": "Odoo DriveNow", "type": "httpHeaderAuth",
         "data": {"name": "Authorization", "value": "Bearer " + chave}}]
json.dump(cred, open(tmp + "/odoo.json", "w"))
EOF
  dc exec -T n8n sh -c 'cat > /tmp/dn_odoo.json; n8n import:credentials --input=/tmp/dn_odoo.json; rc=$?; rm -f /tmp/dn_odoo.json; exit $rc' \
    < "$tmp/odoo.json" > /dev/null
  rm -f "$tmp/odoo.json"
  echo "Credencial \"Odoo DriveNow\": pronta (chave do .env)."

  # 3. Fluxos com as credenciais e a base do Odoo certas.
  mkdir -p "$tmp/wf"
  python3 - "$RAIZ/infra/n8n/workflows" "$tmp" "$ID_ODOO" "$(valor ODOO_DB)" <<'EOF'
import glob, json, os, sys
origem, tmp, id_odoo, base = sys.argv[1:5]
try:
    creds = json.load(open(tmp + "/cred.json"))
except (OSError, ValueError):
    creds = []
sap = [c for c in creds if c.get("type") == "httpBasicAuth" and c.get("name", "").strip().lower() == "sap s20"]
if not sap:
    sap = [c for c in creds if c.get("type") == "httpBasicAuth"]
if len(sap) != 1:
    sys.exit('Crie primeiro no n8n a credencial "SAP s20" (Create > Credential > Basic Auth) e corra outra vez.')
id_sap = sap[0]["id"]
ids = {"cliente_registado": "DriveNowCliente1", "cliente_atualizado": "DriveNowClienteA",
       "cliente_apagado": "DriveNowClienteX", "dano_reportado": "DriveNowDano0001",
       "documentos_carros": "DriveNowDocs0001", "alerta_stock": "DriveNowStock001",
       "viagem_terminada": "DriveNowViagem01"}
for f in sorted(glob.glob(origem + "/*.json")):
    nome = os.path.splitext(os.path.basename(f))[0]
    w = json.load(open(f, encoding="utf-8"))
    w["id"] = ids.get(nome, w.get("id"))
    w["active"] = False
    for chave in ("versionId", "meta", "tags", "nodeGroups"):
        w.pop(chave, None)
    for n in w["nodes"]:
        c = n.get("credentials") or {}
        if "httpBasicAuth" in c:
            c["httpBasicAuth"] = {"id": id_sap, "name": sap[0]["name"]}
        if "httpHeaderAuth" in c:
            c["httpHeaderAuth"] = {"id": id_odoo, "name": "Odoo DriveNow"}
        cab = (n.get("parameters", {}).get("headerParameters") or {}).get("parameters") or []
        for h in cab:
            if h.get("name") == "X-Odoo-Database" and base:
                h["value"] = base
    json.dump(w, open(f"{tmp}/wf/{nome}.json", "w", encoding="utf-8"), ensure_ascii=False)
    print("Fluxo preparado:", w["name"])
EOF
  for f in "$tmp"/wf/*.json; do
    dc exec -T n8n sh -c 'cat > /tmp/dn_wf.json; n8n import:workflow --input=/tmp/dn_wf.json; rc=$?; rm -f /tmp/dn_wf.json; exit $rc' \
      < "$f" > /dev/null
  done
  echo "Fluxos importados."

  # 4. Ativar (publicar) os fluxos.
  ativar

  # 5. Backend: N8N_URL no .env e reinício.
  if [ "$(valor N8N_URL)" != "$URL_BACKEND" ]; then
    sed -i '/^N8N_URL=/d' "$ENV"
    { [ -z "$(tail -c1 "$ENV")" ] || echo; } >> "$ENV"
    echo "N8N_URL=$URL_BACKEND" >> "$ENV"
    echo "N8N_URL=$URL_BACKEND acrescentado ao src/backend/.env."
  fi
  echo "A reiniciar o backend (pode demorar 1 a 2 minutos)..."
  (cd "$RAIZ/src/backend" && docker compose up -d --build --force-recreate api > /dev/null 2>&1)
  echo "Backend reiniciado."
  echo
  estado
}

sap() {
  local utilizador="${1:-}"
  [ -n "$utilizador" ] || { echo "Uso: ./n8n.sh sap UTILIZADOR_DO_SAP (com a password copiada)" >&2; exit 1; }
  garantir_n8n
  command -v powershell.exe > /dev/null || { echo "Não encontrei o powershell.exe (correr no Ubuntu do Windows)." >&2; exit 1; }
  SAP_PASS="$(powershell.exe -NoProfile -Command Get-Clipboard | tr -d '\r\n')"
  local n=${#SAP_PASS}
  if [ "$n" -eq 0 ] || [ "$n" -gt 64 ] || [[ "$SAP_PASS" == *" "* ]]; then
    unset SAP_PASS
    echo "A área de transferência não tem uma password (tem $n caracteres). Copie só a password do SAP e corra outra vez." >&2
    exit 1
  fi
  export SAP_USER="$utilizador" SAP_PASS
  python3 -c '
import json, os
print(json.dumps([{"id": "DriveNowSap00001", "name": "SAP s20", "type": "httpBasicAuth",
                   "data": {"user": os.environ["SAP_USER"], "password": os.environ["SAP_PASS"]}}]))' \
    | dc exec -T n8n sh -c 'cat > /tmp/dn_sap.json; n8n import:credentials --input=/tmp/dn_sap.json; rc=$?; rm -f /tmp/dn_sap.json; exit $rc' > /dev/null
  unset SAP_PASS SAP_USER
  printf '' | clip.exe 2> /dev/null || true
  echo "Credencial \"SAP s20\": pronta (utilizador $utilizador; password da área de transferência, que foi limpa)."
  importar
}

case "${1:-}" in
  importar) importar ;;
  sap) sap "${2:-}" ;;
  ativar) ativar; estado ;;
  "") estado ;;
  *) echo "Uso: ./n8n.sh [importar | sap UTILIZADOR | ativar]" >&2; exit 1 ;;
esac
