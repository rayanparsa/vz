#!/usr/bin/env bash
# Builds hello-os and the disk it boots from.
#
#   os/          the Rust program, a UEFI application
#   hello.img    a raw GPT disk with one FAT partition that holds the program
#                at EFI/BOOT/BOOTAA64.EFI, the path UEFI firmware boots by default
#
# Needs: rustup target add aarch64-unknown-uefi
set -euo pipefail
cd "$(dirname "$0")"

cargo build --release --target aarch64-unknown-uefi --manifest-path os/Cargo.toml

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/esp/EFI/BOOT"
cp os/target/aarch64-unknown-uefi/release/hello-os.efi "$staging/esp/EFI/BOOT/BOOTAA64.EFI"

# UDTO is a raw image (.cdr); vz reads raw disks named .img or .raw.
hdiutil create -quiet -srcfolder "$staging/esp" -volname HELLO -fs MS-DOS -layout GPTSPUD \
  -size 16m -format UDTO -o "$staging/hello"
mv "$staging/hello.cdr" hello.img
echo "wrote hello.img"
