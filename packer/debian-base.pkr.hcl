packer {
  required_plugins {
    virtualbox = {
      version = "~> 1.1"
      source  = "github.com/hashicorp/virtualbox"
    }
    vagrant = {
      version = "~> 1.1"
      source  = "github.com/hashicorp/vagrant"
    }
  }
}

variable "iso_url" {
  type    = string
  default = "https://cdimage.debian.org/debian-cd/13.8.0/amd64/iso-cd/debian-13.8.0-amd64-netinst.iso"
}

variable "iso_checksum" {
  type    = string
  default = "sha256:3770c7a54890f7574a68a8b402e553806a81d6bccfb379554caad3a9a857931e"
}

variable "user" {
  type    = string
  default = env("USER")
}

variable "build_version" {
  type    = string
  default = "v1.0.1"
}

locals {
  goinfre_dir = "/goinfre/${var.user}/yamata/packer/build"
}

source "virtualbox-iso" "debian" {
  vm_name          = "debian-trixie-builder"
  output_directory = "${local.goinfre_dir}/trixie-vm"
  guest_os_type    = "Debian_64"
  iso_url          = var.iso_url
  iso_checksum     = var.iso_checksum
  disk_size        = 30720
  memory           = 1536
  cpus             = 2
  headless         = true
  http_directory   = "http"
  ssh_username     = "vagrant"
  ssh_password     = "vagrant"
  ssh_timeout      = "20m"

  # Scrub host keys after establishing Packer's final SSH session, then zero
  # free space before exporting the disk.
  shutdown_timeout = "20m"
  shutdown_command = <<-EOT
    echo 'vagrant' | sudo -S bash -ec '
      shopt -s nullglob
      # Unlinking alone left recoverable key data in the exported ext4 disk.
      for host_key in /etc/ssh/ssh_host_*_key; do
        shred --iterations=0 --zero --exact -- "$host_key"
        rm -- "$host_key"
      done
      rm -f /etc/ssh/ssh_host_*_key.pub
      dd if=/dev/zero of=/EMPTY bs=1M || true
      sync /EMPTY
      rm -f /EMPTY
      sync
      shutdown -P now
    '
  EOT

  boot_wait = "5s"
  boot_command = [
    "<esc><wait>",
    "auto preseed/url=http://{{ .HTTPIP }}:{{ .HTTPPort }}/preseed.cfg ",
    "debian-installer=en_US.UTF-8 auto locale=en_US.UTF-8 kbd-chooser/method=us ",
    "netcfg/get_hostname=debian-base netcfg/get_domain=local ",
    "fb=false debconf/frontend=noninteractive console-setup/ask_detect=false ",
    "<enter>"
  ]
}

build {
  sources = ["source.virtualbox-iso.debian"]

  provisioner "file" {
    source      = "scripts/yamata-kvm.cfg"
    destination = "/tmp/yamata-kvm.cfg"
  }

  provisioner "shell" {
    execute_command = "echo 'vagrant' | {{.Vars}} sudo -S -E bash '{{.Path}}'"
    script          = "scripts/base-setup.sh"
  }

  post-processor "vagrant" {
    compression_level = 9
    output            = "${local.goinfre_dir}/${var.build_version}/debian-trixie.box"
  }
}
