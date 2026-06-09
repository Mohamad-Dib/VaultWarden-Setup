# VaultWarden

Self-hosted [Vaultwarden](https://github.com/dani-garcia/vaultwarden) (a Bitwarden-compatible
password-manager server) deployment, with an automated backup script that syncs offsite via rclone.

## Setup

```bash
# 1. Configure environment
cp .env.example .env
# edit .env — set DOMAIN and generate an ADMIN_TOKEN:
docker run --rm -it vaultwarden/server /vaultwarden hash

# 2. Start
docker compose up -d
```

The container listens on `127.0.0.1:8000` — put a reverse proxy (Caddy/nginx/Traefik) with
TLS in front of it for `DOMAIN`.

## Backups

`backup-vaultwarden.sh` snapshots the SQLite DB (WAL-safe via `.backup`), copies the
token-signing keys, attachments, sends and config, archives them, and syncs offsite with
rclone. Configure via env vars (see `.env.example`) and run from cron:

```cron
0 3 * * * /path/to/backup-vaultwarden.sh >> /var/log/vw-backup.log 2>&1
```

## Security notes

- **`vw-data/` is never committed** — it holds the encrypted database, the `rsa_key.pem`
  private key, and `config.json` (which contains live SMTP/admin secrets). See `.gitignore`.
- **`.env` is never committed** — only `.env.example` is.
- Back up `vw-data/` securely; losing `rsa_key.pem` invalidates all existing sessions.
