#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-up}" # "up" or "build"
ERRORS=0

pass() { printf "[OK]   %s\n" "$1"; }
warn() { printf "[WARN] %s\n" "$1"; }
fail() { printf "[FAIL] %s\n" "$1"; ERRORS=$((ERRORS + 1)); }

check_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    pass "Found $1 ($(command -v "$1"))"
  else
    fail "Missing required binary: $1"
  fi
}

echo "=== Preflight Check (mode: $MODE) ==="

# 1. Required host binaries
check_cmd "VBoxManage"
check_cmd "vagrant"
check_cmd "curl"
[[ "$MODE" == "build" ]] && check_cmd "packer"

# 2. /goinfre writability & free space (minimum 25 GB)
GOINFRE_ROOT="/goinfre/$USER/yamata"
if [[ ! -d /goinfre || ! -w /goinfre ]]; then
  fail "/goinfre is missing or not writable"
else
  mkdir -p "$GOINFRE_ROOT"
  AVAIL_GB=$(df -Pk "$GOINFRE_ROOT" | awk 'NR==2 {print int($4 / 1024 / 1024)}')
  if (( AVAIL_GB >= 25 )); then
    pass "/goinfre free space: ${AVAIL_GB} GB"
  else
    fail "/goinfre free space too low: ${AVAIL_GB} GB (need >= 25 GB)"
  fi
fi

# 3. Available RAM check (build needs >= 2048 MB, up needs >= 4500 MB)
MIN_AVAIL_MB=$([[ "$MODE" == "build" ]] && echo 2048 || echo 4500)
AVAIL_RAM_MB=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
if (( AVAIL_RAM_MB >= MIN_AVAIL_MB )); then
  pass "Available RAM: ${AVAIL_RAM_MB} MB (need >= ${MIN_AVAIL_MB} MB)"
else
  warn "Low available RAM: ${AVAIL_RAM_MB} MB (recommend >= ${MIN_AVAIL_MB} MB — close browser tabs)"
fi

# 4. Hardware virtualization & VirtualBox kernel driver
if grep -Eq '(vmx|svm)' /proc/cpuinfo; then
  pass "CPU hardware virtualization (VT-x/AMD-V) enabled"
else
  fail "CPU hardware virtualization not detected"
fi

if [[ -e /dev/vboxdrv ]]; then
  pass "VirtualBox driver (/dev/vboxdrv) loaded"
else
  fail "VirtualBox driver (/dev/vboxdrv) missing"
fi

# 5. Network reachability
if curl -fsI --max-time 5 https://deb.debian.org >/dev/null 2>&1; then
  pass "Network reachable (deb.debian.org)"
else
  fail "Cannot reach deb.debian.org"
fi

# 6. /goinfre forwards & session hygiene (prevent heavy writes to $HOME or /tmp)
check_goinfre_var() {
  local var_name="$1"
  local var_val="${!var_name:-}"
  if [[ -z "$var_val" ]]; then
    fail "$var_name is not set (run: source scripts/env.sh)"
  elif [[ "$var_val" != "$GOINFRE_ROOT/"* && "$var_val" != "$GOINFRE_ROOT" ]]; then
    fail "$var_name=$var_val is outside $GOINFRE_ROOT"
  else
    pass "$var_name -> $var_val"
  fi
}

check_goinfre_var "TMPDIR"
check_goinfre_var "IOT_GOINFRE_ROOT"
check_goinfre_var "VBOX_USER_HOME"
if [[ "$MODE" == "build" ]]; then
  check_goinfre_var "PACKER_CACHE_DIR"
  check_goinfre_var "PACKER_PLUGIN_PATH"
  check_goinfre_var "PACKER_CONFIG_DIR"
  check_goinfre_var "PACKER_LOG_PATH"
else
  check_goinfre_var "VAGRANT_HOME"
  check_goinfre_var "VAGRANT_DOTFILE_PATH"
fi

if command -v VBoxManage >/dev/null 2>&1; then
  VBOX_MF=$(VBoxManage list systemproperties 2>/dev/null | awk -F: '/Default machine folder/ {sub(/^[ \t]+/, "", $2); print $2}' || true)
  if [[ -z "$VBOX_MF" ]]; then
    warn "Could not read VirtualBox default machine folder"
  elif [[ "$VBOX_MF" != "$GOINFRE_ROOT/"* ]]; then
    fail "VirtualBox machinefolder is '$VBOX_MF' (expected under $GOINFRE_ROOT; run ./scripts/env.sh)"
  else
    pass "VirtualBox machinefolder -> $VBOX_MF"
  fi

  if [[ "$MODE" == "build" ]]; then
    if VBoxManage list vms 2>/dev/null | grep -q '"debian-trixie-builder"'; then
      fail "Stale VM 'debian-trixie-builder' is still registered in VirtualBox (run: make clean-build)"
    else
      pass "No stale 'debian-trixie-builder' VM registered"
    fi
  fi
fi

# Check current $HOME filesystem usage against 5 GB quota (warn if >= 75%)
read -r HOME_USED_KB HOME_AVAIL_KB HOME_PCT <<< "$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {gsub(/%/, "", $5); print $3, $4, $5}')"
if [[ -n "${HOME_USED_KB:-}" ]]; then
  HOME_USED_MB=$((HOME_USED_KB / 1024))
  HOME_AVAIL_MB=$((HOME_AVAIL_KB / 1024))
  if (( HOME_PCT >= 75 )); then
    warn "Home (~) usage is ${HOME_USED_MB} MB (${HOME_PCT}%, ${HOME_AVAIL_MB} MB free)"
  else
    pass "Home (~) usage: ${HOME_USED_MB} MB (${HOME_PCT}%, ${HOME_AVAIL_MB} MB free)"
  fi
fi

# Warn if heavy directories exist inside $HOME, /tmp, or repo
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
for stray in \
  "$HOME/.config/packer/plugins" \
  "$HOME/.config/VirtualBox" \
  "$HOME/VirtualBox VMs" \
  "$HOME/.vagrant.d" \
  "$REPO_ROOT/packer/packer_cache" \
  "$REPO_ROOT/packer_cache"
do
  if [[ -e "$stray" ]] && [[ -n "$(ls -A "$stray" 2>/dev/null)" ]]; then
    warn "Non-empty directory in home/repo quota: $stray (move or remove to save ~ quota)"
  fi
done

if compgen -G "/tmp/packer*" >/dev/null 2>&1; then
  warn "Found temporary Packer files in /tmp (clean with: rm -rf /tmp/packer*)"
fi

if [[ "$MODE" == "up" ]]; then
  if [[ ! -f "$REPO_ROOT/Vagrantfile" ]]; then
    fail "Missing Vagrantfile at $REPO_ROOT/Vagrantfile"
  else
    pass "Found Vagrantfile"
  fi

  BOX_ARTIFACT="$GOINFRE_ROOT/packer/build/debian-trixie.box"
  RELEASE_BOX="$GOINFRE_ROOT/release/debian-trixie.box"
  RELEASE_BOX_URL="https://github.com/hlaadiou/yamata/releases/download/v1.0.0/debian-trixie.box"
  if vagrant box list 2>/dev/null | grep -qE '^yamata/debian-trixie[[:space:]]'; then
    pass "Vagrant box 'yamata/debian-trixie' is registered"
  elif [[ -s "$BOX_ARTIFACT" ]]; then
    pass "Built box found at $BOX_ARTIFACT (ready for box-add)"
  elif [[ -s "$RELEASE_BOX" ]]; then
    pass "Released box download found at $RELEASE_BOX (ready for box-add)"
  elif curl -fsIL --max-time 10 "$RELEASE_BOX_URL" >/dev/null 2>&1; then
    pass "Published base-box release is reachable"
  else
    fail "Missing 'yamata/debian-trixie' box and local artifacts; could not reach $RELEASE_BOX_URL; run make build to build locally"
  fi
fi

echo "====================================="
if (( ERRORS > 0 )); then
  printf "Preflight FAILED (%d error(s)).\n" "$ERRORS"
  exit 1
fi
echo "Preflight PASSED."
