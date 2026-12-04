#!/bin/sh
# node-images.sh pin|check — the digest pins of the images versions.env names by version.
#
# versions.env pins each of these images by its multi-arch index digest:
#   NODE_DHI_DIGEST      dhi.io/node:<NODE_VERSION>-alpine<ALPINE_VERSION>       (prod runtime)
#   NODE_DHI_DEV_DIGEST  dhi.io/node:<NODE_VERSION>-alpine<ALPINE_VERSION>-dev   (prod build stages)
#   NODE_STOCK_DIGEST    node:<NODE_VERSION>-alpine<ALPINE_VERSION>              (local dev, backend, CI)
#   GIT_CLIFF_DIGEST     orhunp/git-cliff:<GIT_CLIFF_VERSION>                    (CI job `generate release notes`)
#   RENOVATE_DIGEST      ghcr.io/renovatebot/renovate:<RENOVATE_VERSION>         (CI job `renovate`)
#
#   pin    resolve each tag's CURRENT digest and write it into versions.env. Run it after
#          bumping NODE_VERSION / ALPINE_VERSION / GIT_CLIFF_VERSION / RENOVATE_VERSION, or
#          to pick up a rebuilt base (dhi.io rebuilds its images for CVE fixes), then
#          `pnpm sync:versions` and commit.
#   check  fail unless every pinned digest is an image of exactly the version versions.env
#          names: each platform's NODE_VERSION env for the Node images (`-rN` package
#          suffix allowed), its `org.opencontainers.image.version` label for the others —
#          a stale digest left behind by a version bump fails here. It does not compare
#          against the tag's current digest, so an upstream rebuild never fails a pipeline.
#          CI job `docker build test` runs it.
#
# Registry-only (`docker buildx imagetools`, no engine). dhi.io needs a Docker login
# (CI logs in; locally `docker login dhi.io`).
set -eu

MODE="${1:?usage: node-images.sh pin|check}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSIONS="${ROOT}/versions.env"
get() { sed -n "s/^$1=//p" "${VERSIONS}"; }

NODE_VERSION=$(get NODE_VERSION)
ALPINE_VERSION=$(get ALPINE_VERSION)
GIT_CLIFF_VERSION=$(get GIT_CLIFF_VERSION)
RENOVATE_VERSION=$(get RENOVATE_VERSION)
: "${NODE_VERSION:?versions.env has no NODE_VERSION}" "${ALPINE_VERSION:?versions.env has no ALPINE_VERSION}" \
  "${GIT_CLIFF_VERSION:?versions.env has no GIT_CLIFF_VERSION}" "${RENOVATE_VERSION:?versions.env has no RENOVATE_VERSION}"
TAG="${NODE_VERSION}-alpine${ALPINE_VERSION}"

# key image version how-the-image-states-its-version (env = NODE_VERSION env, label = OCI version label)
IMAGES="NODE_DHI_DIGEST dhi.io/node:${TAG} ${NODE_VERSION} env
NODE_DHI_DEV_DIGEST dhi.io/node:${TAG}-dev ${NODE_VERSION} env
NODE_STOCK_DIGEST node:${TAG} ${NODE_VERSION} env
GIT_CLIFF_DIGEST orhunp/git-cliff:${GIT_CLIFF_VERSION} ${GIT_CLIFF_VERSION} label
RENOVATE_DIGEST ghcr.io/renovatebot/renovate:${RENOVATE_VERSION} ${RENOVATE_VERSION} label"

# versions_of <image@digest> <env|label> — one line per platform: "<platform> <version>".
versions_of() {
  if [ "$2" = env ]; then
    docker buildx imagetools inspect "$1" \
      --format '{{range $p, $i := .Image}}{{$p}}{{range $i.Config.Env}} {{.}}{{end}}{{println}}{{end}}' |
      while read -r platform env; do
        [ -n "${platform}" ] || continue
        echo "${platform} $(printf '%s' "${env}" | tr ' ' '\n' | sed -n 's/^NODE_VERSION=//p')"
      done
  else
    docker buildx imagetools inspect "$1" \
      --format '{{range $p, $i := .Image}}{{$p}} {{index $i.Config.Labels "org.opencontainers.image.version"}}{{println}}{{end}}'
  fi
}

case "${MODE}" in
  pin)
    echo "${IMAGES}" | while read -r key image _version _how; do
      digest=$(docker buildx imagetools inspect "${image}" --format '{{.Manifest.Digest}}')
      printf '%s' "${digest}" | grep -Eqx 'sha256:[0-9a-f]{64}' ||
        { echo "node-images: ${image} resolved to '${digest}', not a sha256 digest" >&2; exit 1; }
      sed -i.bak "s|^${key}=.*|${key}=${digest}|" "${VERSIONS}" && rm -f "${VERSIONS}.bak"
      echo "  ${key}=${digest}  (${image})"
    done
    "$0" check
    ;;
  check)
    echo "${IMAGES}" | while read -r key image version how; do
      digest=$(get "${key}")
      printf '%s' "${digest}" | grep -Eqx 'sha256:[0-9a-f]{64}' ||
        { echo "node-images: versions.env ${key} is '${digest}', not sha256:<64 hex>" >&2; exit 1; }
      found_all=$(versions_of "${image}@${digest}" "${how}")
      [ -n "${found_all}" ] || { echo "node-images: ${image}@${digest} has no image config" >&2; exit 1; }
      echo "${found_all}" | while read -r platform found; do
        [ -n "${platform}" ] || continue
        case "${found}" in
          "${version}" | "${version}"-r*) ;;
          *)
            echo "node-images: ${key} (${image}@${digest}) is version '${found:-?}' on ${platform}, versions.env says ${version} — run \`bash scripts/node-images.sh pin\`" >&2
            exit 1
            ;;
        esac
      done
      echo "  ok: ${image}@${digest} is ${version}"
    done
    ;;
  *)
    echo "usage: node-images.sh pin|check" >&2
    exit 1
    ;;
esac
