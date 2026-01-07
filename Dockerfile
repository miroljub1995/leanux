# =============================================================================
# LeanUX - Linux From Scratch in Docker
# Minimal UEFI-bootable ISO with musl + dash
# =============================================================================
# Build: make build-amd64
# Run:   make run
# =============================================================================

# Version arguments (passed from versions.env via Makefile)
ARG GCC_VERSION
ARG BINUTILS_VERSION
ARG MUSL_VERSION
ARG GMP_VERSION
ARG MPC_VERSION
ARG MPFR_VERSION
ARG DASH_VERSION
ARG KERNEL_VERSION

# -----------------------------------------------------------------------------
# Stage 1: Build Cross Toolchain (musl-cross-make)
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS toolchain

# Re-declare ARGs after FROM
ARG GCC_VERSION
ARG BINUTILS_VERSION
ARG MUSL_VERSION
ARG GMP_VERSION
ARG MPC_VERSION
ARG MPFR_VERSION

# Build dependencies
RUN apk add --no-cache \
    bash \
    build-base \
    curl \
    git \
    linux-headers \
    patch \
    rsync \
    texinfo \
    wget \
    xz

# Target architecture handling
ARG TARGETARCH
ENV TARGET_TUPLE=""

# Clone musl-cross-make
WORKDIR /build
RUN git clone --depth 1 https://github.com/richfelker/musl-cross-make.git

WORKDIR /build/musl-cross-make

# Create config.mak based on target architecture
RUN case "${TARGETARCH}" in \
        amd64) echo "TARGET = x86_64-linux-musl" > config.mak ;; \
        arm64) echo "TARGET = aarch64-linux-musl" > config.mak ;; \
        *) echo "Unsupported arch: ${TARGETARCH}" && exit 1 ;; \
    esac && \
    echo "OUTPUT = /toolchain" >> config.mak && \
    echo "GCC_VER = ${GCC_VERSION}" >> config.mak && \
    echo "BINUTILS_VER = ${BINUTILS_VERSION}" >> config.mak && \
    echo "MUSL_VER = ${MUSL_VERSION}" >> config.mak && \
    echo "GMP_VER = ${GMP_VERSION}" >> config.mak && \
    echo "MPC_VER = ${MPC_VERSION}" >> config.mak && \
    echo "MPFR_VER = ${MPFR_VERSION}" >> config.mak && \
    echo "COMMON_CONFIG += --disable-nls" >> config.mak && \
    echo "GCC_CONFIG += --disable-libquadmath --disable-decimal-float" >> config.mak && \
    echo "GCC_CONFIG += --disable-libitm --disable-libsanitizer" >> config.mak

# Build toolchain (this takes 30-60 minutes first time)
RUN make -j$(nproc) && make install

# Set target tuple for later stages
RUN case "${TARGETARCH}" in \
        amd64) echo "x86_64-linux-musl" > /toolchain/target_tuple ;; \
        arm64) echo "aarch64-linux-musl" > /toolchain/target_tuple ;; \
    esac

# -----------------------------------------------------------------------------
# Stage 2: Build dash (static shell)
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS dash

# Re-declare ARGs after FROM
ARG DASH_VERSION

RUN apk add --no-cache build-base curl

COPY --from=toolchain /toolchain /toolchain

ARG TARGETARCH
ENV PATH="/toolchain/bin:$PATH"

# Download dash
WORKDIR /build
RUN curl -LO https://git.kernel.org/pub/scm/utils/dash/dash.git/snapshot/dash-${DASH_VERSION}.tar.gz && \
    echo "0d632f6b945058d84809cac7805326775bd60cb4a316907d0bd4228ff7107154  dash-${DASH_VERSION}.tar.gz" | sha256sum -c - && \
    tar xzf dash-${DASH_VERSION}.tar.gz

WORKDIR /build/dash-${DASH_VERSION}

# Build static dash
RUN TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    apk add --no-cache autoconf automake && \
    autoreconf -fiv && \
    CC="${TARGET_TUPLE}-gcc" \
    CFLAGS="-Os -static" \
    LDFLAGS="-static" \
    ./configure \
        --host=${TARGET_TUPLE} \
        --enable-static && \
    make -j$(nproc)

RUN mkdir -p /output/bin && \
    cp src/dash /output/bin/sh && \
    TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    ${TARGET_TUPLE}-strip /output/bin/sh

# -----------------------------------------------------------------------------
# Stage 3: Build Linux Kernel + Modules
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS kernel

# Re-declare ARGs after FROM
ARG KERNEL_VERSION

RUN apk add --no-cache \
    bash \
    bc \
    bison \
    build-base \
    curl \
    elfutils-dev \
    flex \
    linux-headers \
    openssl-dev \
    perl \
    xz

COPY --from=toolchain /toolchain /toolchain

ARG TARGETARCH
ENV PATH="/toolchain/bin:$PATH"

# Download kernel
WORKDIR /build
RUN curl -LO https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${KERNEL_VERSION}.tar.xz && \
    tar xf linux-${KERNEL_VERSION}.tar.xz

WORKDIR /build/linux-${KERNEL_VERSION}

# Configure and build kernel
RUN TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    case "${TARGETARCH}" in \
        amd64) export ARCH=x86_64 KERNEL_ARCH=x86 ;; \
        arm64) export ARCH=arm64 KERNEL_ARCH=arm64 ;; \
    esac && \
    # Start with minimal config and add only what we need
    make ARCH=${KERNEL_ARCH} CROSS_COMPILE=${TARGET_TUPLE}- allnoconfig && \
    # Core system options
    scripts/config --enable CONFIG_64BIT && \
    scripts/config --enable CONFIG_SMP && \
    scripts/config --enable CONFIG_PRINTK && \
    scripts/config --enable CONFIG_BUG && \
    scripts/config --enable CONFIG_FUTEX && \
    scripts/config --enable CONFIG_EPOLL && \
    scripts/config --enable CONFIG_SIGNALFD && \
    scripts/config --enable CONFIG_TIMERFD && \
    scripts/config --enable CONFIG_EVENTFD && \
    scripts/config --enable CONFIG_SHMEM && \
    scripts/config --enable CONFIG_MULTIUSER && \
    # Block layer
    scripts/config --enable CONFIG_BLOCK && \
    # EFI boot support
    scripts/config --enable CONFIG_EFI && \
    scripts/config --enable CONFIG_EFI_STUB && \
    scripts/config --enable CONFIG_EFI_MIXED && \
    # Console and TTY
    scripts/config --enable CONFIG_TTY && \
    scripts/config --enable CONFIG_VT && \
    scripts/config --enable CONFIG_VT_CONSOLE && \
    scripts/config --enable CONFIG_HW_CONSOLE && \
    scripts/config --enable CONFIG_VGA_CONSOLE && \
    scripts/config --enable CONFIG_FRAMEBUFFER_CONSOLE && \
    scripts/config --enable CONFIG_UNIX98_PTYS && \
    scripts/config --enable CONFIG_SERIAL_8250 && \
    scripts/config --enable CONFIG_SERIAL_8250_CONSOLE && \
    # Initramfs support
    scripts/config --enable CONFIG_BLK_DEV_INITRD && \
    scripts/config --enable CONFIG_RD_GZIP && \
    # Filesystem support
    scripts/config --enable CONFIG_PROC_FS && \
    scripts/config --enable CONFIG_SYSFS && \
    scripts/config --enable CONFIG_DEVTMPFS && \
    scripts/config --enable CONFIG_DEVTMPFS_MOUNT && \
    scripts/config --enable CONFIG_TMPFS && \
    # PCI (needed for most hardware)
    scripts/config --enable CONFIG_PCI && \
    # Storage drivers (built-in for boot)
    scripts/config --enable CONFIG_ATA && \
    scripts/config --enable CONFIG_ATA_SFF && \
    scripts/config --enable CONFIG_ATA_BMDMA && \
    scripts/config --enable CONFIG_ATA_PIIX && \
    scripts/config --enable CONFIG_SATA_AHCI && \
    scripts/config --enable CONFIG_BLK_DEV_SD && \
    # USB support (for booting from USB)
    scripts/config --enable CONFIG_USB_SUPPORT && \
    scripts/config --enable CONFIG_USB && \
    scripts/config --enable CONFIG_USB_PCI && \
    scripts/config --enable CONFIG_USB_XHCI_HCD && \
    scripts/config --enable CONFIG_USB_XHCI_PCI && \
    scripts/config --enable CONFIG_USB_EHCI_HCD && \
    scripts/config --enable CONFIG_USB_EHCI_PCI && \
    scripts/config --enable CONFIG_USB_OHCI_HCD && \
    scripts/config --enable CONFIG_USB_OHCI_PCI && \
    scripts/config --enable CONFIG_USB_STORAGE && \
    # NVMe support (common in modern systems)
    scripts/config --enable CONFIG_BLK_DEV_NVME && \
    # Virtio for QEMU testing
    scripts/config --enable CONFIG_VIRTIO && \
    scripts/config --enable CONFIG_VIRTIO_PCI && \
    scripts/config --enable CONFIG_VIRTIO_BLK && \
    scripts/config --enable CONFIG_VIRTIO_CONSOLE && \
    # Basic networking (useful even for minimal system)
    scripts/config --enable CONFIG_NET && \
    scripts/config --enable CONFIG_INET && \
    scripts/config --enable CONFIG_UNIX && \
    # ISO9660 for CD/DVD boot
    scripts/config --enable CONFIG_ISO9660_FS && \
    # EFI framebuffer
    scripts/config --enable CONFIG_FB && \
    scripts/config --enable CONFIG_FB_EFI && \
    scripts/config --enable CONFIG_FB_SIMPLE && \
    # Input support
    scripts/config --enable CONFIG_INPUT && \
    scripts/config --enable CONFIG_INPUT_KEYBOARD && \
    scripts/config --enable CONFIG_KEYBOARD_ATKBD && \
    # Modules support (we build most built-in but keep option)
    scripts/config --enable CONFIG_MODULES && \
    scripts/config --enable CONFIG_MODULE_UNLOAD && \
    # Apply changes
    make ARCH=${KERNEL_ARCH} CROSS_COMPILE=${TARGET_TUPLE}- olddefconfig

# Build kernel and modules
RUN TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    case "${TARGETARCH}" in \
        amd64) export KERNEL_ARCH=x86 ;; \
        arm64) export KERNEL_ARCH=arm64 ;; \
    esac && \
    make ARCH=${KERNEL_ARCH} CROSS_COMPILE=${TARGET_TUPLE}- -j$(nproc)

# Install modules
RUN TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    case "${TARGETARCH}" in \
        amd64) export KERNEL_ARCH=x86 ;; \
        arm64) export KERNEL_ARCH=arm64 ;; \
    esac && \
    make ARCH=${KERNEL_ARCH} CROSS_COMPILE=${TARGET_TUPLE}- \
        INSTALL_MOD_PATH=/output modules_install && \
    rm -f /output/lib/modules/*/build /output/lib/modules/*/source

# Copy kernel image
RUN mkdir -p /output/boot && \
    case "${TARGETARCH}" in \
        amd64) cp arch/x86/boot/bzImage /output/boot/vmlinuz ;; \
        arm64) cp arch/arm64/boot/Image.gz /output/boot/vmlinuz ;; \
    esac

# -----------------------------------------------------------------------------
# Stage 4: Assemble Root Filesystem
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS rootfs

ARG TARGETARCH

# Create directory structure
RUN mkdir -p /rootfs/bin /rootfs/sbin /rootfs/dev /rootfs/etc \
    /rootfs/lib /rootfs/lib/modules /rootfs/proc /rootfs/sys \
    /rootfs/run /rootfs/tmp /rootfs/root /rootfs/mnt /rootfs/var && \
    chmod 1777 /rootfs/tmp && \
    chmod 0700 /rootfs/root

# Copy dash shell and ensure it's executable
COPY --from=dash /output/bin/sh /rootfs/bin/sh
RUN chmod +x /rootfs/bin/sh

# Copy kernel modules
COPY --from=kernel /output/lib/modules /rootfs/lib/modules

# Copy musl runtime (for any future dynamic binaries)
COPY --from=toolchain /toolchain /toolchain
RUN TARGET_TUPLE=$(cat /toolchain/target_tuple) && \
    cp /toolchain/${TARGET_TUPLE}/lib/libc.so /rootfs/lib/ && \
    case "${TARGETARCH}" in \
        amd64) ln -sf /lib/libc.so /rootfs/lib/ld-musl-x86_64.so.1 ;; \
        arm64) ln -sf /lib/libc.so /rootfs/lib/ld-musl-aarch64.so.1 ;; \
    esac

# Create minimal /etc files
RUN echo "root:x:0:0:root:/root:/bin/sh" > /rootfs/etc/passwd && \
    echo "root:x:0:" > /rootfs/etc/group && \
    echo "leanux" > /rootfs/etc/hostname && \
    echo "127.0.0.1 localhost leanux" > /rootfs/etc/hosts

# -----------------------------------------------------------------------------
# Stage 5: Build Initramfs
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS initramfs

RUN apk add --no-cache cpio gzip

# Copy rootfs
COPY --from=rootfs /rootfs /rootfs

# Create init script and set permissions
COPY --chmod=755 scripts/init /rootfs/init

# Create initramfs (run from / to avoid WORKDIR issues)
RUN cd /rootfs && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > /initramfs.cpio.gz

# -----------------------------------------------------------------------------
# Stage 6: Generate UEFI Bootable ISO
# -----------------------------------------------------------------------------
FROM alpine:3.21 AS iso

ARG TARGETARCH

RUN apk add --no-cache \
    dosfstools \
    grub \
    grub-efi \
    mtools \
    xorriso

# Create ISO directory structure
RUN mkdir -p /iso/boot/grub /iso/EFI/BOOT

# Copy kernel and initramfs
COPY --from=kernel /output/boot/vmlinuz /iso/boot/
COPY --from=initramfs /initramfs.cpio.gz /iso/boot/initramfs.img

# Copy GRUB config
COPY grub.cfg /iso/boot/grub/grub.cfg

# Build GRUB EFI binary and create ISO
RUN case "${TARGETARCH}" in \
        amd64) \
            GRUB_TARGET=x86_64-efi; \
            EFI_BINARY=BOOTX64.EFI; \
            ;; \
        arm64) \
            GRUB_TARGET=arm64-efi; \
            EFI_BINARY=BOOTAA64.EFI; \
            ;; \
    esac && \
    # Create GRUB EFI binary
    grub-mkstandalone \
        --format=${GRUB_TARGET} \
        --output=/iso/EFI/BOOT/${EFI_BINARY} \
        --locales="" \
        --fonts="" \
        --themes="" \
        "boot/grub/grub.cfg=/iso/boot/grub/grub.cfg" && \
    # Create FAT EFI system partition image
    dd if=/dev/zero of=/iso/efiboot.img bs=1M count=16 && \
    mkfs.vfat /iso/efiboot.img && \
    mmd -i /iso/efiboot.img ::/EFI ::/EFI/BOOT && \
    mcopy -i /iso/efiboot.img /iso/EFI/BOOT/${EFI_BINARY} ::/EFI/BOOT/ && \
    # Create ISO
    xorriso -as mkisofs \
        -iso-level 3 \
        -full-iso9660-filenames \
        -volid "LEANUX" \
        -eltorito-alt-boot \
        -e efiboot.img \
        -no-emul-boot \
        -isohybrid-gpt-basdat \
        -output /leanux.iso \
        /iso

# -----------------------------------------------------------------------------
# Output stage - extract ISO
# -----------------------------------------------------------------------------
FROM scratch AS output

ARG TARGETARCH
COPY --from=iso /leanux.iso /leanux.iso
