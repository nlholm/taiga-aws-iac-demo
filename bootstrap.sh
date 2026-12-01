#!/bin/bash
set -euo pipefail

# 1. Install Docker, Compose v2, Nginx, Certbot, and utilities
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y docker.io docker-compose-v2 git curl micro nginx certbot python3-certbot-nginx

systemctl enable --now docker
systemctl enable --now nginx

# 2. Clone the public 3-tier Taiga repository with  modifications for the course project
REPO_DIR="/opt/taiga"
rm -rf "$${REPO_DIR}"
git clone https://github.com/nlholm/taiga-aws-iac-app.git "$${REPO_DIR}"
cd "$${REPO_DIR}"

# 3. Dynamic nip.io domain based on Terraform Elastic IP
DOMAIN="${elastic_ip}.nip.io"

# 4. Configure Nginx reverse proxy for Frontend (9000), Backend API/Admin (8000), and WebSockets (8888)
rm -f /etc/nginx/sites-enabled/default

cat << 'NGINX_EOF' > /etc/nginx/sites-available/taiga.conf
server {
    listen 80 default_server;
    server_name DOMAIN_PLACEHOLDER _;

    client_max_body_size 100M;
    charset utf-8;

    location / {
        proxy_pass http://127.0.0.1:9000;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Scheme $scheme;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }

    location /api {
        proxy_pass http://127.0.0.1:8000/api;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Scheme $scheme;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }

    location /admin {
        proxy_pass http://127.0.0.1:8000/admin;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Scheme $scheme;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }

    location /events {
        proxy_pass http://127.0.0.1:8888/events;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
NGINX_EOF

sed -i "s/DOMAIN_PLACEHOLDER/$${DOMAIN}/g" /etc/nginx/sites-available/taiga.conf
ln -sf /etc/nginx/sites-available/taiga.conf /etc/nginx/sites-enabled/taiga.conf
nginx -t
systemctl reload nginx

# 5. Provision Let's Encrypt HTTPS certificate via Certbot (falls back to HTTP if rate-limited)
SCHEME="http"
WS_SCHEME="ws"
if certbot --nginx -d "$${DOMAIN}" --non-interactive --agree-tos -m "admin@$${DOMAIN}" --redirect; then
    SCHEME="https"
    WS_SCHEME="wss"
fi

# 6. Generate production .env file
cat << ENV_EOF > .env
TAIGA_SCHEME=$${SCHEME}
TAIGA_DOMAIN=$${DOMAIN}
SUBPATH=""
WEBSOCKETS_SCHEME=$${WS_SCHEME}
SECRET_KEY="$(openssl rand -hex 32)"

POSTGRES_HOST=${db_host}
POSTGRES_DB=${db_name}
POSTGRES_USER=${db_user}
POSTGRES_PASSWORD=${db_password}
POSTGRES_PORT=5432
PGSSLMODE=require

RABBITMQ_USER=taiga
RABBITMQ_PASS="$(openssl rand -hex 16)"
RABBITMQ_VHOST=taiga
RABBITMQ_ERLANG_COOKIE="$(openssl rand -hex 16)"

EMAIL_BACKEND=console
EMAIL_HOST=localhost
EMAIL_PORT=587
EMAIL_DEFAULT_FROM=admin@$${DOMAIN}
ENABLE_TELEMETRY=False
ATTACHMENTS_MAX_AGE=360
ENV_EOF

# 7. Start Taiga containers
docker compose up -d

# 8. Wait for database migrations to finish, then ensure admin user and password are set
sleep 45

docker compose exec -T taiga-back python manage.py migrate --noinput || true
docker compose exec -T taiga-back python manage.py loaddata initial_user --noinput || true
docker compose exec -T taiga-back python manage.py loaddata initial_project_templates --noinput || true

docker compose exec -T taiga-back python manage.py shell -c "
from django.contrib.auth import get_user_model
User = get_user_model()
u, _ = User.objects.get_or_create(username='admin')
u.email = 'admin@$${DOMAIN}'
u.full_name = 'Admin'
u.is_active = True
u.is_superuser = True
u.is_staff = True
u.is_system = False
u.set_password('${admin_password}')
u.save()
" || true
