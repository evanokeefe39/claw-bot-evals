# claw-bot-evals — Evaluation Report

Evaluation of 7 AI coding/messaging agents across Docker onboarding, isolation model,
LLM breadth, channel coverage, and operational overhead.

Date: 2026-04-30. All agents validated to Level 3 (container start). OpenClaw excluded
entirely — see CLAUDE.md for rationale.

---

## Summary scorecard

| Agent | Risk | Build time | Image size | Isolation | LLM breadth | Channels | Onboarding |
|---|---|---|---|---|---|---|---|
| NanoClaw | LOW-MEDIUM | ~3 min | 830 MB | Docker-in-Docker (per chat group) | High (multi-provider) | stdio | Hard |
| Nanobot | MEDIUM | ~5 min | 1.84 GB | bubblewrap (SYS_ADMIN) | Broadest | Telegram, Discord, Slack, WhatsApp | Hard |
| PicoClaw | MEDIUM | Pull only | 60 MB | Unknown | Unknown | stdio + gateway | Easy |
| IronClaw | LOW | ~20 min (Rust) | 291 MB | WASM + capability sandbox | High (Anthropic, OpenAI, Google) | HTTP gateway | Moderate |
| ZeroClaw | LOW-MEDIUM | Pull only | 93 MB | Unknown | Unknown | HTTP + metrics | Easy (except config trap) |
| Hermes | LOW-MEDIUM | Pull only | 8.34 GB | Read-only rootfs + command allowlist | Anthropic, OpenAI, Google | Telegram, Discord, Slack | Moderate |
| Pi | MEDIUM-HIGH | ~2 min (npm) | 678 MB | None documented | Multi-provider | stdio only (messaging via wrappers) | Hard |

---

## Per-agent findings

### NanoClaw

**Source:** GitHub (qwibitai fork) — no canonical upstream, three known forks. Whoever
controls that GitHub repo controls what gets built.

**Isolation model:** Container-per-chat-group via Docker socket mount. Each conversation
gets a fresh container. This is a strong isolation boundary but requires mounting
`/var/run/docker.sock`, which grants the agent root-equivalent access to the host Docker
daemon. The isolation is real for lateral movement between chats; it does nothing to
constrain what any single conversation can do to the host.

**Onboarding difficulty: Hard.** Four build failures discovered in sequence:
- `node:20-slim` has no CA certificates — `git clone` fails at build time
- Uses `pnpm@10.33.0` (via `corepack`), not `npm ci`
- VOLUME declaration pointed at `/root/.nanoclaw`; actual write path is `/app/data/v2.db`
- Docker CLI (`docker.io`) missing from runtime stage — agent checks for it at startup
- MSYS/Git Bash translates `/var/run/docker.sock` to a Windows path; requires
  `MSYS_NO_PATHCONV=1` wrapper in smoke tests and documentation

**Security notes:** Docker socket mount is the dominant risk. The fork provenance is
unverified — pin `REPO_REF` to a commit SHA before any non-throwaway use.

---

### Nanobot

**Source:** Build from GitHub (HKUDS/nanobot). HKUDS explicitly states third-party
images are discouraged, so building from source is the only supported path.

**Isolation model:** bubblewrap OS-level sandboxing. Requires `SYS_ADMIN` capability
and unconfined seccomp/AppArmor at runtime — broad privileges for a sandboxing tool.
The WhatsApp bridge is a separate Node.js process compiled from the `bridge/` directory.

**LLM breadth:** Broadest of the seven agents. Supports Anthropic, OpenAI, Google,
DeepSeek, MiniMax, Kimi, Groq, Mistral, Cohere, xAI, Together, Fireworks.

**Channel coverage:** Telegram, Discord, Slack, WhatsApp (via bridge). Most complete
messaging coverage in the set.

**Onboarding difficulty: Hard.** Three Dockerfile issues fixed post-build:
- `npm ci` fails on the WhatsApp bridge — the repo ships `package.json` but no
  `package-lock.json`, requiring `npm install` instead
- `ENTRYPOINT ["entrypoint.sh"]` fails because the script is at `/app/entrypoint.sh`,
  not in `$PATH` — needed absolute path and `PATH=/app/.venv/bin`
- Docker volume for `/home/nanobot/.nanobot` created as root (VOLUME directive runs
  after the filesystem ownership layer) — fixed by `mkdir -p` before `chown -R`

**Startup behavior:** Gateway mode emits no stdout until a channel connects. Container
stays alive silently. Smoke test checks container liveness, not log output.

**Image size:** 1.84 GB. Large due to Python venv + Node.js + bridge dependencies.

---

### PicoClaw

**Source:** `ghcr.io/sipeed/picoclaw` — Sipeed GHCR only. Docker Hub namespace is
squatted; pulling from Docker Hub would give an unrelated image.

**Isolation model:** Not documented in available sources.

**Onboarding difficulty: Easy.** Pull-only. One required env var: `PICOCLAW_GATEWAY_HOST=0.0.0.0`
for Docker Desktop (LAN binding, already set in compose). No build step.

**Image size:** 60 MB — smallest in the set by a wide margin.

**Security notes:** Namespace squatting on Docker Hub is confirmed. Image provenance
trace back to Sipeed GHCR only.

---

### IronClaw

**Source:** Build from GitHub (nearai/ironclaw). No pre-built public image for the main
agent. The sandbox worker (`nearaidev/ironclaw-nearai-worker:latest`) is a separate
image on Docker Hub that must be pulled and tagged before first use.

**Isolation model:** Two-layer. Main agent: WASM sandboxing with capability-based
permissions (grant tools only the capabilities they declare). Sandbox worker: separate
Docker container for tool execution, isolated from the main agent process. TEE
attestation available on NEAR AI Cloud but not in local Docker.

**LLM breadth:** Anthropic, OpenAI, Google confirmed. NEAR AI Cloud integration for
TEE-attested inference.

**Onboarding difficulty: Moderate.** The Rust build is ~20 minutes cold (cargo-chef
caches dependency layers so rebuilds are fast). Two issues found:
- `${IRONCLAW_DB_PASSWORD:?}` in the postgres service blocks `docker compose build`
  when the variable is not set — changed to `:-` (empty default)
- Worker image requires an explicit one-time pull-and-tag step (setup profile) before
  the main agent can invoke sandboxed tools

**Setup wizard:** TUI wizard on first run selects deployment profile (local / local
sandbox). Requires interactive terminal. Stays alive waiting for input.

**Sidecar:** Requires postgres+pgvector. Healthcheck ordering enforced via
`depends_on: condition: service_healthy`. Postgres port 5432 is internal-only.

**Image size:** 291 MB final runtime image (multi-stage Rust build discards the 1.5+ GB
build toolchain).

**Security notes:** Strongest isolation model in the set. WASM sandbox is enforced even
locally, not just in cloud mode. TEE attestation is a genuine differentiator but only
relevant on NEAR AI Cloud.

---

### ZeroClaw

**Source:** `ghcr.io/zeroclaw-labs/zeroclaw` — GHCR only. Impersonation risk: the
domains zeroclaw.org and zeroclaw.net exist and could serve a malicious image if someone
were to pull by domain rather than by registry path.

**Isolation model:** Not documented in available sources.

**Onboarding difficulty: Easy** with one sharp edge: the agent hangs silently and
indefinitely if `config.toml` is absent. It does not exit with an error code. Operators
who start the container without the config file will get a hung process with no signal.
Smoke test documents this as a known skip, not a failure.

**Ports:** 3002 (agent API), 9090 and 9091 (metrics/observability endpoints).

**Image size:** 93 MB.

---

### Hermes

**Source:** `nousresearch/hermes-agent:latest` on Docker Hub (not GHCR — the GHCR path
does not exist).

**Isolation model:** Read-only rootfs Docker backend with a command allowlist. The
self-improving skill loop can create new tools; review the auto-generated skills directory
for unexpected entries. Manual approval mode is available and recommended before enabling
autonomous tools.

**LLM breadth:** Anthropic, OpenAI, Google.

**Channel coverage:** Telegram, Discord, Slack.

**Onboarding difficulty: Moderate.** Interactive setup wizard required before gateway
mode will function — must run `docker run -it ... setup` before daemonizing. Two
gotchas:
- Data path is `/opt/data`, not `/root/.hermes` (changed in a prior upstream release)
- Dashboard is broken in the current image: npm install fails with EACCES on a
  read-only overlayfs layer (GitHub issue #12243, open as of April 2026). Dashboard
  service is commented out in compose.

**Startup behavior:** Drops root privileges on launch, then syncs 18 bundled skills
including browser automation (Playwright requires `shm_size: 1g`), LLM serving, and
third-party integrations.

**Image size:** 8.34 GB — largest by far. Includes bundled skill dependencies, Playwright
browsers, and Python/Node runtimes.

**Security notes:** The `approval_mode = manual` config flag is important before enabling
autonomous tools. The skill loop creates new executables; without approval gating, a
compromised or hallucinated skill could escalate privileges.

---

### Pi

**Source:** npm (`@mariozechner/pi-coding-agent`). Build installs globally from npm then
packages into a Docker image.

**Isolation model:** None documented. Pi is a coding agent, not a messaging/gateway
agent. Tool execution runs in-process.

**Channel coverage:** stdio only natively. Messaging deployment requires a wrapper:
- `pi-mom` — first-party Slack integration by Pi's author
- `@llblab/pi-telegram` — community Telegram wrapper
- `@gguf/pigbot` — multi-channel community wrapper

**Onboarding difficulty: Hard** for messaging use. As a coding agent it is straightforward;
deploying it as a messaging bot requires choosing and configuring a third-party wrapper
with its own onboarding surface. None of these wrappers have the same provenance
guarantees as the core agent.

**Image size:** 678 MB.

**Risk note:** MEDIUM-HIGH. npm supply chain (transitive install-time scripts), no
isolation model, coding agent capabilities in a messaging context.

---

## Evaluation by criteria

### 1. Isolation

Ranked best to worst:

1. **IronClaw** — WASM + capability sandbox + separate worker container. Most rigorous.
2. **Nanobot** — bubblewrap OS sandboxing, though SYS_ADMIN requirement blunts it.
3. **Hermes** — read-only rootfs + command allowlist. Effective but skill loop is a gap.
4. **NanoClaw** — container per conversation is real, but Docker socket mount grants host access.
5. **PicoClaw / ZeroClaw** — isolation model not documented.
6. **Pi** — no isolation. Coding agent running in-process.

### 2. LLM provider breadth

1. **Nanobot** — 12+ providers including Chinese providers (DeepSeek, MiniMax, Kimi)
2. **NanoClaw** — multi-provider (exact list depends on fork)
3. **IronClaw** — Anthropic, OpenAI, Google + NEAR AI Cloud
4. **Hermes** — Anthropic, OpenAI, Google
5. **Pi** — multi-provider (documented in pi-claw.md)
6. **PicoClaw / ZeroClaw** — not evaluated

### 3. Channel coverage

1. **Nanobot** — Telegram, Discord, Slack, WhatsApp
2. **Hermes** — Telegram, Discord, Slack
3. **NanoClaw** — stdio (can be wrapped)
4. **IronClaw** — HTTP gateway (webhook-compatible)
5. **Pi** — stdio only natively; messaging via third-party wrappers
6. **PicoClaw / ZeroClaw** — HTTP gateway; channel adapters not evaluated

### 4. Operational overhead

Lowest to highest:

1. **PicoClaw** — pull, set one env var, run. No build, no sidecar.
2. **ZeroClaw** — pull, create config.toml, run. Silent hang if config missing.
3. **Hermes** — pull, interactive first-run wizard, then daemon. Dashboard broken.
4. **IronClaw** — 20-min Rust build, postgres sidecar, worker image pull, TUI wizard.
5. **Nanobot** — 5-min build from source, multiple build fixes required, bubblewrap caps.
6. **NanoClaw** — build with MSYS workaround, Docker socket, fork trust decision.
7. **Pi** — npm build + wrapper selection + wrapper onboarding for messaging use.

### 5. Security posture

1. **IronClaw** — WASM sandbox, capability model, TEE attestation path, no CVE history found.
2. **Hermes** — command allowlist, read-only rootfs, but skill loop needs governance.
3. **ZeroClaw** — GHCR-only (domain impersonation risk documented but mitigated by pinning registry).
4. **PicoClaw** — GHCR-only (Docker Hub squatted — risk mitigated by registry path).
5. **Nanobot** — SYS_ADMIN + unconfined seccomp weakens bubblewrap. Build from source is correct.
6. **NanoClaw** — Docker socket mount = host root access. Fork provenance unverified.
7. **Pi** — npm supply chain, no isolation, coding capabilities in messaging context.

---

## Build failure log

| Agent | Failure | Root cause | Fix |
|---|---|---|---|
| NanoClaw | `git clone` fails | No CA certs in `node:20-slim` | `apt-get install ca-certificates` in builder |
| NanoClaw | `npm ci` fails | Repo uses `pnpm@10.33.0` | `corepack enable && pnpm install --frozen-lockfile` |
| NanoClaw | Wrong VOLUME path | App writes to `/app/data/v2.db` not `/root/.nanoclaw` | VOLUME and mount corrected |
| NanoClaw | Startup fails | Docker CLI absent at runtime | `apt-get install docker.io` in runtime stage |
| IronClaw | `docker compose build` blocked | `POSTGRES_PASSWORD:?` requires var at build time | Changed to `:-` (empty default) |
| Nanobot | Bridge build fails | No `package-lock.json` in bridge dir | `npm ci` → `npm install` |
| Nanobot | Container crashes | `entrypoint.sh` not in `$PATH` | Absolute path `/app/entrypoint.sh` + `PATH=/app/.venv/bin` |
| Nanobot | Container crashes | `/home/nanobot/.nanobot` volume created as root | `mkdir -p` before `chown -R` in Dockerfile |

---

## Open questions

- **PicoClaw isolation model** — not documented in available sources. Evaluate by
  inspecting what processes run inside the container and whether tool execution is
  sandboxed.
- **ZeroClaw isolation model** — same gap.
- **Hermes skill loop governance** — what audit trail exists for auto-generated skills?
  Is there a way to lock the skills directory after initial sync?
- **NanoClaw fork selection** — qwibitai fork chosen for build but has not been audited.
  Three known forks exist; no canonical upstream. Pin to commit SHA before any
  sustained use.
- **IronClaw worker image provenance** — `nearaidev/ironclaw-nearai-worker:latest` is
  pulled from Docker Hub, not GHCR. Content-addressable pinning recommended.
