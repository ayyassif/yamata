# Yamata

Yamata provisions a Debian 13 (Trixie) workstation for 42’s Inception-of-Things project. Run `make up` to download the prebuilt VirtualBox image and provision the workstation with Ansible. Local work goes in `project/`, which is shared with the VM.

## Prerequisites

- VirtualBox and Vagrant already installed on the host
- `VBoxManage`, `vagrant`, `curl`, and `make`
- `/goinfre/$USER` writable with at least **25 GB** free space
- CPU hardware virtualization (`VT-x` / `AMD-V`) and `/dev/vboxdrv` loaded

## Quickstart

### 1. Base Box
```bash
make up         # Downloads/verifies the v1.0.0 box when needed, then starts the workstation
```

After first provisioning, run `make halt && make start` before starting nested VirtualBox guests. The reboot applies the KVM module option configured by Ansible.

### 2. Work in the Outer VM
```bash
make verify-workstation  # Verify nested VT-x, guest tools, and synced project
make ssh                 # Enter iot-workstation and work inside /home/vagrant/project
```

For day-to-day use, `make start` starts an existing halted VM or resumes a paused VM without reprovisioning. Use `make up` for first-time setup or when bootstrap/provisioning is needed.

Inside `iot-workstation`, `./project` is synced to `/home/vagrant/project`. Its placeholder directories are ready for local work.

### Using the same box for Parts 1 and 2

Put these settings inside the `Vagrant.configure` block of each part's Vagrantfile, alongside the part's machine definitions and K3s provisioning.

```ruby
config.vm.box = "yamata/debian-trixie"
config.vm.box_url = "https://github.com/hlaadiou/yamata/releases/download/v1.0.0/debian-trixie.box"
config.vm.box_download_checksum_type = "sha256"
config.vm.box_download_checksum = "d2714adb0a2e29c10a6bb15b4d1fc4020a8b424b3b880844277441cb876af2b7"
```


### 3. Browser Access During Evaluations (`make tunnel`)
`iot-workstation` stays headless to save host RAM. When testing web endpoints inside the VM (`192.168.56.110` for Part 2, or `localhost:8888` / Argo CD / GitLab UIs for Part 3 / Bonus), run in another host terminal:
```bash
make tunnel
```
This forwards `127.0.0.1:8888` and `127.0.0.1:8080`, and exposes a SOCKS5 proxy on `127.0.0.1:1080` so your host browser can reach `192.168.56.110`.

## How Session / `/goinfre` Isolation Works

Running via `make` automatically exports all heavy paths into `/goinfre/$USER/yamata`:

| Variable | Destination | Purpose |
| :--- | :--- | :--- |
| `IOT_GOINFRE_ROOT` | `/goinfre/$USER/yamata` | Root for all workstation VM/build/tool data |
| `PACKER_CACHE_DIR` | `$IOT_GOINFRE_ROOT/packer/cache` | Debian ISO & Guest Additions ISO cache |
| `PACKER_PLUGIN_PATH` | `$IOT_GOINFRE_ROOT/packer/plugins` | Packer `virtualbox` & `vagrant` plugins |
| `PACKER_CONFIG_DIR` | `$IOT_GOINFRE_ROOT/packer/config` | Packer config & checkpoint state |
| `PACKER_LOG_PATH` / `TMPDIR` | `$IOT_GOINFRE_ROOT/tmp` | Packer logs and temporary files |
| `VBOX_USER_HOME` | `$IOT_GOINFRE_ROOT/virtualbox/user` | Isolated VirtualBox registry & logs |
| `VBOX_MACHINE_FOLDER` | `$IOT_GOINFRE_ROOT/virtualbox/machines` | VirtualBox machine files |
| `VAGRANT_HOME` | `$IOT_GOINFRE_ROOT/vagrant/home` | Registered Vagrant boxes & plugins |
| `VAGRANT_DOTFILE_PATH` | `$IOT_GOINFRE_ROOT/vagrant/state/yamata-workstation-trixie` | Local Vagrant instance metadata |
| Release downloads | `$IOT_GOINFRE_ROOT/release` | Downloaded box and checksum, verified before registration |

`make box-add` downloads the published box and `.sha256` sidecar on a fresh setup, verifies the pinned SHA-256, and registers the box. The release asset is pinned to `v1.0.0`; its direct URL is also configured in `Vagrantfile` for standard Vagrant behavior.

If you invoke `packer`, `vagrant`, or `VBoxManage` directly outside `make`, initialize the isolated paths and Vagrant wrapper once, then load the environment in your shell:

```bash
make setup-goinfre
source scripts/env.sh
```

## Available `make` Targets

| Target | Description |
| :--- | :--- |
| `make setup-goinfre` | Create isolated paths under `/goinfre/$USER/yamata` and set VirtualBox machinefolder |
| `make box-add` | Verify and register the local or released `yamata/debian-trixie` box |
| `make up` | Bootstrap the box if needed, create/provision the VM if needed, and start it |
| `make start` | Start a halted or resume a paused existing VM without bootstrapping/provisioning |
| `make provision` | Run/re-run `ansible_local` in the workstation |
| `make verify-workstation` | Verify nested VT-x and all installed workstation tools without `sudo` |
| `make ssh` / `make status` | SSH into or check status of `iot-workstation` |
| `make tunnel` | Forward `8888`, `8080`, and SOCKS5 `1080` to host |
| `make halt` / `make destroy` | Stop or destroy `iot-workstation` (never modifies `project/`) |
| `make check-home` | Show top disk consumers in `~` and flag stray VM/Packer/Vagrant folders |

## Troubleshooting

- **Starting a VM that has not been created:** Run `make up`; `make start` intentionally does not bootstrap a missing VM.
- **Low RAM warning:** Close heavy desktop apps/browser tabs before running `make up` (`iot-workstation` uses `4096 MB` RAM; host preflight warns if available RAM is `< 4500 MB`).
- **Launching VirtualBox GUI:** Run `make setup-goinfre`, then launch it from a shell with `source scripts/env.sh && VirtualBox &`. `VBOX_USER_HOME` points to `$IOT_GOINFRE_ROOT/virtualbox/user`.
