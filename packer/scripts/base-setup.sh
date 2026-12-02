#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

install -D -o root -g root -m 0644 /tmp/yamata-kvm.cfg /etc/default/grub.d/90-yamata-kvm.cfg
update-grub

# 1. Install Vagrant's default public key (Vagrant rotates this on first `vagrant up`)
mkdir -p /home/vagrant/.ssh
chmod 0700 /home/vagrant/.ssh
curl -fsSL https://raw.githubusercontent.com/hashicorp/vagrant/main/keys/vagrant.pub \
  -o /home/vagrant/.ssh/authorized_keys
chmod 0600 /home/vagrant/.ssh/authorized_keys
chown -R vagrant:vagrant /home/vagrant/.ssh

# 2. Disable SSH reverse DNS lookups for instant `vagrant ssh`
sed -i 's/^#UseDNS.*/UseDNS no/' /etc/ssh/sshd_config
grep -q "^UseDNS no" /etc/ssh/sshd_config || echo "UseDNS no" >> /etc/ssh/sshd_config

# Generate missing host keys before sshd validates its configuration and starts.
install -d -m 0755 /etc/systemd/system/ssh.service.d
cat > /etc/systemd/system/vagrant-ssh-host-keys.service <<'EOF'
[Unit]
Description=Generate missing SSH host keys for the Vagrant guest

[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A
EOF
cat > /etc/systemd/system/ssh.service.d/host-keys.conf <<'EOF'
[Unit]
Requires=vagrant-ssh-host-keys.service
After=vagrant-ssh-host-keys.service
EOF

# 3. Compile VirtualBox Guest Additions (Packer uploads VBoxGuestAdditions.iso to /home/vagrant/)
apt-get update -y
apt-get install -y build-essential dkms ca-certificates
mkdir -p /mnt/vbox
mount -o loop /home/vagrant/VBoxGuestAdditions.iso /mnt/vbox
sh /mnt/vbox/VBoxLinuxAdditions.run || true
umount /mnt/vbox
rm -rf /mnt/vbox /home/vagrant/VBoxGuestAdditions.iso

if ! modinfo vboxguest >/dev/null 2>&1; then
  echo "ERROR: VirtualBox Guest Additions kernel module (vboxguest) failed to build" >&2
  exit 1
fi

# 4. Clean caches and machine-specific identifiers
apt-get autoremove -y
apt-get clean
rm -rf /var/lib/apt/lists/*
truncate -s 0 /etc/machine-id
rm -rf /var/lib/dbus/machine-id /tmp/* /var/tmp/* || true
rm -f /root/.bash_history /home/vagrant/.bash_history
