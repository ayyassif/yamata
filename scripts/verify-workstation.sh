#!/usr/bin/env bash
set -euo pipefail

. /etc/os-release
echo "Guest OS: $PRETTY_NAME"
test "$VERSION_CODENAME" = trixie
if ! grep -Eq '(^|[[:space:]])kvm\.enable_virt_at_load=0([[:space:]]|$)' /proc/cmdline; then
  echo "KVM boot setting is missing. Run 'make provision' and then 'make reboot' from the host." >&2
  exit 1
fi
vtx=$(grep -Ec 'vmx|svm' /proc/cpuinfo || true)
echo "Nested virtualization cores: $vtx"
test "$vtx" -ge 2
VBoxManage list hostinfo >/dev/null
VBoxManage --version
vagrant --version
docker info --format 'Docker server {{.ServerVersion}}'
k3d --version
kubectl version --client
helm version --short
test -f /etc/vbox/networks.conf
if [[ -e /sys/module/kvm/parameters/enable_virt_at_load ]]; then
  kvm_setting=$(sudo -n cat /sys/module/kvm/parameters/enable_virt_at_load)
  echo "KVM enable_virt_at_load: $kvm_setting"
  if [[ "$kvm_setting" != N ]]; then
    echo "KVM still reserves hardware virtualization at load. Check workstation provisioning and reboot." >&2
    exit 1
  fi
else
  echo "KVM live setting unavailable"
fi
mountpoint -q /home/vagrant/project || { echo "Project shared folder is not mounted" >&2; exit 1; }
ls -la /home/vagrant/project
