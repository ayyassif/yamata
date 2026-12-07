#!/usr/bin/env bash
set -euo pipefail

root="/goinfre/$(id -un)/yamata"
if [[ "${IOT_GOINFRE_ROOT:-}" != "$root" || -L "$root" || -L "$(dirname "$root")" || -L /goinfre ]]; then
  echo "Refusing reset: unexpected or symlinked Yamata state directory." >&2
  exit 1
fi
if [[ "${VBOX_USER_HOME:-}" != "$root/virtualbox/user" ||
      "${VAGRANT_HOME:-}" != "$root/vagrant/home" ||
      "${VAGRANT_DOTFILE_PATH:-}" != "$root/vagrant/state/yamata-workstation-trixie" ]]; then
  echo "Refusing reset: VM paths differ from the standard Yamata layout." >&2
  exit 1
fi
for path in virtualbox virtualbox/user vagrant vagrant/home vagrant/state vagrant/state/yamata-workstation-trixie; do
  if [[ -L "$root/$path" ]]; then
    echo "Refusing reset: $root/$path is a symlink." >&2
    exit 1
  fi
done
checkout=$(pwd -P)
case "$checkout/" in
  "$root/"*) echo "Refusing reset: checkout is inside the state directory." >&2; exit 1 ;;
esac

check_project_overlap() {
  local project
  IFS= read -r -d '' project < <(realpath -mz -- "$1") || exit 1
  case "${project%/}/" in
    "$root/"*) echo "Refusing reset: $1 resolves inside the state directory." >&2; exit 1 ;;
  esac
  case "$root/" in
    "${project%/}/"*) echo "Refusing reset: the state directory resolves inside $1." >&2; exit 1 ;;
  esac
}

check_project_overlap "$checkout/project"
settings="$checkout/.yamata-project"
if [[ -e "$settings" || -L "$settings" ]]; then
  if [[ ! -f "$settings" || ! -r "$settings" ]] ||
     IFS= read -r -d '' _ < "$settings" ||
     ! mapfile -t paths < "$settings"; then
    echo "Refusing reset: expected a readable path file at $settings." >&2
    exit 1
  fi
  path=${paths[0]-}
  path=${path%$'\r'}
  if [[ "${#paths[@]}" != 1 || "$path" != /* ]]; then
    echo "Refusing reset: $settings must contain one absolute path to a solutions directory." >&2
    exit 1
  fi
  if [[ ! -d "$path" ]]; then
    echo "Refusing reset: directory in $settings does not exist: $path" >&2
    exit 1
  fi
  check_project_overlap "$path"
fi

echo "Reset destroys the Yamata workstation and builder and removes $root."
if [[ "${1:-}" != 1 ]]; then
  echo "To confirm, run 'make reset CONFIRM=1'."
  exit 0
fi
if [[ ! -d "$root" ]]; then
  exit 0
fi

vagrant destroy -f
registered=$(VBoxManage list vms)
for vm in debian-trixie-builder yamata-workstation-trixie; do
  if grep -Fq "\"$vm\" " <<< "$registered"; then
    VBoxManage unregistervm "$vm" --delete
  fi
done
rm -rf -- "$root"
