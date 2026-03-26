#!/usr/bin/env bash
# ─────────────────────────────────────────────
#  Sira — Local Dev Bootstrap
#  Run once after cloning: bash infra/scripts/setup.sh
# ─────────────────────────────────────────────

set -e

BOLD='\033[1m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

log()  { echo -e "${BOLD}[sira]${NC} $1"; }
ok()   { echo -e "${GREEN}  ✓${NC} $1"; }
warn() { echo -e "${YELLOW}  !${NC} $1"; }
fail() { echo -e "${RED}  ✗${NC} $1"; exit 1; }

log "Setting up Sira development environment..."
echo ""

# ── Check prerequisites ───────────────────────
log "Checking prerequisites..."

command -v node  >/dev/null 2>&1 || fail "Node.js 20+ is required. Install from https://nodejs.org"
command -v pnpm  >/dev/null 2>&1 || fail "pnpm is required. Run: npm install -g pnpm@9"
command -v docker >/dev/null 2>&1 || fail "Docker is required. Install from https://docker.com"

NODE_VER=$(node -e "process.stdout.write(process.version.slice(1).split('.')[0])")
[ "$NODE_VER" -ge 20 ] || fail "Node.js 20+ required (found v$NODE_VER)"

ok "Node.js $(node --version)"
ok "pnpm $(pnpm --version)"
ok "Docker $(docker --version | awk '{print $3}')"
echo ""

# ── Copy .env ─────────────────────────────────
log "Setting up environment..."

if [ ! -f .env ]; then
  cp .env.example .env
  ok "Created .env from .env.example"
  warn "Open .env and set OPENAI_API_KEY before starting services"
else
  ok ".env already exists — skipping"
fi
echo ""

# ── Install dependencies ───────────────────────
log "Installing dependencies..."
pnpm install
ok "Dependencies installed"
echo ""

# ── Start infrastructure ──────────────────────
log "Starting Postgres, PgBouncer, and Redis..."
docker compose -f infra/docker/docker-compose.yml up -d postgres pgbouncer redis

# Wait for Postgres
log "Waiting for Postgres to be ready..."
RETRIES=20
until docker exec sira-postgres pg_isready -U sira_user -d sira_db > /dev/null 2>&1; do
  RETRIES=$((RETRIES - 1))
  [ $RETRIES -eq 0 ] && fail "Postgres did not become ready in time"
  sleep 2
done
ok "Postgres is ready"
echo ""

# ── Summary ───────────────────────────────────
echo -e "${BOLD}Setup complete!${NC}"
echo ""
echo "  Postgres:   postgresql://sira_user:sira_local_password@localhost:5432/sira_db"
echo "  PgBouncer:  postgresql://sira_user:sira_local_password@localhost:6432/sira_db"
echo "  Redis:      redis://:sira_local_redis@localhost:6379"
echo ""
echo "  Start all services:  ${BOLD}pnpm dev${NC}"
echo "  Start infra only:    ${BOLD}docker compose -f infra/docker/docker-compose.yml up -d${NC}"
echo "  BullMQ dashboard:    ${BOLD}http://localhost:3099${NC}  (after pnpm dev)"
echo ""
warn "Remember to set OPENAI_API_KEY in .env before starting the agent service"