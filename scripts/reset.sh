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

project=$(realpath -m -- "$checkout/project")
case "$project/" in
  "$root/"*) echo "Refusing reset: project/ resolves inside the state directory." >&2; exit 1 ;;
esac
case "$root/" in
  "$project/"*) echo "Refusing reset: the state directory resolves inside project/." >&2; exit 1 ;;
esac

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
