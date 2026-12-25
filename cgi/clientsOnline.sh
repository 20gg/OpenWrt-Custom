#!/bin/sh

# 获取已启用的无线接口列表，避免 Wi-Fi 关闭时 iwinfo 输出 Usage 报错
wifi_ifaces=$(iwinfo 2>/dev/null | awk '/ESSID:/ { print $1 }')

if [ -z "$wifi_ifaces" ]; then
    echo "[]"
    exit 0
fi

# 收集所有无线接口当前已关联终端的 MAC 地址（大写去重）
mac_list=$(
    for wifiName in $wifi_ifaces; do
        iwinfo "$wifiName" assoclist 2>/dev/null \
            | sed -n 's/.*\(\([0-9A-Fa-f]\{2\}:\)\{5\}[0-9A-Fa-f]\{2\}\).*/\1/p'
    done | awk '{ m = toupper($0); if (!seen[m]++) print m }'
)

if [ -z "$mac_list" ]; then
    echo "[]"
    exit 0
fi

tmp_dir=$(mktemp -d /tmp/clients_online.XXXXXX) || {
    echo "[]"
    exit 0
}
trap 'rm -rf "$tmp_dir"' EXIT INT TERM

# 抓取当前 IPv4 邻居表快照，避免循环内重复调用 ip neigh
neigh_file="$tmp_dir/neigh.txt"
ip -4 neigh show 2>/dev/null > "$neigh_file" || :

resolve_ips_by_mac() {
    local target_mac="$1"

    {
        # 1. 优先查 DHCP 最新租约（同一 MAC 永远对应最新分配 IP）
        if [ -r /tmp/dhcp.leases ]; then
            awk -v m="$target_mac" 'tolower($2) == tolower(m) { ip = $3 } END { if (ip != "") print ip }' /tmp/dhcp.leases 2>/dev/null
        fi

        # 2. 补充 ip -4 neigh 中非 FAILED/INCOMPLETE 的记录（优先 REACHABLE）
        if [ -s "$neigh_file" ]; then
            awk -v m="$target_mac" '
                $0 !~ /FAILED|INCOMPLETE/ {
                    for (i = 1; i <= NF; i++) {
                        if ($i == "lladdr" && (i + 1) <= NF && tolower($(i + 1)) == tolower(m)) {
                            if ($0 ~ /REACHABLE/) {
                                reachable[++r] = $1
                            } else {
                                others[++o] = $1
                            }
                            break
                        }
                    }
                }
                END {
                    for (i = 1; i <= r; i++) print reachable[i]
                    for (i = 1; i <= o; i++) print others[i]
                }
            ' "$neigh_file" 2>/dev/null
        fi

        # 3. 兜底 /proc/net/arp（过滤 0x0 无效项）
        if [ -r /proc/net/arp ]; then
            awk -v m="$target_mac" 'NR > 1 && $3 != "0x0" && tolower($4) == tolower(m) { print $1 }' /proc/net/arp 2>/dev/null
        fi
    } | awk 'NF && !seen[$1]++ { print $1 }'
}

check_online_client() {
    local ip="$1"
    local mac="$2"
    local out_file="$3"
    local actual_mac=""

    # 实时 ICMP 探活：在线设备毫秒级返回，断电离线设备 1 秒内淘汰
    ping -c 1 -W 1 -q "$ip" >/dev/null 2>&1 || return 1

    # 探活后核对内核邻居表/ARP 中该 IP 的实际 MAC，防止旧离线 MAC 复用已易主 IP
    actual_mac=$(ip -4 neigh show to "$ip" 2>/dev/null | awk '
        $0 !~ /FAILED|INCOMPLETE/ {
            for (i = 1; i <= NF; i++) {
                if ($i == "lladdr" && (i + 1) <= NF) {
                    print toupper($(i + 1))
                    exit
                }
            }
        }
    ')
    if [ -z "$actual_mac" ] && [ -r /proc/net/arp ]; then
        actual_mac=$(awk -v target_ip="$ip" 'NR > 1 && $1 == target_ip && $3 != "0x0" { print toupper($4); exit }' /proc/net/arp 2>/dev/null)
    fi

    if [ -n "$actual_mac" ] && [ "$actual_mac" != "$mac" ]; then
        return 1
    fi

    printf '%s %s\n' "$ip" "$mac" > "$out_file"
}

idx=0
for mac in $mac_list; do
    ips=$(resolve_ips_by_mac "$mac")
    [ -n "$ips" ] || continue

    for ip in $ips; do
        # 仅保留合法 IPv4，并过滤 .100 保留地址
        case "$ip" in
            *.100)
                continue
                ;;
            *.*.*.*)
                ;;
            *)
                continue
                ;;
        esac

        idx=$((idx + 1))
        check_online_client "$ip" "$mac" "$(printf '%s/ok_%04d' "$tmp_dir" "$idx")" &
    done
done

wait

# 合并存活结果：按 IP 和 MAC 去重，按 IPv4 四段数值降序排列输出 JSON
cat "$tmp_dir"/ok_* 2>/dev/null \
    | awk '!seen_ip[$1]++ && !seen_mac[$2]++ {
        split($1, a, ".")
        printf "%03d%03d%03d%03d %s %s\n", a[1], a[2], a[3], a[4], $1, $2
    }' \
    | sort -r \
    | awk '
        BEGIN { printf "[" }
        {
            if (NR > 1) printf ","
            printf "{\"ip\": \"%s\", \"mac\": \"%s\"}", $2, $3
        }
        END { print "]" }
    '
