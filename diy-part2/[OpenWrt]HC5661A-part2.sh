#!/bin/bash

set -e

config_tag=${1:-clean}
if [ "$config_tag" != clean ]; then
    echo "HC5661A currently supports the clean profile only; select config_tag=clean to stay within its 16 MB flash limit." >&2
    exit 1
fi

if [ ! -d target/linux/ramips ]; then
    echo "Run this script from an OpenWrt source tree with the ramips target." >&2
    exit 1
fi

PYTHON_BIN="$(command -v python3 || command -v python || true)"
if [ -z "$PYTHON_BIN" ]; then
    echo "python3 or python is required to apply OpenWrt patches." >&2
    exit 1
fi

#=========================================
# 1. 系统默认配置（网关、时区、主机名）
#=========================================
CONFIG_GENERATE="package/base-files/files/bin/config_generate"
if [ ! -f "$CONFIG_GENERATE" ]; then
    echo "Cannot find $CONFIG_GENERATE." >&2
    exit 1
fi

echo "修改默认网关为 192.168.2.1、时区为 Asia/Shanghai (CST-8)、主机名为 Sichuang"
"$PYTHON_BIN" - "$CONFIG_GENERATE" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", newline="") as f:
    text = f.read()

text = text.replace("192.168.1.1", "192.168.2.1")
text = text.replace("timezone='UTC'", "timezone='CST-8'")
text = text.replace("timezone='GMT0'", "timezone='CST-8'")
text = text.replace("hostname='OpenWrt'", "hostname='Sichuang'")

if "zonename='Asia/Shanghai'" not in text:
    if "zonename='UTC'" in text:
        text = text.replace("zonename='UTC'", "zonename='Asia/Shanghai'")
    elif "timezone='CST-8'" in text:
        text = text.replace(
            "timezone='CST-8'",
            "timezone='CST-8'\n\t\tset system.@system[-1].zonename='Asia/Shanghai'",
            1,
        )

with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(text)
PY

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
else
    echo "Cannot find netifd-wireless.sh in OpenWrt source tree." >&2
    exit 1
fi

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

#=========================================
# 3. 定制默认无线生成脚本 mac80211.uc
#=========================================
MAC80211_UC="package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc"
if [ ! -f "$MAC80211_UC" ]; then
    echo "Cannot find $MAC80211_UC." >&2
    exit 1
fi

echo "定制 $MAC80211_UC 默认开启群控 Wi-Fi 与低延迟互通参数"
"$PYTHON_BIN" - "$MAC80211_UC" <<'PY'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", newline="") as f:
    text = f.read()

replacements = [
    (
        'let channel = rband.default_channel ?? "auto";',
        'let channel = (band_name == "2G") ? "1" : (rband.default_channel ?? "auto");',
    ),
    (
        "set ${s}.country='${country || ''}'",
        'set ${s}.country=\'${country || "CN"}\'',
    ),
    (
        "set ${s}.disabled='${defaults ? 0 : 1}'",
        "set ${s}.disabled='0'",
    ),
    (
        'set ${si}.ssid=\'${defaults?.ssid || "OpenWrt"}\'',
        'set ${si}.ssid=\'${defaults?.ssid || "Sichuang_QunKong"}\'',
    ),
    (
        'set ${si}.encryption=\'${defaults?.encryption || "none"}\'',
        'set ${si}.encryption=\'${defaults?.encryption || "psk2"}\'',
    ),
    (
        'set ${si}.key=\'${defaults?.key || ""}\'',
        """set ${si}.key='${defaults?.key || "12345678"}'
set ${si}.disabled='0'
set ${si}.multicast_to_unicast='0'
set ${si}.isolate='0'
set ${si}.disassoc_low_ack='0'
set ${si}.dtim_period='1'
set ${si}.uapsd='0'
set ${si}.max_inactivity='15'
add_list ${si}.hostapd_bss_options='ap_isolate=0'""",
    ),
]

for old, new in replacements:
    if new in text:
        continue
    if old not in text:
        raise RuntimeError(f"Expected snippet not found in {path}: {old}")
    text = text.replace(old, new, 1)

with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(text)
PY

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
# 6. 生成 HC5661A 16MB 群控精简中文 LuCI 配置
#=========================================
rm -f .config .config.old
cat >> .config <<'EOF'
# Target System (HiWiFi HC5661A / MT7628AN / 16MB Flash)
CONFIG_TARGET_ramips=y
CONFIG_TARGET_ramips_mt76x8=y
CONFIG_TARGET_ramips_mt76x8_DEVICE_hiwifi_hc5661a=y
CONFIG_TARGET_ROOTFS_INITRAMFS=y
CONFIG_TARGET_ROOTFS_SQUASHFS=y

# Stripping options
CONFIG_STRIP_KERNEL_EXPORTS=y
# CONFIG_USE_MKLIBS is not set

# 精简中文 LuCI + uhttpd + iwinfo（支持网页后台与 /cgi-bin/clientsOnline.cgi）
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_uhttpd=y
CONFIG_PACKAGE_iwinfo=y
CONFIG_LUCI_LANG_zh_Hans=y
CONFIG_PACKAGE_luci-theme-bootstrap=y
EOF

echo "Generated the OpenWrt HC5661A mt76x8 group-control configuration."
