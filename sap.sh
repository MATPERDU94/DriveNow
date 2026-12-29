#!/usr/bin/env bash
# Ferramentas para o SAP s20 (client 305) da DriveNow, a partir do Ubuntu da torre/portátil.
#
#   ./sap.sh metadata UTILIZADOR
#       Descarrega a descrição ($metadata) do serviço MD_BUSINESSPARTNER_SRV (clientes/Business Partners)
#       para as Transferências do Windows, como sap_md_bp_metadata.xml.
#   ./sap.sh testar UTILIZADOR
#       Testa no SAP o ciclo de vida do cliente que a DriveNow vai usar, com um rascunho de teste:
#       criar, juntar NIF + email + telemóvel, alterar (PATCH), ler e descartar (DELETE). Mostra o código
#       de cada passo e guarda as respostas em sap_teste.json, nas Transferências. No fim não fica nada no SAP.
#   ./sap.sh cliente UTILIZADOR [EMAIL_DA_CONTA | DRAFTUUID]
#       Mostra o rascunho do cliente no SAP de uma conta da app (a mais recente com rascunho, a do email
#       indicado, ou diretamente o DraftUUID): nome, NIF, email e telemóvel. O DraftUUID vem da base de dados
#       do backend (depois de apagar a conta, use o DraftUUID para confirmar que o rascunho já não existe).
#
# A password do SAP é lida da área de transferência do Windows (copiar só a password antes de correr;
# não aparece no ecrã, não vai para a linha de comandos e a área de transferência é limpa no fim).
set -euo pipefail

SAP_URL="${SAP_URL:-https://s20.gb.ucc.cit.tum.de}"
SAP_CLIENT="${SAP_CLIENT:-305}"
SERVICO="/sap/opu/odata/sap/MD_BUSINESSPARTNER_SRV"
DOWNLOADS="${DOWNLOADS:-/mnt/c/Users/$(powershell.exe -NoProfile -Command '$env:UserName' 2>/dev/null | tr -d '\r\n')/Downloads}"

password_da_area_de_transferencia() {
  command -v powershell.exe > /dev/null || { echo "Não encontrei o powershell.exe (correr no Ubuntu do Windows)." >&2; exit 1; }
  SAP_PASS="$(powershell.exe -NoProfile -Command Get-Clipboard | tr -d '\r\n')"
  local n=${#SAP_PASS}
  if [ "$n" -eq 0 ] || [ "$n" -gt 64 ] || [[ "$SAP_PASS" == *" "* ]]; then
    unset SAP_PASS
    echo "A área de transferência não tem uma password (tem $n caracteres). Copie só a password do SAP e corra outra vez." >&2
    exit 1
  fi
  printf '' | clip.exe 2> /dev/null || true
}

# curl com Basic Auth sem pôr a password nos argumentos (vai pela configuração no stdin).
sap_curl() {
  printf 'user = "%s:%s"\n' "$SAP_USER" "$SAP_PASS" | curl -sS -K - "$@"
}

metadata() {
  SAP_USER="${1:-}"
  [ -n "$SAP_USER" ] || { echo "Uso: ./sap.sh metadata UTILIZADOR_DO_SAP (com a password copiada)" >&2; exit 1; }
  [ -d "$DOWNLOADS" ] || { echo "Não encontrei a pasta $DOWNLOADS (defina DOWNLOADS=...)." >&2; exit 1; }
  password_da_area_de_transferencia
  local destino="$DOWNLOADS/sap_md_bp_metadata.xml" codigo
  codigo="$(sap_curl -o "$destino" -w '%{http_code}' -H 'Accept: application/xml' \
    "$SAP_URL$SERVICO/\$metadata?sap-client=$SAP_CLIENT&sap-language=EN")"
  unset SAP_PASS
  if [ "$codigo" != 200 ]; then
    echo "O SAP respondeu $codigo (utilizador ou password errados?)." >&2
    exit 1
  fi
  echo "Metadata guardada em $destino ($(wc -c < "$destino") bytes)."
}

# Pedido ao serviço com o token CSRF e os cookies da sessão; grava a resposta e devolve o código HTTP.
pedido() {
  local nome="$1" metodo="$2" caminho="$3" corpo="${4:-}" codigo
  local extra=()
  [ -n "$corpo" ] && extra=(-H 'Content-Type: application/json' --data "$corpo")
  codigo="$(sap_curl -b "$JAR" -c "$JAR" -X "$metodo" -o "$TMP/$nome.json" -w '%{http_code}' \
    -H "X-CSRF-Token: $CSRF" -H 'Accept: application/json' "${extra[@]}" \
    "$BASE/$caminho$( [[ "$caminho" == *\?* ]] && echo '&' || echo '?' )$Q")"
  echo "$nome $metodo $codigo" >> "$TMP/passos.txt"
  printf '  %-12s %-6s %s\n' "$nome" "$metodo" "$codigo"
}

json() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); $2" "$TMP/$1.json" 2>/dev/null || true; }

testar() {
  SAP_USER="${1:-}"
  [ -n "$SAP_USER" ] || { echo "Uso: ./sap.sh testar UTILIZADOR_DO_SAP (com a password copiada)" >&2; exit 1; }
  [ -d "$DOWNLOADS" ] || { echo "Não encontrei a pasta $DOWNLOADS (defina DOWNLOADS=...)." >&2; exit 1; }
  password_da_area_de_transferencia
  TMP="$(mktemp -d)"; JAR="$TMP/cookies"; : > "$TMP/passos.txt"
  trap 'rm -rf "$TMP"; unset SAP_PASS' EXIT
  BASE="$SAP_URL$SERVICO"; Q="sap-client=$SAP_CLIENT&sap-language=EN"
  CSRF="$(sap_curl -c "$JAR" -b "$JAR" -D - -o /dev/null -H 'X-CSRF-Token: Fetch' -H 'Accept: application/json' "$BASE/?$Q" \
    | grep -i '^x-csrf-token:' | cut -d' ' -f2 | tr -d '\r')"
  [ -n "$CSRF" ] || { echo "O SAP não deu o token CSRF (utilizador ou password errados?)." >&2; exit 1; }
  echo "Passos (código HTTP):"

  pedido tipos GET "C_TaxTypeVHTemp?\$filter=startswith(TaxType,'PT')%20eq%20true&\$format=json"
  local tipos tipo
  tipos="$(json tipos "print(' '.join(r['TaxType'] for r in d['d']['results']))")"
  # Categoria do NIF: a primeira PT cujo texto não seja de IVA; se não houver lista, PT1.
  tipo="$(json tipos "r=[x for x in d['d']['results'] if not any(w in (x.get('TaxType_Text') or '').upper() for w in ('VAT','IVA'))]; print((r or d['d']['results'])[0]['TaxType'])")"
  tipo="${tipo:-PT1}"
  echo "  categorias PT no SAP: ${tipos:-?}  -> a usar $tipo"

  pedido criar POST "C_BusinessPartner" '{"BusinessPartnerCategory":"1","FirstName":"Teste","LastName":"DriveNow SAP"}'
  local uuid chave
  uuid="$(json criar "print(d['d']['DraftUUID'])")"
  [ -n "$uuid" ] || { echo "Não foi possível criar o rascunho de teste (ver sap_teste.json)."; guardar; exit 1; }
  chave="C_BusinessPartner(BusinessPartner='',DraftUUID=guid'$uuid',IsActiveEntity=false)"

  pedido nif POST "$chave/to_BusinessPartnerTaxNumber" "{\"BPTaxTypeForEdit\":\"$tipo\",\"BPTaxNumber\":\"999999990\"}"
  pedido email POST "$chave/to_BPAddressIndependentEmail" '{"EmailAddress":"teste.sap@drivenow.test","IsDefaultEmailAddress":true}'
  pedido telemovel POST "$chave/to_BPAddressIndependentMobile" '{"MobilePhoneCountry":"PT","MobilePhoneNumber":"912345678","IsDefaultPhoneNumber":true}'
  pedido nome PATCH "$chave" '{"FirstName":"Teste2"}'
  local uri_email
  uri_email="$(json email "u=d['d']['__metadata']['uri']; print(u.split('MD_BUSINESSPARTNER_SRV/',1)[1])")"
  [ -n "$uri_email" ] && pedido email2 PATCH "$uri_email" '{"EmailAddress":"teste2.sap@drivenow.test"}'
  pedido ler GET "$chave?\$expand=to_BusinessPartnerTaxNumber,to_BPAddressIndependentEmail,to_BPAddressIndependentMobile&\$format=json"
  pedido apagar DELETE "$chave"
  pedido confirmar GET "$chave?\$format=json"
  guardar
}

# Junta todas as respostas num só ficheiro, nas Transferências (sem cookies nem tokens).
guardar() {
  python3 - "$TMP" "$DOWNLOADS/sap_teste.json" <<'PY'
import json, os, sys
tmp, destino = sys.argv[1:3]
out = []
for linha in open(os.path.join(tmp, "passos.txt")):
    nome, metodo, codigo = linha.split()
    try:
        corpo = json.load(open(os.path.join(tmp, nome + ".json")))
    except Exception:
        corpo = open(os.path.join(tmp, nome + ".json"), errors="replace").read()[:3000] if os.path.exists(os.path.join(tmp, nome + ".json")) else None
    out.append({"passo": nome, "metodo": metodo, "codigo": int(codigo), "resposta": corpo})
json.dump(out, open(destino, "w"), ensure_ascii=False, indent=1)
print("Respostas guardadas em", destino)
PY
}

cliente() {
  SAP_USER="${1:-}"; local email="${2:-}"
  [ -n "$SAP_USER" ] || { echo "Uso: ./sap.sh cliente UTILIZADOR_DO_SAP [EMAIL_DA_CONTA] (com a password copiada)" >&2; exit 1; }
  local raiz sql="" linha="" uuid nome_app
  raiz="$(cd "$(dirname "$0")" && pwd)"
  if [[ "$email" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    linha="$email|(DraftUUID indicado)"
  elif [ -n "$email" ]; then
    sql="select coalesce(sap_draft_uuid,''), nome from utilizador where lower(email)=lower('${email//\'/}')"
  else
    sql="select sap_draft_uuid, nome from utilizador where sap_draft_uuid is not null order by id desc limit 1"
  fi
  [ -n "${linha:-}" ] || linha="$(cd "$raiz/src/backend" && docker compose exec -T db psql -U drivenow -d drivenow -tA -F '|' -c "$sql" 2>/dev/null | head -1)"
  uuid="${linha%%|*}"; nome_app="${linha#*|}"
  [ -n "$uuid" ] || { echo "Não encontrei nenhuma conta com rascunho no SAP${email:+ para $email} (o n8n devolveu o DraftUUID?)." >&2; exit 1; }
  echo "Conta na app: $nome_app  |  DraftUUID: $uuid"
  password_da_area_de_transferencia
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"; unset SAP_PASS' EXIT
  local codigo base_cli
  base_cli="$SAP_URL$SERVICO/C_BusinessPartner(BusinessPartner='',DraftUUID=guid'$uuid',IsActiveEntity=false)"
  # 1.º sem $expand: um rascunho descartado dá 404 (com $expand o SAP pode devolver um registo vazio).
  codigo="$(sap_curl -o "$TMP/e.json" -w '%{http_code}' -H 'Accept: application/json' \
    "$base_cli?\$format=json&sap-client=$SAP_CLIENT&sap-language=EN")"
  if [ "$codigo" = 404 ]; then echo "No SAP: o rascunho já não existe (foi descartado)."; exit 0; fi
  if [ "$codigo" = 200 ] && ! python3 -c "import json,sys; d=json.load(open(sys.argv[1]))['d']; sys.exit(0 if (d.get('DraftUUID') or '').lower() == sys.argv[2].lower() else 1)" "$TMP/e.json" "$uuid" 2>/dev/null; then
    echo "No SAP: o rascunho já não existe (o SAP devolveu um registo vazio, sem este DraftUUID)."; exit 0
  fi
  codigo="$(sap_curl -o "$TMP/c.json" -w '%{http_code}' -H 'Accept: application/json' \
    "$SAP_URL$SERVICO/C_BusinessPartner(BusinessPartner='',DraftUUID=guid'$uuid',IsActiveEntity=false)?\$expand=to_BusinessPartnerTaxNumber,to_BPAddressIndependentEmail,to_BPAddressIndependentMobile,to_BusinessPartnerAddress&\$format=json&sap-client=$SAP_CLIENT&sap-language=EN")"
  if [ "$codigo" = 404 ]; then echo "No SAP: o rascunho já não existe (foi descartado)."; exit 0; fi
  [ "$codigo" = 200 ] || { echo "O SAP respondeu $codigo." >&2; exit 1; }
  python3 - "$TMP/c.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))["d"]
r = lambda nav: d.get(nav, {}).get("results", [])
print("No SAP (rascunho", d.get("DraftUUID"), "):")
print("  Nome:      ", d.get("FirstName"), d.get("LastName"))
print("  NIF:       ", ", ".join(f'{t.get("BPTaxTypeForEdit") or t.get("BPTaxType")} {t.get("BPTaxNumber")}' for t in r("to_BusinessPartnerTaxNumber")) or "-")
print("  Email:     ", ", ".join(e.get("EmailAddress", "") for e in r("to_BPAddressIndependentEmail")) or "-")
print("  Telemóvel: ", ", ".join(m.get("MobilePhoneNumber", "") for m in r("to_BPAddressIndependentMobile")) or "-")
print("  Morada:    ", ", ".join(f'{a.get("StreetName","")} {a.get("HouseNumber","")}, {a.get("PostalCode","")} {a.get("CityName","")}' for a in r("to_BusinessPartnerAddress")) or "-")
PY
}

case "${1:-}" in
  metadata) metadata "${2:-}" ;;
  testar) testar "${2:-}" ;;
  cliente) cliente "${2:-}" "${3:-}" ;;
  *) echo "Uso: ./sap.sh metadata|testar|cliente UTILIZADOR" >&2; exit 1 ;;
esac
