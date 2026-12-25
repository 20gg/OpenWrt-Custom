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

PYTHON_BIN="$(command -v python3 || command -v python || true)"
if [ -z "$PYTHON_BIN" ]; then
    echo "python3 or python is required to apply Lean's LEDE patches." >&2
    exit 1
fi

#=========================================
# 1. 系统默认配置修改（沿用原 HC5661 定制风格）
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

grep -q "192\.168\.2\.1" "$CONFIG_GENERATE"
grep -q "timezone='CST-8'" "$CONFIG_GENERATE"
grep -q "zonename='Asia/Shanghai'" "$CONFIG_GENERATE"
grep -q "hostname='Sichuang'" "$CONFIG_GENERATE"

#=========================================
# 2. 修复 netifd-wireless.sh 隐式注入 ap_isolate=1 的根因
#=========================================
NETIFD_WIRELESS_SH=""
if [ -f package/network/config/wifi-scripts/files/lib/netifd/netifd-wireless.sh ]; then
    NETIFD_WIRELESS_SH="package/network/config/wifi-scripts/files/lib/netifd/netifd-wireless.sh"
elif [ -f package/network/config/netifd/files/lib/netifd/netifd-wireless.sh ]; then
    NETIFD_WIRELESS_SH="package/network/config/netifd/files/lib/netifd/netifd-wireless.sh"
fi

if [ -n "$NETIFD_WIRELESS_SH" ]; then
    echo "修复 $NETIFD_WIRELESS_SH 中 _wireless_set_brsnoop_isolation 读取 multicast_to_unicast 的作用域 bug"
    "$PYTHON_BIN" - "$NETIFD_WIRELESS_SH" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", newline="") as f:
    text = f.read()

if "cfg_multicast_to_unicast" in text:
    print("netifd-wireless.sh patch already applied, skipping.")
    sys.exit(0)

old = """_wireless_set_brsnoop_isolation() {
\tlocal multicast_to_unicast="$1"
\tlocal isolate

\tjson_get_vars isolate proxy_arp

\t[ ${isolate:-0} -gt 0 -o -z "$network_bridge" ] && return
\t[ ${multicast_to_unicast:-1} -gt 0 -o ${proxy_arp:-0} -gt 0 ] && json_add_boolean isolate 1
}"""

new = """_wireless_set_brsnoop_isolation() {
\tlocal multicast_to_unicast="$1"
\tlocal isolate cfg_multicast_to_unicast

\tjson_get_vars isolate proxy_arp
\tjson_get_var cfg_multicast_to_unicast multicast_to_unicast
\t[ -n "$cfg_multicast_to_unicast" ] && multicast_to_unicast="$cfg_multicast_to_unicast"

\t[ ${isolate:-0} -gt 0 -o -z "$network_bridge" ] && return
\t[ ${multicast_to_unicast:-1} -gt 0 -o ${proxy_arp:-0} -gt 0 ] && json_add_boolean isolate 1
}"""

if old not in text:
    raise RuntimeError(f"Expected _wireless_set_brsnoop_isolation block not found in {path}")

text = text.replace(old, new, 1)
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(text)
PY
    sh -n "$NETIFD_WIRELESS_SH"
elif [ -f package/network/config/netifd/Makefile ]; then
    echo "为 netifd 添加 200-fix-brsnoop-isolation-multicast-to-unicast.patch 补丁"
    mkdir -p package/network/config/netifd/patches
    cat > package/network/config/netifd/patches/200-fix-brsnoop-isolation-multicast-to-unicast.patch <<'EOF'
Subject: netifd: respect config multicast_to_unicast in brsnoop isolation

--- a/scripts/netifd-wireless.sh
+++ b/scripts/netifd-wireless.sh
@@ -301,9 +301,11 @@
 
 _wireless_set_brsnoop_isolation() {
 	local multicast_to_unicast="$1"
-	local isolate
+	local isolate cfg_multicast_to_unicast
 
 	json_get_vars isolate proxy_arp
+	json_get_var cfg_multicast_to_unicast multicast_to_unicast
+	[ -n "$cfg_multicast_to_unicast" ] && multicast_to_unicast="$cfg_multicast_to_unicast"
 
 	[ ${isolate:-0} -gt 0 -o -z "$network_bridge" ] && return
 	[ ${multicast_to_unicast:-1} -gt 0 -o ${proxy_arp:-0} -gt 0 ] && json_add_boolean isolate 1
EOF
else
    echo "Cannot find netifd-wireless.sh or package/network/config/netifd/Makefile in Lean's LEDE source tree." >&2
    exit 1
fi

#=========================================
# 3. 定制默认无线生成脚本 mac80211.sh
#=========================================
MAC80211_SH="package/kernel/mac80211/files/lib/wifi/mac80211.sh"
if [ ! -f "$MAC80211_SH" ]; then
    echo "Cannot find $MAC80211_SH." >&2
    exit 1
fi

echo "修改默认 Wi-Fi：开启无线，SSID=Sichuang_QunKong，WPA2 密码=12345678，地区=CN，2.4G 信道=1，关闭 AP 隔离与低延迟优化"
"$PYTHON_BIN" - "$MAC80211_SH" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", newline="") as f:
    text = f.read()

if '[ -n "$ssid" ] || ssid="LEDE"' in text or '[ -n "$ssid" ] || ssid="Sichuang_QunKong"' in text:
    replacements = [
        (
            '[ -n "$ssid" ] || ssid="LEDE"',
            '[ -n "$ssid" ] || ssid="Sichuang_QunKong"\n\t[ -n "$key" ] || key="12345678"',
        ),
        (
            '[ -n "$country" ] || country="US"',
            '[ -n "$country" ] || country="CN"\n\t[ "$band" = "2g" ] && channel="1"',
        ),
        (
            '[ -n "$encryption" ] || encryption="none"',
            '[ -n "$encryption" ] || encryption="psk2"',
        ),
        (
            "\t\tset wireless.${iface}.disabled='0'",
            """\t\tset wireless.${iface}.disabled='0'
\t\tset wireless.${iface}.multicast_to_unicast='0'
\t\tset wireless.${iface}.isolate='0'
\t\tset wireless.${iface}.disassoc_low_ack='0'
\t\tset wireless.${iface}.dtim_period='1'
\t\tset wireless.${iface}.uapsd='0'
\t\tset wireless.${iface}.max_inactivity='15'
\t\tadd_list wireless.${iface}.hostapd_bss_options='ap_isolate=0'""",
        ),
    ]
    for old, new in replacements:
        if new in text:
            continue
        if old not in text:
            raise RuntimeError(f"Expected snippet not found in {path}: {old}")
        text = text.replace(old, new, 1)
elif "set wireless.default_radio${devidx}.ssid=LEDE" in text or "set wireless.default_radio${devidx}.ssid=Sichuang_QunKong" in text:
    replacements = [
        (
            "set wireless.default_radio${devidx}.ssid=LEDE",
            """set wireless.default_radio${devidx}.ssid=Sichuang_QunKong
\t\t\tset wireless.default_radio${devidx}.key=12345678
\t\t\tset wireless.default_radio${devidx}.multicast_to_unicast=0
\t\t\tset wireless.default_radio${devidx}.isolate=0
\t\t\tset wireless.default_radio${devidx}.disassoc_low_ack=0
\t\t\tset wireless.default_radio${devidx}.dtim_period=1
\t\t\tset wireless.default_radio${devidx}.uapsd=0
\t\t\tset wireless.default_radio${devidx}.max_inactivity=15
\t\t\tadd_list wireless.default_radio${devidx}.hostapd_bss_options=ap_isolate=0""",
        ),
        (
            "set wireless.default_radio${devidx}.encryption=none",
            "set wireless.default_radio${devidx}.encryption=psk2",
        ),
    ]
    for old, new in replacements:
        if new in text:
            continue
        if old not in text:
            raise RuntimeError(f"Expected legacy snippet not found in {path}: {old}")
        text = text.replace(old, new, 1)
else:
    raise RuntimeError(f"Unsupported mac80211.sh format in {path}")

with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(text)
PY

sh -n "$MAC80211_SH"

#=========================================
# 4. 配置 DHCP 顺序自增分配（192.168.2.101 起共 150 个地址）
#=========================================
DHCP_CONF="package/network/services/dnsmasq/files/dhcp.conf"
if [ ! -f "$DHCP_CONF" ]; then
    echo "Cannot find $DHCP_CONF." >&2
    exit 1
fi

echo "修改 $DHCP_CONF：启用 sequential_ip=1，设置 LAN 地址池 start=101、limit=150"
"$PYTHON_BIN" - "$DHCP_CONF" <<'PY'
import re
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", newline="") as f:
    text = f.read()

lines = text.splitlines(keepends=True)

def patch_section(lines, header_re, updates):
    start_idx = None
    end_idx = len(lines)
    for i, line in enumerate(lines):
        if start_idx is None:
            if header_re.match(line):
                start_idx = i
        elif re.match(r"^\s*config\s+", line):
            end_idx = i
            break
    if start_idx is None:
        raise RuntimeError(f"Section matching {header_re.pattern} not found in {path}")

    section = lines[start_idx:end_idx]
    insert_pos = 1
    for opt, val in updates:
        opt_re = re.compile(rf"^(\s*option\s+{re.escape(opt)}\s+).*$")
        found = False
        for j in range(1, len(section)):
            m = opt_re.match(section[j])
            if m:
                eol = "\n" if section[j].endswith("\n") else ""
                section[j] = f"{m.group(1)}{val}{eol}"
                found = True
                break
        if not found:
            section.insert(insert_pos, f"\toption {opt}\t{val}\n")
            insert_pos += 1

    return lines[:start_idx] + section + lines[end_idx:]

lines = patch_section(
    lines,
    re.compile(r"^\s*config\s+dnsmasq(\s|$)"),
    [("sequential_ip", "1")],
)
lines = patch_section(
    lines,
    re.compile(r"^\s*config\s+dhcp\s+['\"]?lan['\"]?(\s|$)"),
    [("start", "101"), ("limit", "150")],
)

out = "".join(lines)
if out and not out.endswith("\n"):
    out += "\n"
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(out)
PY

grep -qE "option[[:space:]]+sequential_ip[[:space:]]+'?1'?" "$DHCP_CONF"
grep -qE "option[[:space:]]+start[[:space:]]+'?101'?" "$DHCP_CONF"

#=========================================
# 5. 保留配置升级兜底脚本（仅调整 AP 接口与 DHCP）
#=========================================
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-qunkong-wireless <<'EOF'
#!/bin/sh

if [ -f /etc/config/wireless ]; then
	. /lib/functions.sh

	has_ap_isolate_zero=0

	check_bss_opt() {
		[ "$1" = "ap_isolate=0" ] && has_ap_isolate_zero=1
	}

	patch_ap_iface() {
		local cfg="$1"
		local mode

		config_get mode "$cfg" mode
		[ "$mode" = "ap" ] || return 0

		uci -q set "wireless.${cfg}.multicast_to_unicast=0"
		uci -q set "wireless.${cfg}.isolate=0"
		uci -q set "wireless.${cfg}.disassoc_low_ack=0"
		uci -q set "wireless.${cfg}.dtim_period=1"
		uci -q set "wireless.${cfg}.uapsd=0"
		uci -q set "wireless.${cfg}.max_inactivity=15"

		has_ap_isolate_zero=0
		config_list_foreach "$cfg" hostapd_bss_options check_bss_opt
		if [ "$has_ap_isolate_zero" -eq 0 ]; then
			uci -q add_list "wireless.${cfg}.hostapd_bss_options=ap_isolate=0"
		fi
	}

	config_load wireless
	config_foreach patch_ap_iface wifi-iface
	uci -q commit wireless
fi

if [ -f /etc/config/dhcp ]; then
	uci -q set dhcp.@dnsmasq[0].sequential_ip='1'
	uci -q set dhcp.lan.start='101'
	uci -q set dhcp.lan.limit='150'
	uci -q commit dhcp
fi

exit 0
EOF
chmod +x files/etc/uci-defaults/99-qunkong-wireless
sh -n files/etc/uci-defaults/99-qunkong-wireless

#=========================================
# 6. 生成 HC5661A 16MB 最小精简中文 LuCI 配置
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

# 仅保留精简中文 LuCI + uhttpd + iwinfo（支持网页后台与 clientsOnline.cgi）
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_uhttpd=y
CONFIG_PACKAGE_iwinfo=y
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
