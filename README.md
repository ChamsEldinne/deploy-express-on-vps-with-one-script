# Express VPS Setup Script

This repository contains a Bash script that automates the initial setup of a VPS for an Express.js backend.

## What the script does

The script performs these tasks:

1. Verifies that it is being run as `root`.
2. Generates and stores deployment secrets in `/root/.express-secrets`.
3. Prompts for required credentials and keys:
   - SSH public key
   - Google Client ID
   - Google Client Secret
   - Google Android Client ID
   - Mailtrap token
4. Updates the system and installs base packages.
5. Enables unattended security updates.
6. Creates or updates a `deploy` user.
7. Configures SSH access for that user.
8. Prompts you to test SSH login before SSH hardening continues.
9. Generates an SSH key pair for GitHub deploy access.
10. Installs Node.js 20 and PM2.
11. Installs and configures PostgreSQL.
12. Installs and configures Nginx as the reverse proxy.
13. Sets up SSL with Certbot when a domain is available.
14. Sets up UFW and Fail2ban for basic server hardening.
15. Clones your GitHub repository and prepares the app directory.

## Requirements

- Ubuntu or Debian-based VPS
- Root access
- A working SSH public key
- A GitHub repository URL for your backend
- Google and Mailtrap credentials if your app uses them

## Usage

run it as root on your vps:

```bash
chmod +x setup-vps.sh
bash setup-vps.sh
```

## Important notes

- The script is interactive and will pause for you to enter secrets and confirm SSH access.
- It writes generated secrets to `/root/.express-secrets`, so keep that file secure.
- Because it changes SSH, Nginx, SSL, and firewall settings, test it on a fresh VPS first.
- Replace placeholder values like `yourdomain.com` and your GitHub repo URL before running it.



