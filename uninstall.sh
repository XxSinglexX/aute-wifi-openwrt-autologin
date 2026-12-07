#!/bin/sh
# ============================================================
# AuteWiFi 校园网自动认证卸载脚本
#
# 用法：
#   sh uninstall.sh            删除脚本与 hotplug，保留配置
#   sh uninstall.sh --purge    连同 /etc/campus-login.conf 一起删除
#   sh uninstall.sh --dry-run  只打印将执行的操作
# ============================================================

set -u

DST_SCRIPT="/etc/campus-login.sh"
DST_HOTPLUG="/etc/hotplug.d/iface/95-campus-login"
DST_CONF="/etc/campus-login.conf"
CRON_FILE="/etc/crontabs/root"
SYSUPGRADE="/etc/sysupgrade.conf"

DRY_RUN=0
PURGE=0

usage() {
  cat <<'EOF'
AuteWiFi 校园网自动认证卸载脚本

用法：
  sh uninstall.sh            删除脚本与 hotplug，保留配置
  sh uninstall.sh --purge    连同 /etc/campus-login.conf 一起删除
  sh uninstall.sh --dry-run  只打印将执行的操作
  sh uninstall.sh --help     显示本帮助
EOF
}

say() {
  printf '%s\n' "$*"
}

die() {
  printf '错误：%s\n' "$*" >&2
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
    --purge) PURGE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) printf '未知参数：%s\n' "$arg" >&2; usage; exit 1 ;;
  esac
done

if [ "$DRY_RUN" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  die "请使用 root 运行：sh uninstall.sh"
fi

say "==> 删除认证脚本与 hotplug"
if [ -e "$DST_SCRIPT" ]; then
  run rm -f "$DST_SCRIPT"
  say "已删除：$DST_SCRIPT"
else
  say "不存在：$DST_SCRIPT"
fi

if [ -e "$DST_HOTPLUG" ]; then
  run rm -f "$DST_HOTPLUG"
  say "已删除：$DST_HOTPLUG"
else
  say "不存在：$DST_HOTPLUG"
fi

say "==> 清理 cron"
if [ -f "$CRON_FILE" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] 从 $CRON_FILE 删除 campus-login.sh 行"
  else
    CRON_TMP="$CRON_FILE.tmp.$$"
    grep -v 'campus-login.sh' "$CRON_FILE" > "$CRON_TMP" 2>/dev/null || true
    mv "$CRON_TMP" "$CRON_FILE" || die "写入 cron 失败"
    chmod 600 "$CRON_FILE"
    say "已清理：$CRON_FILE"
  fi
else
  say "不存在：$CRON_FILE"
fi

say "==> 清理 sysupgrade.conf"
if [ -f "$SYSUPGRADE" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] 从 $SYSUPGRADE 删除三个 campus 路径"
  else
    SYS_TMP="$SYSUPGRADE.tmp.$$"
    grep -vxF -e "$DST_SCRIPT" -e "$DST_CONF" -e "$DST_HOTPLUG" "$SYSUPGRADE" > "$SYS_TMP" 2>/dev/null || true
    mv "$SYS_TMP" "$SYSUPGRADE" || die "写入 sysupgrade.conf 失败"
    say "已清理：$SYSUPGRADE"
  fi
else
  say "不存在：$SYSUPGRADE"
fi

say "==> 重启 cron"
if [ -x /etc/init.d/cron ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    say "[dry-run] /etc/init.d/cron restart"
  else
    /etc/init.d/cron restart >/dev/null 2>&1 || true
    say "已重启 cron"
  fi
else
  say "警告：未找到 /etc/init.d/cron"
fi

if [ "$PURGE" -eq 1 ]; then
  if [ -e "$DST_CONF" ]; then
    run rm -f "$DST_CONF"
    say "已删除配置：$DST_CONF"
  else
    say "不存在：$DST_CONF"
  fi
else
  say "保留配置：$DST_CONF（需要删除请加 --purge）"
fi

say ""
if [ "$DRY_RUN" -eq 1 ]; then
  say "dry-run 完成，未修改任何文件。"
else
  say "卸载完成。若仍看到认证日志，请确认没有其他 campus-login 副本。"
fi
