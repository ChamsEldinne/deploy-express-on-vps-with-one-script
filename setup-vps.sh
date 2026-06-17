#!/bin/bash

# =============================================================================
# express Backend - Secure VPS Setup Script v2
# Domain: yourdomain.com
# Run as: root
# Usage: bash setup-vps.sh
# =============================================================================

set -euo pipefail  # Exit on error, undefined vars, pipe failures

# ─── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()     { echo -e "${GREEN}[✔]${NC} $1"; }
info()    { echo -e "${BLUE}[→]${NC} $1"; }
warn()    { echo -e "${YELLOW}[!]${NC} $1"; }
error()   { echo -e "${RED}[✘]${NC} $1"; exit 1; }
section() {
  echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BLUE}  $1${NC}"
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"
}

# ─── Safety Check ─────────────────────────────────────────────────────────────
if [ "$EUID" -ne 0 ]; then
  error "Please run this script as root: bash setup-vps.sh"
fi

# ─── Config ───────────────────────────────────────────────────────────────────
DEPLOY_USER="deploy"
DOMAIN="yourdomain.com"
APP_PORT=8080
REPO="your github ssh link ex: git@github.com:user/example.git  "
APP_DIR="/var/www/backend"

DB_NAME="db"
DB_USER="db_user"

# Auto-generate strong secrets
DB_PASS=$(openssl rand -base64 32 | tr -d '/+=' | head -c 32)
REDIS_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | head -c 32)
JWT_SECRET=$(openssl rand -base64 48 | tr -d '/+=' | head -c 48)
DEPLOY_PASS=$(openssl rand -base64 16 | tr -d '/+=' | head -c 16)
EMAIL_VERIFICATION_SECRET=$(openssl rand -base64 48 | tr -d '/+=' | head -c 48)
# Save secrets to a file only root can read
SECRETS_FILE="/root/.express-secrets"
cat > "$SECRETS_FILE" <<SECRETS
# express Backend — Generated Secrets
# Generated: $(date)
# Keep this file safe!

DEPLOY_USER=$DEPLOY_USER
DEPLOY_PASS=$DEPLOY_PASS
DB_NAME=$DB_NAME
DB_USER=$DB_USER
DB_PASS=$DB_PASS
REDIS_PASSWORD=$REDIS_PASSWORD
JWT_SECRET=$JWT_SECRET
EMAIL_VERIFICATION_SECRET=$EMAIL_VERIFICATION_SECRET
SECRETS
chmod 600 "$SECRETS_FILE"
log "Secrets generated and saved to $SECRETS_FILE"

# ─── Step 0: Collect Credentials ──────────────────────────────────────────────
section "0 — Collecting Required Info"

echo -e "${YELLOW}Paste your SSH public key (starts with ssh-ed25519 or ssh-rsa),${NC}"
echo -e "${YELLOW}then press ENTER, then Ctrl+D:${NC}\n"
SSH_PUBLIC_KEY=$(cat)
[ -z "$SSH_PUBLIC_KEY" ] && error "No SSH public key provided. Aborting."
log "SSH public key received."

echo ""
echo -e "${YELLOW}Enter your Google Client ID:${NC}"
read -r GOOGLE_CLIENT_ID

echo -e "${YELLOW}Enter your Google Client Secret:${NC}"
read -r GOOGLE_CLIENT_SECRET

echo -e "${YELLOW}Enter your Google Android Client ID:${NC}"
read -r GOOGLE_ANDROID_CLIENT_ID

echo -e "${YELLOW}Enter your Mailtrap Token:${NC}"
read -r MAILTRAP_TOKEN

# Append to secrets file
cat >> "$SECRETS_FILE" <<SECRETS
GOOGLE_CLIENT_ID=$GOOGLE_CLIENT_ID
GOOGLE_CLIENT_SECRET=$GOOGLE_CLIENT_SECRET
GOOGLE_ANDROID_CLIENT_ID=$GOOGLE_ANDROID_CLIENT_ID
MAILTRAP_TOKEN=$MAILTRAP_TOKEN
SECRETS

# ─── Step 1: System Update & Base Packages ────────────────────────────────────
section "1/12 — System Update & Base Packages"
apt update -y && apt upgrade -y
apt install -y curl wget git unzip htop ufw fail2ban unattended-upgrades
log "Base packages installed."

# Enable automatic security updates
cat > /etc/apt/apt.conf.d/20auto-upgrades <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
log "Automatic security updates enabled."

# ─── Step 2: Create deploy user ───────────────────────────────────────────────
section "2/12 — Creating Deploy User"
if id "$DEPLOY_USER" &>/dev/null; then
  warn "User '$DEPLOY_USER' already exists. Updating password."
  echo "$DEPLOY_USER:$DEPLOY_PASS" | chpasswd
else
  useradd -m -s /bin/bash "$DEPLOY_USER"
  echo "$DEPLOY_USER:$DEPLOY_PASS" | chpasswd
  usermod -aG sudo "$DEPLOY_USER"
  log "User '$DEPLOY_USER' created."
fi

# Setup SSH authorized_keys
mkdir -p /home/$DEPLOY_USER/.ssh
echo "$SSH_PUBLIC_KEY" > /home/$DEPLOY_USER/.ssh/authorized_keys
chown -R $DEPLOY_USER:$DEPLOY_USER /home/$DEPLOY_USER/.ssh
chmod 700 /home/$DEPLOY_USER/.ssh
chmod 600 /home/$DEPLOY_USER/.ssh/authorized_keys
log "SSH key configured for $DEPLOY_USER."

# ─── Step 3: Verify SSH Key Works BEFORE hardening ────────────────────────────
section "3/12 — SSH Key Verification"
echo ""
echo -e "${YELLOW}════════════════════════════════════════════════════════════${NC}"
echo -e "${YELLOW}  IMPORTANT: Test your SSH key NOW before we harden SSH    ${NC}"
echo -e "${YELLOW}════════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  Open a ${GREEN}new terminal${NC} on your local machine and run:"
echo -e "  ${GREEN}ssh deploy@$(curl -s ifconfig.me 2>/dev/null || echo YOUR_VPS_IP)${NC}"
echo ""
echo -e "  If login succeeds, come back here and press ENTER to continue."
echo -e "  If it fails, press Ctrl+C NOW to abort before you get locked out."
echo ""
read -p "Press ENTER only after confirming SSH login works as deploy..."
log "SSH key verified by user."

# ─── Step 4: Generate GitHub Deploy Key ───────────────────────────────────────
section "4/12 — Generating GitHub Deploy Key"
if [ ! -f /home/$DEPLOY_USER/.ssh/id_ed25519 ]; then
  sudo -u $DEPLOY_USER ssh-keygen -t ed25519 -C "github-vps" -f /home/$DEPLOY_USER/.ssh/id_ed25519 -N ""
  log "SSH keypair generated."
else
  warn "Deploy key already exists. Skipping."
fi

echo ""
echo -e "${YELLOW}════════════════════════════════════════════════════════${NC}"
echo -e "${YELLOW}  ACTION REQUIRED: Add this key to GitHub              ${NC}"
echo -e "${YELLOW}  Repo → Settings → Deploy keys → Add deploy key       ${NC}"
echo -e "${YELLOW}════════════════════════════════════════════════════════${NC}"
echo ""
cat /home/$DEPLOY_USER/.ssh/id_ed25519.pub
echo ""
read -p "Press ENTER after you've added the key to GitHub..."

# ─── Step 5: Node.js & PM2 ────────────────────────────────────────────────────
section "5/12 — Installing Node.js & PM2"
if ! command -v node &>/dev/null; then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt install -y nodejs
  log "Node.js $(node -v) installed."
else
  log "Node.js already installed: $(node -v)"
fi

npm install -g pm2
log "PM2 installed."

# ─── Step 6: PostgreSQL ───────────────────────────────────────────────────────
section "6/12 — Setting Up PostgreSQL"
apt install -y postgresql postgresql-contrib
systemctl enable postgresql
systemctl start postgresql

sudo -u postgres psql <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '${DB_USER}') THEN
    CREATE USER ${DB_USER} WITH PASSWORD '${DB_PASS}';
  END IF;
END
\$\$;

SELECT 'CREATE DATABASE ${DB_NAME} OWNER ${DB_USER}'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '${DB_NAME}')\gexec

GRANT ALL PRIVILEGES ON DATABASE ${DB_NAME} TO ${DB_USER};
ALTER DATABASE ${DB_NAME} OWNER TO ${DB_USER};
SQL

# Restrict PostgreSQL to localhost only
PG_HBA=$(find /etc/postgresql -name pg_hba.conf | head -1)
PG_CONF=$(find /etc/postgresql -name postgresql.conf | head -1)
sed -i "s/^#listen_addresses.*/listen_addresses = 'localhost'/" "$PG_CONF"
systemctl restart postgresql
log "PostgreSQL ready and restricted to localhost."

# ─── Step 7: Docker & Redis ───────────────────────────────────────────────────
section "7/12 — Installing Docker & Redis"
if ! command -v docker &>/dev/null; then
  curl -fsSL https://get.docker.com | sh
  systemctl enable docker
  systemctl start docker
  log "Docker installed."
else
  log "Docker already installed."
fi

usermod -aG docker $DEPLOY_USER

# Create isolated Docker network (not accessible from host network)
docker network create backend-net 2>/dev/null || true

if [ "$(docker ps -aq -f name=redis)" ]; then
  warn "Redis container already exists. Recreating with secure config..."
  docker stop redis && docker rm redis
fi

docker run -d \
  --name redis \
  --restart unless-stopped \
  --network backend-net \
  -p 127.0.0.1:6379:6379 \
  redis:latest \
  redis-server --requirepass "$REDIS_PASSWORD" --bind 0.0.0.0 --protected-mode no

log "Redis started — localhost only, password protected."

# ─── Step 8: Clone & Setup App ────────────────────────────────────────────────
section "8/12 — Cloning & Configuring App"
mkdir -p /var/www
chown -R $DEPLOY_USER:$DEPLOY_USER /var/www

sudo -u $DEPLOY_USER ssh-keyscan -H github.com >> /home/$DEPLOY_USER/.ssh/known_hosts 2>/dev/null

if [ -d "$APP_DIR" ]; then
  warn "App directory exists. Pulling latest..."
  sudo -u $DEPLOY_USER git -C "$APP_DIR" pull
else
  sudo -u $DEPLOY_USER git clone "$REPO" "$APP_DIR"
  log "Repository cloned."
fi

# Write .env — permissions restricted to deploy user only
cat > "$APP_DIR/.env" <<ENV
DATABASE=${DB_NAME}
DATABASE_USER=${DB_USER}
DATABASE_PASSWORD=${DB_PASS}
DATABASE_PORT=5432
DATABASE_HOST=localhost
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_PASSWORD=${REDIS_PASSWORD}
JWT_SECRET=${JWT_SECRET}
EMAIL_VERIFICATION_SECRET=${EMAIL_VERIFICATION_SECRET}
JWT_EXPIRE=7d
NODE_ENV=production
GOOGLE_CLIENT_ID=${GOOGLE_CLIENT_ID}
GOOGLE_CLIENT_SECRET=${GOOGLE_CLIENT_SECRET}
GOOGLE_ANDROID_CLIENT_ID=${GOOGLE_ANDROID_CLIENT_ID}
MAILTRAP_TOKEN=${MAILTRAP_TOKEN}
ENV

chown $DEPLOY_USER:$DEPLOY_USER "$APP_DIR/.env"
chmod 600 "$APP_DIR/.env"  # Only deploy user can read it
log ".env written with restricted permissions."

cd "$APP_DIR"
sudo -u $DEPLOY_USER npm install --omit=dev
NODE_ENV=production sudo -u $DEPLOY_USER npx sequelize-cli db:migrate
NODE_ENV=production sudo -u $DEPLOY_USER npx sequelize-cli db:seed:all
log "Dependencies installed, migrations and seeds applied."

# ─── Step 9: PM2 Start App ────────────────────────────────────────────────────
section "9/12 — Starting App with PM2"
sudo -u $DEPLOY_USER pm2 delete api 2>/dev/null || true

cd "$APP_DIR"
# Use npm start (production) not npm run dev
sudo -u $DEPLOY_USER pm2 start "npm start" --name api --time
sudo -u $DEPLOY_USER pm2 save
sudo env PATH=$PATH:/usr/bin pm2 startup systemd -u $DEPLOY_USER --hp /home/$DEPLOY_USER
log "App started with PM2 in production mode."

# ─── Step 10: Nginx ───────────────────────────────────────────────────────────
section "10/12 — Configuring Nginx"
apt install -y nginx
systemctl enable nginx

cat > /etc/nginx/sites-available/api <<NGINX
server {
    listen 80;
    server_name ${DOMAIN};

    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;

    # Hide Nginx version
    server_tokens off;

    # Gzip
    gzip on;
    gzip_types text/plain application/json application/javascript text/css;

    # Rate limiting
    limit_req_zone \$binary_remote_addr zone=api:10m rate=30r/m;
    limit_req zone=api burst=20 nodelay;

    location / {
        proxy_pass http://127.0.0.1:${APP_PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_cache_bypass \$http_upgrade;

        # Timeouts
        proxy_connect_timeout 60s;
        proxy_send_timeout    60s;
        proxy_read_timeout    60s;
    }
}
NGINX

ln -sf /etc/nginx/sites-available/api /etc/nginx/sites-enabled/api
rm -f /etc/nginx/sites-enabled/default
nginx -t && systemctl reload nginx
log "Nginx configured."

# ─── Step 11: SSL & Firewall ──────────────────────────────────────────────────
section "11/12 — SSL Certificate & Firewall"
apt install -y certbot python3-certbot-nginx

certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email \
  || warn "Certbot failed — make sure DNS points to this IP, then run: sudo certbot --nginx -d $DOMAIN"

# UFW rules — deny everything except SSH and Nginx
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw deny 6379    # Redis — extra safety layer
ufw deny 5432    # PostgreSQL — extra safety layer
ufw --force enable
log "Firewall configured — only SSH and Nginx are open."

# ─── Step 12: Harden SSH & Setup fail2ban ─────────────────────────────────────
section "12/12 — SSH Hardening & fail2ban"

# Backup original SSH config
cp /etc/ssh/sshd_config /etc/ssh/sshd_config.bak

# Apply hardening
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/'           /etc/ssh/sshd_config
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/'  /etc/ssh/sshd_config
sed -i 's/^#\?X11Forwarding.*/X11Forwarding no/'               /etc/ssh/sshd_config
sed -i 's/^#\?MaxAuthTries.*/MaxAuthTries 3/'                   /etc/ssh/sshd_config

# Handle Ubuntu override files
for f in /etc/ssh/sshd_config.d/*.conf; do
  [ -f "$f" ] && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' "$f"
done

# Add missing lines
grep -q "^PermitRootLogin"        /etc/ssh/sshd_config || echo "PermitRootLogin no"          >> /etc/ssh/sshd_config
grep -q "^PasswordAuthentication" /etc/ssh/sshd_config || echo "PasswordAuthentication no"   >> /etc/ssh/sshd_config
grep -q "^PubkeyAuthentication"   /etc/ssh/sshd_config || echo "PubkeyAuthentication yes"    >> /etc/ssh/sshd_config
grep -q "^MaxAuthTries"           /etc/ssh/sshd_config || echo "MaxAuthTries 3"               >> /etc/ssh/sshd_config

sshd -t && systemctl restart sshd && log "SSH hardened." \
  || error "sshd config test failed. Check /etc/ssh/sshd_config manually."

# Configure fail2ban for SSH
cat > /etc/fail2ban/jail.local <<F2B
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled  = true
port     = ssh
logpath  = %(sshd_log)s
backend  = %(sshd_backend)s
maxretry = 3
bantime  = 24h

[nginx-http-auth]
enabled = true

[nginx-limit-req]
enabled  = true
filter   = nginx-limit-req
logpath  = /var/log/nginx/error.log
maxretry = 10
F2B

systemctl enable fail2ban
systemctl restart fail2ban
log "fail2ban configured — SSH brute force protection active."

# ─── Done ─────────────────────────────────────────────────────────────────────
section "✅ Setup Complete!"
echo -e "${GREEN}Your Massar backend is live at: https://${DOMAIN}${NC}"
echo ""
echo -e "${YELLOW}════════════════════════════════════════════════════${NC}"
echo -e "${YELLOW}  Your generated secrets are saved at:             ${NC}"
echo -e "${YELLOW}  $SECRETS_FILE (only root can read this)          ${NC}"
echo -e "${YELLOW}════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${BLUE}Useful commands:${NC}"
echo -e "  • App logs:          ${YELLOW}sudo -u deploy pm2 logs api${NC}"
echo -e "  • Restart app:       ${YELLOW}sudo -u deploy pm2 restart api${NC}"
echo -e "  • Nginx status:      ${YELLOW}systemctl status nginx${NC}"
echo -e "  • PostgreSQL shell:  ${YELLOW}sudo -u postgres psql${NC}"
echo -e "  • Redis logs:        ${YELLOW}docker logs redis${NC}"
echo -e "  • Banned IPs:        ${YELLOW}sudo fail2ban-client status sshd${NC}"
echo -e "  • View secrets:      ${YELLOW}sudo cat $SECRETS_FILE${NC}"
echo ""
warn "Your .env and secrets use auto-generated passwords. Back up $SECRETS_FILE now!"