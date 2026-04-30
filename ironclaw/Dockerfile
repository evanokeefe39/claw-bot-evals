# IronClaw — multi-stage Rust build from nearai/ironclaw.
# No pre-built public image exists for the main agent. Build from source.
#
# WARNING: this is a heavy build (~20 min cold, ~5 min with layer cache).
# Rust 1.92+ required. Builds the `runtime` target (no pre-bundled WASM extensions).
# Use --target runtime-staging for the variant that includes pre-built WASM bundles.
#
# Pin REPO_REF to a commit SHA for any non-throwaway use.
ARG REPO_URL=https://github.com/nearai/ironclaw
ARG REPO_REF=main

# ── Stage 1: clone ────────────────────────────────────────────────────────────
FROM alpine/git AS cloner
ARG REPO_URL
ARG REPO_REF
WORKDIR /src
RUN git clone "${REPO_URL}" . && git checkout "${REPO_REF}"

# ── Stage 2: dependency cache (cargo-chef) ────────────────────────────────────
FROM rust:1.92-bookworm AS chef
RUN cargo install cargo-chef --locked
WORKDIR /app

FROM chef AS planner
COPY --from=cloner /src .
RUN cargo chef prepare --recipe-path recipe.json

# ── Stage 3: build dependencies ───────────────────────────────────────────────
FROM chef AS deps
COPY --from=planner /app/recipe.json recipe.json
RUN cargo chef cook --profile dist --recipe-path recipe.json

# ── Stage 4: compile ironclaw binary ─────────────────────────────────────────
FROM deps AS builder
COPY --from=cloner /src .
RUN cargo build --profile dist --bin ironclaw

# ── Stage 5: runtime ──────────────────────────────────────────────────────────
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates libssl3 \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 1000 ironclaw && useradd -u 1000 -g 1000 -m ironclaw

WORKDIR /home/ironclaw
COPY --from=builder /app/target/dist/ironclaw /usr/local/bin/ironclaw

USER ironclaw
EXPOSE 3000
ENV RUST_LOG=ironclaw=info

ENTRYPOINT ["ironclaw"]
