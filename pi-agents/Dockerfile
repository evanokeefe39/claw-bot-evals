# Default: installs the published @mariozechner/pi-coding-agent from npm.
# Source build: docker build --build-arg USE_SOURCE=true
#               --build-arg REPO_URL=https://github.com/badlogic/pi-mono
#               --build-arg REPO_REF=<commit-sha> .
# Note: OpenClaw is built directly on Pi's SDK (createAgentSession). Pi is the foundation.

ARG USE_SOURCE=false
ARG REPO_URL=https://github.com/badlogic/pi-mono
ARG REPO_REF=main

FROM node:20-slim

ARG USE_SOURCE
ARG REPO_URL
ARG REPO_REF

RUN if [ "$USE_SOURCE" = "true" ]; then \
      apt-get update && apt-get install -y --no-install-recommends git ca-certificates \
      && rm -rf /var/lib/apt/lists/* \
      && git clone "${REPO_URL}" /build \
      && cd /build && git checkout "${REPO_REF}" \
      && npm ci && npm run build && npm install -g . \
      && rm -rf /build ; \
    else \
      npm install -g @mariozechner/pi-coding-agent ; \
    fi

WORKDIR /workspace
VOLUME ["/root/.pi"]
ENTRYPOINT ["pi"]
