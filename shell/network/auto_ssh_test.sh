#!/usr/bin/env bash

# ================= 配置区域 =================
TIMEOUT=${TIMEOUT:-3}

# 颜色
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NOCOL='\033[0m' # No Color

# 寻找 SSH 配置文件：顺序为 显式环境变量 → CLI 参数 → 常见位置
pick_ssh_config() {
  # 0) 显式环境变量覆盖
  if [ -n "$SSH_CONFIG_FILE" ] && [ -f "$SSH_CONFIG_FILE" ]; then
    echo "$SSH_CONFIG_FILE"; return 0
  fi
  # 1) 命令行第一个参数作为覆盖
  if [ -n "$1" ] && [ -f "$1" ]; then
    echo "$1"; return 0
  fi

  candidates=()

  # 2) Windows 用户目录（原生 & 转为类 Unix 路径）
  if [ -n "$USERPROFILE" ]; then
    up_raw="$USERPROFILE"
    if command -v cygpath >/dev/null 2>&1; then
      up_unix="$(cygpath -u "$USERPROFILE")"
    else
      # 粗略把 C:\Users\xx 变成 /c/Users/xx
      up_unix="$(echo "$USERPROFILE" | sed -E 's#\\#/#g; s#^([A-Za-z]):#/\L\1#')"
    fi
    candidates+=("$up_unix/.ssh/config")
    candidates+=("$up_raw/.ssh/config")

    # 3) WSL 下 Windows 家目录的挂载路径 (/mnt/c/Users/xx)
    if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
      drv="$(printf '%s' "$USERPROFILE" | cut -c1 | tr 'A-Z' 'a-z')"
      rest="$(printf '%s' "$USERPROFILE" | cut -c3- | sed 's#\\#/#g')"
      candidates+=("/mnt/$drv$rest/.ssh/config")
    fi
  fi

  # 4) 标准的 Unix 家目录
  if [ -n "$HOME" ]; then
    candidates+=("$HOME/.ssh/config")
  fi

  # 5) Git Bash 常见映射
  if [ -n "$USERNAME" ]; then
    candidates+=("/c/Users/$USERNAME/.ssh/config")
  fi

  for p in "${candidates[@]}"; do
    if [ -f "$p" ]; then
      echo "$p"; return 0
    fi
  done

  return 1
}

SSH_CONFIG_FILE="$(pick_ssh_config "$1")"
if [ -z "$SSH_CONFIG_FILE" ]; then
  echo -e "${RED}错误：${NOCOL}未找到 SSH 配置文件于常见位置。"
  echo "请至少确保以下路径之一存在（任选其一）："
  echo "  - \$USERPROFILE/.ssh/config"
  echo "  - \$HOME/.ssh/config"
  echo "  - /c/Users/<你的用户名>/.ssh/config"
  echo "  - 或通过环境变量 SSH_CONFIG_FILE / 脚本第一个参数显式指定"
  exit 1
fi

echo -e "使用的 SSH 配置文件：$SSH_CONFIG_FILE"

# =============== 提取 Host 别名 ===============
# 提取 “主机别名 + 注释”
# 规则：
# - 支持 Host 一行多个别名
# - 注释优先取 Host 行内 # 之后的内容；没有则取“紧挨着 Host 上方”的连续注释块
# - 跳过 * / !pattern / 含通配符的别名
mapfile -t PAIRS < <(awk '
  function trim(s){ sub(/^[ \t]+/,"",s); sub(/[ \t]+$/,"",s); return s }
  /^[ \t]*#/ {
    l=$0; sub(/^[ \t]*#[ \t]*/, "", l);
    pre = pre ? pre " | " l : l; next
  }
  /^[ \t]*$/ { pre=""; next }
  tolower($1)=="host" {
    c=""; i=index($0,"#"); if(i){ c=trim(substr($0,i+1)) }
    if(c=="") c=pre
    for (j=2;j<=NF;j++){
      if ($j ~ /^#/) break
      if ($j=="*" || $j ~ /^[!]/ || $j ~ /[*?]/) continue
      print $j "\t" c
    }
    pre=""
    next
  }
  { pre="" }
' "$SSH_CONFIG_FILE")

if [[ ${#PAIRS[@]} -eq 0 ]]; then
  echo -e "${YELLOW}警告：${NOCOL}未在 $SSH_CONFIG_FILE 中找到具体 Host 别名。"
  exit 0
fi

echo "共 ${#PAIRS[@]} 个主机，开始并发测试..."
echo "--------------------------------------------------------"

# 解析别名对应的最终 HostName（可能是 IP 或域名）
resolve_hostname() {
  local alias="$1"
  # -G 打印合并后的配置，不会真正连接；从中取 hostname 字段
  ssh -G -F "$SSH_CONFIG_FILE" "$alias" 2>/dev/null \
    | awk '/^hostname[[:space:]]+/ {print $2; exit}'
}

check_ssh() {
  local host="$1" comment="${2-}"
  # 取 HostName（可能为空，例如极老的 OpenSSH 不支持 -G）
  local hn
  hn="$(resolve_hostname "$host")"

  # 统一组合输出的后缀：先注释，再 HostName
  local suffix=""
  if [[ -n "$comment" ]]; then
    suffix+="  ${YELLOW}# $comment${NOCOL}"
  fi
  if [[ -n "$hn" ]]; then
    suffix+="  (${BLUE}$hn${NOCOL})"
  fi

  ssh -q -F "$SSH_CONFIG_FILE" \
      -o BatchMode=yes \
      -o ConnectTimeout="$TIMEOUT" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o GlobalKnownHostsFile=/dev/null \
      "$host" "exit" &>/dev/null

  if [ $? -eq 0 ]; then
    echo -e "[ ${GREEN}OK${NOCOL} ] $host$suffix"
  else
    echo -e "[${RED}FAIL${NOCOL}] $host$suffix"
  fi
}


for line in "${PAIRS[@]}"; do
  host="${line%%$'\t'*}"
  comment="${line#*$'\t'}"
  [[ "$comment" == "$host" ]] && comment=""   # 无注释时防止误带
  check_ssh "$host" "$comment" &
done

wait

echo "--------------------------------------------------------"
echo "所有自动化测试已完成。"
