# 自用编译库

## 设备型号

| [Model](https://openwrt.org/toh) | SoC               | CPU MHz | Flash MB | RAM MB | WLAN Hardware                        | WLAN2.4 | WLAN5.0 | 100M ports | Gbit ports | Modem | USB    |
| :------------------------------- | :---------------- | :------ | :------- | :----- | :----------------------------------- | :------ | :------ | :--------- | :--------- | :---- | :----- |
| HC5661                           | MediaTek MT7620A  | 580     | 16       | 128    | MediaTek MT7620A                     | b/g/n   | -       | 5          | -          | -     | -      |
| Newifi D2 (Newifi3)              | MediaTek MT7621AT | 880     | 32       | 512    | MediaTek MT7603EN, MediaTek MT7612EN | b/g/n   | a/n/ac  | -          | 5          | -     | 1x 3.0 |
| RE-SP-01B                        | MediaTek MT7621AT | 880     | 32       | 512    | MediaTek MT7603, MediaTek MT7615     | b/g/n   | a/n/ac  | -          | 3          | -     | 1x 2.0 |



## 适配系统

| Model               | [Lean's LEDE](https://github.com/coolsnowwolf/lede) | [OpenWrt](https://github.com/openwrt/openwrt) |
| ------------------- | --------------------------------------------------- | --------------------------------------------- |
| HC5661              | ✅                                                   |                                               |
| Newifi D2 (Newifi3) | ✅                                                   | ✅                                             |
| RE-SP-01B           | ✅                                                   | ✅                                             |
| HC5661A             |                                                     | ✅ (24.10.4)                                  |

暂无更多适配计划

HC5661A 云编译：在 `Build Image` 工作流中选择设备编号 `6` 和 `clean` 配置。默认固定使用 OpenWrt `v24.10.4`（指定 `commit_sha` 时则使用指定提交），包含以下群控默认配置：
- 系统与后台：默认网关 `192.168.2.1`、主机名 `Sichuang`、时区 `Asia/Shanghai`、16 MB 精简中文 LuCI（含 `uhttpd`、`iwinfo` 与 `/cgi-bin/clientsOnline.cgi`）。
- 无线与互通优化：默认开启 Wi-Fi `Sichuang_QunKong`（密码 `12345678`，2.4G 信道 `1` / `HT20` / 地区 `CN`），修复 `netifd-wireless.sh` 隐式注入 `ap_isolate=1` 的问题，默认关闭 AP 隔离并启用群控低延迟无线参数（`multicast_to_unicast=0`、`isolate=0`、`disassoc_low_ack=0`、`dtim_period=1`、`uapsd=0`、`max_inactivity=15`、`hostapd_bss_options='ap_isolate=0'`），启用 DHCP 顺序自增分配（`sequential_ip=1`，`192.168.2.101` 起共 150 个地址），`/cgi-bin/clientsOnline.cgi` 实时探活并按 IP 降序仅返回在线设备，同时提供保留配置升级兜底脚本 `99-qunkong-wireless`。

——如果能帮到你，那是我的荣幸——



#### 致谢

云编译模板源自 [P3TERX 的 Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) Ver.[97697df](https://github.com/P3TERX/Actions-OpenWrt/tree/97697df385dc2036681aafed73afd2cd903632f1)

> Actions-OpenWrt - A template for building OpenWrt with GitHub Actions
>
> [English](https://github.com/P3TERX/Actions-OpenWrt/blob/main/README.md) | [中文](https://p3terx.com/archives/build-openwrt-with-github-actions.html)
>
> [![LICENSE](https://img.shields.io/github/license/mashape/apistatus.svg?style=flat-square&label=LICENSE)](https://github.com/P3TERX/Actions-OpenWrt/blob/master/LICENSE) ![GitHub Stars](https://img.shields.io/github/stars/P3TERX/Actions-OpenWrt.svg?style=flat-square&label=Stars&logo=github) ![GitHub Forks](https://img.shields.io/github/forks/P3TERX/Actions-OpenWrt.svg?style=flat-square&label=Forks&logo=github)

