#!/usr/bin/env bash
# Configure /goinfre/$USER paths so Packer, VirtualBox, and Vagrant never write
# heavy artifacts into $HOME or /tmp.
#
# Usage:
#   source scripts/env.sh      # Export env vars into current bash/zsh session
#   ./scripts/env.sh           # Also create /goinfre dirs, extract Vagrant AppImage if needed, and configure VirtualBox
#   eval "$(./scripts/env.sh --print)"

_iot_goinfre_root="/goinfre/${USER:?USER must be set}/yamata"
_iot_goinfre_bin="${_iot_goinfre_root}/bin"
_iot_vagrant_app="${_iot_goinfre_root}/vagrant-app"

export IOT_GOINFRE_ROOT="${_iot_goinfre_root}"
export PACKER_CACHE_DIR="${_iot_goinfre_root}/packer/cache"
export PACKER_PLUGIN_PATH="${_iot_goinfre_root}/packer/plugins"
export PACKER_CONFIG_DIR="${_iot_goinfre_root}/packer/config"
export PACKER_LOG_PATH="${_iot_goinfre_root}/tmp/packer.log"
export TMPDIR="${_iot_goinfre_root}/tmp"
export VAGRANT_HOME="${_iot_goinfre_root}/vagrant/home"
export VAGRANT_DOTFILE_PATH="${_iot_goinfre_root}/vagrant/state/yamata-workstation-trixie"
export VBOX_USER_HOME="${_iot_goinfre_root}/virtualbox/user"
export VBOX_MACHINE_FOLDER="${_iot_goinfre_root}/virtualbox/machines"

if [[ -x "${_iot_goinfre_bin}/vagrant" ]] && [[ ":${PATH}:" != *":${_iot_goinfre_bin}:"* ]]; then
  export PATH="${_iot_goinfre_bin}:${PATH}"
fi

_iot_find_host_vagrant() {
  local IFS=':'
  local dir candidate
  for dir in $PATH; do
    [[ "$dir" == "$_iot_goinfre_bin" ]] && continue
    candidate="${dir}/vagrant"
    if [[ -x "$candidate" && ! -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

_iot_is_appimage() {
  local bin="$1"
  [[ -r "$bin" ]] && dd if="$bin" bs=1 skip=8 count=3 2>/dev/null | grep -qa $'AI\x02'
}

if [[ "${BASH_SOURCE[0]:-}" == "${0}" ]]; then
  set -euo pipefail

  if [[ "${1:-}" == "--print" ]]; then
    cat <<EOF
export PACKER_CACHE_DIR="${PACKER_CACHE_DIR}"
export PACKER_PLUGIN_PATH="${PACKER_PLUGIN_PATH}"
export PACKER_CONFIG_DIR="${PACKER_CONFIG_DIR}"
export PACKER_LOG_PATH="${PACKER_LOG_PATH}"
export TMPDIR="${TMPDIR}"
export IOT_GOINFRE_ROOT="${IOT_GOINFRE_ROOT}"
export VAGRANT_HOME="${VAGRANT_HOME}"
export VAGRANT_DOTFILE_PATH="${VAGRANT_DOTFILE_PATH}"
export VBOX_USER_HOME="${VBOX_USER_HOME}"
export VBOX_MACHINE_FOLDER="${VBOX_MACHINE_FOLDER}"
EOF
    if [[ -x "${_iot_goinfre_bin}/vagrant" ]]; then
      printf 'export PATH="%s:${PATH}"\n' "${_iot_goinfre_bin}"
    fi
    exit 0
  fi

  if [[ ! -d /goinfre || ! -w /goinfre ]]; then
    echo "ERROR: /goinfre does not exist or is not writable" >&2
    exit 1
  fi

  mkdir -p \
    "$_iot_goinfre_bin" \
    "$PACKER_CACHE_DIR" \
    "$PACKER_PLUGIN_PATH" \
    "$PACKER_CONFIG_DIR" \
    "${_iot_goinfre_root}/packer/build" \
    "${_iot_goinfre_root}/release" \
    "$TMPDIR" \
    "$VAGRANT_HOME" \
    "$(dirname "$VAGRANT_DOTFILE_PATH")" \
    "$VBOX_USER_HOME" \
    "$VBOX_MACHINE_FOLDER"

  # If host vagrant is an AppImage, extract it once into the isolated Goinfre root
  # so VirtualBox daemons never inherit FUSE mount FDs or AppRun LD_PRELOAD/LD_LIBRARY_PATH.
  if host_vagrant="$(_iot_find_host_vagrant)"; then
    if _iot_is_appimage "$host_vagrant"; then
      src_stamp="$(stat -c '%Y:%s' "$host_vagrant")"
      cur_stamp="$(cat "${_iot_vagrant_app}/.stamp" 2>/dev/null || true)"
      if [[ "$src_stamp" != "$cur_stamp" || ! -x "${_iot_vagrant_app}/usr/bin/vagrant" ]]; then
        extract_tmp="${TMPDIR}/vagrant-extract.$$"
        rm -rf "$extract_tmp"
        mkdir -p "$extract_tmp"
        echo "Extracting Vagrant AppImage into ${_iot_vagrant_app} (one-time /goinfre setup)..."
        (cd "$extract_tmp" && "$host_vagrant" --appimage-extract >/dev/null)
        rm -rf "$_iot_vagrant_app"
        mv "${extract_tmp}/squashfs-root" "$_iot_vagrant_app"
        rm -rf "$extract_tmp"
        printf '%s\n' "$src_stamp" > "${_iot_vagrant_app}/.stamp"
      fi
      # Create a wrapper that sets LD_LIBRARY_PATH for the AppImage's bundled libs
      # (libssl-vagrant.so.3, libruby.so.3.3, etc.) WITHOUT AppRun's LD_PRELOAD
      # (libunionpreload.so) which causes VBoxSVC to inherit FUSE mount FDs.
      cat > "${_iot_goinfre_bin}/vagrant" <<'WRAPPER'
#!/usr/bin/env bash
_VAG_ROOT="PLACEHOLDER_VAGRANT_APP"
_VAG_LIB="${_VAG_ROOT}/usr/lib"

# Preserve host LD_LIBRARY_PATH for VBoxManage subprocess calls
_host_ldpath="/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu:/lib:/usr/lib:/lib64:/usr/lib64${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export VAGRANT_APPIMAGE_HOST_LD_LIBRARY_PATH="${_host_ldpath}"
export VAGRANT_APPIMAGE_LD_LIBRARY_PATH="${_VAG_LIB}:${_host_ldpath}"
export VAGRANT_APPIMAGE="1"

# Set LD_LIBRARY_PATH so Ruby finds libssl-vagrant.so.3, libruby.so.3.3, etc.
export LD_LIBRARY_PATH="${_VAG_LIB}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

exec "${_VAG_ROOT}/usr/bin/vagrant" "$@"
WRAPPER
      sed -i "s|PLACEHOLDER_VAGRANT_APP|${_iot_vagrant_app}|" "${_iot_goinfre_bin}/vagrant"
      chmod +x "${_iot_goinfre_bin}/vagrant"
      export PATH="${_iot_goinfre_bin}:${PATH}"
    fi
  fi

  if command -v VBoxManage >/dev/null 2>&1; then
    setsid VBoxManage setproperty machinefolder "$VBOX_MACHINE_FOLDER" </dev/null >/dev/null 2>&1 || \
      VBoxManage setproperty machinefolder "$VBOX_MACHINE_FOLDER"
    vbox_mf=$(VBoxManage list systemproperties 2>/dev/null | awk -F: '/Default machine folder/ {sub(/^[ \t]+/, "", $2); print $2}' || true)
    echo "Configured isolated paths at ${_iot_goinfre_root} (VBox machinefolder: ${vbox_mf:-unknown})"
  else
    echo "Configured isolated directories at ${_iot_goinfre_root}"
  fi
fi

unset _iot_goinfre_root _iot_goinfre_bin _iot_vagrant_app
unset -f _iot_find_host_vagrant _iot_is_appimage 2>/dev/null || true
