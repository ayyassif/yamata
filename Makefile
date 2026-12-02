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
include box-release.env
BUILD_VERSION := v1.0.1
BOX_OUTPUT := $(IOT_GOINFRE_ROOT)/packer/build/$(BUILD_VERSION)/debian-trixie.box
BOX_SHA256 := $(BOX_OUTPUT).sha256
RELEASE_BOX := $(IOT_GOINFRE_ROOT)/release/$(RELEASE_VERSION)/debian-trixie.box
RELEASE_SHA256 := $(RELEASE_BOX).sha256
RELEASE_BOX_URL := https://github.com/hlaadiou/yamata/releases/download/$(RELEASE_VERSION)/debian-trixie.box
RELEASE_BOX_NAME := $(if $(filter v1.0.0,$(RELEASE_VERSION)),yamata/debian-trixie,yamata/debian-trixie-$(RELEASE_VERSION))
BOX_NAME := $(if $(wildcard $(BOX_OUTPUT)),yamata/debian-trixie-$(BUILD_VERSION)-local,$(RELEASE_BOX_NAME))
export YAMATA_BOX_NAME := $(BOX_NAME)

.PHONY: help setup-goinfre preflight preflight-build validate build verify-box rebuild clean-build check-home doctor \
	box-add up start reboot provision verify-workstation tunnel ssh status halt destroy \
	doctor-build clean-release clean-packer-cache reset

help:
	@printf '%s\n' 'Workstation' \
		'  up REBOOT=1        Install/start, then explicitly reboot and verify' \
		'  up / start        Bootstrap / start an existing workstation' \
		'  ssh / status      Connect / show VM state' \
		'  halt / reboot     Stop / restart the running workstation' \
		'  verify-workstation  Check guest tools and shared folder' \
		'  provision / tunnel  Reprovision / open local forwards' \
		'  doctor            Diagnose peer installation' \
		'' 'Build and maintenance' \
		'  doctor-build / validate  Check Packer prerequisites / template' \
		'  build / rebuild   Build a box / clean and build' \
		'  verify-box / box-add  Verify a local box / register a box' \
		'  setup-goinfre / check-home  Initialize paths / audit disk usage' \
		'' 'Cleanup' \
		'  clean-release     Remove cached release downloads' \
		'  clean-packer-cache  Remove the Packer download cache' \
		'  clean-build       Remove builder and build artifacts' \
		'  destroy           Destroy only the workstation' \
		'  reset CONFIRM=1   Destroy Yamata VMs and remove all Yamata state'

setup-goinfre:
	@./scripts/env.sh

preflight-build: setup-goinfre
	@./scripts/preflight.sh build

preflight: setup-goinfre
	@./scripts/preflight.sh up "$(BOX_NAME)" "$(BOX_OUTPUT)" "$(RELEASE_BOX)" "$(RELEASE_BOX_URL)"

validate: setup-goinfre
	cd $(PACKER_DIR) && packer fmt -check -diff $(PACKER_TPL) && packer init $(PACKER_TPL) && packer validate $(PACKER_TPL)

build: preflight-build validate
	mkdir -p "$(dir $(BOX_OUTPUT))"
	cd $(PACKER_DIR) && packer build -var "build_version=$(BUILD_VERSION)" $(PACKER_TPL)
	@$(MAKE) --no-print-directory verify-box

verify-box:
	@test -s "$(BOX_OUTPUT)" || { echo "ERROR: Missing or empty box at $(BOX_OUTPUT)" >&2; exit 1; }
	@tar -tzf "$(BOX_OUTPUT)" >/dev/null
	@cd "$(dir $(BOX_OUTPUT))" && sha256sum "$(notdir $(BOX_OUTPUT))" > "$(notdir $(BOX_SHA256))"
	@echo "Box verified: $(BOX_OUTPUT) ($$(du -sh "$(BOX_OUTPUT)" | cut -f1))"
	@echo "SHA256 file:  $(BOX_SHA256)"
	@cat "$(BOX_SHA256)"
	@df -Ph "$$HOME" | awk 'NR==2 {printf "Home (~) usage: %s used / %s total (%s, %s free)\n", $$3, $$2, $$5, $$4}'

rebuild: clean-build
	@$(MAKE) --no-print-directory build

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

doctor: preflight check-home

doctor-build: preflight-build validate check-home

box-add: setup-goinfre
	@bash scripts/box-add.sh "$(BOX_NAME)" "$(BOX_OUTPUT)" "$(RELEASE_BOX)" "$(RELEASE_BOX_URL)" "$(RELEASE_BOX_DIGEST)"

define ensure_vboxsvc
	@if command -v VBoxManage >/dev/null 2>&1; then \
		setsid VBoxManage list systemproperties </dev/null >/dev/null 2>&1 || true; \
	fi
endef

up: preflight
	@if vagrant box list | awk '$$1 == "$(BOX_NAME)" && $$2 ~ /^[(]virtualbox,/ { found=1 } END { exit !found }'; then \
		echo "Using installed VirtualBox box $(BOX_NAME)"; \
	else \
		$(MAKE) --no-print-directory box-add; \
	fi
	$(ensure_vboxsvc)
	vagrant up
ifeq ($(REBOOT),1)
	@$(MAKE) --no-print-directory reboot
endif

reboot: setup-goinfre
	$(ensure_vboxsvc)
	@set -euo pipefail; \
	state=$$(vagrant status --machine-readable | awk -F, '$$3 == "state" { print $$4 }'); \
	if [[ "$$state" != running ]]; then \
		echo "Workstation is not running. Use 'make up' or 'make start' first." >&2; exit 1; \
	fi
	vagrant halt
	vagrant up --no-provision
	@$(MAKE) --no-print-directory verify-workstation

start: setup-goinfre
	$(ensure_vboxsvc)
	@state="$$(vagrant status --machine-readable | awk -F, '$$3 == "state" { print $$4; exit }')"; \
	if [ -z "$$state" ] || [ "$$state" = "not_created" ]; then \
		echo "ERROR: iot-workstation does not exist; run 'make up' to create it." >&2; exit 1; \
	fi
	vagrant up --no-provision

provision: preflight
	$(ensure_vboxsvc)
	vagrant provision

verify-workstation: setup-goinfre
	$(ensure_vboxsvc)
	vagrant ssh -c "$$(cat scripts/verify-workstation.sh)"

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


clean-release:
	@printf 'Removing %s and its checksum and partial downloads\n' "$(RELEASE_BOX)"
	@rm -f -- "$(RELEASE_BOX)" "$(RELEASE_SHA256)" "$(RELEASE_BOX)".part.* "$(RELEASE_SHA256)".part.*

clean-packer-cache:
	@printf 'Removing %s\n' "$(PACKER_CACHE_DIR)"
	@rm -rf -- "$(PACKER_CACHE_DIR)"

reset:
	@bash scripts/reset.sh "$(CONFIRM)"
