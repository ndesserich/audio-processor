.PHONY: all hw sdt yocto-setup yocto-build yocto-shell clean-hw clean-sdt help

# Paths
SCRIPTS_DIR       := scripts
BUILD_DIR         := build
YOCTO_CACHE_DIR   := $(HOME)/yocto-cache
YOCTO_SETUP_STAMP := $(BUILD_DIR)/yocto/.setup-done

HOST_UID := $(shell id -u)
HOST_GID := $(shell id -g)

YOCTO_IMAGE    := xilinx/edf:ubuntu2204-25.11
GITCONFIG_ARGS := $(if $(wildcard $(HOME)/.gitconfig),-v $(HOME)/.gitconfig:/tmp/.gitconfig:ro -e GIT_CONFIG_GLOBAL=/tmp/.gitconfig)

DOCKER_RUN := docker run --rm -it \
	--user $(HOST_UID):$(HOST_GID) \
	-e HOME=/tmp \
	$(GITCONFIG_ARGS) \
	-v /etc/passwd:/etc/passwd:ro \
	-v /etc/group:/etc/group:ro \
	-v $(CURDIR):/workdir \
	-v $(YOCTO_CACHE_DIR):/yocto-cache \
	-w /workdir \
	$(YOCTO_IMAGE)

# Default target
help:
	@echo "AUP-ZU3 Build System"
	@echo "  make all          - Run hw -> sdt -> yocto-setup (if needed) -> yocto-build"
	@echo "  make hw           - Build Vivado project and export aup_zu3.xsa"
	@echo "  make sdt          - Generate System Device Tree (sdtgen) from XSA"
	@echo "  make yocto-setup  - Initialize/refresh Yocto layers & machine config"
	@echo "  make yocto-build  - Run setup if needed, then build EDF Linux disk image"
	@echo "  make yocto-shell  - Open an interactive shell in the Yocto container"
	@echo "  make clean-hw     - Remove build/hw"
	@echo "  make clean-sdt    - Remove build/sdt and invalidate Yocto setup stamp"

# Sequential sub-makes keep hw -> sdt -> yocto-build ordered even with `make -j`
all:
	$(MAKE) hw
	$(MAKE) sdt
	$(MAKE) yocto-build

hw:
	./$(SCRIPTS_DIR)/build_hw.sh

sdt:
	./$(SCRIPTS_DIR)/gen_sdt.sh
	rm -f $(YOCTO_SETUP_STAMP)

$(YOCTO_SETUP_STAMP): $(SCRIPTS_DIR)/setup_yocto.sh
	@test -f "$(BUILD_DIR)/sdt/system-top.dts" || { \
		echo "Error: $(BUILD_DIR)/sdt/system-top.dts not found. Run 'make sdt' first."; \
		exit 1; \
	}
	mkdir -p $(YOCTO_CACHE_DIR)/downloads $(YOCTO_CACHE_DIR)/sstate-cache
	$(DOCKER_RUN) bash -lc "./$(SCRIPTS_DIR)/setup_yocto.sh"
	touch $@

# Force a fresh setup run (e.g., after editing layers or build/sdt)
yocto-setup:
	rm -f $(YOCTO_SETUP_STAMP)
	$(MAKE) $(YOCTO_SETUP_STAMP)

yocto-build: $(YOCTO_SETUP_STAMP)
	mkdir -p $(YOCTO_CACHE_DIR)/downloads $(YOCTO_CACHE_DIR)/sstate-cache
	$(DOCKER_RUN) bash -lc "./$(SCRIPTS_DIR)/build_linux.sh"

yocto-shell:
	mkdir -p $(YOCTO_CACHE_DIR)/downloads $(YOCTO_CACHE_DIR)/sstate-cache
	$(DOCKER_RUN)

clean-hw:
	rm -rf $(BUILD_DIR)/hw

clean-sdt:
	rm -rf $(BUILD_DIR)/sdt $(YOCTO_SETUP_STAMP)
