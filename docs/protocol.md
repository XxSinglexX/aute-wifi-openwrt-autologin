# AuteWiFi Portal 协议说明

本文记录 AuteWiFi（安冉云/大学掌）校园网 Portal 的实测流程，用于理解和适配 `campus-login.sh`。所有地址、账号、AC 名称均为占位符，不要填入真实值后公开。

## 1. 角色与流程

| 角色 | 说明 |
| --- | --- |
| 客户端 | 路由器 STA/WAN 接口，IP 为 `10.x.x.x` |
| 校园网网关 | 未认证时劫持 HTTP，返回登录页 |
| Portal 服务器 | `PORTAL`，处理 `PortalJsonAction.do` 和 `quickauth.do` |

流程：

```text
客户端                         网关/Portal
  |  GET http://2.2.2.2/          |
  | ----------------------------> |
  |  302 / 200 含 portal.do       |
  | <---------------------------- |
  |  GET /PortalJsonAction.do     |
  | ----------------------------> |
  |  JSON: timestamp/uuid/id/...  |
  | <---------------------------- |
  |  GET /quickauth.do?...        |
  | ----------------------------> |
  |  {"code":"0"}                 |
  | <---------------------------- |
```

## 2. 请求参数

### 2.1 PortalJsonAction.do

`GET {PORTAL}/PortalJsonAction.do`

| 参数 | 必填 | 示例 | 说明 |
| --- | --- | --- | --- |
| `wlanuserip` | 是 | `10.0.0.23` | 客户端当前 IPv4 |
| `wlanacname` | 是 | `[AC_NAME]` | AC 名称 |
| `mac` | 是 | `[STA_MAC]` | 客户端 MAC |
| `vlan` | 是 | `[VLAN_ID]` | 接入 VLAN，没有填 `0` |
| `hostname` | 否 | `openwrt` | 客户端主机名 |
| `rand` | 否 | `1730000000` | 时间戳/随机数 |
| `url` | 否 | 空 | 登录后跳转地址 |
| `viewStatus` | 是 | `1` | 固定值 |

### 2.2 quickauth.do

`GET {PORTAL}/quickauth.do`

| 参数 | 必填 | 来源 |
| --- | --- | --- |
| `userid` | 是 | 账号（含运营商后缀） |
| `passwd` | 是 | 密码 |
| `wlanuserip` | 是 | 客户端 IP |
| `wlanacname` | 是 | 配置 `ACNAME` |
| `wlanacIp` | 是 | `serverForm.serverip` |
| `vlan` | 是 | 配置 `VLAN` |
| `mac` | 是 | `portalForm.mac`，回退接口 MAC |
| `portalpageid` | 是 | `portalconfig.id` |
| `timestamp` | 是 | `portalconfig.timestamp` |
| `uuid` | 是 | `portalconfig.uuid` |
| `hostname` | 否 | 客户端主机名 |

## 3. 响应字段

`PortalJsonAction.do` 返回 JSON（字段顺序可能变化）：

| 字段 | 说明 |
| --- | --- |
| `portalconfig.timestamp` | 本次 Portal 会话时间戳 |
| `portalconfig.uuid` | 会话 UUID |
| `portalconfig.id` | 登录页 ID，即 `portalpageid` |
| `serverForm.serverip` | 认证服务器/AC IP，即 `wlanacIp` |
| `portalForm.mac` | Portal 识别的客户端 MAC |

`quickauth.do` 成功：

```json
{"code":"0","message":"认证成功"}
```

失败：

```json
{"code":"1","message":"用户名或密码错误"}
```

`code` 为字符串 `"0"` 或数字 `0` 都视为成功；其他值按失败处理。

## 4. 用浏览器复现

1. 退出校园网认证，打开无痕窗口。
2. 访问 `http://2.2.2.2/`，应跳转登录页。
3. F12 → Network → 勾选 Preserve log。
4. 输入账号密码登录。
5. 在请求列表里找到 `PortalJsonAction.do` 和 `quickauth.do`：
   - 右键 → Copy → Copy as cURL，可看到完整 URL。
   - 查看 Response，确认 `code`。
6. 把 `wlanacname`、`vlan`、`serverip`、`id`、`timestamp`、`uuid` 对照脚本日志。

## 5. 用 tcpdump 复现

Portal 是明文 HTTP，可在路由器上抓包：

```sh
opkg update && opkg install tcpdump
tcpdump -i [IFACE] -A -s 0 'host [PORTAL_IP] and port 6060'
```

登录一次，观察 `GET /PortalJsonAction.do` 和 `GET /quickauth.do` 的完整参数。注意：抓包会包含明文密码，不要上传或分享。

## 6. 判断 Portal 类型

在 `PortalJsonAction.do` 响应里找：

- `"authByRas":false`：明文 GET，本项目支持。
- `"authByRas":true`：RSA/加密流程，本项目不支持。
- 响应里出现 `rsa`、`publicKey`、`encrypt`、`sign` 等字段：通常需要加密/签名，需自行实现。

其他常见 Portal：

- **srun**：`srun_portal` 接口，参数常带 `callback`、`ac_id`、`enc_ver`，多数需要加密。
- **drcom**：`drcom` 登录接口，字段与 AuteWiFi 不同。
- **锐捷**：`eportal/portal/login`，常见 `sign`/`mac` 校验。

## 7. 安全说明

- Portal 使用 HTTP 明文，账号密码在同网段可被嗅探。
- 不要把抓包、日志、配置文件提交到公开仓库。
- 只在自己的账号和授权网络内测试。
