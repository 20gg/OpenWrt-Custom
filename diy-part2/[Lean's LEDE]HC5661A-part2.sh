#!/bin/bash

config_tag=${1:-clean}
if [ "$config_tag" != clean ]; then
    echo "HC5661A currently supports the clean profile only; select config_tag=clean to stay within its 16 MB flash limit." >&2
    exit 1
fi

if [ ! -d target/linux/ramips/mt76x8 ]; then
    echo "Run this script from a Lean's LEDE source tree with the ramips mt76x8 target." >&2
    exit 1
fi

rm -f .config
cat >> .config <<'EOF'
CONFIG_TARGET_ramips=y
CONFIG_TARGET_ramips_mt76x8=y
CONFIG_TARGET_ramips_mt76x8_DEVICE_hiwifi_hc5661a=y
CONFIG_TARGET_ROOTFS_INITRAMFS=y
CONFIG_TARGET_ROOTFS_SQUASHFS=y
EOF

echo "Generated the HC5661A mt76x8 minimal configuration for Lean's LEDE."
