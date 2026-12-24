#!/bin/sh

# 获取已启用的无线接口列表，避免 Wi-Fi 关闭时 iwinfo 输出 Usage 报错
wifi_ifaces=$(iwinfo 2>/dev/null | awk '/ESSID:/ { print $1 }')

if [ -z "$wifi_ifaces" ]; then
    echo "[]"
    exit 0
fi

# 收集所有无线接口的已关联终端 MAC 地址
mac_list=""
for wifiName in $wifi_ifaces; do
    assoc_macs=$(iwinfo "$wifiName" assoclist 2>/dev/null | sed -n 's/.*\(\([0-9A-Fa-f]\{2\}:\)\{5\}[0-9A-Fa-f]\{2\}\).*/\1/p')
    if [ -n "$assoc_macs" ]; then
        mac_list="$mac_list $assoc_macs"
    fi
done

# 生成 JSON 数组
json_array="["
first=1

for mac in $mac_list; do
    ip=$(awk -v m="$mac" 'NR > 1 && $3 != "0x0" && tolower($4) == tolower(m) { print $1; exit }' /proc/net/arp 2>/dev/null)
    if [ -n "$ip" ]; then
        # 过滤掉 IP 末尾是 100 的地址
        case "$ip" in
            *100)
                continue
                ;;
        esac
        if [ "$first" -eq 0 ]; then
            json_array="${json_array},"
        fi
        json_array="${json_array}{\"ip\": \"${ip}\", \"mac\": \"${mac}\"}"
        first=0
    fi
done

json_array="${json_array}]"
echo "$json_array"
