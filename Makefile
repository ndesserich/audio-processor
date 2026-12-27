SHELL := /bin/bash

# --- Project & Target Configuration ---
PROJ_NAME        ?= aup_zu3_audio_dsp
MACHINE_NAME     ?= aup-zu3-custom
IMAGE_TARGET     ?= edf-linux-disk-image

# --- AMD / Xilinx Tools & Manifests ---
VIVADO_SETTINGS  ?= C:\AMDDesignTools\2025.2\Vivado\settings64.bat
VITIS_SETTINGS   ?= C:\AMDDesignTools\2025.2\Vitis\settings64.bat
EDF_MANIFEST     ?= https://github.com/Xilinx/yocto-manifests.git
EDF_BRANCH       ?= rel-v2025.2
EDF_MANIFEST_XML ?= default-edf.xml
POKY_IMAGE       ?= aup-zu3-poky:22.04

# --- Directory Paths ---
ROOT_DIR         := $(abspath $(CURDIR))
HW_DIR           := $(ROOT_DIR)/hw
HW_SCRIPTS       := $(HW_DIR)/scripts
SDT_OUT_DIR      := $(HW_DIR)/sdt
BOARD_REPO_DIR   := $(HW_DIR)/board_files
DIGILENT_IP_DIR  := $(HW_DIR)/vivado-library
WIN_SCRATCH      := C:/Temp/$(PROJ_NAME)_ws
WSL_SCRATCH      := /mnt/c/Temp/$(PROJ_NAME)_ws

YOCTO_DIR        := $(ROOT_DIR)/yocto
EDF_WS           := $(YOCTO_DIR)/edf
BUILD_DIR        := $(EDF_WS)/build-aup-zu3
CUSTOM_LAYER     := $(YOCTO_DIR)/meta-aup-zu3
DEPLOY_DIR       := $(BUILD_DIR)/tmp/deploy/images/$(MACHINE_NAME)

# --- Stamp & Output Artifacts ---
SDT_STAMP        := $(SDT_OUT_DIR)/.stamp_generated
EDF_SYNC_STAMP   := $(EDF_WS)/.stamp_synced
EDF_CFG_STAMP    := $(BUILD_DIR)/.stamp_configured
WIC_OUT          := $(DEPLOY_DIR)/$(IMAGE_TARGET)-$(MACHINE_NAME).rootfs.wic

# --- Docker Runner (Ubuntu 22.04 container mapped to host UID/GID) ---
DOCKER_RUN       := docker run --rm \
	-v $(ROOT_DIR):$(ROOT_DIR) \
	-w $(EDF_WS) \
	$(POKY_IMAGE) \
	--workdir=$(EDF_WS)

.PHONY: all sdt setup setup-edf dtb image shell-edf flash clean-hw clean-edf

all: image

# ==============================================================================
# 1. Hardware Build & System Device Tree (Windows Vivado + Vitis sdtgen)
# ==============================================================================
sdt: $(SDT_STAMP)

$(SDT_STAMP): $(HW_SCRIPTS)/build_project.tcl $(HW_SCRIPTS)/build_bd.tcl
	@echo "Running Vivado synthesis/bitstream and Vitis sdtgen on Windows..."
	@mkdir -p $(WSL_SCRATCH) $(SDT_OUT_DIR)
	@cmd.exe /c "cd /d C:\Temp && call $(VIVADO_SETTINGS) && call $(VITIS_SETTINGS) && vivado.bat -mode batch -source $$(wslpath -w $(HW_SCRIPTS)/build_project.tcl) -tclargs $$(wslpath -w $(SDT_OUT_DIR)) $$(wslpath -w $(BOARD_REPO_DIR)) $$(wslpath -w $(DIGILENT_IP_DIR))"
	@touch $@

# ==============================================================================
# 2. AMD EDF / Yocto Workspace Sync & Configuration (Ubuntu 22.04 Container)
# ==============================================================================
setup: $(EDF_SYNC_STAMP)

$(EDF_SYNC_STAMP):
	@echo "Syncing AMD EDF/Yocto manifest ($(EDF_BRANCH) / $(EDF_MANIFEST_XML))..."
	@mkdir -p $(EDF_WS)
	@$(DOCKER_RUN) /bin/bash -c "repo init -u $(EDF_MANIFEST) -b $(EDF_BRANCH) -m $(EDF_MANIFEST_XML) && repo sync -j$$(nproc)"
	@touch $@

setup-edf: $(EDF_CFG_STAMP)

$(EDF_CFG_STAMP): $(EDF_SYNC_STAMP) $(SDT_STAMP) $(CUSTOM_LAYER)/conf/layer.conf
	@echo "Configuring AMD EDF build and parsing SDT..."
	@$(DOCKER_RUN) /bin/bash -c "\
		source edf-init-build-env $(BUILD_DIR) && \
		(bitbake-layers add-layer $(CUSTOM_LAYER) || true) && \
		gen-machine-conf parse-sdt --hw-description $(SDT_OUT_DIR) -c $(BUILD_DIR)/conf/ --machine-name $(MACHINE_NAME)"
	@if ! grep -q "# AUP-ZU3 AUDIO DSP CONFIG" $(BUILD_DIR)/conf/local.conf; then \
		printf '\n# AUP-ZU3 AUDIO DSP CONFIG\n\
MACHINE = "%s"\n\
MACHINEOVERRIDES =. "amd-cortexa53-common:"\n\
COMPATIBLE_MACHINE:pn-edf-linux-disk-image = ".*"\n\
IMAGE_INSTALL:append = " i2c-tools alsa-utils libdrm libdrm-tests"\n\
DISTRO_FEATURES:remove = "ptest"\n\
GLIBC_GENERATE_LOCALES = "en_US.UTF-8"\n\
IMAGE_LINGUAS = "en-us"\n\
BB_NUMBER_THREADS = "4"\n\
PARALLEL_MAKE = "-j 4"\n' "$(MACHINE_NAME)" >> $(BUILD_DIR)/conf/local.conf; \
	fi
	@touch $@

# ==============================================================================
# 3. Device Tree, Full WIC Image & Interactive BitBake Shell
# ==============================================================================
dtb: $(EDF_CFG_STAMP)
	@echo "Compiling Device Tree (virtual/dtb)..."
	@$(DOCKER_RUN) /bin/bash -c "source edf-init-build-env $(BUILD_DIR) && bitbake -c cleansstate virtual/dtb && bitbake virtual/dtb"

image: $(EDF_CFG_STAMP)
	@echo "Building boot firmware (BOOT.BIN) and EDF disk image ($(IMAGE_TARGET))..."
	@$(DOCKER_RUN) /bin/bash -c "source edf-init-build-env $(BUILD_DIR) && bitbake xilinx-bootbin $(IMAGE_TARGET)"
	@echo "Boot image ready at: $(DEPLOY_DIR)/BOOT.BIN"
	@echo "SD card image ready at: $(WIC_OUT)"

shell-edf:
	@docker run --rm -it \
		-v $(ROOT_DIR):$(ROOT_DIR) \
		-w $(EDF_WS) \
		$(POKY_IMAGE) \
		--workdir=$(EDF_WS)

# ==============================================================================
# 4. Flash WIC Image to microSD Card (Host WSL USBIPD Block Device)
# ==============================================================================
flash:
	@if [ -z "$(SD_DEV)" ]; then \
		echo "Error: Specify target block device, e.g. make flash SD_DEV=/dev/sdX"; \
		exit 1; \
	fi
	@if [ ! -b "$(SD_DEV)" ]; then \
		echo "Error: $(SD_DEV) is not a valid block device."; \
		exit 1; \
	fi
	@WIC_FILE=$$(ls -1t $(DEPLOY_DIR)/$(IMAGE_TARGET)-$(MACHINE_NAME)*.wic 2>/dev/null | head -n 1); \
	if [ -z "$$WIC_FILE" ]; then \
		echo "Error: No .wic image found in $(DEPLOY_DIR). Run 'make image' first."; \
		exit 1; \
	fi; \
	echo "Unmounting any mounted partitions on $(SD_DEV)..."; \
	sudo umount $(SD_DEV)* 2>/dev/null || true; \
	echo "Flashing $$WIC_FILE -> $(SD_DEV) with bmaptool..."; \
	if [ -f "$$WIC_FILE.bmap" ]; then \
		sudo bmaptool copy --bmap "$$WIC_FILE.bmap" "$$WIC_FILE" "$(SD_DEV)"; \
	else \
		sudo bmaptool copy --nobmap "$$WIC_FILE" "$(SD_DEV)"; \
	fi; \
	sync; \
	echo "Flash complete! Safe to remove microSD card."

# ==============================================================================
# 5. Cleanup Targets
# ==============================================================================
clean-hw:
	@rm -rf $(SDT_OUT_DIR) $(WSL_SCRATCH)

clean-edf:
	@rm -rf $(BUILD_DIR)/tmp $(BUILD_DIR)/cache $(EDF_CFG_STAMP)
