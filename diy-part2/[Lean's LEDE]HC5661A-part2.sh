#!/bin/bash

set -e

config_tag=${1:-clean}
if [ "$config_tag" != clean ]; then
    echo "HC5661A currently supports the clean profile only; select config_tag=clean to stay within its 16 MB flash limit." >&2
    exit 1
fi

if [ ! -d target/linux/ramips/mt76x8 ]; then
    echo "Run this script from a Lean's LEDE source tree with the ramips mt76x8 target." >&2
    exit 1
fi

#=========================================
# 系统默认配置修改（沿用原 HC5661 定制风格）
#=========================================
CONFIG_GENERATE=""
if [ -f package/base-files/files/bin/config_generate ]; then
    CONFIG_GENERATE="package/base-files/files/bin/config_generate"
elif [ -f package/base-files/luci2/bin/config_generate ]; then
    CONFIG_GENERATE="package/base-files/luci2/bin/config_generate"
else
    echo "Cannot find config_generate in package/base-files." >&2
    exit 1
fi

echo "修改网关地址为 192.168.2.1 ($CONFIG_GENERATE)"
sed -i 's/192\.168\.1\.1/192.168.2.1/g' "$CONFIG_GENERATE"

echo "修改时区为 Asia/Shanghai (CST-8)"
sed -i "s/timezone='GMT0'/timezone='CST-8'/g; s/timezone='UTC'/timezone='CST-8'/g" "$CONFIG_GENERATE"
if grep -q "zonename=" "$CONFIG_GENERATE"; then
    sed -i "s/zonename='UTC'/zonename='Asia\/Shanghai'/g" "$CONFIG_GENERATE"
else
    sed -i "/timezone='CST-8'/a\\        set system.@system[-1].zonename='Asia/Shanghai'" "$CONFIG_GENERATE"
fi

echo "修改机器名称为 Sichuang"
sed -i "s/hostname='LEDE'/hostname='Sichuang'/g" "$CONFIG_GENERATE"

MAC80211_SH="package/kernel/mac80211/files/lib/wifi/mac80211.sh"
if [ -f "$MAC80211_SH" ]; then
    echo "修改默认 Wi-Fi：开启无线，SSID=Sichuang_QunKong，WPA2 密码=12345678，地区=CN"
    if grep -q 'ssid="LEDE"' "$MAC80211_SH"; then
        sed -i 's/\[ -n "\$ssid" \] || ssid="LEDE"/[ -n "$ssid" ] || ssid="Sichuang_QunKong"\n\t[ -n "$key" ] || key="12345678"/' "$MAC80211_SH"
        sed -i 's/\[ -n "\$country" \] || country="US"/[ -n "$country" ] || country="CN"/' "$MAC80211_SH"
        sed -i 's/\[ -n "\$encryption" \] || encryption="none"/[ -n "$encryption" ] || encryption="psk2"/' "$MAC80211_SH"
    else
        sed -i '/set wireless\.default_radio\${devidx}\.ssid=LEDE/a\\t\t\tset wireless.default_radio${devidx}.key=12345678' "$MAC80211_SH"
        sed -i 's/ssid=LEDE/ssid=Sichuang_QunKong/g' "$MAC80211_SH"
        sed -i 's/encryption=none/encryption=psk2/g' "$MAC80211_SH"
    fi
else
    echo "Warning: $MAC80211_SH not found, skipping Wi-Fi defaults patch." >&2
fi

#=========================================
# 生成 HC5661A 16MB 最小精简中文 LuCI 配置
#=========================================
rm -f .config .config.old
cat >> .config <<'EOF'
# Target System (HiWiFi HC5661A / MT7628AN / 16MB Flash)
CONFIG_TARGET_ramips=y
CONFIG_TARGET_ramips_mt76x8=y
CONFIG_TARGET_ramips_mt76x8_DEVICE_hiwifi_hc5661a=y
CONFIG_TARGET_ROOTFS_SQUASHFS=y

# Stripping options
CONFIG_STRIP_KERNEL_EXPORTS=y
# CONFIG_USE_MKLIBS is not set

# 仅保留精简中文 LuCI + uhttpd（支持网页后台与 clientsOnline.cgi）
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_uhttpd=y
CONFIG_PACKAGE_default-settings=y
CONFIG_LUCI_LANG_zh_Hans=y
CONFIG_PACKAGE_luci-theme-bootstrap=y

# 精简 Lean's LEDE 默认附带的体积较大/额外插件，确保 16MB 闪存余量充足
# CONFIG_PACKAGE_luci-app-ssr-plus is not set
# CONFIG_PACKAGE_luci-app-vlmcsd is not set
# CONFIG_PACKAGE_luci-app-vsftpd is not set
# CONFIG_PACKAGE_luci-app-ddns is not set
# CONFIG_PACKAGE_ddns-scripts_aliyun is not set
# CONFIG_PACKAGE_ddns-scripts_dnspod is not set
# CONFIG_PACKAGE_luci-app-upnp is not set
# CONFIG_PACKAGE_luci-app-autoreboot is not set
# CONFIG_PACKAGE_luci-app-arpbind is not set
# CONFIG_PACKAGE_luci-app-filetransfer is not set
# CONFIG_PACKAGE_luci-app-accesscontrol is not set
# CONFIG_PACKAGE_luci-app-nlbwmon is not set
# CONFIG_PACKAGE_luci-app-turboacc is not set
# CONFIG_PACKAGE_luci-app-wol is not set
# CONFIG_PACKAGE_luci-theme-design is not set
# CONFIG_PACKAGE_coremark is not set
EOF

echo "Generated the HC5661A mt76x8 minimal Chinese LuCI configuration for Lean's LEDE."
