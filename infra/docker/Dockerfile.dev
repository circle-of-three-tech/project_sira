# ─────────────────────────────────────────────
#  Sira — Development Dockerfile (shared template)
#  Each service copies this as Dockerfile.dev
#  and sets SERVICE_NAME to its own name
#
#  Build context is the monorepo root so all
#  packages/ are available
# ─────────────────────────────────────────────

FROM node:20-alpine

# Install pnpm
RUN corepack enable && corepack prepare pnpm@9.0.0 --activate

WORKDIR /app

# Copy workspace manifests first (better layer caching)
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY packages/db/package.json        ./packages/db/
COPY packages/queue/package.json     ./packages/queue/
COPY packages/logger/package.json    ./packages/logger/
COPY packages/types/package.json     ./packages/types/

# SERVICE_NAME is set per-service (e.g. orchestrator)
ARG SERVICE_NAME
COPY services/${SERVICE_NAME}/package.json ./services/${SERVICE_NAME}/

# Install all deps (including dev deps for hot reload)
RUN pnpm install

# Copy source — in dev this is overridden by a volume mount
COPY packages/ ./packages/
COPY services/${SERVICE_NAME}/ ./services/${SERVICE_NAME}/

WORKDIR /app/services/${SERVICE_NAME}

# nodemon for hot reload in dev
RUN pnpm add -D nodemon

EXPOSE ${PORT:-3000}

CMD ["pnpm", "run", "dev"]