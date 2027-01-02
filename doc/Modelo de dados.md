# DriveNow — Modelo de dados

O backend guarda numa base PostgreSQL só o que é da app: contas, meios de pagamento, reservas, relatos, cobranças, trajetos e posições dos carros. Os dados mestre dos carros, dos danos e da oficina ficam no Odoo; os documentos de faturação no Moloni; o cliente, em rascunho, no SAP s20. O backend guarda apenas o identificador de cada registo nesses sistemas.

Diagrama: `doc/Diagramas/9 - Modelo de dados.png` (código em `doc/Diagramas/src/9 - Modelo de dados.puml`). As tabelas são criadas pelo Hibernate a partir das entidades JPA do backend (`src/backend/src/main/java/pt/drivenow`).

## Onde vive cada dado mestre

| Dado | Sistema dono | O que o backend guarda |
| --- | --- | --- |
| Carros (matrícula, modelo, km, próxima revisão, preços) | Odoo (`fleet.vehicle`) | `reserva.viatura_odoo_id`, `posicao_viatura.viatura_odoo_id` e uma cópia da matrícula e dos preços no momento da reserva |
| Tipos de dano e custos | Odoo (`fleet.service.type`) | `relato_dano.tipo_dano_odoo_id` e uma cópia do nome |
| Danos registados, revisões e peças usadas | Odoo (`fleet.vehicle.log.services`) | `relato_dano.odoo_registo_id` |
| Contas dos clientes | Backend (`utilizador`) | — |
| Cliente para faturação | Moloni (`customers`) | `utilizador.moloni_cliente_id` |
| Documentos da viagem e da penalização | Moloni (`internalDocuments` ou `invoiceReceipts`) | `reserva.moloni_documento_id`, `fatura_tipo`, `fatura_numero`, `fatura_pdf_url`; `relato_dano.moloni_documento_id` |
| Cliente no SAP (rascunho) | SAP s20 (`C_BusinessPartner`) | `utilizador.sap_draft_uuid` |

Os preços são copiados para a reserva quando ela é criada: uma mudança de tarifário no Odoo não altera viagens já feitas.

## Tabelas do backend

| Tabela | Para que serve | Regras principais |
| --- | --- | --- |
| `utilizador` | Conta do cliente | Email único; password com BCrypt; ao apagar a conta, nome, email, NIF, telefone e password são retirados e fica a data em `apagada_em` |
| `meio_pagamento` | Cartão ou conta bancária do cliente (um por conta) | Só os últimos 4 dígitos; `recusa_simulada` serve para testar pagamentos recusados |
| `reserva` | Reserva e viagem, do início ao documento do Moloni | Estados: RESERVADA → EM_CURSO → CONCLUIDA (ou CANCELADA); guarda km, minutos, valores, estado do pagamento e do documento |
| `relato` | Estado do carro no início e no fim da viagem | No máximo um de cada tipo (INICIO, FIM) por reserva |
| `relato_dano` | Cada dano indicado num relato | A penalização é cobrada ao próprio cliente (relato de fim) ou ao condutor anterior (`reserva_responsavel_id`, relato de início) |
| `cobranca` | Cada cobrança: viagem ou penalização | EM_DIVIDA bloqueia novas reservas até ser paga; conta as tentativas |
| `trajeto` | Rota da viagem (OSRM) para o mapa do resumo | Um por reserva |
| `posicao_viatura` | Última posição de cada carro no mapa | Uma linha por carro do Odoo |

## Estados

| Campo | Valores |
| --- | --- |
| `reserva.estado` | RESERVADA, EM_CURSO, CONCLUIDA, CANCELADA |
| `reserva.estado_pagamento` | PENDENTE, PAGO, EM_DIVIDA |
| `reserva.estado_fatura`, `relato_dano.estado_fatura` | PENDENTE, RASCUNHO, EMITIDA, ERRO |
| `reserva.fatura_tipo` | FR (fatura-recibo), DI (documento interno) |
| `cobranca.tipo` / `cobranca.estado` | VIAGEM, PENALIZACAO / PAGA, EM_DIVIDA |
| `relato.tipo` | INICIO, FIM |
| `meio_pagamento.tipo` | CARTAO, CONTA_BANCARIA |

`utilizador.sap_business_partner_id` fica vazio: no s20 o cliente não pode ser ativado, por isso só existe o rascunho identificado por `sap_draft_uuid`.
