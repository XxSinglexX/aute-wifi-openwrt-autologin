# AuteWiFi 校园网 OpenWrt 自动认证（安冉云 / 大学掌）

在 OpenWrt / ImmortalWrt 路由器上运行一个 POSIX Shell 脚本，自动完成 AuteWiFi（安冉云/大学掌）校园网 Portal 认证，让路由器下的手机、电脑、平板和 IoT 设备共享同一个已认证会话上网。

![OpenWrt](https://img.shields.io/badge/OpenWrt-23.05%2B-00b5e2)
![Shell](https://img.shields.io/badge/Shell-POSIX%20sh-4eaa25)
![License](https://img.shields.io/badge/License-MIT-yellow)
![AuteWiFi](https://img.shields.io/badge/AuteWiFi-campus%20portal-2f6feb)

> **非官方声明**：本项目为个人实践项目，与安冉云、大学掌及学校网络管理部门无隶属关系。项目不提供绕过计费、绕过实名认证或攻击校园网的能力，只复现“用浏览器登录 Portal”这一公开流程。

## ⚠️ 免责声明

- 本项目为个人技术实践，与 AuteWiFi、安冉云、大学掌、学校网络中心及运营商无隶属、合作或授权关系。
- 仅限个人学习和你本人有权使用的网络；严禁绕过计费、实名认证、准入控制，严禁盗用、共享、售卖他人账号，严禁攻击校园网或商业转售。
- 使用前请确认学校规定与当地法律；账号封禁、限速、计费争议、纪律处分及法律责任由使用者自行承担。
- 脚本按“现状”提供，不保证兼容性、稳定性、安全性；作者不对任何直接或间接损失负责。
- 如学校或运营商要求停止使用，请立即停止并删除相关脚本、配置和日志。
- 使用即视为已阅读并同意；完整条款见 [DISCLAIMER.md](DISCLAIMER.md)。

## 功能特性

- **自动认证**：定时检测，未认证时自动调用 Portal 接口。
- **掉线重连**：cron 每 2 分钟检查一次，接口 up 时 hotplug 立即触发。
- **开机自启**：hotplug + cron 双保险，路由器重启后自动恢复。
- **多设备共享**：路由器完成一次认证，LAN 侧设备通过 NAT 共享会话。
- **日志可查**：文件日志 + `logger`，超过 256 KB 自动截断。
- **无第三方依赖**：BusyBox ash + wget 或 curl，不需要 jq、Python、Node.js。
- **可卸载**：`uninstall.sh` 清理脚本、hotplug、cron 与 sysupgrade 条目。
- **可移植**：Portal 参数全部放在 `/etc/campus-login.conf`，换学校只改配置。

## 适用场景与不支持的情况

| 场景 | 是否支持 | 说明 |
| --- | --- | --- |
| 标准 Portal 认证（明文 GET，`authByRas=false`） | 支持 | 本项目实测流程 |
| 账号带运营商后缀（`@telecom`、`@unicom` 等） | 支持 | 按原样填入 `USERID` |
| 路由器 STA 连接校园网 Wi-Fi | 支持 | 推荐，接口名如 `campus` |
| 路由器 WAN 口接校园网网线 | 支持 | 把 `IFACE` 改成 `wan` |
| Portal 使用 RSA / AES 加密参数 | 不支持 | `authByRas=true` 或参数加密的场景不适用 |
| 802.1X / EAP 认证 | 不支持 | 需要 `wpa_supplicant` 配置，不是 Portal |
| 需要安装客户端、签名或证书 | 不支持 | 本项目不模拟私有客户端 |
| IPv6 认证 | 不支持 | 只处理 IPv4 Portal；IPv6 能否上网取决于学校 |

## 支持的学校

目前收录 **31 个学校/校区条目**：地区条目 28 个，其他/直属 3 个。名单来自使用者反馈与社区整理，不代表官方兼容性承诺；未列出的学校只要 Portal 流程一致，也可以按[适配其他学校](#适配其他学校)接入。

| 地区 | 数量 |
| --- | --- |
| 郑州 | 8 |
| 新乡 | 12 |
| 洛阳 | 2 |
| 开封 | 2 |
| 南阳 | 1 |
| 周口 | 1 |
| 平顶山 | 2 |
| 其他/直属 | 3 |
| **合计** | **31** |

完整名单、参数登记方式和投稿模板见 [docs/schools.md](docs/schools.md)。

## 网络拓扑

```mermaid
graph LR
  A[校园网 AP / 认证网关] -->|Wi-Fi STA 或网线| B[OpenWrt 路由器<br/>WAN/STA 获得 10.x.x.x]
  B -->|NAT / masquerade| C[LAN 192.168.1.1/24]
  C --> D[手机]
  C --> E[电脑]
  C --> F[平板 / IoT]
```

路由器只保留一个校园网会话：WAN/STA 侧完成 Portal 认证，LAN 侧所有设备共享这个会话。

## 认证原理

1. **判断是否已认证**：请求 `CHECK_URL`（默认 `http://2.2.2.2/`）。响应里出现 `portal.do`、`PortalJsonAction.do` 或 `quickauth`，说明被 Portal 劫持，需要认证。
2. **取 Portal 会话参数**：请求 `PortalJsonAction.do`，从 JSON 中取 `portalconfig.timestamp`、`portalconfig.uuid`、`portalconfig.id`（即 `portalpageid`）、`serverForm.serverip`（即 `wlanacIp`）和 `portalForm.mac`。
3. **提交账号密码**：请求 `quickauth.do`，把账号、密码、IP、MAC、AC 名称、VLAN 和上一步的参数一起提交；返回 JSON 中 `code` 为 `"0"` 即成功。

```mermaid
sequenceDiagram
  participant R as 路由器脚本
  participant G as 校园网网关
  participant P as Portal 服务器
  R->>G: GET http://2.2.2.2/
  G-->>R: 响应含 portal.do（未认证）
  R->>P: GET /PortalJsonAction.do?...&viewStatus=1
  P-->>R: JSON: timestamp / uuid / id / serverip / mac
  R->>P: GET /quickauth.do?userid=...&passwd=...&...
  P-->>R: {"code":"0"}
  R->>G: 再次检测（可选）
  G-->>R: 已放行
```

关键事实：本项目适配的 Portal 是 `authByRas=false` 的明文 GET 流程，不需要 RSA、不需要客户端软件。账号通常带运营商后缀，例如 `[USERNAME]@[OPERATOR]`。

## 前置条件

- OpenWrt 23.05+ 或 ImmortalWrt（BusyBox ash）。
- 路由器能连接校园网：STA 模式连 SSID，或 WAN 口接网线。
- 一个可用的校园网账号（学号/手机号 + 运营商后缀）。
- 能 SSH 登录路由器，`wget` 或 `curl` 至少有一个。
- 已确认 Portal 类型是明文 GET；如果是 RSA/802.1X，请先看[适配其他学校](#适配其他学校)。

## 快速开始

### 1. 上传或克隆到路由器

```sh
# 在路由器上（确保有 git；没有就电脑 scp 上传）
git clone https://github.com/XxSinglexX/aute-wifi-openwrt-autologin.git
cd aute-wifi-openwrt-autologin
```

没有 git 时，在电脑上克隆后把整个目录 scp 到路由器 `/tmp/aute-wifi-openwrt-autologin`。

### 2. 填写配置

```sh
cp files/campus-login.conf.example files/campus-login.conf
vi files/campus-login.conf
```

至少填写 `PORTAL`、`USERID`、`PASSWD`、`ACNAME`、`VLAN`。参数从哪里来见下一节。

### 3. 安装并首次运行

```sh
sh install.sh
```

安装脚本会复制文件、设置权限、写入 cron、注册 hotplug、把路径加入 `/etc/sysupgrade.conf`，然后运行一次认证。看到 `认证成功` 或 `当前已在线` 即可。

## AI 一键部署（小白）

不想手动 SSH？把 [docs/ai-deploy.md](docs/ai-deploy.md) 里的提示词整段发给能执行命令的 AI 工具（DeepSeek Harness、Claude Code、Codex CLI、Cursor Terminal），它会先问参数，再帮你克隆、写配置、`--dry-run`、安装和验证。

- 适合：第一次用 OpenWrt，不熟悉 `vi`、cron、hotplug。
- 不适合：Portal 是 RSA/802.1X，或学校禁止路由器共享。
- 安全：密码只写进路由器 `/etc/campus-login.conf`；用云端 AI 时先确认工具是否上传对话。

## 配置说明

配置文件：`/etc/campus-login.conf`（安装时从 `files/campus-login.conf` 或示例复制）。

| 变量 | 必填 | 示例 | 说明 / 从哪里获取 |
| --- | --- | --- | --- |
| `PORTAL` | 是 | `http://[PORTAL_IP]:6060` | 浏览器打开认证页后的地址，只保留 `scheme://host:port`，不要带 `/portal.do` |
| `USERID` | 是 | `[USERNAME]@[OPERATOR]` | 学号/手机号 + 运营商后缀；后缀问学校或看登录页提示 |
| `PASSWD` | 是 | `[PASSWORD]` | 校园网密码；只保存在路由器 `/etc/campus-login.conf`，权限 600 |
| `ACNAME` | 是 | `[AC_NAME]` | F12 抓 `PortalJsonAction.do` 的 `wlanacname` 参数 |
| `VLAN` | 是 | `[VLAN_ID]` | 同一个请求里的 `vlan` 参数；没有就填 `0` |
| `IFACE` | 否 | `campus` | 连校园网的接口名；`ip addr` 或 `uci show network` 查看 |
| `STA_DEVICE` | 否 | `phy1-sta0` | STA 设备名，仅 hotplug 在 `INTERFACE` 为空时用于匹配 |
| `CHECK_URL` | 否 | `http://2.2.2.2/` | 在线检测地址；默认即可，学校有专用检测页可替换 |
| `HTTP_TIMEOUT` | 否 | `8` | 单次 HTTP 超时秒数 |
| `UA` | 否 | `Mozilla/5.0 ...` | User-Agent；一般不用改 |
| `LOG` | 否 | `/var/log/campus-login.log` | 日志路径；目录不可写时自动退回 `/tmp` |
| `LOCK_DIR` | 否 | `/var/run/campus-login.lock` | 单实例锁目录 |
| `FORCE` | 否 | `0` | 设为 `1` 跳过在线检测，强制认证 |
| `DEBUG` | 否 | `0` | 设为 `1` 输出调试日志（密码会打码） |

> `PORTAL`、`USERID`、`PASSWD`、`ACNAME`、`VLAN` 是核心参数。`ACNAME`/`VLAN` 填错时，Portal 通常返回 `code` 非 0 或直接 404。

## 安装脚本做了什么

`install.sh` 按顺序执行：

1. 检查 root、`/etc/config`、`wget`/`curl`。
2. 备份已有的 `/etc/campus-login.sh`、hotplug、`/etc/campus-login.conf`、`/etc/crontabs/root`、`/etc/sysupgrade.conf`，后缀 `.bak.时间戳.$$`。
3. 复制 `files/campus-login.sh` → `/etc/campus-login.sh`，权限 `755`。
4. 复制 `files/95-campus-login` → `/etc/hotplug.d/iface/95-campus-login`，权限 `755`。
5. 配置不存在时复制 `files/campus-login.conf`（没有则用 `.example`）→ `/etc/campus-login.conf`，权限 `600`；已有配置默认保留，`--force` 才覆盖。
6. 删除 `/etc/crontabs/root` 里旧的 `campus-login.sh` 行，追加 `*/2 * * * * /etc/campus-login.sh`，重启 cron。
7. 把 `/etc/campus-login.sh`、`/etc/campus-login.conf`、`/etc/hotplug.d/iface/95-campus-login` 写入 `/etc/sysupgrade.conf`（去重），固件升级后保留。
8. 首次运行认证脚本，打印退出码和日志尾部。

支持：

```sh
sh install.sh --dry-run   # 只打印将执行的操作
sh install.sh --force     # 覆盖已有 /etc/campus-login.conf
```

## 常用命令

| 目的 | 命令 |
| --- | --- |
| 手动检查一次 | `sh /etc/campus-login.sh` |
| 强制重新认证 | `sh /etc/campus-login.sh --force` |
| 调试模式 | `sh /etc/campus-login.sh --debug` |
| 实时看日志 | `tail -f /var/log/campus-login.log` |
| 看系统日志 | `logread -f \| grep campus-login` |
| 看 cron | `crontab -l \| grep campus-login` |
| 看接口 IP | `ip -4 addr show dev campus` |
| 卸载（保留配置） | `sh uninstall.sh` |
| 彻底卸载 | `sh uninstall.sh --purge` |

## 多设备共享说明

校园网 Portal 按“一个账号 + 一个会话”放行。路由器用 STA/WAN 完成认证后，LAN 侧设备经过 NAT 复用这个会话：

- 手机、电脑、平板、IoT 不需要各自登录 Portal。
- 学校若限制“同一账号并发设备数”，手机直接登录会把路由器踢下线；此时不要用手机登录，或先退出手机会话。
- 校园网常按 MAC 绑定 DHCP。更换 STA MAC 可以拿一个新 IP：

```sh
uci set wireless.campus.macaddr='[STA_MAC]'
uci commit wireless
wifi reload
```

`[STA_MAC]` 用本地管理地址（第二字节为 `2`、`6`、`A`、`E` 的 MAC），不要用真实设备 MAC。换 MAC 后重新运行 `/etc/campus-login.sh --force`。

- 如果学校只允许 1 台设备，路由器共享仍可能被判定为多设备；请先阅读学校网络管理规定。

## 适配其他学校

不同学校的 Portal 域名、参数名和加密方式不同。按下面步骤抓一次自己的流程：

1. 断开认证，打开浏览器无痕窗口，访问任意 HTTP 站点，等待跳转登录页。
2. F12 → Network → 勾选 Preserve log，筛选 `PortalJsonAction` 和 `quickauth`。
3. 正常登录一次，找到两个请求：
   - `PortalJsonAction.do`：记录 `wlanacname`、`vlan`、`wlanuserip`、`mac`，以及响应里的 `timestamp`、`uuid`、`id`、`serverip`。
   - `quickauth.do`：记录完整 query 参数和响应 `code`。
4. 看响应里 `authByRas`：
   - `false`：明文流程，本项目可直接适配。
   - `true`：RSA/加密流程，本项目不支持，需要自己实现加密。
5. 把 `PORTAL` 改成登录页的 `scheme://host:port`，把 `ACNAME`、`VLAN` 填进配置；如果接口路径不是 `/PortalJsonAction.do` 和 `/quickauth.do`，改 `files/campus-login.sh` 里两个 URL。
6. 用 `sh /etc/campus-login.sh --debug` 验证；成功后再装 cron。

Portal 类型差异（一句话）：

- **srun**：通常有 `srun_portal` 接口和加密参数，需要单独适配。
- **drcom**：常见 `drcom` 登录接口，参数与 AuteWiFi 不同。
- **锐捷**：常见 `eportal/portal/login`，多数带加密或签名。

## 常见问题

1. **安全吗？** 密码以明文保存在路由器 `/etc/campus-login.conf`（权限 600），HTTP 传输本身不加密。路由器必须可信；不要在公共设备上使用。
2. **会被封号吗？** 只用自己的账号、遵守学校规定，通常是正常登录行为。账号共享、超并发、频繁重试可能触发学校风控。
3. **支持多设备吗？** 支持。路由器认证一次，LAN 侧通过 NAT 共享；但学校并发设备数限制仍然存在。
4. **支持路由器拨号吗？** 支持 WAN 口接校园网网线，把 `IFACE` 改成 `wan`；PPPoE 场景不适用。
5. **支持 IPv6 吗？** 脚本只处理 IPv4 Portal；IPv6 能否上网取决于学校是否放行。
6. **支持哪些 OpenWrt 版本？** OpenWrt 23.05+、ImmortalWrt 25.x 实测；更老版本只要 BusyBox ash + wget 也能跑。
7. **能不能不用路由器？** 可以手动用浏览器登录，但多设备共享需要路由器做 NAT。
8. **能不能分享给室友？** 技术上可以，但是否允许取决于学校服务条款；账号共享可能违反规定。
9. **为什么需要 VLAN？** `vlan` 是 Portal 用来区分接入层的参数，填错会认证失败；没有就填 `0`。
10. **换学校怎么改？** 按“适配其他学校”抓一次请求，改 `PORTAL`、`ACNAME`、`VLAN` 和两个接口路径即可。
11. **会不会违反校规？** 取决于学校规定；本项目不承诺规避检测，风险由使用者承担。
12. **学校要求停止怎么办？** 立即停止并删除脚本、配置和日志，不做对抗。
13. **不会 SSH，能让 AI 帮我装吗？** 可以，按 [AI 一键部署](docs/ai-deploy.md) 复制提示词给能执行命令的 AI 工具。

更多问答见 [docs/faq.md](docs/faq.md)。

## 故障排查

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| `接口 campus 没有 IPv4 地址` | STA 没连上、DHCP 没拿到地址 | `ip -4 addr show dev campus`；`logread` 看 STA 关联 |
| `PortalJsonAction.do` 404 | `PORTAL` 多了路径或端口错 | 只保留 `scheme://host:port`；`curl -v "$PORTAL/PortalJsonAction.do"` |
| `code` 非 0 | 账号/密码/ACNAME/VLAN/MAC 不对 | 用 `--debug` 看参数；对照 F12 原始请求 |
| 认证成功但不能上网 | DNS、路由、防火墙 NAT | `ping 223.5.5.5`；`nslookup baidu.com`；`iptables -t nat -L -n -v` |
| 被踢下线 | 手机也登录了，或并发数满 | 退出手机 Portal；换 STA MAC 重新拿 IP |
| 升级固件后失效 | `/etc` 被重置 | 确认 `/etc/sysupgrade.conf` 有路径；重跑 `install.sh` |
| IP 被限制 | 校园网按 MAC 绑定 | 换 STA MAC；`uci set wireless.campus.macaddr=...` |
| DNS 污染/解析失败 | 学校 DNS 限制 | `nslookup`；在 LAN DHCP 里下发可用 DNS |
| 5G STA 不稳定 | 与 AP 同信道/干扰 | 固定信道；优先 2.4G 做 STA；`iwinfo` 看信号 |
| 日志过大 | 长期运行 | 脚本超过 256 KB 自动截断；也可 `logrotate` |

完整命令见 [docs/troubleshooting.md](docs/troubleshooting.md)。

## 安全与合规提示

- 只用于自己的账号，不要提交、分享或售卖他人账号。
- 遵守学校网络管理规定；账号共享、超并发可能违反服务条款。
- 不要把填好的 `campus-login.conf`、日志、抓包提交到 Git；仓库只保留 `.example`。
- 密码在路由器上是明文文件，务必 `chmod 600`，并限制 SSH 访问。
- Portal 使用 HTTP 明文传输，同网段抓包可能看到密码；尽量在可信网络使用。
- 本项目不提供绕过计费、绕过实名、攻击校园网的功能。

## 目录结构

```text
aute-wifi-openwrt-autologin/
├── README.md
├── DISCLAIMER.md
├── LICENSE
├── .gitignore
├── install.sh
├── uninstall.sh
├── files/
│   ├── campus-login.sh
│   ├── campus-login.conf.example
│   └── 95-campus-login
└── docs/
    ├── protocol.md
    ├── schools.md
    ├── ai-deploy.md
    ├── faq.md
    └── troubleshooting.md
```

## 致谢

- OpenWrt / ImmortalWrt 社区与 BusyBox。
- 所有在论坛、博客分享 Portal 抓包思路的人。
- DeepSeek Harness（DSH）—— 在本项目的文档整理、脚本校对和发布流程中提供了协助。
- 本项目为个人实践，与 AuteWiFi（安冉云/大学掌）及学校网络管理部门无隶属关系。

## License

[MIT](LICENSE)
