# 用 AI 工具一键部署（小白版）

> 适合第一次用 OpenWrt、不想手动敲命令的人。AI 负责执行和排错，账号、Portal 参数仍要你自己提供。

## 3 步搞定

1. 路由器开 SSH，准备好校园网账号和 Portal 参数。
2. 把下面的提示词整段发给能执行命令的 AI 工具。
3. 回答 6 个问题，AI 先 `--dry-run` 再安装，最后按“装完怎么验收”检查。

## 你需要准备

1. 路由器已联网、已开 SSH（OpenWrt 默认 `root@192.168.1.1`）。
2. 电脑能 `ssh root@[ROUTER_IP]` 登录。
3. 校园网账号：`[USERNAME]@[OPERATOR]` 和密码。
4. Portal 参数：`PORTAL`、`ACNAME`、`VLAN`；不知道就先按 [protocol.md](protocol.md) 抓一次。

## 选一个能执行命令的 AI 工具

- DeepSeek Harness（DSH）
- Claude Code
- Codex CLI
- Cursor 的 Terminal / Agent
- 其他能读终端输出、执行 `ssh` 的本地 Agent

纯聊天网页（不能执行命令）只能给你命令，不能“一键”；把下面的提示词给它，它会一步一步告诉你复制什么。

## 复制这段提示词

```text
你是我的 OpenWrt 部署助手。目标：把
https://github.com/XxSinglexX/aute-wifi-openwrt-autologin
部署到我的路由器，并完成一次校园网 Portal 认证。

开始前先问我 6 个信息，缺一不可：
1. 路由器 SSH 地址（例如 root@192.168.1.1）
2. 路由器 root 密码
3. PORTAL 地址（只填 http://IP:端口，不要带 /portal.do）
4. 校园网账号（含 @运营商后缀）
5. 校园网密码
6. ACNAME 和 VLAN（不知道就说“不知道”，教我从浏览器 F12 抓）

拿到信息后，按顺序执行；每条命令先说明用途，再执行：
1. ssh 登录，确认 `uname -a`、`cat /etc/openwrt_release`。
2. 检查 `wget` 或 `curl`、`/etc/config` 是否存在、`df -h` 空间。
3. 克隆仓库到 `/tmp/aute-wifi-openwrt-autologin`；没有 git 就用 scp 上传。
4. 进入仓库目录，复制 `files/campus-login.conf.example` 为 `files/campus-login.conf`，写入我给的参数，权限 600。
5. 先运行 `sh install.sh --dry-run`，把完整输出给我看。
6. 我确认后运行 `sh install.sh`。
7. 运行 `sh /etc/campus-login.sh --debug`，把最后 30 行日志给我。
8. 用 `ping -c 3 223.5.5.5` 和 `nslookup baidu.com` 验证；再 `tail -n 30 /var/log/campus-login.log`。
9. 失败时不要重启、不要重刷固件；收集 `logread | grep campus-login`、`cat /var/log/campus-login.log`，告诉我最可能的原因和下一步。

限制：
- 不要编造 PORTAL、ACNAME、VLAN；不知道就停下来问我，或教我抓包。
- 不要改 LAN IP、不要改防火墙默认策略、不要执行 `rm -rf`。
- 密码只写入 `/etc/campus-login.conf`，不要在聊天里回显。
- 安装成功后删除 `/tmp` 仓库里的 `files/campus-login.conf`，避免密码留在临时目录。
- 每次改文件前先备份；最后列出改了哪些文件。
- 我确认前不要执行安装命令。
```

## AI 会做什么

1. 登录路由器，检查型号、固件和依赖。
2. 下载仓库，生成 `/etc/campus-login.conf`。
3. 先 `--dry-run` 给你看，再安装。
4. 写 cron、hotplug、`/etc/sysupgrade.conf`。
5. 跑一次认证，验证 `ping` 和 DNS。
6. 失败时收集日志，不反复重试。

## 装完怎么验收

```sh
sh /etc/campus-login.sh --debug
tail -n 30 /var/log/campus-login.log
ping -c 3 223.5.5.5
nslookup baidu.com
```

日志出现 `认证成功` 或 `当前已在线`，并且 `ping` 通，就完成了。

## 安全提醒

- 云端 AI 可能把对话上传；密码敏感时用本地 DSH/本地模型，或让 AI 只写占位符，最后自己 `vi /etc/campus-login.conf` 填密码。
- 不要把 `campus-login.conf`、日志、抓包提交到 Git。
- 学校禁止路由器共享或 Portal 自动登录时，不要用。
