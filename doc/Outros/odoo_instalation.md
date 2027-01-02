# Instalação do Odoo – DriveNow

Guia para pôr o Odoo do projeto DriveNow a funcionar numa máquina nova, com a frota, a tabela de custos de danos e o módulo `drivenow_danos`.

## O que está no repositório

| Pasta / ficheiro | Conteúdo |
|---|---|
| `docker-compose.yml` (raiz) | Todos os contentores da DriveNow no projeto Docker `drivenow`: Odoo 19 (`odoo`) e o seu PostgreSQL 16 (`odoo-db`), n8n, backend e app |
| `infra/odoo/addons/drivenow_danos/` | Módulo DriveNow: menu **Frota → Danos** (tabela de custos e registo de danos) |
| `infra/odoo/backup/*.zip` | Backup completo da base de dados (frota, danos, utilizadores, imagens) |
| `doc/CSV/` | `FROTA.csv` (base original) e ficheiros de importação para o Odoo |

> O código (docker-compose e módulo) vem pelo Git. Os **dados** (viaturas, danos registados, utilizadores) estão no backup `.zip`.

---

## 1. Pré-requisitos

- **Git**
- **Docker** com Docker Compose
  - Windows: instalar o **Docker Desktop** e ativar *Settings → Resources → WSL Integration → Ubuntu*
  - Linux: `sudo apt install -y docker.io docker-compose-v2` e depois `sudo usermod -aG docker $USER` (terminar sessão e voltar a entrar)

Para confirmar:

```bash
docker --version
docker compose version
```

## 2. Clonar o repositório

```bash
cd ~
git clone https://github.com/MATPERDU94/DriveNow.git drivenow
```

O repositório é privado, por isso pede autenticação. Usa o utilizador do GitHub e um **token** como password.

Se já tiveres o repositório clonado, basta:

```bash
cd ~/drivenow
git pull
```

## 3. Arrancar o Odoo

Num PC novo, criar primeiro os volumes vazios (uma só vez): `cd ~/drivenow && ./docker_migrar.sh criar`.
Num PC que já tinha a DriveNow com um docker-compose por pasta: `cd ~/drivenow && ./docker_migrar.sh` (mantém os dados).

```bash
cd ~/drivenow
python3 app.py          # ou: docker compose up -d --build
docker compose ps
```

Os contentores `drivenow-odoo-db-1` e `drivenow-odoo-1` (projeto `drivenow` no Docker Desktop) devem estar **Up**. A primeira vez demora uns minutos a descarregar as imagens.

Abrir no browser: **http://localhost:8069**

## 4. Restaurar a base de dados a partir do backup (recomendado)

Com esta opção ficas com tudo igual: frota, tabela de danos, utilizadores e módulo já instalado.

> O passo 2 (`git clone` / `git pull`) tem de ser feito **antes**, porque a base de dados precisa de encontrar o módulo `drivenow_danos` na pasta `addons`.

1. Abrir **http://localhost:8069/web/database/manager**
2. Clicar em **Restore Database**
3. **Master Password**: a master password do Odoo. Numa instalação nova, define-se aqui.
4. **File**: escolher o `.zip` da pasta `infra/odoo/backup/` do projeto
   - No Windows com WSL, a pasta abre-se no Explorador em `\\wsl.localhost\Ubuntu\home\<utilizador>\drivenow\backup`
5. **Database Name**: um nome à escolha (por exemplo `drivenow`)
6. Escolher **This database was copied** e clicar em **Continue**
7. Entrar com o login de administrador da base original

## 5. Alternativa: começar com uma base de dados vazia

Usa esta opção se não tiveres o backup.

1. Abrir **http://localhost:8069**, criar uma base de dados nova (nome, email e password de administrador; idioma Português)
2. **Apps** → procurar **Frota** → **Ativar**
3. Ativar o **modo de programador**: *Definições* → fundo da página → **Ativar o modo de programador**
4. **Apps** → **Atualizar lista de aplicações** → **Atualizar**
5. Apagar o filtro "Apps" na pesquisa, procurar **DriveNow** → **Ativar** no **DriveNow - Danos**
   - Os 16 tipos de dano da tabela de custos entram automaticamente
6. Importar a frota pela ordem indicada, em cada lista: vista de lista → ⚙️ → **Importar registos** → **Testar** → **Importar**

| Ordem | Ficheiro | Onde importar |
|---|---|---|
| 1º | `doc/CSV/Odoo/1_Marcas.csv` | Frota → Configuração → **Fabricantes** |
| 2º | `doc/CSV/Odoo/2_Modelos.csv` | Frota → Configuração → **Modelos** |
| 3º | `doc/CSV/Odoo/3_Veiculos.csv` | Frota → Frota → **Veículos** |

A ordem é obrigatória: cada veículo depende de um modelo, e cada modelo de um fabricante.

## 6. Verificar

- **Frota → Veículos**: 30 viaturas
- **Frota → Danos → Tabela de custos**: 16 tipos de dano, com gravidade, custo e se imobilizam o carro
- **Frota → Danos → Registo de danos**: ocorrências de danos por viatura

---

## Fazer um novo backup

1. **http://localhost:8069/web/database/manager** → **Backup** ao lado da base de dados
2. Master Password, formato **zip (includes filestore)** → **Backup**
3. Copiar o `.zip` para `~/drivenow/infra/odoo/backup/` e fazer commit e push

> O GitHub recusa ficheiros com mais de **100 MB**. Se o backup for maior, partilha-o por outro meio (OneDrive, pen).

## Atualizar o módulo depois de alterações no código

```bash
cd ~/drivenow
git pull
docker compose exec -T odoo odoo -d drivenow -u drivenow_oficina --db_host=odoo-db --db_user=odoo --db_password=odoo --stop-after-init --no-http
docker compose restart odoo
```

(`-d` = nome da base: `drivenow` na torre, `DriveNow` no portátil; `-u` = módulo a atualizar, ex.: `drivenow_danos`.) Também se pode fazer no Odoo, em modo de programador: **Apps** → procurar **DriveNow** → ⋮ → **Atualizar**.

## Comandos úteis

| Ação | Comando (em `~/drivenow`) |
|---|---|
| Arrancar tudo | `python3 app.py` (ou `docker compose up -d`) |
| Parar tudo | `python3 app.py parar` (ou `docker compose stop`) |
| Estado | `docker compose ps` |
| Ver logs do Odoo | `docker compose logs -f odoo` |
| Reiniciar o Odoo | `docker compose restart odoo` |

> ⚠️ **Nunca** usar `docker compose down -v`: o `-v` apaga os volumes, ou seja, a base de dados inteira.

## Problemas comuns

- **O menu "Danos" não aparece**: o módulo não está instalado. Confirma que a pasta `infra/odoo/addons/drivenow_danos` existe e que o `docker-compose.yml` tem a linha `- ./addons:/mnt/extra-addons`. Depois reinicia o Odoo e atualiza a lista de aplicações.
- **A frota desapareceu depois de mexer no `docker-compose.yml`**: confirma que o serviço `db` tem o volume `- odoo-db:/var/lib/postgresql/data`. Os dados continuam no volume; basta repor a linha e fazer `docker compose up -d`.
- **Erro ao apagar um modelo ou fabricante** ("Another model is using the record"): apaga primeiro os veículos, depois os modelos e só depois os fabricantes. Verifica também os registos arquivados (filtro **Arquivado**).
