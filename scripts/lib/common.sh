#!/usr/bin/env bash
# Shared helpers for smoke tests. Source this file; do not execute directly.

# ── MSYS/Git Bash path translation ───────────────────────────────────────────
# Git Bash translates Linux paths (e.g. /var/run/docker.sock) to Windows paths,
# breaking docker -v mounts. Wrap any docker command that takes Linux path args
# with docker_npx to disable translation on MSYS; no-op on Linux/macOS.
docker_npx() {
  if [[ -n "${MSYSTEM:-}" ]] || [[ "${OSTYPE:-}" == msys* ]]; then
    MSYS_NO_PATHCONV=1 docker "$@"
  else
    docker "$@"
  fi
}

# ── Terminal colors ──────────────────────────────────────────────────────────
if [[ -t 1 ]]; then
  RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
  BLUE='\033[0;34m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; BOLD=''; NC=''
fi

# ── Result counters ──────────────────────────────────────────────────────────
PASS=0; FAIL=0; SKIP=0
declare -a FAILURES=()

pass() { echo -e "${GREEN}[PASS]${NC} $1"; ((PASS++)); }
fail() {
  echo -e "${RED}[FAIL]${NC} $1"
  ((FAIL++))
  FAILURES+=("$1")
}
skip() { echo -e "${YELLOW}[SKIP]${NC} $1"; ((SKIP++)); }
section() { echo -e "\n${CYAN}${BOLD}── $1 ──${NC}"; }
info() { echo -e "      ${BLUE}$1${NC}"; }

summary() {
  echo -e "\n${BOLD}═══════════════════════════════════${NC}"
  echo -e "${BOLD}Results: ${GREEN}${PASS} passed${NC}  ${RED}${FAIL} failed${NC}  ${YELLOW}${SKIP} skipped${NC}"
  if [[ ${#FAILURES[@]} -gt 0 ]]; then
    echo -e "\n${RED}Failed tests:${NC}"
    for f in "${FAILURES[@]}"; do echo "  • $f"; done
  fi
  echo -e "${BOLD}═══════════════════════════════════${NC}"
  [[ $FAIL -eq 0 ]]  # exit 0 if all passed
}

# ── Test helpers ─────────────────────────────────────────────────────────────

# Assert a file exists.
assert_file() {
  local label="$1" path="$2"
  if [[ -f "$path" ]]; then pass "$label"; else fail "$label (missing: $path)"; fi
}

# Assert docker compose config is valid for a given compose file.
assert_compose_config() {
  local agent="$1" file="$2"
  local out
  if out=$(docker compose -f "$file" config 2>&1); then
    pass "${agent}: YAML valid"
  else
    fail "${agent}: YAML invalid"
    info "$out"
  fi
}

# Pull an image; skip gracefully on failure (registry may not exist yet).
pull_or_skip() {
  local agent="$1" image="$2"
  info "pulling ${image} …"
  if timeout 120 docker pull "${image}" > /dev/null 2>&1; then
    pass "${agent}: pull ${image}"
    return 0
  else
    skip "${agent}: pull ${image} (registry unavailable — expected during eval setup)"
    return 1
  fi
}

# Run a docker compose stack, wait for a TCP port to accept connections, then
# tear down. Sets caller variable CONTAINER_UP=true on success.
compose_up_check_port_down() {
  local agent="$1" compose_file="$2" service="$3" port="$4"
  shift 4
  local extra_env=("$@")   # additional KEY=VALUE pairs for -e flags

  local env_flags=()
  for kv in "${extra_env[@]}"; do env_flags+=(-e "$kv"); done

  info "starting ${service} …"
  if ! timeout 60 docker compose -f "$compose_file" \
        "${env_flags[@]}" up -d "$service" > /dev/null 2>&1; then
    fail "${agent}: ${service} start"
    return
  fi

  local waited=0 max=45
  while ! bash -c "echo > /dev/tcp/localhost/${port}" 2>/dev/null; do
    sleep 1; ((waited++))
    if [[ $waited -ge $max ]]; then
      fail "${agent}: port ${port} not open after ${max}s"
      docker compose -f "$compose_file" down --timeout 10 > /dev/null 2>&1
      return
    fi
  done
  pass "${agent}: port ${port} open"

  if timeout 20 docker compose -f "$compose_file" down --timeout 10 > /dev/null 2>&1; then
    pass "${agent}: clean shutdown"
  else
    fail "${agent}: clean shutdown"
  fi
}

# Run a container expecting it to exit non-zero quickly (error, not hang).
assert_exits_with_error() {
  local agent="$1" label="$2"
  shift 2
  # "$@" is the full docker run command
  local exit_code=0
  timeout 30 "$@" > /dev/null 2>&1 || exit_code=$?
  if [[ $exit_code -eq 0 ]]; then
    fail "${agent}: ${label} (expected non-zero exit, got 0)"
  elif [[ $exit_code -eq 124 ]]; then
    fail "${agent}: ${label} (timed out — likely a silent hang, not a clean error)"
  else
    pass "${agent}: ${label} (exited ${exit_code})"
  fi
}

# Check whether an image exists locally.
image_exists() { docker image inspect "$1" > /dev/null 2>&1; }

# Require docker daemon to be available; skip section if not.
require_docker() {
  if ! docker info > /dev/null 2>&1; then
    echo -e "${YELLOW}Docker daemon not available — skipping runtime tests${NC}"
    return 1
  fi
  return 0
}
