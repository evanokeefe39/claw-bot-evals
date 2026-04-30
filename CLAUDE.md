# claw-bot-evals

Evaluation harness for 7 AI coding/messaging agents running in Docker. The goal is to compare agents across a consistent set of criteria: isolation model, LLM provider breadth, channel coverage, and operational overhead.

## What is and is not in scope

**In scope:** Docker configuration, smoke testing, and comparative evaluation of the 7 agents listed below.

**Excluded — OpenClaw:** 138 CVEs in 5 months (7 critical), ClawHavoc supply-chain attack, RCE-class CVEs at CVSS 8.8/9.9, banned by the Chinese government in March 2026. The `openclaw/` directory exists as a placeholder only and must not be given a Dockerfile or running configuration.

## Agents

| Agent | Risk | Image source | Primary port |
|---|---|---|---|
| NanoClaw | LOW-MEDIUM | Build from GitHub — no official image; requires Docker socket mount | stdio |
| Nanobot | MEDIUM | Build from GitHub — HKUDS explicitly discourages third-party images | 18790 |
| PicoClaw | MEDIUM | `ghcr.io/sipeed/picoclaw` (Sipeed GHCR only — Docker Hub squatted) | 18800 |
| IronClaw | LOW | Build from GitHub — no pre-built public image; heavy Rust build | 3001 |
| ZeroClaw | LOW-MEDIUM | `ghcr.io/zeroclaw-labs/zeroclaw` (GHCR only — .org/.net domains impersonate) | 3002/9090/9091 |
| Hermes | LOW-MEDIUM | `nousresearch/hermes-agent` (Docker Hub — dashboard broken, issue #12243) | 8642 |
| Pi | MEDIUM-HIGH | Build from npm (`@mariozechner/pi-coding-agent`) | stdio |

## Directory layout

```
claw-bot-evals/
├── docker-compose.yml          # root include-all (7 agents, Docker Compose v2.20+)
├── .env.example                # all keys grouped by provider
├── CLAUDE.md                   # this file
├── scripts/
│   ├── smoke.sh                # main smoke test runner
│   └── lib/
│       └── common.sh           # shared test helpers
├── nanoclaw/                   # build from GitHub; ARG REPO_URL/REPO_REF
├── nanobot/
├── picoclaw/
├── ironclaw/                   # postgres+pgvector sidecar
├── zeroclaw/                   # requires config.toml before first run
├── hermes/
├── pi-agents/                  # build from npm; pi-claw.md has ecosystem research
└── openclaw/                   # placeholder only — do not add Docker config
```

## Running individual agents

```bash
# copy and fill in credentials
cp .env.example .env

# run a single agent
docker compose up nanoclaw
docker compose up ironclaw postgres    # IronClaw needs the sidecar named explicitly

# ZeroClaw requires config.toml first
cp zeroclaw/config.toml.example zeroclaw/config.toml
# edit zeroclaw/config.toml, then:
docker compose up zeroclaw
```

## Smoke tests

```bash
# Level 1 only (YAML validation, file checks — no Docker daemon needed)
./scripts/smoke.sh --static-only

# All levels, all agents
./scripts/smoke.sh

# Single agent
./scripts/smoke.sh ironclaw

# Skip build-required agents (nanoclaw, pi) — faster for pull-only testing
./scripts/smoke.sh --no-build

# Specific levels
./scripts/smoke.sh --level 1,2
```

Test levels:
- **1** — Static: YAML validity, required files, security invariants in compose
- **2** — Images: pull official images (skip gracefully if registry unavailable)
- **3** — Runtime: container start, port probe, clean shutdown
- **4** — Edge cases: ZeroClaw missing-config error, IronClaw healthcheck ordering

## Key gotchas

**PicoClaw:** `PICOCLAW_GATEWAY_HOST=0.0.0.0` is required in Docker Desktop. Already set in `picoclaw/docker-compose.yml`. Do not override it in `.env`.

**PicoClaw / ZeroClaw image sources:** Namespace squatting (PicoClaw) and domain impersonation (zeroclaw.org/zeroclaw.net) are documented risks. Images must only come from the GHCR paths in the compose files.

**NanoClaw / Pi source builds:** `REPO_REF` defaults to `main` (tracks HEAD). Pin to a commit SHA before any non-throwaway use. The fork providing the build is also operator-controlled — whoever owns that GitHub repo controls what gets built.

**IronClaw TEE features:** WASM sandboxing and capability-based permissions work locally. TEE attestation (NEAR_ACCOUNT_ID / NEAR_PRIVATE_KEY) only works on NEAR AI Cloud, not in local Docker.

**ZeroClaw config.toml:** The agent hangs silently and indefinitely if `config.toml` is missing. It does not exit or log an error. Smoke test level 4 documents this as a known skip.

**Nanobot build quirks:** The bridge directory has `package.json` but no `package-lock.json` — use `npm install`, not `npm ci`. Entrypoint is at `/app/entrypoint.sh` (not in `$PATH`). The `.nanobot` volume directory must be created as the nanobot user before the `VOLUME` declaration or it initialises as root. See `nanobot/Dockerfile` for the fixes.

**IronClaw worker image:** The main agent and the sandbox worker are separate images. Pull and tag the worker once before first use: `docker compose --profile setup run --rm worker-pull`. Without this, sandboxed tool execution silently fails.

**Hermes first run:** The setup wizard requires an interactive terminal. The compose file sets `stdin_open: true, tty: true` for this reason. After first-run setup, change `restart: "no"` to `restart: unless-stopped` and remove the stdin/tty lines to daemonize.

**Pi as a messaging agent:** Pi is a coding agent first. For messaging deployment, evaluate `pi-mom` (Slack, first-party by Pi's author), `@llblab/pi-telegram`, or `@gguf/pigbot` (multi-channel) over raw Pi. See `pi-agents/pi-claw.md` for the full ecosystem breakdown.

## Evaluation criteria

Assess each agent on: isolation model, LLM breadth, channel coverage, operational overhead, security posture.

Findings to date are in `EVAL.md`.

## Adding a new agent

1. Create `<agent>/docker-compose.yml` and `<agent>/.env.example`
2. Add `<agent>/docker-compose.yml` to the root `docker-compose.yml` include list
3. Add a test function to `scripts/smoke.sh` following the existing pattern
4. Add a row to the agents table above with risk level and image source
