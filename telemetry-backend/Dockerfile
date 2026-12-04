# syntax=docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# NODE_VERSION / ALPINE_VERSION / NODE_STOCK_DIGEST / COREPACK_VERSION build-args —
# REQUIRED, no defaults. The values come from versions.env (mise exports it; compose
# passes them through). The build fails loudly if one is unset. The base is pinned by
# digest: the tag documents the version, the digest is what is pulled.
ARG NODE_VERSION
ARG ALPINE_VERSION
ARG NODE_STOCK_DIGEST
ARG NODE_IMAGE=node:${NODE_VERSION:?"NODE_VERSION build-arg is required"}-alpine${ALPINE_VERSION:?"ALPINE_VERSION build-arg is required"}@${NODE_STOCK_DIGEST:?"NODE_STOCK_DIGEST build-arg is required"}
ARG COREPACK_VERSION

# ── Stage 1: build ──────────────────────────────────────────────────
# Standard Alpine image — not the hardened bridge container.
FROM ${NODE_IMAGE} AS builder
ARG COREPACK_VERSION

WORKDIR /app

# Copy root package.json for package manager detection
COPY ./package.json ./application.json

# Copy source files
COPY ./telemetry-backend/ .

# Install package manager, all dependencies, and compile TypeScript.
# Node 25+ no longer bundles Corepack, so COREPACK_VERSION (versions.env) is
# installed first (npm is still bundled).
# The pnpm version is activated in corepack directly from the root package.json pin
# instead of being written into this package's own "packageManager" field: pnpm 12
# records that field as packageManagerDependencies in the lockfile, so injecting it at
# build time would make `--frozen-lockfile` fail (ERR_PNPM_FROZEN_LOCKFILE_WITH_OUTDATED_LOCKFILE).
ENV CI=true
RUN PACKAGE_MANAGER=$(node -p "require('./application.json').packageManager") && \
    npm install --global --no-audit --no-fund "corepack@${COREPACK_VERSION:?COREPACK_VERSION build-arg is required}" && \
    corepack enable && \
    corepack install -g "${PACKAGE_MANAGER}" && \
    echo "====================================================================================" && \
    echo "                Node Version:                 $(node --version)" && \
    echo "                Package manager:              ${PACKAGE_MANAGER}" && \
    echo "====================================================================================" && \
    pnpm install --frozen-lockfile && \
    pnpm run build

# ── Stage 2: production ────────────────────────────────────────────
FROM ${NODE_IMAGE}
ARG COREPACK_VERSION

WORKDIR /app

# Copy root package.json for package manager detection
COPY ./package.json ./application.json

# Copy package manifest, lock file, and workspace config from builder.
# pnpm-workspace.yaml carries the dependency overrides; without it the
# frozen install fails ERR_PNPM_LOCKFILE_CONFIG_MISMATCH.
COPY --from=builder /app/package.json ./
COPY --from=builder /app/pnpm-lock.yaml ./
COPY --from=builder /app/pnpm-workspace.yaml ./

# Install only production dependencies
ENV CI=true
RUN PACKAGE_MANAGER=$(node -p "require('./application.json').packageManager") && \
    npm install --global --no-audit --no-fund "corepack@${COREPACK_VERSION:?COREPACK_VERSION build-arg is required}" && \
    corepack enable && \
    corepack install -g "${PACKAGE_MANAGER}" && \
    pnpm install --prod --frozen-lockfile && \
    rm -f application.json

# Copy compiled output
COPY --from=builder /app/dist ./dist

ENV NODE_ENV=production

# Run as non-root user
RUN addgroup -S nodejs && adduser -S nodejs -G nodejs
# Badge output dir (OUTPUT_DIR) — writable by the non-root user even when the
# bind-mounted host dir is empty.
RUN mkdir -p /app/badge && chown nodejs:nodejs /app/badge
USER nodejs

EXPOSE 3001

CMD ["node", "dist/index.js"]
