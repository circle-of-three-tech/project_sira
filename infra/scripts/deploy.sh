#!/usr/bin/env bash
# ─────────────────────────────────────────────
#  Sira — Production Deploy Script
#  Run on your VPS: bash infra/scripts/deploy.sh
#  Or from CI: ssh user@vps 'cd /opt/sira && bash infra/scripts/deploy.sh'
# ─────────────────────────────────────────────

set -e

BOLD='\033[1m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log()  { echo -e "${BOLD}[deploy]${NC} $1"; }
ok()   { echo -e "${GREEN}  ✓${NC} $1"; }
warn() { echo -e "${YELLOW}  !${NC} $1"; }

COMPOSE="docker compose -f infra/docker/docker-compose.yml -f infra/docker/docker-compose.prod.yml"

log "Starting Sira production deploy..."

# ── Pull latest code ──────────────────────────
log "Pulling latest code..."
git pull origin main
ok "Code updated"

# ── Build images ──────────────────────────────
log "Building service images..."
$COMPOSE build --no-cache
ok "Images built"

# ── Run DB migrations ─────────────────────────
log "Running database migrations..."
$COMPOSE run --rm --no-deps api node dist/scripts/migrate.js
ok "Migrations complete"

# ── Rolling restart (zero downtime) ───────────
log "Restarting services..."

SERVICES=(orchestrator agent pipeline ingest api)
for svc in "${SERVICES[@]}"; do
  log "  Restarting $svc..."
  $COMPOSE up -d --no-deps --force-recreate "$svc"
  sleep 3
  ok "  $svc restarted"
done

# Always restart nginx last
$COMPOSE up -d --no-deps --force-recreate nginx
ok "nginx restarted"

# ── Health check ──────────────────────────────
log "Running health checks..."
sleep 5

HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost/health)
if [ "$HEALTH" = "200" ]; then
  ok "Health check passed (HTTP $HEALTH)"
else
  warn "Health check returned HTTP $HEALTH — check logs with: docker compose logs"
fi

# ── Cleanup old images ────────────────────────
log "Cleaning up old images..."
docker image prune -f
ok "Cleanup done"

echo ""
echo -e "${BOLD}Deploy complete.${NC}"
echo "  Logs: docker compose -f infra/docker/docker-compose.yml logs -f"