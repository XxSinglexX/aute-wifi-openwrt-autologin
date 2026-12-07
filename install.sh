#!/bin/sh
# ============================================================
# AuteWiFi 校园网自动认证安装脚本
# 适用：OpenWrt / ImmortalWrt 23.05+
#
# 用法：
#   sh install.sh              安装并首次运行
#   sh install.sh --dry-run    只打印将执行的操作
#   sh install.sh --force      覆盖已有 /etc/campus-login.conf
# ============================================================

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC_SCRIPT="$SCRIPT_DIR/files/campus-login.sh"
SRC_HOTPLUG="$SCRIPT_DIR/files/95-campus-login"
SRC_CONF_EXAMPLE="$SCRIPT_DIR/files/campus-login.conf.example"
SRC_CONF_LOCAL="$SCRIPT_DIR/files/campus-login.conf"

DST_SCRIPT="/etc/campus-login.sh"
DST_HOTPLUG="/etc/hotplug.d/iface/95-campus-login"
DST_CONF="/etc/campus-login.conf"
CRON_FILE="/etc/crontabs/root"
SYSUPGRADE="/etc/sysupgrade.conf"

DRY_RUN=0
FORCE=0
BACKUP_SUFFIX=".bak.$(date +%Y%m%d%H%M%S).$$"

usage() {
  cat <<'EOF'
AuteWiFi 校园网自动认证安装脚本

用法：
  sh install.sh              安装并首次运行
  sh install.sh --dry-run    只打印将执行的操作，不写文件
  sh install.sh --force      覆盖已有 /etc/campus-login.conf
  sh install.sh --help       显示本帮助
EOF
}

say() {
  printf '%s\n' "$*"
}

die() {
  printf '错误：%s\n' "$*" >&2
  printf '备份后缀：%s；如需回滚，可使用同目录下的 *.bak.* 文件。\n' "$BACKUP_SUFFIX" >&2
  exit 1
}

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) printf '未知参数：%s\n' "$arg" >&2; usage; exit 1 ;;
  esac
done

[ -f "$SRC_SCRIPT" ] || die "缺少 $SRC_SCRIPT，请在仓库根目录运行"
[ -f "$SRC_HOTPLUG" ] || die "缺少 $SRC_HOTPLUG，请在仓库根目录运行"
[ -f "$SRC_CONF_EXAMPLE" ] || die "缺少 $SRC_CONF_EXAMPLE，请在仓库根目录运行"

if [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  die "请使用 root 运行：sh install.sh"
fi

if [ ! -f /etc/openwrt_release ] && [ ! -d /etc/config ]; then
  say "警告：未检测到 OpenWrt 的 /etc/openwrt_release 或 /etc/config，仍继续。"
fi

if ! command -v wget >/dev/null 2>&1 && ! command -v curl >/dev/null 2>&1; then
  die "需要 wget 或 curl，请先执行：opkg update && opkg install wget-ssl"
fi

backup_file() {
  src=$1
  [ -e "$src" ] || return 0
  dst="$src$BACKUP_SUFFIX"
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] 备份 $src -> $dst"
  else
    cp -p "$src" "$dst" || die "备份 $src 失败"
    say "已备份：$src -> $dst"
  fi
}

say "==> 备份已有文件"
backup_file "$DST_SCRIPT"
backup_file "$DST_HOTPLUG"
backup_file "$DST_CONF"
# crontab 备份放到 /root，避免 cron 把 root.bak.* 当成新的 crontab 加载
if [ -f "$CRON_FILE" ]; then
  CRON_BACKUP="/root/campus-login-crontab$BACKUP_SUFFIX"
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] 备份 $CRON_FILE -> $CRON_BACKUP"
  else
    cp -p "$CRON_FILE" "$CRON_BACKUP" || die "备份 $CRON_FILE 失败"
    say "已备份：$CRON_FILE -> $CRON_BACKUP"
  fi
fi
backup_file "$SYSUPGRADE"

say "==> 安装认证脚本"
run mkdir -p /etc/hotplug.d/iface
run cp "$SRC_SCRIPT" "$DST_SCRIPT"
run chmod 755 "$DST_SCRIPT"

say "==> 安装 hotplug 触发器"
run cp "$SRC_HOTPLUG" "$DST_HOTPLUG"
run chmod 755 "$DST_HOTPLUG"

say "==> 安装配置"
if [ -f "$DST_CONF" ] && [ "$FORCE" -eq 0 ]; then
  say "保留现有配置：$DST_CONF（使用 --force 可覆盖）"
else
  if [ -f "$SRC_CONF_LOCAL" ]; then
    CONF_SRC="$SRC_CONF_LOCAL"
  else
    CONF_SRC="$SRC_CONF_EXAMPLE"
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] 安装配置 $CONF_SRC -> $DST_CONF（权限 600）"
  else
    cp "$CONF_SRC" "$DST_CONF" || die "安装配置失败"
    chmod 600 "$DST_CONF"
    say "已安装配置：$DST_CONF"
  fi
fi

say "==> 写入 cron（每 2 分钟检查一次）"
if [ "$DRY_RUN" -eq 1 ]; then
  say "[dry-run] 从 $CRON_FILE 删除旧的 campus-login.sh 行并追加 */2 * * * *"
else
  mkdir -p /etc/crontabs
  touch "$CRON_FILE"
  CRON_TMP="$CRON_FILE.tmp.$$"
  grep -v 'campus-login.sh' "$CRON_FILE" > "$CRON_TMP" 2>/dev/null || true
  printf '%s\n' '*/2 * * * * /etc/campus-login.sh >/dev/null 2>&1' >> "$CRON_TMP"
  mv "$CRON_TMP" "$CRON_FILE" || die "写入 cron 失败"
  chmod 600 "$CRON_FILE"
  say "已写入 cron：*/2 * * * * /etc/campus-login.sh"
fi

if [ -x /etc/init.d/cron ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] /etc/init.d/cron enable && /etc/init.d/cron restart"
  else
    /etc/init.d/cron enable >/dev/null 2>&1 || true
    /etc/init.d/cron restart >/dev/null 2>&1 || true
    say "已重启 cron"
  fi
else
  say "警告：未找到 /etc/init.d/cron，请手动重启 cron"
fi

say "==> 写入 sysupgrade.conf（固件升级保留）"
if [ "$DRY_RUN" -eq 1 ]; then
  say "[dry-run] 向 $SYSUPGRADE 追加三个路径并去重"
else
  touch "$SYSUPGRADE"
  for p in "$DST_SCRIPT" "$DST_CONF" "$DST_HOTPLUG"; do
    grep -qxF "$p" "$SYSUPGRADE" 2>/dev/null || printf '%s\n' "$p" >> "$SYSUPGRADE"
  done
  say "已写入：$DST_SCRIPT、$DST_CONF、$DST_HOTPLUG"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  say "[dry-run] 首次运行 $DST_SCRIPT"
  say "dry-run 完成，未修改任何文件。"
  exit 0
fi

say ""
if grep -Eq '\[PORTAL_IP\]|\[USERNAME\]|\[PASSWORD\]|\[AC_NAME\]|\[VLAN_ID\]|\[OPERATOR\]' "$DST_CONF" 2>/dev/null; then
  say "配置仍是占位符，已跳过首次运行。"
  say "请编辑 $DST_CONF，然后执行：sh $DST_SCRIPT"
  exit 0
fi

say "==> 首次运行认证脚本"
sh "$DST_SCRIPT"
rc=$?
say "退出码：$rc"

if [ -f /var/log/campus-login.log ]; then
  say "----- 日志尾部 -----"
  tail -n 20 /var/log/campus-login.log
fi

case "$rc" in
  0) say "安装完成：当前已在线或认证成功。" ;;
  1) say "安装完成，但接口没有 IP：请检查 STA 是否连上校园网。" ;;
  2) say "安装完成，但认证失败：请检查账号、ACNAME、VLAN。" ;;
  3) say "安装完成，但 Portal 不可达：请检查 PORTAL 地址与网络。" ;;
  4) say "安装完成，但配置缺失：请编辑 $DST_CONF。" ;;
  *) say "安装完成，但首次运行返回未知状态。" ;;
esac

say ""
say "后续："
say "  tail -f /var/log/campus-login.log"
say "  sh /etc/campus-login.sh --force"
say "  sh uninstall.sh"
