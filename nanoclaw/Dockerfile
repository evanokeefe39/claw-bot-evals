# Stage 1: build
# Pin REPO_REF to a commit SHA in production — the default "main" tracks HEAD.
# Three known forks: qwibitai/nanoclaw, nickpourazima/nanoclaw, bubble65/nanoclaw.
# Override at build time: docker build --build-arg REPO_URL=... --build-arg REPO_REF=<sha> .
ARG REPO_URL=https://github.com/qwibitai/nanoclaw
ARG REPO_REF=main

FROM node:20-slim AS builder
ARG REPO_URL
ARG REPO_REF

RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# nanoclaw uses pnpm (packageManager: pnpm@10.33.0 in package.json)
RUN corepack enable

WORKDIR /build
RUN git clone "${REPO_URL}" . \
    && git checkout "${REPO_REF}"

RUN corepack prepare --activate && pnpm install --frozen-lockfile && pnpm run build

# Stage 2: runtime
FROM node:20-slim

# NanoClaw runs `docker info` and spawns containers via the Docker CLI.
# docker.io provides the client binary; the daemon is not started inside the container —
# commands are proxied to the host daemon via the /var/run/docker.sock mount.
RUN apt-get update && apt-get install -y --no-install-recommends docker.io \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=builder /build/dist ./dist
COPY --from=builder /build/node_modules ./node_modules
COPY --from=builder /build/package.json ./package.json

VOLUME ["/app/data"]

ENTRYPOINT ["node", "dist/index.js"]
