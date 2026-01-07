# =============================================================================
# LeanUX - Linux From Scratch Build System
# =============================================================================

.PHONY: all build-amd64 build-arm64 run run-arm64 clean

DIST_DIR = dist
IMAGE_NAME = leanux-builder

# Load versions from external file
include versions.env
export

# Build args to pass to Docker
BUILD_ARGS = \
	--build-arg GCC_VERSION=$(GCC_VERSION) \
	--build-arg BINUTILS_VERSION=$(BINUTILS_VERSION) \
	--build-arg MUSL_VERSION=$(MUSL_VERSION) \
	--build-arg GMP_VERSION=$(GMP_VERSION) \
	--build-arg MPC_VERSION=$(MPC_VERSION) \
	--build-arg MPFR_VERSION=$(MPFR_VERSION) \
	--build-arg DASH_VERSION=$(DASH_VERSION) \
	--build-arg KERNEL_VERSION=$(KERNEL_VERSION)

# Default target
all: build-amd64

# -----------------------------------------------------------------------------
# Build ISO for amd64
# -----------------------------------------------------------------------------
build-amd64:
	@echo "==> Building LeanUX ISO for amd64..."
	@echo "    Kernel: $(KERNEL_VERSION), GCC: $(GCC_VERSION), musl: $(MUSL_VERSION)"
	@mkdir -p $(DIST_DIR)
	docker build \
		--target iso \
		--tag $(IMAGE_NAME):amd64 \
		--progress=plain \
		$(BUILD_ARGS) \
		.
	@echo "==> Extracting ISO..."
	@docker create --name leanux-extract $(IMAGE_NAME):amd64 2>/dev/null || \
		(docker rm -f leanux-extract && docker create --name leanux-extract $(IMAGE_NAME):amd64)
	@docker cp leanux-extract:/leanux.iso $(DIST_DIR)/leanux-amd64.iso
	@docker rm -f leanux-extract
	@echo "==> ISO created: $(DIST_DIR)/leanux-amd64.iso"
	@ls -lh $(DIST_DIR)/leanux-amd64.iso

# -----------------------------------------------------------------------------
# Build ISO for arm64
# -----------------------------------------------------------------------------
build-arm64:
	@echo "==> Building LeanUX ISO for arm64..."
	@echo "    Kernel: $(KERNEL_VERSION), GCC: $(GCC_VERSION), musl: $(MUSL_VERSION)"
	@mkdir -p $(DIST_DIR)
	docker build \
		--platform linux/arm64 \
		--target iso \
		--tag $(IMAGE_NAME):arm64 \
		--progress=plain \
		$(BUILD_ARGS) \
		.
	@echo "==> Extracting ISO..."
	@docker create --name leanux-extract $(IMAGE_NAME):arm64 2>/dev/null || \
		(docker rm -f leanux-extract && docker create --name leanux-extract $(IMAGE_NAME):arm64)
	@docker cp leanux-extract:/leanux.iso $(DIST_DIR)/leanux-arm64.iso
	@docker rm -f leanux-extract
	@echo "==> ISO created: $(DIST_DIR)/leanux-arm64.iso"
	@ls -lh $(DIST_DIR)/leanux-arm64.iso

# -----------------------------------------------------------------------------
# Run ISO in QEMU (amd64 - UEFI)
# -----------------------------------------------------------------------------
run: $(DIST_DIR)/leanux-amd64.iso
	@echo "==> Booting LeanUX in QEMU (amd64, UEFI)..."
	@echo "    Press Ctrl+A then X to exit QEMU"
	@echo ""
	@# Try to find OVMF firmware
	@OVMF_CODE=""; \
	for path in \
		/usr/share/OVMF/OVMF_CODE.fd \
		/usr/share/edk2/ovmf/OVMF_CODE.fd \
		/usr/share/qemu/OVMF.fd \
		/opt/homebrew/share/qemu/edk2-x86_64-code.fd \
		/usr/local/share/qemu/edk2-x86_64-code.fd; do \
		if [ -f "$$path" ]; then \
			OVMF_CODE="$$path"; \
			break; \
		fi; \
	done; \
	if [ -z "$$OVMF_CODE" ]; then \
		echo "ERROR: OVMF firmware not found."; \
		echo "Install with: brew install qemu (macOS) or apt install ovmf (Linux)"; \
		exit 1; \
	fi; \
	echo "Using OVMF: $$OVMF_CODE"; \
	qemu-system-x86_64 \
		-bios "$$OVMF_CODE" \
		-cdrom $(DIST_DIR)/leanux-amd64.iso \
		-m 512M \
		-serial stdio \
		-display none \
		-no-reboot

# Run with display (for debugging)
run-gui: $(DIST_DIR)/leanux-amd64.iso
	@echo "==> Booting LeanUX in QEMU with GUI..."
	@OVMF_CODE=""; \
	for path in \
		/usr/share/OVMF/OVMF_CODE.fd \
		/usr/share/edk2/ovmf/OVMF_CODE.fd \
		/usr/share/qemu/OVMF.fd \
		/opt/homebrew/share/qemu/edk2-x86_64-code.fd \
		/usr/local/share/qemu/edk2-x86_64-code.fd; do \
		if [ -f "$$path" ]; then \
			OVMF_CODE="$$path"; \
			break; \
		fi; \
	done; \
	qemu-system-x86_64 \
		-bios "$$OVMF_CODE" \
		-cdrom $(DIST_DIR)/leanux-amd64.iso \
		-m 512M \
		-serial mon:stdio \
		-no-reboot

# -----------------------------------------------------------------------------
# Run ISO in QEMU (arm64 - UEFI)
# -----------------------------------------------------------------------------
run-arm64: $(DIST_DIR)/leanux-arm64.iso
	@echo "==> Booting LeanUX in QEMU (arm64, UEFI)..."
	@echo "    Press Ctrl+A then X to exit QEMU"
	@AAVMF_CODE=""; \
	for path in \
		/usr/share/AAVMF/AAVMF_CODE.fd \
		/usr/share/qemu-efi-aarch64/QEMU_EFI.fd \
		/opt/homebrew/share/qemu/edk2-aarch64-code.fd \
		/usr/local/share/qemu/edk2-aarch64-code.fd; do \
		if [ -f "$$path" ]; then \
			AAVMF_CODE="$$path"; \
			break; \
		fi; \
	done; \
	if [ -z "$$AAVMF_CODE" ]; then \
		echo "ERROR: AAVMF firmware not found."; \
		exit 1; \
	fi; \
	qemu-system-aarch64 \
		-M virt \
		-cpu cortex-a72 \
		-bios "$$AAVMF_CODE" \
		-cdrom $(DIST_DIR)/leanux-arm64.iso \
		-m 512M \
		-serial stdio \
		-display none \
		-no-reboot

# -----------------------------------------------------------------------------
# Write ISO to USB drive (use with caution!)
# -----------------------------------------------------------------------------
write-usb:
	@echo "Available disks:"
	@diskutil list
	@echo ""
	@echo "Usage: make write-usb DISK=/dev/diskX"
	@echo "WARNING: This will ERASE the target disk!"
	@if [ -n "$(DISK)" ]; then \
		read -p "Write to $(DISK)? Type YES to confirm: " confirm; \
		if [ "$$confirm" = "YES" ]; then \
			sudo dd if=$(DIST_DIR)/leanux-amd64.iso of=$(DISK) bs=4M status=progress; \
			sync; \
			echo "Done!"; \
		else \
			echo "Aborted."; \
		fi; \
	fi

# -----------------------------------------------------------------------------
# Clean build artifacts
# -----------------------------------------------------------------------------
clean:
	@echo "==> Cleaning build artifacts..."
	rm -rf $(DIST_DIR)
	docker rmi -f $(IMAGE_NAME):amd64 $(IMAGE_NAME):arm64 2>/dev/null || true
	docker rm -f leanux-extract 2>/dev/null || true
	@echo "==> Clean complete"

# -----------------------------------------------------------------------------
# Help
# -----------------------------------------------------------------------------
help:
	@echo "LeanUX Build System"
	@echo ""
	@echo "Targets:"
	@echo "  build-amd64  - Build ISO for x86_64 (default)"
	@echo "  build-arm64  - Build ISO for ARM64"
	@echo "  run          - Boot amd64 ISO in QEMU"
	@echo "  run-gui      - Boot amd64 ISO in QEMU with display"
	@echo "  run-arm64    - Boot arm64 ISO in QEMU"
	@echo "  write-usb    - Write ISO to USB (use DISK=/dev/diskX)"
	@echo "  clean        - Remove build artifacts"
	@echo "  help         - Show this message"
	@echo ""
	@echo "Prerequisites:"
	@echo "  - Docker"
	@echo "  - QEMU with OVMF/AAVMF (for testing)"
	@echo ""
	@echo "First build takes 30-60 minutes (toolchain). Subsequent builds ~5 min."
