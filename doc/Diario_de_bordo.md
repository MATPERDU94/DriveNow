24/09/2026
Arranque do projeto: Formação do grupo e escolha do tema, inspirado na vertente autónoma da Bolt com carros conduzidos pelos próprios clientes em Guimarães.

30/09/2026
Base técnica inicial: Criação do projeto base do backend em Spring Boot no repositório GitHub.

02/10/2026
Dados e primeiro protótipo: Criação dos ficheiros CSV da frota (FROTA.csv) e dos hubs de estacionamento (HUB.csv), e primeira versão do frontend com a listagem de viaturas elétricas.

07/10/2026
Continuação do trabalho realizado na aula anterior.

14/10/2026
Reorganização do repositório: Remoção das pastas iniciais do protótipo (frontend, backend e data), para recomeçar com uma estrutura nova.

21/10/2026
Continuação do trabalho realizado na aula anterior.

25/10/2026
Continuação do trabalho realizado na aula anterior.

28/10/2026
Modelação do processo: Primeiros diagramas de atividades em PlantUML (login e registo, registo da reserva, aluguer do carro e entrega do carro), reorganização das pastas doc, frontend e backend, e notas de revisão dos diagramas (rever as cobranças na entrega do carro e o registo da reserva).

30/10/2026
Continuação do trabalho realizado na aula anterior.

31/10/2026
Diagramas: Correção do diagrama de aluguer do carro.

03/11/2026
Mockups e app: Ecrã de login e ajustes de design do protótipo, na preparação do MA1.

04/11/2026 (MA1)
Aula de avaliação: Indicação do docente para descomplicar a estrutura geral do projeto e eliminar o conceito de hubs de estacionamento, simplificando a arquitetura do trabalho.

05/11/2026 a 10/11/2026
Base técnica e integrações: Configuração do Odoo 19 em Docker com 30 viaturas e módulo drivenow_danos (danos e tarifário), backend Spring Boot (mapa GPS, reservas, relatos, danos, preço), ligação ao Moloni, coleção Postman com o SAP e refazer dos diagramas 1 a 5.
Decisões de arquitetura: Substituição do React pelo SAP Build Apps, adoção do n8n para orquestração e definição do Odoo como referência das viaturas (dado que os produtos do s20 são da Global Bike).

11/11/2026
Acompanhamento e documentação: Aula com atualização do plano e criação do documento não técnico doc/Funcionamento_DriveNow.md (ver ata de 11/11), com aceitação da arquitetura v2 e avaliação positiva do uso do Odoo para a frota.
SAP BTP e Build Apps: Configuração de conta SAP BTP trial, login próprio, permissões e projeto DriveNow, juntamente com túnel Cloudflare, CORS no backend e primeiro ecrã com carros reais. O booster automático falhou no identity provider (configurado manualmente), e foi anunciada a descontinuação da edição gratuita do Build Apps.
Pagamentos simulados e Moloni: Testes de pagamentos simulados via scripts/testar_fluxo.sh (aprovado, recusado, dívida que bloqueia reservas e nova cobrança), adiando o frontend para priorizar integrações. Preenchidos os dados da empresa no Moloni, com pedido ao Prof. Rui Dinis de um subutilizador das Finanças para registo da série na AT.

16/11/2026
Documentos dos carros (Diagrama 5): Registo de 90 documentos (seguro, inspeção e IUC) como contratos de viatura no Odoo, com bloqueio no backend, alerta diário no n8n e renovação testada. O alerta passa a ser uma nota no carro, sem envio de email.
Orquestração com n8n: Instalação do n8n em Docker com os fluxos cliente registado → SAP, viagem terminada → Odoo e dano reportado → Odoo, exportados para infra/n8n/workflows. Resolvida a ausência de resposta do n8n ao backend (que pedia HTTP/2 em Java) forçando HTTP/1.1, com gravação direta de km e danos pelo backend se o n8n falhar.
Integração SAP: Criação de cliente pela API em rascunho com papel de cliente (FLCU01) e morada, e exportação da coleção do Postman para o repositório. A ativação falha com CHECK_TABLE_MISSING (configuração do s20) e a API_BUSINESS_PARTNER não está ativa, ficando a questão registada para o docente.

17/11/2026
Aplicação em React: Desenvolvimento da app em React a partir dos mockups (src/frontend) ligada ao backend, cobrindo entrar, criar conta, mapa, reserva, viagem, estado do carro no início e no fim, viagem terminada, viagens e faturas, perfil, modo demonstração e versão num só ficheiro. Inclui confirmação prévia antes de reservar com dados do carro por o tempo contar desde a reserva, em substituição do SAP Build Apps (confirmado na PL de 18/11).
Ambiente do portátil e cópia de segurança: Preparação do portátil com Odoo, backend e app, e criação de cópia de segurança do Odoo (frota, danos e documentos). Corrigido erro 404 No database is selected no backend ajustando ODOO_DB para "DriveNow", nome da base de dados no portátil.

18/11/2026
Aula PL: Sessão prática com o docente (conforme ata de 18/11), com validação do React, Moloni em pausa (registo na AT tratado pelo regente), pagamentos apenas com cartões fictícios e contagem do tempo desde a reserva com confirmação prévia. Definido o acréscimo de preço por km, trajeto simulado, revisões por km e oficina com stock de peças, ficando para a próxima aula a definição das responsabilidades de cada sistema.
Mapa e bloqueio por documentos: Migração do mapa da app para o OpenStreetMap após o CARTO passar a exigir chave (API KEY REQUIRED), e criação do script scripts/bloquear_carros.py para testar o bloqueio por documentos caducados.
Aula online e revisão adicional com o docente: Atualizações do que foi discutido na última aula online (com apenas um elemento do grupo presente), apresentação de dificuldades ao professor, revisão das alterações com o professor avaliador e demonstração do trabalho realizado até ao momento. Alerta do professor para considerar alterar a base de dados para MySQL (por potencial maior resiliência), referência exemplificativa de 0,30 $ por km, pedido para a semana seguinte da relação entre Moloni, SAP e middleware, e definição/finalização da tabela mestre.

20/11/2026
Requisitos e documentação v3: Atualizados os requisitos (RF18 a RF20, RI10 a RI12, RNF11 e RNF12), plano e funcionamento não técnico, com novas secções de revisões e oficina. Criada a documentação v3 (arquitetura v3, diagramas 1 a 7, com os novos diagramas 6 Revisões por km e 7 Armazém e compras, e o documento "Oficina, revisões e peças"), movendo as versões antigas para doc/Diagramas/old version.
Decisões e notas: Moloni marcado como em pausa e SAP Build Apps como abandonado; o aviso dos documentos passa a ser uma nota no carro, sem envio de email. Diagramas 2 e 4 divididos (2a/2b e 4a/4b) por serem extensos, e nas revisões de carros elétricos não há troca de óleo. Objeto do Git corrompido no portátil resolvido com git fsck.
Revisões por km (Diagrama 6): Atualizado o módulo drivenow_danos (19.0.1.3.0) com os km da próxima revisão, o serviço "Revisão" e o menu Frota → Revisões, acompanhado do script scripts/revisoes.py. O backend retira do mapa os carros com "Revisão por fazer".
Regras e funcionamento das revisões: Revisão a cada 15 000 km para os 30 carros; ao atualizar o módulo, cada carro fica com o múltiplo de 15 000 km seguinte, e ao concluir uma ordem, a próxima passa para mais 15 000 km. A criação da ordem de revisão é feita pelo backend (sem n8n), e os menus novos no Odoo só surgem após recarregar a página.
Trajeto da viagem: A reserva guarda os locais de início e de fim, o backend pede o percurso pelas ruas ao serviço de rotas OSRM e guarda-o, e o resumo da viagem apresenta o mapa do trajeto. Trajeto simulado por falta de seguimento GPS, sendo os km cobrados os do painel; se o OSRM não responder, a viagem termina na mesma e a app mostra a linha reta.
Preço por km: Adicionado campo no tarifário do Odoo (4_precos.csv), com a reserva a guardar os km iniciais e exigindo os km do painel no fim, segundo a fórmula taxa + minutos × preço/min + km × preço/km + penalizações, visível na app no mapa, na confirmação e no resumo. Escalões por taxa de entrada em 0,10 €, 0,15 € (a maioria), 0,25 € e 0,40 €; os km do painel não podem ser inferiores aos iniciais nem exceder 1000 km, e o Odoo tem de arrancar antes do backend (caso contrário surge "Não foi possível contactar o Odoo").

25/11/2026
App React (passo 6): Melhorias no frontend com o teclado e as cores dos ecrãs, integradas por pull request (#1). Criação do script app.py, que liga o Docker, o Odoo, o backend e a app com um só comando (python3 app.py).

27/11/2026
Oficina e peças (diagrama 7): Criação do módulo drivenow_oficina no Odoo, com o armazém da oficina, 11 peças, fornecedores e propostas de compra automáticas quando o stock desce abaixo do mínimo. Documento "Oficina, revisões e peças" atualizado. Falta instalar e testar o módulo.

02/12/2026
Documentação: Atualização do diário de bordo.

07/12/2026
Ambiente num segundo computador: Instalação do Odoo, do backend e da app em Docker. O backup do Odoo de 17/11 não restaurava, porque foi feito com o PostgreSQL 18 e o Odoo usa o 16; corrigido retirando do ficheiro os três comandos que o PostgreSQL 16 não conhece. Atualizado o módulo drivenow_danos na base restaurada (faltavam os campos das revisões por km) e carregados os preços por km a partir de 4_precos.csv. Backend ligado ao Odoo com as 30 viaturas e app a funcionar.
Preparação do MA2: Coleção do Postman com a escrita no Moloni (inserir, consultar com filtros, atualizar e apagar clientes, artigos e faturas-recibo em rascunho, como indicado pelo docente) e slides da apresentação.
Problema: O diagrama 4a desapareceu do repositório, porque o nome do ficheiro tinha dois pontos (":"), que o Windows não aceita. Reposto com o nome "4a - Danos - registo e cobrança".