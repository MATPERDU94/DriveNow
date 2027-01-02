# DriveNow – Backend (Spring Boot)

API REST da DriveNow: utilizadores, reservas, relatos de início e de fim de viagem, e integração com o Odoo (frota e danos).

- Java 21 · Spring Boot 3.5 · PostgreSQL 16
- Corre em Docker: não é preciso instalar Java nem Maven no PC.

## Estrutura

```
src/main/java/pt/drivenow/
├── odoo/          OdooClient: chamadas à API JSON-2 do Odoo 19
├── moloni/        MoloniClient: login OAuth e chamadas à API do Moloni
├── faturacao/     fatura-recibo ou documento interno no Moloni no fim de cada viagem
├── frota/         GET /api/viaturas (Odoo + posição GPS + disponibilidade)
├── localizacao/   posição GPS de cada viatura (atualizada no fim de cada viagem)
├── danos/         GET /api/danos/tipos (tabela de custos do Odoo)
├── auth/          criar conta, login e token (JWT)
├── utilizadores/  perfil do utilizador (/api/me)
├── pagamentos/    meio de pagamento e cobranças (simuladas)
├── reservas/      reservas e estado da viagem
├── relatos/       relatos de início/fim + atribuição de danos e penalizações
├── trajetos/      trajeto de cada viagem (serviço de rotas OSRM)
├── revisoes/      revisões por km: carros com "Revisão por fazer" e ordens de revisão no Odoo
└── common/        erros da API
```

## 1. Criar a chave de API no Odoo

1. No Odoo, clica no teu avatar (canto superior direito) → **Preferências** (ou **O meu perfil**)
2. Separador **Segurança da conta** → **Nova chave de API**
3. Dá-lhe um nome (ex.: `backend`) e a duração mais longa disponível
4. Copia a chave: só aparece uma vez

## 2. Configurar

```bash
cd ~/drivenow/src/backend
cp .env.example .env
nano .env
```

Preenche:

- `ODOO_DB`: o nome da base de dados do Odoo (vê-o em http://localhost:8069/web/database/manager)
- `ODOO_API_KEY`: a chave do passo 1

Opcional: `ROTAS_URL`, o serviço de rotas usado no trajeto das viagens (por omissão `https://router.project-osrm.org`;
vazio = não pede rotas e a app mostra a linha reta).

O `.env` não vai para o Git.

## 3. Arrancar

Todos os contentores (Odoo, n8n, backend, app) estão no `docker-compose.yml` da raiz, no projeto Docker `drivenow`.

```bash
cd ~/drivenow
python3 app.py                 # liga tudo e espera que cada parte responda
docker compose logs -f api     # logs do backend
```

Quando aparecer `Started DriveNowApplication`, a API está em **http://localhost:8080** (`Ctrl+C` sai dos logs).

## 4. Testar o fluxo completo

O script `scripts/testar_fluxo.sh` corre tudo de uma vez: cria duas contas (uma com um cartão que aprova e outra com um que recusa), faz login, faz viagens, mostra os pagamentos, a dívida que bloqueia reservas e o pagamento da dívida depois de atualizar o cartão.

```bash
cd ~/drivenow/src/backend
bash scripts/testar_fluxo.sh
```

Para testar à mão com o `curl`, primeiro faz-se login e guarda-se o token:

```bash
TOKEN=$(curl -s -X POST localhost:8080/api/auth/login -H "Content-Type: application/json" \
  -d '{"email":"o_teu_email","password":"a_tua_password"}' | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])")
curl -s localhost:8080/api/me -H "Authorization: Bearer $TOKEN" | python3 -m json.tool
```

## Contas e login

- `POST /api/auth/registar` cria a conta com os dados pessoais **e** o meio de pagamento (ecrã "Criar conta"):
  ```json
  {"nome": "Ana Silva", "email": "ana@exemplo.pt", "nif": "291000010", "telefone": "912345678",
   "password": "segredo123", "aceitaTermos": true,
   "pagamento": {"tipo": "CARTAO", "titular": "ANA SILVA", "numero": "4242 4242 4242 4242", "validade": "08/28", "cvv": "123"}}
  ```
  ou, com conta bancária: `"pagamento": {"tipo": "CONTA_BANCARIA", "titular": "Ana Silva", "iban": "PT50 0002 0123 1234 5678 9015 4"}`.
- `POST /api/auth/login` com `{"email", "password"}` devolve `{"token", "expiraEm", "utilizador"}`.
- Todos os outros pedidos (exceto o mapa e a tabela de danos) levam o cabeçalho `Authorization: Bearer {token}`. Cada cliente só vê e mexe nas suas reservas.
- A password é guardada com BCrypt. O NIF tem de ser válido (dígito de controlo).

## Pagamentos (simulados)

- Guarda-se só o titular, a marca, os **últimos 4 dígitos** e a validade. O número completo, o IBAN completo e o CVV nunca são guardados.
- No fim da viagem (ou ao cancelar), o valor é cobrado logo ao meio de pagamento.
- **Cartões de teste:** `4242 4242 4242 4242` aprova; `4000 0000 0000 0002` recusa sempre. Um cartão expirado também é recusado.
- Uma cobrança recusada fica **em dívida** e **bloqueia novas reservas**. Ao alterar o meio de pagamento (`PUT /api/me/pagamento`), as dívidas são cobradas de novo automaticamente.
- A **fatura só é emitida depois de o pagamento ser aprovado** (diagrama 3).
- Penalizações cobradas ao condutor anterior têm uma cobrança e uma fatura à parte.

## Endpoints

| Método | Caminho | Descrição |
|---|---|---|
| POST | `/api/auth/registar` | Criar conta (dados + meio de pagamento) → token |
| POST | `/api/auth/login` | Login → token |
| GET / PUT | `/api/me` | Ver / alterar os dados pessoais |
| DELETE | `/api/me` | Apagar a conta (sem reserva ativa nem dívidas): retira os dados pessoais e descarta o cliente no SAP |
| PUT | `/api/me/pagamento` | Alterar o meio de pagamento (paga as dívidas pendentes) |
| GET | `/api/me/cobrancas` | Cobranças do utilizador |
| POST | `/api/me/cobrancas/pagar` | Tentar pagar de novo as dívidas |
| GET | `/api/viaturas[?lat=&lng=&raio=&disponiveis=true]` | Frota com coordenadas; com lat/lng, ordenada por distância (km) |
| GET | `/api/viaturas/{id}` | Uma viatura |
| GET | `/api/danos/tipos` | Tabela de custos de danos (Odoo) |
| POST | `/api/reservas` | Reservar `{viaturaId}` (o cliente vem do token) |
| GET | `/api/reservas` | Histórico de reservas do cliente |
| GET | `/api/reservas/ativa` | Reserva ativa (204 se não houver) |
| GET | `/api/reservas/{id}` | Uma reserva |
| POST | `/api/reservas/{id}/cancelar` | Cancelar (só antes de começar) |
| POST | `/api/reservas/{id}/faturar` | Emitir (ou repetir) o documento da viagem no Moloni |
| POST | `/api/reservas/{id}/relatos` | Relato `{tipo: INICIO/FIM, observacoes, danos: [{tipoDanoId, descricao}], latitude, longitude, quilometragem}` (coordenadas e quilometragem obrigatórias no FIM) |
| GET | `/api/reservas/{id}/relatos` | Relatos da reserva |
| GET | `/api/reservas/{id}/trajeto` | Trajeto da viagem: percurso pelas ruas entre o início e o fim (204 se a reserva foi cancelada) |

## Preço da viagem

```
total = taxa de entrada + minutos × preço por minuto + km × preço por km + penalizações
```

- Os preços estão no Odoo, por modelo, em **Frota → Tarifário** (ex.: Renault Zoe 10 € + 0,18 €/min + 0,10 €/km; Porsche Taycan 200 € + 0,63 €/min + 0,40 €/km). Os valores vêm de `doc/CSV/Odoo/4_precos.csv`.
- **Km da viagem** = km do painel no fim (relato de FIM, obrigatórios) − km do carro no momento da reserva (`kmInicial`). Os km iniciais são os do Odoo ou, se forem maiores, os km finais da última viagem desse carro.
- Os km do painel não podem ser inferiores aos km iniciais, nem dar uma viagem com mais de 1000 km (quase de certeza um engano ao escrever).
- A reserva guarda `precoKm`, `kmInicial`, `kmFinal`, `kmViagem` e `valorKm` (km da viagem × preço por km).
- A **taxa de entrada** é fixada ao reservar e não é devolvida se a reserva for cancelada.
- O **temporizador começa no momento da reserva** e para no relato de fim (ou no cancelamento); cada minuto começado conta (mínimo 1).
- Enquanto a reserva está ativa, `minutosDecorridos` e `valorAteAgora` dão o tempo e o valor até ao momento (ecrã "Em viagem").
- **Cancelar** (antes do relato de início) paga a taxa de entrada e os minutos decorridos (0 km), e é faturado.
- Os preços são copiados para a reserva no momento em que é criada: se o tarifário mudar a meio da viagem, o cliente paga o preço que viu.
- O `valorAteAgora` (ecrã "Em viagem") ainda não inclui os km: só se sabem no fim.
- Não é possível reservar uma viatura sem preço por minuto definido no Odoo.

## Trajeto da viagem (diagrama 2b)

A DriveNow não segue o carro por GPS durante a viagem, por isso o trajeto é **simulado**: é o percurso de carro pelas ruas
entre o sítio onde o carro estava quando foi reservado e o sítio onde o cliente o deixou.

- Ao reservar, a reserva guarda a posição do carro (`latInicial`, `lngInicial`); no relato de FIM guarda onde ficou (`latFinal`, `lngFinal`).
- Depois do pagamento, o backend pede o percurso ao **serviço de rotas OSRM**
  (`GET {ROTAS_URL}/route/v1/driving/{lng1},{lat1};{lng2},{lat2}?overview=full&geometries=geojson`) e guarda-o na tabela `trajeto`
  (pontos, distância pelas ruas e tempo estimado).
- O servidor público do OSRM não garante disponibilidade: se não responder (até 3 s para ligar e 6 s para responder), a viagem
  termina na mesma. Quando a app pedir o trajeto, o backend tenta outra vez; se continuar sem resposta, devolve a **linha reta**
  (`tipo: LINHA_RETA`).
- Os km cobrados são sempre os do painel; a distância do trajeto serve só para mostrar o percurso (o cliente pode ter dado voltas).
- Reservas canceladas não têm trajeto (o carro não saiu do sítio).

## Revisões por km (diagrama 6)

Todos os carros vão à oficina DriveNow a cada **15 000 km** (documento "Oficina, revisões e peças").

- **Odoo** (módulo `drivenow_danos` 19.0.1.3.0): cada carro tem os **km da próxima revisão** (Frota → Revisões → Revisões por km,
  a vermelho os que já passaram, a laranja os que estão a menos de 1 000 km). Ao atualizar o módulo, os carros que ainda não os
  têm ficam com o múltiplo de 15 000 km seguinte (ex.: 12 500 km → 15 000). Há um serviço novo, **Revisão**, e a lista
  Frota → Revisões → **Ordens de revisão**. Quando a oficina marca uma ordem como **Concluído**, o Odoo passa a próxima revisão
  para os km atuais + 15 000.
- **Backend**: um carro sai do mapa com o motivo **"Revisão por fazer"** quando o conta-km chega aos km da próxima revisão
  ou quando tem uma ordem de revisão por concluir.
- **Fim da viagem**: os km vão para o Odoo pelo n8n (fluxo "Viagem terminada") ou, sem n8n, pelo backend. Em ambos os casos o
  backend vê depois se o carro chegou à revisão e, se ainda não houver ordem aberta, cria a ordem "Revisão" (estado Novo).
- Para testar: `python3 scripts/revisoes.py estado` (km que faltam em cada carro), `python3 scripts/revisoes.py preparar 12-AB-34 10`
  (a revisão desse carro fica a 10 km) e `python3 scripts/revisoes.py repor` (volta aos múltiplos de 15 000 km).

## n8n (orquestração)

Com `N8N_URL` no `.env`, o backend envia os eventos ao n8n (`POST {N8N_URL}/webhook/<evento>`):

- **cliente-registado** (conta criada): cria o cliente em rascunho no SAP s20 com nome, NIF (categoria PT0), email,
  telemóvel, papel de cliente e morada, e devolve `{"draftUuid": ...}`, que o backend guarda (`utilizador.sap_draft_uuid`);
- **cliente-atualizado** (perfil alterado): PATCH ao nome do rascunho e atualização do NIF, email e telemóvel;
- **cliente-apagado** (`DELETE /api/me`): descarta o rascunho no SAP;
- **viagem-terminada** (km no Odoo), **dano-reportado** (dano no Odoo, devolve o id) e, todos os dias às 8h,
  **Documentos dos carros** (alerta na ficha do carro no Odoo) e **Alerta de stock** (peças da oficina abaixo do mínimo:
  alerta na ficha da peça no Odoo; para verificar já, abrir http://localhost:5678/webhook/verificar-stock).

O s20 não deixa ativar o cliente (falta a tabela das moradas com datas), por isso o ciclo de vida é todo sobre o rascunho.
Se o n8n não responder, o backend faz diretamente a parte do Odoo (o SAP fica de fora).

Primeira vez: `python3 app.py` (liga o n8n), abrir http://localhost:5678, criar a conta de dono e a credencial
**"SAP s20"** (Create → Credential → Basic Auth, com o utilizador e a password do SAP). Depois, na raiz do repositório:

- `./n8n.sh importar`: cria a credencial "Odoo DriveNow" com a `ODOO_API_KEY` do `.env` (sem a mostrar), importa e ativa os 7
  fluxos de `infra/n8n/workflows` ligados às credenciais e à base `ODOO_DB`, põe `N8N_URL` no `.env` e reinicia o backend.
  Pode correr-se outra vez sem duplicar nada (por exemplo, depois de uma chave nova do Odoo).
- `./n8n.sh`: mostra se o n8n está a correr, os fluxos ativos e o `N8N_URL` do backend.

## Faturação (Moloni)

No fim de cada viagem (relato de FIM), o backend emite no Moloni um documento com as linhas da viagem.
O tipo de documento, a empresa e a série são parâmetros do `.env`:

| Variável | Valores |
|---|---|
| `MOLONI_COMPANY_ID` | `404033` = empresa DriveNow; `5` = Empresa Demonstração (partilhada); vazio = primeira empresa da conta |
| `MOLONI_TIPO_DOCUMENTO` | `fatura-recibo` (por omissão; exige a série comunicada à AT) ou `documento-interno` (sem valor fiscal) |
| `MOLONI_SERIE_ID` | id da série (`documentSets/getAll`); vazio = primeira série da empresa |
| `MOLONI_FECHAR_DOCUMENTOS` | `false` = rascunho, sem PDF; `true` = finalizado, com PDF |

A série da empresa DriveNow não está comunicada à AT (empresa fictícia; não se comunica em nome de um contribuinte real),
por isso o Moloni recusa nela faturas-recibo, mesmo em rascunho ("Field 'document_set_wsat_id' must be valid").
Aceita **documentos internos**, que não têm valor fiscal e cujo PDF sai com os dados da DriveNow. Para trocar tudo de uma vez:
`./moloni.sh empresa` (DriveNow, documento interno finalizado) ou `./moloni.sh demo` (Empresa Demonstração, fatura-recibo
finalizada). Numa empresa real, com a série comunicada à AT, bastaria `MOLONI_TIPO_DOCUMENTO=fatura-recibo`.

Linhas do documento:

| Linha | Artigo no Moloni (referência) |
|---|---|
| Taxa de entrada | `DN-TAXA` |
| Minutos de viagem (qtd = minutos) | `DN-MIN` |
| Km percorridos (qtd = 1, preço = km × preço/km) | `DN-KM` |
| Uma linha por penalização de dano | `DN-DANO` |

- Os quatro artigos têm de ser criados uma vez no Moloni (**Tabelas → Artigos**), do tipo **Serviço** e com **IVA 23%**.
- Os preços do tarifário **incluem IVA**; no Moloni as linhas levam o preço sem IVA.
- O cliente é criado no Moloni com o NIF do utilizador (ou como "Consumidor final", NIF 999999990, se não tiver NIF).
- Quando o utilizador muda o perfil (`PUT /api/me`), o backend atualiza no Moloni o nome, o email e o telefone do cliente
  (`customers/update`, em segundo plano). Se o NIF mudar, passa a usar o cliente desse NIF (ou cria-o). O cliente
  "Consumidor final" é partilhado e nunca é alterado.
- `MOLONI_FECHAR_DOCUMENTOS=false` (por omissão): o documento fica em **rascunho**, sem PDF (a app mostra "Ver rascunho"). Com `true`, é finalizado e o `faturaPdfUrl` da reserva traz o link do PDF. O campo `faturaTipo` da reserva diz que documento foi criado (`FR` ou `DI`).
- Se o Moloni falhar, a viagem termina na mesma; a reserva fica com `estadoFatura: ERRO` e o motivo em `faturaErro`. Para tentar de novo: `curl -X POST localhost:8080/api/reservas/{id}/faturar`.

## Danos (diagrama 4)

Para cada dano assinalado num relato:

1. **Já registado?** Se o Odoo já tem esse tipo de dano nessa viatura por reparar (estado Novo ou Em curso), é ignorado.
2. **Responsável:** no relato de **fim**, o próprio cliente; no relato de **início**, o **condutor anterior** (a última viagem concluída nessa viatura). Sem condutor anterior, o dano é registado mas não é cobrado.
3. **Penalização:** o custo da tabela de danos, até ao limite da **franquia** (`DRIVENOW_FRANQUIA`, 1000 € por omissão) por viagem.
4. As penalizações do fim vão na fatura da viagem; as cobradas ao condutor anterior têm uma **fatura-recibo à parte**.
5. Um dano de um tipo que **imobiliza o carro** deixa a viatura **"Em reparação"** (indisponível no mapa) até o gestor de frota marcar o registo como **Concluído** no Odoo.

## Regras implementadas

- Um utilizador só pode ter uma reserva ativa; só se reservam viaturas disponíveis (não reservadas nem em reparação).
- Relato de **início**: só com a reserva em `RESERVADA`; passa a `EM_CURSO`.
- Relato de **fim**: só com a reserva em `EM_CURSO`; passa a `CONCLUIDA`, calcula os km da viagem e o preço, e a posição da viatura é atualizada com as coordenadas enviadas. A quilometragem é obrigatória e é registada no Odoo (pelo n8n ou, se o n8n não responder, pelo backend).
- Não há hubs: cada viatura tem uma posição GPS. No primeiro arranque, as viaturas sem posição ficam distribuídas por 30 pontos de Guimarães.
- `disponivel` é `false` enquanto a viatura estiver numa reserva ativa, em reparação, com a revisão por fazer ou com documentos caducados.

## Próximos passos

- `SapClient` (Business Partner, Sales Order)
- Documentação dos carros (seguro, inspeção, IUC) e alertas de validade (diagrama 5)
- Envio da fatura por email

## Comandos úteis

| Ação | Comando (em `~/drivenow`) |
|---|---|
| Arrancar/recompilar tudo | `python3 app.py` (ou `docker compose up -d --build`) |
| Recompilar só o backend | `docker compose up -d --build api` |
| Logs | `docker compose logs -f api` |
| Parar tudo | `python3 app.py parar` (ou `docker compose stop`) |
| Apagar a BD do backend (recomeçar do zero) | `docker compose stop api backend-db && docker compose rm -f backend-db && docker volume rm backend_backend-db && docker volume create backend_backend-db` |

Nunca usar `docker compose down -v` na raiz: apagava também a base do Odoo e os fluxos do n8n.
