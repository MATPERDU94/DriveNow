# Ligar tudo (no Ubuntu/WSL): Docker e o projeto "drivenow" (Odoo, n8n, backend e app), e abre o browser
cd ~/drivenow && python3 app.py

# Ver o que está ligado / desligar tudo (os dados ficam guardados)
cd ~/drivenow && python3 app.py estado
cd ~/drivenow && python3 app.py parar

# O mesmo à mão (é o que o app.py faz): todos os contentores estão no docker-compose.yml da raiz
cd ~/drivenow && docker compose up -d --build
cd ~/drivenow && docker compose ps
cd ~/drivenow && docker compose logs -f api      # ou odoo, n8n, app

# Para mexer no código da app (recarrega ao gravar; Ctrl+C volta ao contentor da app)
cd ~/drivenow && python3 app.py dev

# Atualizar um módulo do Odoo depois de mudar o código (ex.: drivenow_oficina; base drivenow na torre, DriveNow no portátil)
cd ~/drivenow && docker compose exec -T odoo odoo -d drivenow -u drivenow_oficina --db_host=odoo-db --db_user=odoo --db_password=odoo --stop-after-init --no-http && docker compose restart odoo

# Uma só vez por PC, ao passar da organização antiga (um docker-compose por pasta) para o projeto drivenow
cd ~/drivenow && ./docker_migrar.sh

# Cópia de segurança do Odoo (base + ficheiros) para infra/odoo/backup/drivenow_<data>.zip; restaurar em http://localhost:8069/web/database/manager
cd ~/drivenow && ./backup_odoo.sh
