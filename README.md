# LeanUX

Linux From Scratch built entirely in Docker. Produces a minimal UEFI-bootable ISO with musl libc and dash shell.

## What's Included

| Component | Version | Purpose |
|-----------|---------|---------|
| Linux kernel | 6.12.6 | Kernel + modules |
| musl | 1.2.5 | C library |
| dash | 0.5.12 | POSIX shell (static) |
| GRUB2 | - | UEFI bootloader |

## Prerequisites

- Docker with buildx support
- QEMU + OVMF (for testing)

### macOS
```bash
brew install qemu
```

### Linux
```bash
apt install qemu-system-x86 ovmf  # Debian/Ubuntu
dnf install qemu-system-x86 edk2-ovmf  # Fedora
```

## Build

```bash
# Build for x86_64 (first build takes 30-60 minutes)
make build-amd64

# Build for ARM64
make build-arm64
```

Output: `dist/leanux-amd64.iso` or `dist/leanux-arm64.iso`

## Test in QEMU

```bash
# Boot with serial console (headless)
make run

# Boot with GUI window
make run-gui
```

Press `Ctrl+A` then `X` to exit QEMU.

## Write to USB

```bash
# List disks first
diskutil list  # macOS
lsblk          # Linux

# Write ISO (replace /dev/diskX with your USB device)
make write-usb DISK=/dev/diskX
```

**⚠️ Warning:** This will erase the target disk!

## Boot Menu Options

1. **LeanUX** - Normal boot (quiet)
2. **LeanUX (verbose)** - Boot with kernel messages
3. **LeanUX (emergency shell)** - Direct shell via `init=/bin/sh`

## What You Can Do

Once booted, you have a minimal shell with:
- Shell builtins: `cd`, `echo`, `exit`, `export`, `pwd`, `read`, `set`, `test`, `[`, etc.
- `/proc` and `/sys` filesystems mounted
- Kernel modules in `/lib/modules/`

This is a proof-of-concept. No `ls`, `cat`, or other external commands yet.

## Next Steps

To make this more usable, add:
1. **busybox** - 300+ utilities in one static binary
2. **OpenRC** - Init system with service management
3. **kmod** - Kernel module loading
4. **networking** - iproute2, dhcpcd

## Project Structure

```
.
├── Dockerfile          # Multi-stage build (6 stages)
├── Makefile           # Build/run targets
├── grub.cfg           # GRUB boot menu
├── scripts/
│   └── init           # Initramfs init script
└── dist/
    └── leanux-*.iso   # Output ISOs
```

## License

Public domain / CC0
