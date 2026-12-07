# 故障排查

先看日志：

```sh
tail -n 50 /var/log/campus-login.log
logread | grep campus-login | tail -n 50
```

## 快速定位表

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 接口没有 IPv4 | STA 未关联、DHCP 失败、接口名错 | `ip -4 addr show dev campus`；`iwinfo` 看关联；改 `IFACE` |
| `PortalJsonAction.do` 404 | `PORTAL` 带了路径或端口错 | 只保留 `scheme://host:port`；`curl -v` 验证 |
| `code` 非 0 | 账号/密码/ACNAME/VLAN/MAC 不对 | `--debug` 对照 F12 原始请求 |
| 认证成功但不能上网 | DNS、路由、NAT 未生效 | `ping 223.5.5.5`、`nslookup`、`iptables -t nat -L -n -v` |
| 被踢下线 | 手机也登录了、并发数满 | 退出手机会话；换 STA MAC；等几分钟 |
| 升级固件后失效 | `/etc` 被重置 | 查 `/etc/sysupgrade.conf`；重跑 `install.sh` |
| IP 被限制 | 校园网按 MAC 绑定 | 换 STA MAC 重新拿 IP |
| DNS 污染/解析失败 | 学校 DNS 限制 | 换 DNS；检查 `resolv.conf` 与 dnsmasq |
| 5G STA 不稳定 | 与 AP 同信道、干扰 | 固定信道；优先 2.4G；`iwinfo` 看信号 |
| 日志过大 | 长期运行 | 脚本自动截断；也可 `logrotate` |
| `wget: not found` | 固件没带 wget | `opkg update && opkg install wget-ssl` |
| `Permission denied` | 脚本没有执行权限 | `chmod 755 /etc/campus-login.sh` |

## 1. 无法获取 IP

```sh
ip -4 addr show dev campus
iwinfo
logread | grep -iE 'sta|wpa|dhcp' | tail -n 50
uci show wireless | grep -i campus
```

确认 STA 已关联、DHCP 客户端在跑、`IFACE` 名称正确。接口名不是 `campus` 时改 `/etc/campus-login.conf` 的 `IFACE`。

## 2. PortalJsonAction.do 返回 404

```sh
. /etc/campus-login.conf
curl -v "$PORTAL/PortalJsonAction.do?wlanuserip=10.0.0.2&wlanacname=$ACNAME&mac=00:00:00:00:00:00&vlan=$VLAN&hostname=openwrt&rand=1&url=&viewStatus=1"
```

常见原因：

- `PORTAL` 写成了登录页完整地址，带了 `/portal.do` 或查询参数。
- 端口不是 `6060`，或 Portal 在另一个网段。
- 学校接口路径不是 `/PortalJsonAction.do`。

## 3. 返回 code 非 0

```sh
sh /etc/campus-login.sh --debug
```

逐项对照浏览器 F12 的原始请求：

- `userid` 是否带运营商后缀。
- `passwd` 是否被 URL 编码。
- `wlanacname` 是否与 `wlanacname` 参数一致。
- `vlan` 是否与 `vlan` 参数一致。
- `mac` 是否与 `portalForm.mac` 一致。

Portal 返回的 `message` 通常会提示“密码错误”“AC 不存在”“VLAN 不匹配”。

## 4. 认证成功但不能上网

```sh
ping -c 3 223.5.5.5
nslookup baidu.com
ip route
iptables -t nat -L -n -v
uci show firewall | grep -i masq
```

- 能 ping IP 但不能解析域名：DNS 问题，检查 `/etc/resolv.conf`、dnsmasq、LAN DHCP 下发的 DNS。
- 完全不通：检查 WAN/STA 默认路由、防火墙 `masquerade`、`zone` 是否包含 `campus`。
- 只有部分设备不通：检查设备网关和 DNS 是否指向路由器。

## 5. 被踢下线

校园网可能限制同一账号的并发设备数。手机直接登录 Portal 会把路由器会话踢掉。

```sh
# 退出手机会话后，重新认证
sh /etc/campus-login.sh --force

# 或换一个 STA MAC 拿新 IP
uci set wireless.campus.macaddr='[STA_MAC]'
uci commit wireless
wifi reload
```

不要频繁强制认证，避免触发学校风控。

## 6. 固件升级后失效

```sh
cat /etc/sysupgrade.conf
ls -l /etc/campus-login.sh /etc/hotplug.d/iface/95-campus-login
```

确认三个路径都在 `/etc/sysupgrade.conf`：

```text
/etc/campus-login.sh
/etc/campus-login.conf
/etc/hotplug.d/iface/95-campus-login
```

不在就重跑 `sh install.sh`。升级后配置被重置时，从备份恢复或重新填写。

## 7. IP 被限制 / 换 MAC

校园网常按 MAC 绑定 DHCP。换 MAC 后重新拿地址：

```sh
uci set wireless.campus.macaddr='[STA_MAC]'
uci commit wireless
wifi reload
sleep 5
ip -4 addr show dev campus
sh /etc/campus-login.sh --force
```

`[STA_MAC]` 用本地管理地址（第二字节为 `2`、`6`、`A`、`E`），不要用真实设备 MAC。

## 8. DNS 污染 / 解析失败

```sh
cat /etc/resolv.conf
nslookup baidu.com
nslookup baidu.com 223.5.5.5
uci show dhcp | grep -i dns
```

如果只有学校 DNS 能解析，保留学校 DNS；如果被污染，在 LAN DHCP 里下发可信 DNS，或在路由器上用 `dnsmasq` 指定上游。

## 9. 5G STA 与 AP 同信道

```sh
iwinfo
iw dev
uci show wireless | grep -E 'channel|htmode|band'
```

STA 与 AP 同信道时可能反复掉线。优先用 2.4G 做 STA；5G 做 LAN AP 时固定信道、避免 DFS，带宽可降到 80 MHz 或 40 MHz。

## 10. 日志过大

脚本在每次运行时检查日志大小，超过 256 KB 会截断到 128 KB：

```sh
ls -lh /var/log/campus-login.log
```

如果仍然过大，检查是否有其他进程反复写入，或用 `logrotate` 管理。

## 11. wget / curl 缺失

```sh
command -v wget
command -v curl
opkg update && opkg install wget-ssl
```

脚本优先用 wget，没有 wget 时用 curl。

## 12. hotplug 没有触发

```sh
logread | grep hotplug | tail -n 50
ls -l /etc/hotplug.d/iface/95-campus-login
```

确认：

- 文件权限 `755`。
- `ACTION=ifup`。
- `INTERFACE` 与配置的 `IFACE` 一致，或 `INTERFACE` 为空时 `DEVICE` 与 `STA_DEVICE` 一致。
- `/etc/campus-login.sh` 存在且可执行。
