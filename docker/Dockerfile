# syntax=docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

### Build and publish the Docker image
# docker buildx build \
#   --platform linux/arm64,linux/amd64 \
#   --build-arg NODE_VERSION --build-arg ALPINE_VERSION --build-arg COREPACK_VERSION \  # from versions.env, REQUIRED
#   --build-arg NODE_DHI_DIGEST --build-arg NODE_DHI_DEV_DIGEST \                       # from versions.env, REQUIRED
#   --build-arg VERSION=$(git describe --tags --always) \
#   --build-arg BUILD_DATE=$(date -u +'%Y-%m-%dT%H:%M:%SZ') \
#   --build-arg VCS_REF=$(git rev-parse --short HEAD) \
#   -t kirbownz/electrolux-to-mqtt:latest \
#   -t kirbownz/electrolux-to-mqtt:$(git describe --tags --always) \
#   --push \
#   -f docker/Dockerfile .

# Check the base images from: https://hub.docker.com/hardened-images/catalog/dhi/node/images

# Define build arguments
# NODE_VERSION / ALPINE_VERSION / NODE_DHI_DIGEST / NODE_DHI_DEV_DIGEST /
# COREPACK_VERSION: REQUIRED, no defaults — the values come from versions.env (CI loads
# it as dotenv, mise exports it locally); a missing one fails the build loudly. Both
# base images are pinned by digest: the tag documents the version, the digest is what
# BuildKit pulls (scripts/node-images.sh refreshes the digests).
ARG NODE_VERSION
ARG ALPINE_VERSION
ARG NODE_DHI_DIGEST
ARG NODE_DHI_DEV_DIGEST
ARG NODE_TAG=${NODE_VERSION:?"NODE_VERSION build-arg is required"}-alpine${ALPINE_VERSION:?"ALPINE_VERSION build-arg is required"}
ARG NODE_IMAGE=dhi.io/node:${NODE_TAG}@${NODE_DHI_DIGEST:?"NODE_DHI_DIGEST build-arg is required"}
ARG NODE_DEV_IMAGE=dhi.io/node:${NODE_TAG}-dev@${NODE_DHI_DEV_DIGEST:?"NODE_DHI_DEV_DIGEST build-arg is required"}
ARG COREPACK_VERSION
ARG VERSION=development
ARG BUILD_DATE
ARG VCS_REF

################## Stamp the version
# Node runs src/*.ts directly (built-in type stripping) — there is no compile step.
# This stage only writes the release version into package.json (read at runtime).
FROM ${NODE_DEV_IMAGE} AS builder

ARG VERSION
ARG NODE_IMAGE

WORKDIR /app

# CHANGELOG.m[d] glob: the file is a CI artifact (generate changelog job) and does
# not exist in a fresh clone — the glob makes it optional so local builds work.
COPY package.json CHANGELOG.m[d] ./

RUN if [ -n "${VERSION}" ]; then \
  npm pkg set version="${VERSION}"; \
  fi && \
  echo "====================================================================================" && \
  echo "                Application Version:          ${VERSION}" && \
  echo "                Node Image:                   ${NODE_IMAGE}" && \
  echo "===================================================================================="





################## Install production dependencies + the source
FROM ${NODE_DEV_IMAGE} AS purge

# Set environment for production
ENV NODE_ENV=production
ARG COREPACK_VERSION

WORKDIR /app

# Copy only what's needed for production install
COPY pnpm-lock.yaml pnpm-workspace.yaml ./
COPY --from=builder --chown=node:node /app/package.json ./package.json

# Install only production dependencies.
# Node 25+ no longer bundles Corepack: install COREPACK_VERSION (versions.env) first
# (npm is still bundled; scripts/bootstrap-pnpm.sh does the same in CI).
RUN npm install --global --no-audit --no-fund "corepack@${COREPACK_VERSION:?COREPACK_VERSION build-arg is required}" && \
  corepack enable && \
  corepack install && \
  echo "                Package manager:              $(node -p "require('./package.json').packageManager")" && \
  DOCKER_BUILD=1 pnpm install --frozen-lockfile --prod --config.scripts-prepend-node-path=true

# The TypeScript source runs as-is (CHANGELOG optional — absent in local builds)
COPY src ./src
# Legacy entry points (dist/index.js, dist/health.js) for containers recreated from an
# older container config that still runs `node dist/index.js` — see docker/compat/.
COPY docker/compat/legacy-dist ./dist
COPY --from=builder /app/CHANGELOG.m[d] ./





################## Create the runtime image
FROM ${NODE_IMAGE} AS runner

# Define build arguments for this stage
ARG LOG_LEVEL=info
ARG VERSION=development
ARG BUILD_DATE
ARG VCS_REF
# UPDATE_CHANNEL is set to 'stable' or 'beta' by CI when building :latest/:next images.
# Empty default is intentional: local/dev builds leave it unset so the app falls through
# to version-derived channel resolution (see resolveUpdateChannel in src/version-checker.ts).
ARG UPDATE_CHANNEL=""

# Set environment variables from build args (baked in at build time)
ENV LOG_LEVEL=${LOG_LEVEL}
ENV NODE_ENV=production
ENV E2M_IMAGE_CHANNEL=${UPDATE_CHANNEL}

# OCI Image Format Specification labels (https://github.com/opencontainers/image-spec/blob/main/annotations.md)
LABEL org.opencontainers.image.title="Electrolux to MQTT Bridge"
LABEL org.opencontainers.image.description="Bridge application that connects Electrolux appliances to MQTT for home automation"
LABEL org.opencontainers.image.version="${VERSION}"
LABEL org.opencontainers.image.created="${BUILD_DATE}"
LABEL org.opencontainers.image.authors="Kimmo Saari <kirbo@kirbo-designs.com>"
LABEL org.opencontainers.image.url="https://gitlab.com/kirbodev/electrolux-to-mqtt"
LABEL org.opencontainers.image.documentation="https://gitlab.com/kirbodev/electrolux-to-mqtt/-/blob/main/README.md?ref_type=heads"
LABEL org.opencontainers.image.source="https://gitlab.com/kirbodev/electrolux-to-mqtt"
LABEL org.opencontainers.image.revision="${VCS_REF}"
LABEL org.opencontainers.image.vendor="Kimmo Saari"
LABEL org.opencontainers.image.licenses="MIT"

# Additional metadata
LABEL maintainer="Kimmo Saari <kirbo@kirbo-designs.com>"
LABEL description="Electrolux to MQTT bridge"

# Copy all app files from purge with node ownership
# This creates /app owned by node:node without needing a shell (hardened image has no /bin/sh)
COPY --from=purge --chown=node:node /app /app

WORKDIR /app

# Add signal handling for graceful shutdown
STOPSIGNAL SIGTERM

# Health check — reads the app's effective healthCheck.enabled (YAML or env config,
# via the healthCheckEnabled export) and, when enabled, verifies the health file was
# updated within the last 60 seconds. Previously the check keyed only on the
# HEALTH_CHECK_ENABLED env var, silently no-oping for YAML-configured installs.
# Checks every 2s during the 5s startup period, then every 30s thereafter.
HEALTHCHECK --interval=30s --timeout=5s --retries=3 --start-period=5s --start-interval=2s \
  CMD ["node", "-e", "import('./src/health.ts').then(m=>{if(!m.healthCheckEnabled)process.exit(0);process.exit(m.isHealthy(60)?0:1)}).catch(()=>process.exit(1))"]

# Run the application
CMD ["node", "src/index.ts"]
