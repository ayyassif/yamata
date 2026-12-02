SHELL := /usr/bin/env bash

IOT_GOINFRE_ROOT           := /goinfre/$(USER)/yamata
export IOT_GOINFRE_ROOT
export PATH                 := $(IOT_GOINFRE_ROOT)/bin:$(PATH)
export PACKER_CACHE_DIR     := $(IOT_GOINFRE_ROOT)/packer/cache
export PACKER_PLUGIN_PATH   := $(IOT_GOINFRE_ROOT)/packer/plugins
export PACKER_CONFIG_DIR    := $(IOT_GOINFRE_ROOT)/packer/config
export PACKER_LOG_PATH      := $(IOT_GOINFRE_ROOT)/tmp/packer.log
export TMPDIR               := $(IOT_GOINFRE_ROOT)/tmp
export VAGRANT_HOME         := $(IOT_GOINFRE_ROOT)/vagrant/home
export VAGRANT_DOTFILE_PATH := $(IOT_GOINFRE_ROOT)/vagrant/state/yamata-workstation-trixie
export VBOX_USER_HOME       := $(IOT_GOINFRE_ROOT)/virtualbox/user
export VBOX_MACHINE_FOLDER  := $(IOT_GOINFRE_ROOT)/virtualbox/machines

PACKER_DIR := packer
PACKER_TPL := debian-base.pkr.hcl
BOX_NAME   := yamata/debian-trixie
BOX_OUTPUT := $(IOT_GOINFRE_ROOT)/packer/build/debian-trixie.box
BOX_SHA256 := $(BOX_OUTPUT).sha256
RELEASE_BOX := $(IOT_GOINFRE_ROOT)/release/debian-trixie.box
RELEASE_SHA256 := $(RELEASE_BOX).sha256
RELEASE_BOX_URL := https://github.com/hlaadiou/yamata/releases/download/v1.0.0/debian-trixie.box
RELEASE_BOX_DIGEST := d2714adb0a2e29c10a6bb15b4d1fc4020a8b424b3b880844277441cb876af2b7
RELEASE_SHA256_URL := $(RELEASE_BOX_URL).sha256

.PHONY: help setup-goinfre preflight preflight-build validate build verify-box rebuild clean-build check-home doctor \
	box-add up start provision verify-workstation tunnel ssh status halt destroy

help:
	@echo "Environment"
	@echo "  doctor             Check host requirements, Packer template, and home quota"
	@echo "  setup-goinfre      Create isolated paths under $(IOT_GOINFRE_ROOT)"
	@echo "  check-home         Audit home usage and stray VM/Packer/Vagrant paths"
	@echo ""
	@echo "Base box"
	@echo "  validate           Format and validate the Packer template"
	@echo "  build              Build the Debian base box locally"
	@echo "  verify-box         Verify the box archive and write a portable checksum"
	@echo "  rebuild            Remove only the Packer builder artifacts and rebuild"
	@echo "  clean-build        Remove the registered Packer builder and build outputs"
	@echo "  box-add            Verify and register the local or released base box"
	@echo ""
	@echo "Workstation"
	@echo "  up                 Bootstrap if needed, provision if new, and start"
	@echo "  start              Start/resume an existing VM without provisioning"
	@echo "  provision          Re-run Ansible provisioning"
	@echo "  verify-workstation Verify guest tools, nested VT-x, and synced project"
	@echo "  ssh                Open a shell in the workstation"
	@echo "  status             Show workstation status"
	@echo "  tunnel             Forward browser ports and open SOCKS5 proxy"
	@echo "  halt               Gracefully stop the workstation"
	@echo "  destroy            Destroy the VM without touching ./project"

setup-goinfre:
	@./scripts/env.sh

preflight-build: setup-goinfre
	@./scripts/preflight.sh build

preflight: setup-goinfre
	@./scripts/preflight.sh up

validate: setup-goinfre
	cd $(PACKER_DIR) && packer fmt -check -diff $(PACKER_TPL) && packer init $(PACKER_TPL) && packer validate $(PACKER_TPL)

build: preflight-build validate
	cd $(PACKER_DIR) && packer build $(PACKER_TPL)
	@$(MAKE) --no-print-directory verify-box

verify-box:
	@test -s "$(BOX_OUTPUT)" || { echo "ERROR: Missing or empty box at $(BOX_OUTPUT)" >&2; exit 1; }
	@tar -tzf "$(BOX_OUTPUT)" >/dev/null
	@cd "$(dir $(BOX_OUTPUT))" && sha256sum "$(notdir $(BOX_OUTPUT))" > "$(notdir $(BOX_SHA256))"
	@echo "Box verified: $(BOX_OUTPUT) ($$(du -sh "$(BOX_OUTPUT)" | cut -f1))"
	@echo "SHA256 file:  $(BOX_SHA256)"
	@cat "$(BOX_SHA256)"
	@df -Ph "$$HOME" | awk 'NR==2 {printf "Home (~) usage: %s used / %s total (%s, %s free)\n", $$3, $$2, $$5, $$4}'

rebuild: clean-build build

clean-build:
	@if command -v VBoxManage >/dev/null 2>&1; then \
		$(MAKE) --no-print-directory setup-goinfre >/dev/null; \
		if VBoxManage list vms 2>/dev/null | grep -q '"debian-trixie-builder"'; then \
			echo "Unregistering stale debian-trixie-builder VM..."; \
			VBoxManage unregistervm debian-trixie-builder --delete; \
		fi; \
	fi
	rm -rf "$(IOT_GOINFRE_ROOT)/packer/build/trixie-vm" "$(BOX_OUTPUT)" "$(BOX_SHA256)"
	rm -rf "$(TMPDIR)"/packer* "$(PACKER_DIR)/packer_cache" packer_cache

check-home:
	@echo "=== Home (~) total & top disk consumers ==="
	@du -sh "$$HOME" 2>/dev/null || true
	@du -sh "$$HOME"/* "$$HOME"/.[!.]* 2>/dev/null | sort -hr | head -n 15 || true
	@echo "=== Stray VM/Packer/Vagrant paths check ==="
	@for p in "$$HOME/.config/packer/plugins" "$$HOME/.config/VirtualBox" "$$HOME/VirtualBox VMs" "$$HOME/.vagrant.d" "$(PACKER_DIR)/packer_cache" packer_cache; do \
		if [ -e "$$p" ]; then echo "[FOUND] $$p ($$(du -sh "$$p" 2>/dev/null | cut -f1))"; else echo "[CLEAN] $$p"; fi; \
	done

doctor: preflight-build validate check-home

box-add: setup-goinfre
	@set -euo pipefail; \
	if [ -s "$(BOX_OUTPUT)" ]; then \
		box="$(BOX_OUTPUT)"; checksum="$(BOX_SHA256)"; \
	elif [ -s "$(RELEASE_BOX)" ]; then \
		box="$(RELEASE_BOX)"; checksum="$(RELEASE_SHA256)"; \
	else \
		box="$(RELEASE_BOX)"; checksum="$(RELEASE_SHA256)"; \
	fi; \
	if [ "$$box" = "$(RELEASE_BOX)" ]; then \
		tmp_checksum="$${checksum}.part.$$$$"; tmp_box="$${box}.part.$$$$"; \
		trap 'rm -f "$$tmp_checksum" "$$tmp_box"' EXIT; \
		if [ ! -s "$$checksum" ]; then \
			echo "Downloading checksum into $(IOT_GOINFRE_ROOT)..."; \
			curl -fL --retry 3 --output "$$tmp_checksum" "$(RELEASE_SHA256_URL)"; \
			mv "$$tmp_checksum" "$$checksum"; \
		fi; \
		if [ ! -s "$$box" ]; then \
			echo "Downloading released base box into $(IOT_GOINFRE_ROOT)..."; \
			curl -fL --retry 3 --output "$$tmp_box" "$(RELEASE_BOX_URL)"; \
			mv "$$tmp_box" "$$box"; \
		fi; \
	fi; \
	if [ "$$box" = "$(RELEASE_BOX)" ]; then \
		printf "%s  %s\n" "$(RELEASE_BOX_DIGEST)" "$$box" | sha256sum -c -; \
	fi; \
	if [ -s "$$checksum" ]; then \
		(cd "$$(dirname "$$box")" && sha256sum -c "$$(basename "$$checksum")"); \
	elif [ "$$box" = "$(RELEASE_BOX)" ]; then \
		echo "ERROR: Missing checksum for released box: $$checksum" >&2; exit 1; \
	fi; \
	tar -tzf "$$box" >/dev/null || { echo "ERROR: Invalid box archive: $$box" >&2; exit 1; }; \
	vagrant box add --force "$(BOX_NAME)" "$$box"

define ensure_vboxsvc
	@if command -v VBoxManage >/dev/null 2>&1; then \
		setsid VBoxManage list systemproperties </dev/null >/dev/null 2>&1 || true; \
	fi
endef

up: preflight
	@if ! vagrant box list 2>/dev/null | grep -qE '^$(BOX_NAME)[[:space:]]'; then \
		$(MAKE) --no-print-directory box-add; \
	fi
	$(ensure_vboxsvc)
	vagrant up

start: setup-goinfre
	@$(ensure_vboxsvc)
	@state="$$(vagrant status --machine-readable | awk -F, '$$3 == "state" { print $$4; exit }')"; \
	if [ -z "$$state" ] || [ "$$state" = "not_created" ]; then \
		echo "ERROR: iot-workstation does not exist; run 'make up' to create it." >&2; exit 1; \
	fi
	vagrant up

provision: preflight
	$(ensure_vboxsvc)
	vagrant provision

verify-workstation: setup-goinfre
	$(ensure_vboxsvc)
	vagrant ssh -c '\
		set -e; \
		. /etc/os-release; \
		test "$$VERSION_CODENAME" = trixie; \
		echo "Guest OS:   $$PRETTY_NAME"; \
		vtx=$$(grep -Ec "(vmx|svm)" /proc/cpuinfo); \
		echo "Nested VT-x cores: $$vtx"; \
		test "$$vtx" -ge 2; \
		VBoxManage list hostinfo >/dev/null; \
		VBoxManage --version; \
		vagrant --version; \
		docker info --format "Docker server {{.ServerVersion}}"; \
		k3d --version; \
		kubectl version --client; \
		helm version --short; \
		test -f /etc/vbox/networks.conf; \
		mountpoint -q /home/vagrant/project || { echo "Project shared folder is not mounted" >&2; exit 1; }; \
		echo "Synced /home/vagrant/project:"; \
		ls -la /home/vagrant/project \
	'

tunnel: setup-goinfre
	@echo "Opening SSH SOCKS5 proxy on 127.0.0.1:1080 and forwards 8888, 8080 (Ctrl+C to close)..."
	vagrant ssh -- -N -D 1080 -L 8888:127.0.0.1:8888 -L 8080:127.0.0.1:8080

ssh: setup-goinfre
	$(ensure_vboxsvc)
	vagrant ssh

status: setup-goinfre
	$(ensure_vboxsvc)
	vagrant status

halt: setup-goinfre
	$(ensure_vboxsvc)
	vagrant halt

destroy: setup-goinfre
	$(ensure_vboxsvc)
	vagrant destroy -f
