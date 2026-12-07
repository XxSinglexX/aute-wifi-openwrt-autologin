#!/bin/sh
# ============================================================
# AuteWiFi（安冉云 / 大学掌）校园网 Portal 自动认证脚本
# 适用：OpenWrt / ImmortalWrt 23.05+，BusyBox ash
#
# 用法：
#   /etc/campus-login.sh            自动检测，未认证则登录
#   /etc/campus-login.sh --force    跳过在线检测，强制重新认证
#   /etc/campus-login.sh --debug    输出调试日志
#
# 配置文件：/etc/campus-login.conf
# 退出码：
#   0 已在线 / 认证成功
#   1 接口没有 IPv4 地址
#   2 Portal 返回认证失败
#   3 网络错误 / Portal 不可达
#   4 配置缺失
# ============================================================

umask 077

CONF="/etc/campus-login.conf"
[ -f "$CONF" ] && . "$CONF"

# ---------- 可调参数（也可写在配置文件里） ----------
PORTAL="${PORTAL:-}"
USERID="${USERID:-}"
PASSWD="${PASSWD:-}"
ACNAME="${ACNAME:-}"
VLAN="${VLAN:-0}"
IFACE="${IFACE:-campus}"
CHECK_URL="${CHECK_URL:-http://2.2.2.2/}"
UA="${UA:-Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36}"
LOG="${LOG:-/var/log/campus-login.log}"
LOCK_DIR="${LOCK_DIR:-/var/run/campus-login.lock}"
HTTP_TIMEOUT="${HTTP_TIMEOUT:-8}"
FORCE="${FORCE:-0}"
DEBUG="${DEBUG:-0}"
HOSTNAME="${HOSTNAME:-$(cat /proc/sys/kernel/hostname 2>/dev/null || hostname 2>/dev/null || echo openwrt)}"

# 命令行参数
for arg in "$@"; do
  case "$arg" in
    -f|--force) FORCE=1 ;;
    -d|--debug) DEBUG=1 ;;
    -h|--help)
      sed -n '2,20p' "$0" 2>/dev/null
      exit 0
      ;;
  esac
done

# 日志目录不可写时退回 /tmp
LOG_DIR=$(dirname "$LOG")
if [ ! -d "$LOG_DIR" ] || [ ! -w "$LOG_DIR" ]; then
  LOG="/tmp/campus-login.log"
fi

# ---------- 日志 ----------
log() {
  level=$1
  shift
  msg=$*
  line="$(date '+%Y-%m-%d %H:%M:%S') [$level] $msg"
  if [ "$DEBUG" = "1" ]; then
    printf '%s\n' "$line" >&2
  fi
  printf '%s\n' "$line" >> "$LOG" 2>/dev/null
  logger -t campus-login "$level $msg" 2>/dev/null
}

truncate_log() {
  [ -f "$LOG" ] || return 0
  size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
  if [ -n "$size" ] && [ "$size" -gt 262144 ]; then
    tail -c 131072 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
  fi
}

# ---------- 单实例锁 ----------
acquire_lock() {
  if mkdir "$LOCK_DIR" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCK_DIR/pid"
    return 0
  fi
  oldpid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
  if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
    log WARN "已有实例在运行（pid $oldpid），本次退出"
    return 1
  fi
  rm -rf "$LOCK_DIR"
  if mkdir "$LOCK_DIR" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCK_DIR/pid"
    return 0
  fi
  return 1
}

release_lock() {
  rm -rf "$LOCK_DIR" 2>/dev/null
}

# ---------- 工具函数 ----------
urlencode() {
  printf '%s' "$1" | sed \
    -e 's/%/%25/g' \
    -e 's/ /%20/g' \
    -e 's/+/%2B/g' \
    -e 's/@/%40/g' \
    -e 's/#/%23/g' \
    -e 's/&/%26/g' \
    -e 's/?/%3F/g' \
    -e 's/=/%3D/g' \
    -e 's|/|%2F|g' \
    -e 's/:/%3A/g'
}

http_get() {
  url=$1
  timeout=${2:-$HTTP_TIMEOUT}
  if command -v wget >/dev/null 2>&1; then
    wget -q -O - -T "$timeout" -U "$UA" "$url" 2>/dev/null
    return $?
  fi
  if command -v curl >/dev/null 2>&1; then
    curl -fsS --max-time "$timeout" -A "$UA" "$url" 2>/dev/null
    return $?
  fi
  return 127
}

get_ip() {
  ip=""
  if command -v ip >/dev/null 2>&1; then
    ip=$(ip -4 addr show dev "$IFACE" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -n 1)
  fi
  if [ -z "$ip" ] && command -v ifconfig >/dev/null 2>&1; then
    ip=$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -n 1)
    if [ -z "$ip" ]; then
      ip=$(ifconfig "$IFACE" 2>/dev/null | awk '/inet /{print $2}' | sed 's/addr://' | head -n 1)
    fi
  fi
  printf '%s' "$ip"
}

get_mac() {
  mac=""
  if command -v ip >/dev/null 2>&1; then
    mac=$(ip link show dev "$IFACE" 2>/dev/null | awk '/link\/ether/{print $2; exit}')
  fi
  if [ -z "$mac" ] && command -v ifconfig >/dev/null 2>&1; then
    mac=$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*HWaddr \([0-9A-Fa-f:]*\).*/\1/p' | head -n 1)
  fi
  printf '%s' "$(printf '%s' "$mac" | tr 'A-F' 'a-f')"
}

json_str() {
  # $1=JSON  $2=字段名  $3=可选：限定对象名
  json=$1
  key=$2
  scope=${3:-}
  if [ -n "$scope" ]; then
    block=$(printf '%s' "$json" | sed -n "s/.*\"$scope\"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p" | head -n 1)
    [ -n "$block" ] && json=$block
  fi
  value=$(printf '%s' "$json" | sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1)
  if [ -z "$value" ]; then
    value=$(printf '%s' "$json" | sed -n "s/.*\"$key\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1)
  fi
  printf '%s' "$value"
}

check_online() {
  body=$(http_get "$CHECK_URL" 6)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    return 2
  fi
  case "$body" in
    *portal.do*|*PortalJsonAction*|*quickauth*) return 1 ;;
    *) return 0 ;;
  esac
}

mask_user() {
  case "$USERID" in
    *@*)
      u=${USERID%%@*}
      d=${USERID#*@}
      if [ ${#u} -gt 2 ]; then
        u=$(printf '%s' "$u" | cut -c1-2)
      fi
      printf '%s***@%s' "$u" "$d"
      ;;
    *)
      printf '%s***' "$(printf '%s' "$USERID" | cut -c1-2)"
      ;;
  esac
}

# ---------- 主流程 ----------
truncate_log

if ! acquire_lock; then
  exit 0
fi
trap 'release_lock' EXIT INT TERM

if [ -z "$PORTAL" ] || [ -z "$USERID" ] || [ -z "$PASSWD" ]; then
  log ERROR "配置不完整：请编辑 $CONF，至少填写 PORTAL、USERID、PASSWD"
  exit 4
fi

PORTAL=${PORTAL%/}

if [ -z "$ACNAME" ]; then
  log WARN "ACNAME 为空，Portal 可能拒绝认证"
fi

if [ "$FORCE" != "1" ]; then
  check_online
  online=$?
  if [ "$online" -eq 0 ]; then
    log INFO "当前已在线，无需认证"
    exit 0
  elif [ "$online" -eq 1 ]; then
    log INFO "检测到 Portal 劫持，开始认证"
  else
    log WARN "在线检测失败（$CHECK_URL），尝试直接认证"
  fi
fi

IP=$(get_ip)
if [ -z "$IP" ]; then
  log ERROR "接口 $IFACE 没有 IPv4 地址，请检查 STA 是否已连接校园网"
  exit 1
fi

MAC=$(get_mac)
if [ -z "$MAC" ]; then
  log WARN "无法读取 $IFACE 的 MAC，使用 00:00:00:00:00:00"
  MAC="00:00:00:00:00:00"
fi

TS=$(date +%s)
HOST_ENC=$(urlencode "$HOSTNAME")
AC_ENC=$(urlencode "$ACNAME")

log INFO "接口=$IFACE IP=$IP MAC=$MAC AC=$ACNAME VLAN=$VLAN"

portal_url="$PORTAL/PortalJsonAction.do?wlanuserip=$IP&wlanacname=$AC_ENC&mac=$MAC&vlan=$VLAN&hostname=$HOST_ENC&rand=$TS&url=&viewStatus=1"
[ "$DEBUG" = "1" ] && log DEBUG "PortalJsonAction: $portal_url"

portal_json=$(http_get "$portal_url" 8)
rc=$?
if [ "$rc" -ne 0 ] || [ -z "$portal_json" ]; then
  log ERROR "请求 PortalJsonAction.do 失败（rc=$rc），Portal 不可达或地址错误"
  exit 3
fi

# 压掉换行，兼容格式化过的 JSON
portal_json=$(printf '%s' "$portal_json" | tr -d '\n\r')

timestamp=$(json_str "$portal_json" "timestamp" "portalconfig")
uuid=$(json_str "$portal_json" "uuid" "portalconfig")
pageid=$(json_str "$portal_json" "id" "portalconfig")
serverip=$(json_str "$portal_json" "serverip" "serverForm")
portal_mac=$(json_str "$portal_json" "mac" "portalForm")

[ -z "$timestamp" ] && timestamp="$TS"
[ -z "$pageid" ] && pageid="1"
[ -z "$serverip" ] && serverip="$ACNAME"
[ -n "$portal_mac" ] && MAC="$portal_mac"

if [ -z "$uuid" ]; then
  log WARN "Portal 响应缺少 uuid，继续尝试认证"
fi

log INFO "Portal 参数：timestamp=$timestamp pageid=$pageid serverip=$serverip"

auth_url="$PORTAL/quickauth.do?userid=$(urlencode "$USERID")&passwd=$(urlencode "$PASSWD")&wlanuserip=$IP&wlanacname=$AC_ENC&wlanacIp=$(urlencode "$serverip")&vlan=$VLAN&mac=$MAC&portalpageid=$(urlencode "$pageid")&timestamp=$(urlencode "$timestamp")&uuid=$(urlencode "$uuid")&hostname=$HOST_ENC"
if [ "$DEBUG" = "1" ]; then
  log DEBUG "quickauth: $(printf '%s' "$auth_url" | sed 's/passwd=[^&]*/passwd=***/')"
fi

auth_resp=$(http_get "$auth_url" 10)
rc=$?
if [ "$rc" -ne 0 ] || [ -z "$auth_resp" ]; then
  log ERROR "请求 quickauth.do 失败（rc=$rc）"
  exit 3
fi

auth_resp=$(printf '%s' "$auth_resp" | tr -d '\n\r')

code=$(printf '%s' "$auth_resp" | sed -n 's/.*"code"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
if [ -z "$code" ]; then
  code=$(printf '%s' "$auth_resp" | sed -n 's/.*"code"[[:space:]]*:[[:space:]]*\([0-9-][0-9-]*\).*/\1/p' | head -n 1)
fi

if [ "$code" = "0" ]; then
  log INFO "认证成功，账号 $(mask_user)"
  sleep 2
  if [ "$FORCE" != "1" ]; then
    check_online
    if [ "$?" -eq 1 ]; then
      log WARN "认证返回成功，但检测仍被 Portal 劫持；可能账号已在其他设备登录或并发数已满"
    fi
  fi
  exit 0
fi

msg=$(json_str "$auth_resp" "message")
[ -z "$msg" ] && msg=$(json_str "$auth_resp" "msg")
log ERROR "认证失败：code=${code:-unknown} message=${msg:-无}"
[ "$DEBUG" = "1" ] && log DEBUG "响应：$(printf '%s' "$auth_resp" | cut -c1-500)"
exit 2
