# Nanobot — build from HKUDS/nanobot source.
# HKUDS states: "Official Docker usage currently means building from this repository
# with the included Dockerfile. Third-party images are explicitly discouraged."
# This Dockerfile clones the repo and mirrors the upstream build process.
#
# Pin REPO_REF to a commit SHA before any non-throwaway use.
ARG REPO_URL=https://github.com/HKUDS/nanobot
ARG REPO_REF=main

# ── Stage 1: clone ────────────────────────────────────────────────────────────
FROM alpine/git AS cloner
ARG REPO_URL
ARG REPO_REF
WORKDIR /src
RUN git clone "${REPO_URL}" . && git checkout "${REPO_REF}"

# ── Stage 2: build ────────────────────────────────────────────────────────────
# Upstream base: ghcr.io/astral-sh/uv:python3.12-bookworm-slim
# Mirrors HKUDS/nanobot Dockerfile: uv for Python deps, Node 20 for WA bridge.
FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim

ARG REPO_URL
ARG REPO_REF

# Install system dependencies matching upstream Dockerfile requirements.
# bubblewrap provides OS-level sandboxing — requires SYS_ADMIN at runtime.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git openssh-client bubblewrap \
    && curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

COPY --from=cloner /src /app
WORKDIR /app

# Install Python dependencies via uv
RUN uv sync --frozen --no-cache 2>/dev/null || uv pip install -e ".[telegram,discord,slack]"

# Build WhatsApp bridge (Node component)
RUN if [ -d bridge ]; then \
      cd bridge && npm install && npm run build; \
    fi

# Non-root user matching upstream (UID 1000)
RUN groupadd -g 1000 nanobot && useradd -u 1000 -g 1000 -m nanobot \
    && mkdir -p /home/nanobot/.nanobot \
    && chown -R nanobot:nanobot /app /home/nanobot

ENV PATH="/app/.venv/bin:${PATH}"

VOLUME ["/home/nanobot/.nanobot"]

USER nanobot
ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["gateway", "run"]
