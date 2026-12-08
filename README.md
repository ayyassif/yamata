# Yamata

Yamata provisions a Debian 13 (Trixie) workstation for 42’s Inception-of-Things project. Run `make up` to download the prebuilt VirtualBox image and provision the workstation with Ansible. Yamata shares its starter `project/` directory or your separate solutions checkout with the VM.

## Prerequisites

- VirtualBox and Vagrant already installed on the host
- `VBoxManage`, `vagrant`, `curl`, and `make`
- `/goinfre/$USER` writable with at least **25 GB** free space
- CPU hardware virtualization (`VT-x` / `AMD-V`) and `/dev/vboxdrv` loaded

## Typical workflow

### First session on a lab machine

Open a terminal on the lab host and clone Yamata into your workspace. Run the Make commands from the checkout:

```bash
git clone https://github.com/hlaadiou/yamata.git
cd yamata
make doctor
make up
make ssh
```

`make doctor` checks the host prerequisites. On a fresh setup, `make up` downloads and verifies the release box, then boots and provisions the workstation. Fresh `v1.0.1` workstations can run nested VirtualBox on the first boot. To use a local build, run `make build` before creating the workstation with `make up`.

### Work inside the workstation

After `make ssh`, switch to the shared folder and select the part you are working on:

```bash
cd /home/vagrant/project
ls
```

The guest's `/home/vagrant/project/` shows the selected host workspace. You can edit it with your host editor and run your project commands inside the VM. For a browser on the host, start `make tunnel` in a second host terminal when you need access to services inside the VM.

### Connect a separate solutions checkout

Put `p1/`, `p2/`, `p3/`, and `bonus/` at the root of your solutions repository. From the Yamata checkout, record its absolute path in the Git-ignored `.yamata-project` file:

```bash
printf '%s\n' '/home/me/work/iot-solutions' > .yamata-project
```

Use your actual path. Paths with spaces work, and the file should contain just the path on one line. If you already have work in Yamata's `project/`, copy it into the solutions checkout and verify it before switching. Commit solution changes from the solutions checkout.

For a new VM, run `make up`. If the VM is running, run `make halt` and then `make start` to apply the new mount. If it is already stopped, run `make start`. The guest path is still `/home/vagrant/project`. Remove `.yamata-project` and restart the VM to return to the starter folders.

### End the session and return later

Type `exit` to leave the guest, then run `make halt` from the host checkout to shut down the VM. On your next session with the same machine and Yamata state, run `make start` and `make ssh`. This reuses the box and workstation without reprovisioning. Use `make status` if you are unsure whether the VM is running.

To update an existing workstation, update the checkout to `v1.0.1`, start the workstation if stopped, and run `make provision`. If provisioning reports that the running kernel still needs the KVM setting, run `make reboot` once. This applies the setting in place and verifies the guest tools and shared mount.

### Run Yamata commands from any directory

This step is optional. To run the Make targets without changing into the checkout, run this once from the checkout:

```bash
bash yamata --install
```

It adds the checkout to your `PATH` with one marked line in `~/.zshrc` for zsh. For Bash, it adds the line to `~/.bashrc` for interactive non-login shells and to the active Bash login profile (`~/.bash_profile`, `~/.bash_login`, or `~/.profile`) for login shells. The line is safe to load from both files and avoids duplicate PATH entries. Installation needs no root or sudo. For any other shell, `--install` stops without changing anything; add the checkout to `PATH` in that shell's startup file yourself. Open a new terminal, then use `yamata` in place of `make` from any directory:

```bash
yamata up
yamata ssh
yamata reset CONFIRM=1
```

`yamata` runs `make -C` on the checkout, so every target and variable works as it does with `make`. `yamata --help` (or plain `yamata`) shows the Make help followed by the `yamata` commands. If you move the checkout, run `bash yamata --install` again from its new location. Run `yamata --uninstall` to remove the `PATH` line from the supported startup files.

### Open the workstation in VS Code (`yamata code`)

With the workstation running, run:

```bash
yamata code
```

This opens VS Code on the host, connected to `iot-workstation` over SSH, in `/home/vagrant/project`. The integrated terminal and extensions run inside the VM. If VS Code asks for the remote platform, choose Linux. The first connection installs the VS Code Server inside the VM, so it takes longer.

`yamata code` installs VS Code's Remote - SSH extension if it is missing. On every run it writes the VM's SSH entry to `$IOT_GOINFRE_ROOT/ssh/config`, so the entry follows the VM's current port and key. The first run also adds one `Include` line for that entry at the top of `~/.ssh/config`, so `ssh iot-workstation` works from a host terminal too. `make reset` removes the entry; the `Include` line then does nothing and can stay.

`yamata code` looks for VS Code on your `PATH`, in the usual snap, `.deb`, and Flatpak locations, and in any VS Code window that is open. If it reports that VS Code was not found, open a VS Code window and run it again, or set `YAMATA_CODE` to VS Code's `code` command:

```bash
YAMATA_CODE=/path/to/VSCode-linux-x64/bin/code yamata code
```

### Using the same box for Parts 1 and 2

Put these settings inside the `Vagrant.configure` block of each part's Vagrantfile, alongside the part's machine definitions and K3s provisioning.

```ruby
config.vm.box = "yamata/debian-trixie-v1.0.1"
config.vm.box_url = "https://github.com/hlaadiou/yamata/releases/download/v1.0.1/debian-trixie.box"
config.vm.box_download_checksum_type = "sha256"
config.vm.box_download_checksum = "4a19c4a177513dc30f0c191b13e740feb607b7ee908e2cdf0de7fe49635eac00"
```


### Browser access during evaluations (`make tunnel`)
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

`make box-add` downloads the published box and `.sha256` sidecar on a fresh setup, verifies the pinned SHA-256, and registers the box. The release asset is pinned to `v1.0.1`; `box-release.env` supplies the version and digest used by both Make and Vagrant.

If you invoke `packer`, `vagrant`, or `VBoxManage` directly outside `make`, initialize the isolated paths and Vagrant wrapper once, then load the environment in your shell:

```bash
make setup-goinfre
source scripts/env.sh
```

## Available `make` targets

### Everyday use

| Command | What it does |
| --- | --- |
| `make help` | List commands. This is the default when you run plain `make`. |
| `make up` | Register the box if needed and start the workstation, provisioning it on first creation. |
| `make up REBOOT=1` | Explicitly reboot after startup and verify the guest. |
| `make start` | Start or resume an existing workstation without provisioning. |
| `make reboot` | Restart the running workstation without provisioning, then verify the guest. |
| `make ssh` | Open a shell inside the workstation. |
| `make status` | Show the workstation state. |
| `make halt` | Shut down the workstation. |
| `make provision` | Rerun Ansible provisioning in the workstation. |
| `make verify-workstation` | Check guest tools, nested virtualization, the live KVM setting when available, and the shared folder. |
| `make tunnel` | Forward host ports 8888 and 8080 and open a SOCKS5 proxy on port 1080. |

### Build and diagnostics

| Command | What it does |
| --- | --- |
| `make doctor` | Check peer install prerequisites and audit home disk usage. |
| `make doctor-build` | Check build prerequisites, validate the Packer template, and audit home disk usage. |
| `make preflight` | Check host prerequisites and base box availability for workstation setup. |
| `make preflight-build` | Check host prerequisites for building the box. |
| `make setup-goinfre` | Initialize isolated Yamata paths and set the VirtualBox machine folder. |
| `make check-home` | Show home disk usage and flag VM or builder paths outside the isolated state. |
| `make validate` | Check Packer formatting, initialize plugins, and validate the template. |
| `make build` | Build the Debian box locally and generate its checksum. |
| `make verify-box` | Check the local box archive and write its SHA-256 checksum. |
| `make box-add` | Verify and register the local build or release box. |
| `make rebuild` | Clean local builder artifacts, then build the box again. |

### Cleanup

| Command | What it does |
| --- | --- |
| `make clean-release` | Remove cached release assets and partial downloads. |
| `make clean-packer-cache` | Remove the Packer download cache. |
| `make clean-build` | Remove the Packer builder VM and local build artifacts. |
| `make destroy` | Destroy the workstation while keeping cached boxes and downloads. |
| `make reset` | Preview full cleanup. Run `make reset CONFIRM=1` to remove Yamata state while preserving your host workspace. |

### Remove all Yamata state

Exit the guest shell, stop any running `make tunnel` with Ctrl+C, and run these commands from the host checkout:

```bash
make reset
make reset CONFIRM=1
```

The first command previews the reset. The second destroys the workstation, unregisters the Yamata builder if present, and removes Yamata's boxes, caches, logs, and VM metadata under `/goinfre/$USER/yamata`. Files stored only inside the VM are lost.

Reset targets Yamata's dedicated state directory. It refuses to proceed if the state directory overlaps either the starter `project/` or the configured solutions checkout, including through symlinks. If you want to remove the Yamata checkout itself, first move any work stored in its `project/` somewhere you intend to keep. VirtualBox, Vagrant, and Packer on the host are shared tools and stay installed.

## Troubleshooting

- **Starting a VM that has not been created:** Run `make up`; `make start` intentionally does not bootstrap a missing VM.
- **Low RAM warning:** Close heavy desktop apps/browser tabs before running `make up` (`iot-workstation` uses `4096 MB` RAM; host preflight warns if available RAM is `< 4500 MB`).
- **Launching VirtualBox GUI:** Run `make setup-goinfre`, then launch it from a shell with `source scripts/env.sh && VirtualBox &`. `VBOX_USER_HOME` points to `$IOT_GOINFRE_ROOT/virtualbox/user`.
