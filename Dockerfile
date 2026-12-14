FROM node:26.15.0-alpine@sha256:86e5f875d14818ce8131f24a3e8936c20694140045b8f03b645e60534852424e AS build
WORKDIR /app

ARG SITE_URL=https://itart.studio
ARG BASE_PATH=/
ARG VCS_REF=unknown
ARG TREE_SHA
ARG BUILD_RUN_ID
ARG BUILD_ATTEMPT
ARG PUBLICATION_DATE
ARG RELEASE_VARIANT
ARG RELEASE_CONFIGURATION

COPY package.json package-lock.json ./
RUN npm ci && npm audit --audit-level=moderate

COPY astro.config.mjs tsconfig.json ./
COPY public ./public
COPY scripts ./scripts
COPY src ./src

RUN SITE_URL="${SITE_URL}" BASE_PATH="${BASE_PATH}" npm run build \
  && if [ -n "$RELEASE_CONFIGURATION" ]; then node scripts/qa/release-candidate.mjs metadata; fi

FROM golang:1.27.5-alpine@sha256:116c17d8c68fa18fe4d06e6701246279c4640780f2b45d91282fa33b3bc8e3b1 AS caddy-build
WORKDIR /src

RUN apk add --no-cache ca-certificates git
RUN CGO_ENABLED=0 go install -trimpath -ldflags="-s -w -X github.com/caddyserver/caddy/v2.CustomVersion=v2.11.4" github.com/caddyserver/caddy/v2/cmd/caddy@v2.11.4

FROM alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
WORKDIR /srv

ARG VCS_REF=unknown
LABEL org.opencontainers.image.title="IT Art Studio" \
  org.opencontainers.image.description="Static Astro showcase for itart.studio" \
  org.opencontainers.image.source="https://github.com/amineamanzou/ItArtStudio" \
  org.opencontainers.image.url="https://itart.studio" \
  org.opencontainers.image.revision="${VCS_REF}"

RUN apk add --no-cache ca-certificates mailcap tzdata \
  && addgroup -S caddy \
  && adduser -S -D -H -h /srv -s /sbin/nologin -G caddy caddy \
  && mkdir -p /config /data /etc/caddy /srv \
  && chown -R caddy:caddy /config /data /etc/caddy /srv

COPY --from=caddy-build /go/bin/caddy /usr/bin/caddy
COPY ops/Caddyfile /etc/caddy/Caddyfile
COPY --from=build /app/dist /srv

ENV XDG_CONFIG_HOME=/config \
  XDG_DATA_HOME=/data

USER caddy
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/healthz >/dev/null || exit 1

ENTRYPOINT ["/usr/bin/caddy"]
CMD ["run", "--config", "/etc/caddy/Caddyfile", "--adapter", "caddyfile"]
