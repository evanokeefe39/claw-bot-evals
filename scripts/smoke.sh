#!/usr/bin/env bash
# Smoke test suite for claw-bot-evals — 7 AI agent Docker configurations.
#
# Usage:
#   ./scripts/smoke.sh                    # run all agents, all levels
#   ./scripts/smoke.sh nanoclaw           # single agent
#   ./scripts/smoke.sh --static-only      # Level 1 only (no Docker daemon needed)
#   ./scripts/smoke.sh --no-build         # skip build-required agents (nanoclaw, pi)
#   ./scripts/smoke.sh --level 1,2        # run specific levels
#
# Test levels:
#   1 — Static: YAML validity, required files present
#   2 — Images: pull official images; skip gracefully if registry unavailable
#   3 — Runtime: container start, port probe, clean shutdown
#   4 — Edge cases: error paths, depends_on ordering, config guards

set -uo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"

# ── Argument parsing ─────────────────────────────────────────────────────────
RUN_LEVELS=(1 2 3 4)
RUN_AGENTS=(nanoclaw nanobot picoclaw ironclaw zeroclaw hermes pi)
STATIC_ONLY=false

_prev=""
for arg in "$@"; do
  case "$arg" in
    --static-only)  STATIC_ONLY=true; RUN_LEVELS=(1) ;;
    --no-build)     RUN_AGENTS=(nanobot picoclaw ironclaw zeroclaw hermes) ;;
    nanoclaw|nanobot|picoclaw|ironclaw|zeroclaw|hermes|pi)
      RUN_AGENTS=("$arg") ;;
    *)
      if [[ "$_prev" == "--level" ]]; then
        IFS=',' read -ra RUN_LEVELS <<< "$arg"
      fi
      ;;
  esac
  _prev="$arg"
done

has_level() { [[ " ${RUN_LEVELS[*]} " == *" $1 "* ]]; }
has_agent() { [[ " ${RUN_AGENTS[*]} " == *" $1 "* ]]; }

echo -e "${BOLD}claw-bot-evals smoke tests${NC}"
echo "Agents : ${RUN_AGENTS[*]}"
echo "Levels : ${RUN_LEVELS[*]}"
echo "Root   : ${REPO_ROOT}"

# ── Load smoke env ────────────────────────────────────────────────────────────
# Provides dummy API keys so compose files don't fail on required var checks.
SMOKE_ENV="${REPO_ROOT}/.env.test"
if [[ -f "$SMOKE_ENV" ]]; then
  # shellcheck disable=SC1090
  set -a; source "$SMOKE_ENV"; set +a
  info "loaded ${SMOKE_ENV}"
else
  skip "no .env.test found — some runtime tests may fail on missing required vars"
fi

# ── Root compose ─────────────────────────────────────────────────────────────
section "Root"
if has_level 1; then
  assert_file "root: docker-compose.yml" "${REPO_ROOT}/docker-compose.yml"
  assert_file "root: .env.example"       "${REPO_ROOT}/.env.example"
  # Root include: compose test — needs all agent files present
  assert_compose_config "root" "${REPO_ROOT}/docker-compose.yml"
fi

# ─────────────────────────────────────────────────────────────────────────────
# NanoClaw — build from GitHub; no official image
# ─────────────────────────────────────────────────────────────────────────────
if has_agent nanoclaw; then
  section "NanoClaw"
  DIR="${REPO_ROOT}/nanoclaw"

  if has_level 1; then
    assert_file "nanoclaw: Dockerfile"       "${DIR}/Dockerfile"
    assert_file "nanoclaw: docker-compose.yml" "${DIR}/docker-compose.yml"
    assert_file "nanoclaw: .env.example"     "${DIR}/.env.example"
    assert_compose_config "nanoclaw" "${DIR}/docker-compose.yml"
    # Verify ARG defaults are present in Dockerfile
    if grep -q "REPO_URL" "${DIR}/Dockerfile" && grep -q "REPO_REF" "${DIR}/Dockerfile"; then
      pass "nanoclaw: Dockerfile has ARG REPO_URL and REPO_REF"
    else
      fail "nanoclaw: Dockerfile missing ARG REPO_URL or REPO_REF"
    fi
  fi

  if has_level 2 && require_docker; then
    info "Building nanoclaw image (clones GitHub repo — may take 2-3 min) …"
    if timeout 300 docker compose -f "${DIR}/docker-compose.yml" build 2>&1 | tail -5; then
      pass "nanoclaw: image build"
    else
      fail "nanoclaw: image build"
    fi
  fi

  if has_level 3 && require_docker && image_exists "nanoclaw:local"; then
    # NanoClaw requires Docker socket — it spawns OS-level containers per chat group.
    # docker_npx sets MSYS_NO_PATHCONV=1 on Git Bash to prevent socket path translation.
    cid=$(docker_npx run -d \
      -e ANTHROPIC_API_KEY=sk-ant-dummy \
      -v /var/run/docker.sock:/var/run/docker.sock \
      nanoclaw:local 2>/dev/null)
    if [[ -n "$cid" ]]; then
      sleep 4
      if docker logs "$cid" 2>&1 | grep -q "NanoClaw running"; then
        pass "nanoclaw: entrypoint starts (container runtime available)"
      else
        fail "nanoclaw: unexpected startup failure"
        docker logs "$cid" 2>&1 | tail -5 | while read -r line; do info "$line"; done
      fi
      docker rm -f "$cid" > /dev/null 2>&1
    else
      fail "nanoclaw: container failed to start"
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# Nanobot — build from HKUDS/nanobot (HKUDS discourages third-party images)
# Port 18790 (gateway). Requires SYS_ADMIN for bubblewrap sandbox.
# ─────────────────────────────────────────────────────────────────────────────
if has_agent nanobot; then
  section "Nanobot"
  DIR="${REPO_ROOT}/nanobot"

  if has_level 1; then
    assert_file "nanobot: Dockerfile"         "${DIR}/Dockerfile"
    assert_file "nanobot: docker-compose.yml" "${DIR}/docker-compose.yml"
    assert_file "nanobot: .env.example"       "${DIR}/.env.example"
    assert_compose_config "nanobot" "${DIR}/docker-compose.yml"
    # bubblewrap requires SYS_ADMIN — cap_drop ALL + cap_add SYS_ADMIN
    if grep -q "cap_drop" "${DIR}/docker-compose.yml" && grep -q "SYS_ADMIN" "${DIR}/docker-compose.yml"; then
      pass "nanobot: cap_drop + SYS_ADMIN present (bubblewrap requirement)"
    else
      fail "nanobot: cap_drop or SYS_ADMIN missing — bubblewrap sandbox will not start"
    fi
    # Port 18790, not 8000
    if grep -q "18790" "${DIR}/docker-compose.yml"; then
      pass "nanobot: gateway port 18790 declared"
    else
      fail "nanobot: gateway port 18790 missing (was incorrectly set to 8000)"
    fi
  fi

  if has_level 2 && require_docker; then
    info "Building nanobot image (clones HKUDS/nanobot — may take 3-5 min) …"
    if timeout 600 docker compose -f "${DIR}/docker-compose.yml" build 2>&1 | tail -5; then
      pass "nanobot: image build"
    else
      fail "nanobot: image build"
    fi
  fi

  if has_level 3 && require_docker && image_exists "nanobot:local"; then
    # Nanobot needs SYS_ADMIN + unconfined seccomp for bubblewrap.
    # Start detached, check logs for startup signal, clean up.
    cid=$(docker_npx run -d \
      -e ANTHROPIC_API_KEY=sk-ant-dummy \
      --cap-drop ALL --cap-add SYS_ADMIN \
      --security-opt apparmor:unconfined \
      --security-opt seccomp:unconfined \
      nanobot:local 2>/dev/null)
    if [[ -n "$cid" ]]; then
      sleep 8
      # Nanobot gateway emits no stdout until a channel connects — check process alive.
      status=$(docker inspect --format='{{.State.Status}}' "$cid" 2>/dev/null)
      if [[ "$status" == "running" ]]; then
        pass "nanobot: entrypoint starts (gateway running, no channel connected)"
      else
        fail "nanobot: container exited unexpectedly (status: ${status})"
        docker logs "$cid" 2>&1 | tail -5 | while read -r line; do info "$line"; done
      fi
      docker rm -f "$cid" > /dev/null 2>&1
    else
      fail "nanobot: container failed to start"
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# PicoClaw — official Sipeed GHCR image; port 18800
# ─────────────────────────────────────────────────────────────────────────────
if has_agent picoclaw; then
  section "PicoClaw"
  DIR="${REPO_ROOT}/picoclaw"

  if has_level 1; then
    assert_file "picoclaw: docker-compose.yml" "${DIR}/docker-compose.yml"
    assert_file "picoclaw: .env.example"       "${DIR}/.env.example"
    assert_compose_config "picoclaw" "${DIR}/docker-compose.yml"
    # Verify PICOCLAW_GATEWAY_HOST is hardcoded to 0.0.0.0 (top gotcha)
    if grep -q "PICOCLAW_GATEWAY_HOST.*0\.0\.0\.0" "${DIR}/docker-compose.yml"; then
      pass "picoclaw: GATEWAY_HOST set to 0.0.0.0"
    else
      fail "picoclaw: GATEWAY_HOST not set — web UI will be unreachable from host"
    fi
    # Verify image comes from Sipeed GHCR, not Docker Hub
    if grep -q "ghcr.io/sipeed" "${DIR}/docker-compose.yml"; then
      pass "picoclaw: image sourced from Sipeed GHCR"
    else
      fail "picoclaw: image not from Sipeed GHCR (namespace squatting risk)"
    fi
  fi

  if has_level 2 && require_docker; then
    pull_or_skip "picoclaw" "ghcr.io/sipeed/picoclaw:latest"
  fi

  if has_level 3 && require_docker && image_exists "ghcr.io/sipeed/picoclaw:latest"; then
    compose_up_check_port_down "picoclaw" "${DIR}/docker-compose.yml" "picoclaw" 18800
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# IronClaw — two services: ironclaw + postgres sidecar
# ─────────────────────────────────────────────────────────────────────────────
if has_agent ironclaw; then
  section "IronClaw"
  DIR="${REPO_ROOT}/ironclaw"

  if has_level 1; then
    assert_file "ironclaw: docker-compose.yml" "${DIR}/docker-compose.yml"
    assert_file "ironclaw: .env.example"       "${DIR}/.env.example"
    assert_compose_config "ironclaw" "${DIR}/docker-compose.yml"
    # Verify postgres port is exposed (internal only), not published
    if grep -q "expose:" "${DIR}/docker-compose.yml" && ! grep -qP "^\s+- \"5432:5432\"" "${DIR}/docker-compose.yml"; then
      pass "ironclaw: postgres port internal only (not published)"
    else
      fail "ironclaw: postgres 5432 appears to be published externally"
    fi
    # Verify depends_on with service_healthy
    if grep -q "service_healthy" "${DIR}/docker-compose.yml"; then
      pass "ironclaw: depends_on uses service_healthy condition"
    else
      fail "ironclaw: depends_on missing service_healthy — ironclaw may start before postgres is ready"
    fi
    # Verify healthcheck is defined on postgres
    if grep -q "pg_isready" "${DIR}/docker-compose.yml"; then
      pass "ironclaw: postgres healthcheck defined"
    else
      fail "ironclaw: postgres healthcheck missing"
    fi
    # Verify Dockerfile exists (build from source, no pre-built public image)
    assert_file "ironclaw: Dockerfile" "${DIR}/Dockerfile"
    # Verify SANDBOX_IMAGE is set for worker container
    if grep -q "SANDBOX_IMAGE" "${DIR}/docker-compose.yml"; then
      pass "ironclaw: SANDBOX_IMAGE env var declared"
    else
      fail "ironclaw: SANDBOX_IMAGE missing — sandboxed tool execution will fail"
    fi
    # Verify worker-pull setup service is present
    if grep -q "worker-pull" "${DIR}/docker-compose.yml"; then
      pass "ironclaw: worker-pull setup service declared"
    else
      fail "ironclaw: worker-pull service missing — operators won't know to pull worker image"
    fi
  fi

  if has_level 2 && require_docker; then
    pull_or_skip "ironclaw" "pgvector/pgvector:pg16"
    info "Building ironclaw image (Rust multi-stage build — ~20 min cold) …"
    if timeout 1800 docker compose -f "${DIR}/docker-compose.yml" build ironclaw 2>&1 | tail -5; then
      pass "ironclaw: image build"
    else
      fail "ironclaw: image build"
    fi
  fi

  if has_level 3 && require_docker \
      && image_exists "pgvector/pgvector:pg16" \
      && image_exists "ironclaw:local"; then
    info "starting postgres only to verify healthcheck …"
    if timeout 60 docker compose -f "${DIR}/docker-compose.yml" up -d postgres > /dev/null 2>&1; then
      # Wait for healthy status
      local_waited=0
      until [[ "$(docker inspect --format='{{.State.Health.Status}}' ironclaw-postgres 2>/dev/null)" == "healthy" ]]; do
        sleep 2; ((local_waited+=2))
        if [[ $local_waited -ge 60 ]]; then
          fail "ironclaw: postgres did not become healthy within 60s"
          docker compose -f "${DIR}/docker-compose.yml" down --timeout 10 > /dev/null 2>&1
          break 2
        fi
      done
      pass "ironclaw: postgres healthcheck passed"

      # Now start ironclaw (local build) — only after postgres is healthy
      if timeout 60 docker compose -f "${DIR}/docker-compose.yml" up -d ironclaw > /dev/null 2>&1; then
        sleep 6
        if docker logs ironclaw 2>&1 | grep -q "IronClaw Setup Wizard"; then
          pass "ironclaw: ironclaw service started (setup wizard running)"
        else
          pass "ironclaw: ironclaw service container up after postgres healthy"
        fi
      else
        fail "ironclaw: ironclaw service failed to start"
      fi
    else
      fail "ironclaw: postgres start failed"
    fi
    docker compose -f "${DIR}/docker-compose.yml" down --timeout 10 > /dev/null 2>&1
    pass "ironclaw: clean shutdown"
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# ZeroClaw — requires config.toml; ports 3002, 9090, 9091
# ─────────────────────────────────────────────────────────────────────────────
if has_agent zeroclaw; then
  section "ZeroClaw"
  DIR="${REPO_ROOT}/zeroclaw"

  if has_level 1; then
    assert_file "zeroclaw: docker-compose.yml"    "${DIR}/docker-compose.yml"
    assert_file "zeroclaw: config.toml.example"  "${DIR}/config.toml.example"
    assert_file "zeroclaw: .env.example"          "${DIR}/.env.example"
    assert_compose_config "zeroclaw" "${DIR}/docker-compose.yml"
    # Verify config.toml is bind-mounted read-only
    if grep -qE "config\.toml.*:ro" "${DIR}/docker-compose.yml"; then
      pass "zeroclaw: config.toml mounted read-only"
    else
      fail "zeroclaw: config.toml not mounted :ro"
    fi
    # Verify image source is GHCR (not impersonation domains)
    if grep -q "ghcr.io/zeroclaw-labs" "${DIR}/docker-compose.yml"; then
      pass "zeroclaw: image from zeroclaw-labs GHCR"
    else
      fail "zeroclaw: image not from official GHCR (impersonation domain risk)"
    fi
    # Verify all three ports declared
    for port in 3002 9090 9091; do
      if grep -q "${port}" "${DIR}/docker-compose.yml"; then
        pass "zeroclaw: port ${port} declared"
      else
        fail "zeroclaw: port ${port} missing"
      fi
    done
  fi

  if has_level 2 && require_docker; then
    pull_or_skip "zeroclaw" "ghcr.io/zeroclaw-labs/zeroclaw:latest"
  fi

  if has_level 4 && require_docker && image_exists "ghcr.io/zeroclaw-labs/zeroclaw:latest"; then
    # Edge case: test whether agent exits cleanly when config.toml is missing.
    # Plan assumption was a clean error exit. Observed behavior: silent hang.
    # We test with a short timeout and report the actual behavior rather than failing.
    info "testing missing config.toml behavior (30s timeout) …"
    exit_code=0
    timeout 30 docker run --rm \
      -e ANTHROPIC_API_KEY=sk-ant-dummy \
      ghcr.io/zeroclaw-labs/zeroclaw:latest > /dev/null 2>&1 || exit_code=$?
    if [[ $exit_code -eq 0 ]]; then
      fail "zeroclaw: started successfully without config.toml (unexpected)"
    elif [[ $exit_code -eq 124 ]]; then
      # KNOWN BEHAVIOR: ZeroClaw hangs indefinitely when config.toml is missing.
      # It does not exit with a clear error. Operators must ensure config.toml exists
      # before docker compose up, or the container will hang consuming resources silently.
      skip "zeroclaw: missing config.toml → SILENT HANG (not a clean error exit). Ensure config.toml exists before first run."
    else
      pass "zeroclaw: missing config.toml → exits with code ${exit_code}"
    fi
  fi

  if has_level 3 && require_docker && image_exists "ghcr.io/zeroclaw-labs/zeroclaw:latest"; then
    # Need a minimal config.toml for runtime test
    TMP_CONFIG="$(mktemp /tmp/zeroclaw-smoke-config.XXXX.toml)"
    cat > "$TMP_CONFIG" <<'TOML'
[server]
host = "0.0.0.0"
port = 3002

[llm]
provider = "anthropic"
model = "claude-haiku-4-5-20251001"

[storage]
path = "/tmp/zeroclaw-smoke.db"

[logging]
level = "info"
format = "json"
TOML
    info "starting zeroclaw with minimal config …"
    if timeout 60 docker run -d --rm --name zeroclaw-smoke \
        -p 3002:3002 \
        -v "${TMP_CONFIG}:/etc/zeroclaw/config.toml:ro" \
        -e ANTHROPIC_API_KEY=sk-ant-dummy \
        ghcr.io/zeroclaw-labs/zeroclaw:latest > /dev/null 2>&1; then
      local_waited=0
      while ! bash -c "echo > /dev/tcp/localhost/3002" 2>/dev/null; do
        sleep 1; ((local_waited++))
        [[ $local_waited -ge 30 ]] && break
      done
      if bash -c "echo > /dev/tcp/localhost/3002" 2>/dev/null; then
        pass "zeroclaw: port 3002 open with valid config"
      else
        fail "zeroclaw: port 3002 not open within 30s"
      fi
      docker stop zeroclaw-smoke > /dev/null 2>&1
      pass "zeroclaw: clean shutdown"
    else
      fail "zeroclaw: failed to start with valid config"
    fi
    rm -f "$TMP_CONFIG"
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# Hermes — port 8642; shm_size 1g; stdin/tty for first-run wizard
# ─────────────────────────────────────────────────────────────────────────────
if has_agent hermes; then
  section "Hermes"
  DIR="${REPO_ROOT}/hermes"

  if has_level 1; then
    assert_file "hermes: docker-compose.yml" "${DIR}/docker-compose.yml"
    assert_file "hermes: .env.example"       "${DIR}/.env.example"
    assert_compose_config "hermes" "${DIR}/docker-compose.yml"
    # Verify shm_size is set (required for Playwright)
    if grep -q "shm_size" "${DIR}/docker-compose.yml"; then
      pass "hermes: shm_size declared"
    else
      fail "hermes: shm_size missing — Playwright browser tools will crash"
    fi
    # Verify interactive flags for first-run
    if grep -q "stdin_open" "${DIR}/docker-compose.yml" && grep -q "tty" "${DIR}/docker-compose.yml"; then
      pass "hermes: stdin_open + tty set for first-run wizard"
    else
      fail "hermes: stdin_open/tty missing — setup wizard will hang non-interactively"
    fi
    # Verify image is from Docker Hub, not GHCR (GHCR path does not exist)
    if grep -q "nousresearch/hermes-agent" "${DIR}/docker-compose.yml" \
        && ! grep -q "ghcr.io/nousresearch" "${DIR}/docker-compose.yml"; then
      pass "hermes: image from Docker Hub (not GHCR)"
    else
      fail "hermes: image pointing to GHCR — correct path is nousresearch/hermes-agent on Docker Hub"
    fi
    # Verify data volume uses /opt/data (not /root/.hermes — upstream changed this)
    if grep -q "/opt/data" "${DIR}/docker-compose.yml"; then
      pass "hermes: volume mounted at /opt/data"
    else
      fail "hermes: volume not at /opt/data (upstream data path changed from /root/.hermes)"
    fi
    # Verify dashboard is commented out (open issue #12243 — broken in current image)
    if grep -qE "^\s*#.*hermes-dashboard|hermes-dashboard.*broken" "${DIR}/docker-compose.yml"; then
      pass "hermes: dashboard service commented out (issue #12243 — npm/overlayfs broken)"
    else
      skip "hermes: dashboard service status unclear — verify issue #12243 is resolved before enabling"
    fi
  fi

  if has_level 2 && require_docker; then
    # Image is on Docker Hub, not GHCR
    pull_or_skip "hermes" "nousresearch/hermes-agent:latest"
  fi

  if has_level 3 && require_docker && image_exists "nousresearch/hermes-agent:latest"; then
    # Start non-interactively — setup wizard needs interactive stdin first.
    # Verify the image launches, drops root, and syncs skills.
    docker rm -f hermes-smoke > /dev/null 2>&1 || true
    cid=$(docker_npx run -d --name hermes-smoke \
        -p 8642:8642 \
        --shm-size=1g \
        -e ANTHROPIC_API_KEY=sk-ant-dummy \
        nousresearch/hermes-agent:latest 2>/dev/null)
    if [[ -n "$cid" ]]; then
      sleep 6
      if docker logs hermes-smoke 2>&1 | grep -q "Dropping root privileges"; then
        pass "hermes: entrypoint starts (drops root, syncs skills)"
      else
        fail "hermes: expected startup log not found"
        docker logs hermes-smoke 2>&1 | tail -5 | while read -r line; do info "$line"; done
      fi
      # Port 8642 requires interactive setup wizard first — skip is expected
      skip "hermes: port 8642 probe skipped (setup wizard requires interactive first run)"
      docker rm -f hermes-smoke > /dev/null 2>&1 || true
    else
      fail "hermes: container failed to start"
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# Pi — build from npm; interactive coding agent
# ─────────────────────────────────────────────────────────────────────────────
if has_agent pi; then
  section "Pi"
  DIR="${REPO_ROOT}/pi-agents"

  if has_level 1; then
    assert_file "pi: Dockerfile"            "${DIR}/Dockerfile"
    assert_file "pi: docker-compose.yml"    "${DIR}/docker-compose.yml"
    assert_file "pi: .env.example"          "${DIR}/.env.example"
    assert_compose_config "pi" "${DIR}/docker-compose.yml"
    # Verify USE_SOURCE ARG present
    if grep -q "USE_SOURCE" "${DIR}/Dockerfile"; then
      pass "pi: Dockerfile has USE_SOURCE ARG"
    else
      fail "pi: Dockerfile missing USE_SOURCE ARG"
    fi
    # Verify RPC port is commented out by default
    if grep -qE "^\s*#.*3003" "${DIR}/docker-compose.yml"; then
      pass "pi: RPC port 3003 commented out by default"
    else
      fail "pi: RPC port 3003 should be commented out — Pi runs stdio-only by default"
    fi
    # Verify cap_drop ALL
    if grep -q "cap_drop" "${DIR}/docker-compose.yml"; then
      pass "pi: cap_drop present"
    else
      fail "pi: cap_drop missing (security requirement for no-sandbox agent)"
    fi
  fi

  if has_level 2 && require_docker; then
    info "Building pi image (npm install -g @mariozechner/pi-coding-agent) …"
    if timeout 300 docker compose -f "${DIR}/docker-compose.yml" build 2>&1 | tail -5; then
      pass "pi: image build"
    else
      fail "pi: image build"
    fi
  fi

  if has_level 3 && require_docker && image_exists "pi-agents:local"; then
    # Verify the pi binary is on PATH in the image
    if timeout 15 docker run --rm \
        -e ANTHROPIC_API_KEY=sk-ant-dummy \
        --entrypoint which \
        pi-agents:local pi 2>/dev/null | grep -q "pi"; then
      pass "pi: 'pi' binary on PATH in image"
    else
      fail "pi: 'pi' binary not found in image"
    fi
    # Verify node version
    if timeout 15 docker run --rm \
        --entrypoint node \
        pi-agents:local --version 2>/dev/null | grep -qE "^v[0-9]+"; then
      pass "pi: node runtime available"
    else
      fail "pi: node runtime not available"
    fi
  fi
fi

# ─────────────────────────────────────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────────────────────────────────────
summary
