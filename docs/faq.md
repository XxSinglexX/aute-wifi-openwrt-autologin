# 常见问题（FAQ）

## 1. 这个项目安全吗？

脚本只做一件事：按浏览器登录 Portal 的同一套 HTTP 请求，替路由器提交账号密码。

需要注意：

- 密码以明文保存在路由器 `/etc/campus-login.conf`，权限必须是 `600`。
- Portal 使用 HTTP 明文传输，同网段抓包可能看到密码。
- 路由器必须可信：不要用弱 SSH 密码，不要开启不必要的公网访问。

项目不上传任何数据，也不包含第三方统计或远程控制。

## 2. 会被学校封号吗？

只用自己的账号、按正常频率登录，通常就是一次普通 Portal 认证。以下行为可能触发风控：

- 账号共享给多人，超过学校并发设备数。
- 高频强制重认证（例如每分钟一次）。
- 使用他人账号或批量账号。

脚本默认每 2 分钟检查一次，已在线时不会重复提交认证；不要把它改成几秒一次。

## 3. 支持多设备吗？

支持。路由器完成一次认证后，LAN 侧设备通过 NAT 共享这个会话，手机、电脑、平板、IoT 都不需要单独登录。

但“多设备共享”不等于“绕过并发限制”：学校如果限制同一账号 1 台设备，路由器共享仍可能被判定为多设备。请先阅读学校网络管理规定。

## 4. 支持路由器拨号（PPPoE）吗？

不支持 PPPoE 拨号场景。本项目针对 Portal 认证：

- 路由器 STA 连校园网 Wi-Fi：支持。
- 路由器 WAN 口接校园网网线、由上游 DHCP 下发地址：支持，把 `IFACE` 改成 `wan`。
- 路由器自己 PPPoE 拨号：不适用。

## 5. 支持 IPv6 吗？

脚本只处理 IPv4 Portal，不处理 IPv6 认证。IPv6 能否上网取决于学校是否放行；如果学校对 IPv6 也做 Portal 劫持，本项目不覆盖。

## 6. 支持哪些 OpenWrt 版本？

- OpenWrt 23.05+：支持。
- ImmortalWrt 25.x：实测。
- 更老版本：只要 BusyBox ash、`wget` 或 `curl`、cron、hotplug 齐全，通常也能运行。

脚本不使用 bash 数组、`[[ ]]`、`local -n` 等 bash 专有语法。

## 7. 能不能不用路由器，直接在电脑上跑？

可以手动用浏览器登录，但“多设备共享”需要一台做 NAT 的设备。电脑开热点也能共享，但电脑关机或休眠就断网；路由器更稳定。

## 8. 能不能分享给室友？

技术上可以，但是否允许取决于学校服务条款。账号共享、多人共用同一账号可能违反规定；由此导致的限速、封号或纪律处理由使用者承担。

## 9. 为什么需要 VLAN？没有 VLAN 怎么办？

`vlan` 是 Portal 用来区分接入层的参数。学校可能按 VLAN 决定走哪个认证服务器或哪个运营商出口，填错会认证失败。

如果抓包请求里 `vlan` 是空或 `0`，配置里就填 `0`。

## 10. 换学校怎么改？

1. 按 [README 的“适配其他学校”](../README.md#适配其他学校) 用 F12 抓一次 `PortalJsonAction.do` 和 `quickauth.do`。
2. 确认 `authByRas` 为 `false`。
3. 改 `PORTAL`、`ACNAME`、`VLAN`。
4. 如果接口路径不同，改 `files/campus-login.sh` 里的两个 URL。
5. 用 `--debug` 验证后再装 cron。

## 11. 为什么认证成功但上不了网？

常见原因：

- DNS 不可用：`nslookup baidu.com`。
- 防火墙没有对 `campus` 区域做 `masquerade`。
- 默认路由不在 `campus` 接口。
- 学校还有二次准入（例如客户端检测、MAC 白名单）。

先 `ping 223.5.5.5`，再 `nslookup`，最后看 `iptables -t nat -L -n -v`。

## 12. 为什么手机一登录，路由器就掉线？

学校限制同一账号的并发设备数。手机直接登录 Portal 会占用会话，把路由器踢下线。解决方法：

- 手机不要登录 Portal，只连路由器 LAN/Wi-Fi。
- 退出手机上的 Portal 会话。
- 必要时换 STA MAC 重新拿 IP，再强制认证。

## 13. 固件升级后脚本没了怎么办？

把路径写入 `/etc/sysupgrade.conf`，升级时保留：

```text
/etc/campus-login.sh
/etc/campus-login.conf
/etc/hotplug.d/iface/95-campus-login
```

`install.sh` 会自动写入；升级后仍建议检查一遍，必要时重跑 `install.sh`。

## 14. 日志在哪里？会占满空间吗？

默认 `/var/log/campus-login.log`，同时写入 `logread`。脚本超过 256 KB 会自动截断到 128 KB。如果 `/var/log` 不可写，会退回 `/tmp/campus-login.log`。

## 15. 会不会和 OpenWrt 自带的重连机制冲突？

不会。hotplug 在接口 up 时触发一次，cron 每 2 分钟兜底；脚本用 `mkdir` 锁保证同一时间只有一个实例。接口频繁闪断时，最多每 2 分钟认证一次。

## 16. 为什么不用 Python / jq？

路由器空间有限，BusyBox 环境不一定有 Python 和 jq。脚本只用 `sed`、`grep`、`awk` 和 `wget`/`curl`，依赖最少。

## 17. 可以改成 systemd 服务吗？

OpenWrt 使用 procd，不是 systemd。本项目用 cron + hotplug，已经覆盖开机自启和掉线重连；不需要额外服务。

## 18. 怎么确认脚本真的认证成功了？

```sh
sh /etc/campus-login.sh --debug
echo $?
```

退出码 `0` 表示已在线或认证成功；再看日志里是否有 `认证成功` 或 `当前已在线`。最后用 `ping 223.5.5.5` 验证出口。
