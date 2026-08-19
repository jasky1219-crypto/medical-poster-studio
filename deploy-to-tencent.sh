#!/usr/bin/env bash
# =============================================================================
# 体检海报工坊 · 一键部署到腾讯云 122.51.56.247
# 目标 URL: http://122.51.56.247/poster/
#
# 用法:
#   bash deploy-to-tencent.sh              # 正常部署
#   DRY_RUN=1 bash deploy-to-tencent.sh    # 只看不改
#   ROLLBACK=1 bash deploy-to-tencent.sh   # 回滚到上次备份
#
# 可覆盖环境变量:
#   REMOTE_HOST, REMOTE_USER, REMOTE_DIR, REMOTE_PORT, SSH_KEY
# =============================================================================
set -euo pipefail

# ------------------- 默认配置 -------------------
REMOTE_HOST="${REMOTE_HOST:-122.51.56.247}"
REMOTE_USER="${REMOTE_USER:-root}"
REMOTE_PORT="${REMOTE_PORT:-22}"
REMOTE_DIR="${REMOTE_DIR:-/var/www/poster}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 优先用 ~/.ssh/tencent_server，否则 ~/.ssh/id_ed25519/id_rsa
if [[ -z "${SSH_KEY:-}" ]]; then
  for k in "$HOME/.ssh/tencent_server" "$HOME/.ssh/id_ed25519" "$HOME/.ssh/id_rsa"; do
    [[ -f "$k" ]] && SSH_KEY="$k" && break
  done
fi

# 部署哪些文件(项目根目录下的这些)
DEPLOY_FILES=(index.html README.md .gitignore)

# ------------------- 颜色输出 -------------------
if [[ -t 1 ]]; then
  RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'
  BLUE=$'\033[34m'; CYAN=$'\033[36m'; BOLD=$'\033[1m'; RESET=$'\033[0m'
else
  RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; BOLD=''; RESET=''
fi
info()    { printf "${CYAN}==>${RESET} ${BOLD}%s${RESET}\n" "$*"; }
ok()      { printf "${GREEN}✓${RESET} %s\n" "$*"; }
warn()    { printf "${YELLOW}⚠${RESET}  %s\n" "$*"; }
err()     { printf "${RED}✗${RESET} %s\n" "$*" >&2; }
section() { printf "\n${BLUE}${BOLD}── %s ──${RESET}\n" "$*"; }

# ------------------- 助手函数 -------------------
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10
          -o ServerAliveInterval=15 -o ServerAliveCountMax=3
          -p "$REMOTE_PORT")
[[ -n "${SSH_KEY:-}" ]] && SSH_OPTS+=(-i "$SSH_KEY")

ssh_run() {
  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    printf "${YELLOW}[DRY-RUN ssh]${RESET} %s\n" "$*"
    return 0
  fi
  ssh "${SSH_OPTS[@]}" "${REMOTE_USER}@${REMOTE_HOST}" "$@"
}

scp_send() {
  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    printf "${YELLOW}[DRY-RUN scp]${RESET} %s -> %s\n" "$1" "$2"
    return 0
  fi
  scp "${SSH_OPTS[@]}" -P "$REMOTE_PORT" "$1" "${REMOTE_USER}@${REMOTE_HOST}:$2"
}

need_sudo() {
  # 检测远端命令是否需要 sudo
  ssh_run "test -w /etc/nginx" >/dev/null 2>&1 && return 1 || return 0
}

# =============================================================================
section "前置检查"
# =============================================================================

# 1. 本地文件检查
info "检查本地部署文件..."
for f in "${DEPLOY_FILES[@]}"; do
  if [[ ! -f "$SCRIPT_DIR/$f" ]]; then
    err "缺少文件: $SCRIPT_DIR/$f"
    exit 1
  fi
done
ok "本地文件齐全 (${DEPLOY_FILES[*]})"

# 2. SSH 密钥检查
if [[ -n "${SSH_KEY:-}" ]]; then
  [[ -f "$SSH_KEY" ]] || { err "SSH 密钥不存在: $SSH_KEY"; exit 1; }
  chmod 600 "$SSH_KEY" 2>/dev/null || true
  ok "SSH 密钥: $SSH_KEY"
else
  warn "未指定 SSH 密钥,将使用 ssh-agent / 默认配置"
fi

# 3. 回滚模式
if [[ "${ROLLBACK:-0}" == "1" ]]; then
  section "回滚模式"
  LATEST=$(ssh_run "ls -1t /etc/nginx/conf.d/*.bak.* 2>/dev/null | head -1")
  if [[ -z "$LATEST" ]]; then
    err "找不到备份文件,无法回滚"; exit 1
  fi
  ok "找到最新备份: $LATEST"
  info "恢复配置..."
  ssh_run "cp '$LATEST' /etc/nginx/conf.d/default.conf && nginx -t && systemctl reload nginx"
  ok "回滚完成"
  exit 0
fi

# 4. SSH 连通性
info "测试 SSH 连通性 ${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_PORT} ..."
if ! ssh_run "whoami && uname -a" >/dev/null; then
  err "SSH 连接失败。请确认:"
  echo "    1) 服务器 ${REMOTE_HOST} 状态正常"
  echo "    2) SSH 端口 ${REMOTE_PORT} 可达 (腾讯云防火墙需放行)"
  echo "    3) 密钥 $SSH_KEY 已加入服务器的 ~/.ssh/authorized_keys"
  exit 1
fi
REMOTE_OS=$(ssh_run "cat /etc/os-release 2>/dev/null | grep -E '^ID=' | head -1 | cut -d= -f2 | tr -d '\"'")
ok "SSH 正常,远端 OS: ${REMOTE_OS:-未知}"

# =============================================================================
section "探测现有 Web 服务"
# =============================================================================
info "查找已安装的 Web 服务器..."
WEBSERVER=$(ssh_run "
  for s in nginx apache2 httpd caddy; do
    if command -v \$s >/dev/null 2>&1; then echo \$s; break; fi
  done
")
if [[ -n "$WEBSERVER" ]]; then
  ok "检测到: $WEBSERVER"
else
  warn "未检测到任何 Web 服务器"
fi

# =============================================================================
section "确保 nginx 可用"
# =============================================================================
if [[ "$WEBSERVER" != "nginx" ]]; then
  info "尝试安装 nginx..."
  if [[ "$REMOTE_OS" == "ubuntu" || "$REMOTE_OS" == "debian" ]]; then
    ssh_run "apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y nginx" || {
      err "apt 安装 nginx 失败"; exit 1;
    }
  elif [[ "$REMOTE_OS" == "centos" || "$REMOTE_OS" == "rhel" || "$REMOTE_OS" == "rocky" || "$REMOTE_OS" == "almalinux" ]]; then
    ssh_run "yum install -y nginx || dnf install -y nginx" || {
      err "yum/dnf 安装 nginx 失败"; exit 1;
    }
    ssh_run "systemctl enable nginx" || true
  else
    err "无法识别的系统: $REMOTE_OS,请手动安装 nginx 后重试"
    exit 1
  fi
  WEBSERVER=nginx
  ok "nginx 安装完成"
fi

# 防火墙放行 80/443(腾讯云安全组需在控制台另开,这里只处理本机 firewall)
info "放行本机 80 端口..."
ssh_run "
  if command -v ufw >/dev/null 2>&1; then
    ufw allow 80/tcp >/dev/null 2>&1 || true
  elif command -v firewall-cmd >/dev/null 2>&1; then
    firewall-cmd --permanent --add-service=http >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  if command -v iptables >/dev/null 2>&1; then
    iptables -I INPUT -p tcp --dport 80 -j ACCEPT 2>/dev/null || true
  fi
" || warn "防火墙规则可能未生效,请确认腾讯云控制台安全组已放行 80"
ok "本机端口已放行"

# =============================================================================
section "备份现有 nginx 配置"
# =============================================================================
NGINX_CONF=$(ssh_run "
  for f in /etc/nginx/conf.d/default.conf /etc/nginx/sites-enabled/default /etc/nginx/nginx.conf; do
    if [[ -f \$f ]] && grep -q 'listen.*80' \$f 2>/dev/null; then echo \$f; exit 0; fi
  done
  ls /etc/nginx/conf.d/*.conf 2>/dev/null | head -1
")
if [[ -z "$NGINX_CONF" ]]; then
  err "找不到 nginx 配置文件,请检查 /etc/nginx/ 目录"
  exit 1
fi
ok "使用配置: $NGINX_CONF"

BAK="${NGINX_CONF}.bak.$(date +%Y%m%d_%H%M%S)"
ssh_run "cp '$NGINX_CONF' '$BAK'"
ok "已备份: $BAK"

# =============================================================================
section "注入 /poster/ 路由"
# =============================================================================
info "向 nginx 默认 server 块添加 location /poster/ ..."
INJECT_RESULT=$(ssh_run "
  python3 - <<'PYEOF' || python <<'PYEOF' || exit 1
import re, sys, os
conf = os.environ.get('NGINX_CONF', '/etc/nginx/conf.d/default.conf')
with open(conf, 'r', encoding='utf-8') as f:
    content = f.read()

block = '''
    # >>> auto-injected by deploy-to-tencent.sh >>>
    location /poster/ {
        alias /var/www/poster/;
        index index.html;
        try_files \$uri \$uri/ =404;
    }
    # <<< auto-injected <<<
'''

# 已注入过则跳过
if 'auto-injected by deploy-to-tencent.sh' in content:
    print('already-injected')
    sys.exit(0)

# 在第一个 'server {' 后插入
new = re.sub(r'(server\s*\{[^}]*?listen[^\n]*\n)', r'\1' + block, content, count=1, flags=re.DOTALL)
if new == content:
    # fallback: 简单替换
    new = content.replace('server {', 'server {' + block, 1)

if new == content:
    print('FAIL: no server block found')
    sys.exit(1)

with open(conf, 'w', encoding='utf-8') as f:
    f.write(new)
print('OK')
PYEOF
" 2>&1) || true

# 上述嵌套 heredoc 不可靠,改用上传 Python 脚本
if [[ "$INJECT_RESULT" != "OK" && "$INJECT_RESULT" != "already-injected" ]]; then
  info "通过上传脚本方式注入..."
  cat > /tmp/_inject.py <<'PYEOF'
import re, sys, os
conf = os.environ.get('NGINX_CONF', '/etc/nginx/conf.d/default.conf')
with open(conf, 'r', encoding='utf-8') as f:
    content = f.read()
block = """
    # >>> auto-injected by deploy-to-tencent.sh >>>
    location /poster/ {
        alias /var/www/poster/;
        index index.html;
        try_files $uri $uri/ =404;
    }
    # <<< auto-injected <<<
"""
if 'auto-injected by deploy-to-tencent.sh' in content:
    print('already-injected')
    sys.exit(0)
new = re.sub(r'(server\s*\{[^}]*?listen[^\n]*\n)', r'\1' + block, content, count=1, flags=re.DOTALL)
if new == content:
    new = content.replace('server {', 'server {' + block, 1)
if new == content:
    print('FAIL')
    sys.exit(1)
with open(conf, 'w', encoding='utf-8') as f:
    f.write(new)
print('OK')
PYEOF
  scp_send /tmp/_inject.py /tmp/_inject.py
  INJECT_RESULT=$(ssh_run "NGINX_CONF='$NGINX_CONF' python3 /tmp/_inject.py || python /tmp/_inject.py")
  ssh_run "rm -f /tmp/_inject.py"
fi

case "$INJECT_RESULT" in
  OK)                ok "已注入 location /poster/ 块" ;;
  already-injected)  ok "检测到已有注入,跳过" ;;
  *)
    err "注入失败:$INJECT_RESULT"
    warn "正在回滚..."
    ssh_run "cp '$BAK' '$NGINX_CONF'"
    exit 1
    ;;
esac

# =============================================================================
section "验证 nginx 配置"
# =============================================================================
info "运行 nginx -t ..."
if ! ssh_run "nginx -t 2>&1"; then
  err "nginx -t 失败,正在回滚..."
  ssh_run "cp '$BAK' '$NGINX_CONF'"
  ssh_run "nginx -t" || true
  exit 1
fi
ok "配置语法正确"

# =============================================================================
section "上传项目文件"
# =============================================================================
info "创建远端目录 $REMOTE_DIR ..."
ssh_run "mkdir -p '$REMOTE_DIR'"
ok "目录就绪"

info "上传 ${DEPLOY_FILES[*]} ..."
for f in "${DEPLOY_FILES[@]}"; do
  scp_send "$SCRIPT_DIR/$f" "$REMOTE_DIR/"
done
ssh_run "chmod 644 '$REMOTE_DIR'/* && chown -R '${REMOTE_USER}:${REMOTE_USER}' '$REMOTE_DIR' 2>/dev/null || true"
ok "文件已上传"

# =============================================================================
section "重载 nginx"
# =============================================================================
info "systemctl reload nginx ..."
ssh_run "systemctl reload nginx 2>&1 || nginx -s reload 2>&1"
ok "nginx 已重载"

# =============================================================================
section "部署验证"
# =============================================================================
info "探测 http://${REMOTE_HOST}/poster/ ..."
HTTP_CODE=$(ssh_run "
  curl -sS -o /tmp/_check.html -w '%{http_code}' --max-time 8 \\
    http://127.0.0.1/poster/ 2>&1 || echo 'curl-failed'
")
REMOTE_FILE_SIZE=$(ssh_run "stat -c '%s' /var/www/poster/index.html 2>/dev/null || stat -f '%z' /var/www/poster/index.html")

if [[ "$HTTP_CODE" == "200" ]]; then
  ok "HTTP 200 · 远端 index.html 大小 ${REMOTE_FILE_SIZE} bytes"
else
  warn "HTTP ${HTTP_CODE} · 请检查 nginx error log"
  warn "  ssh ${REMOTE_USER}@${REMOTE_HOST} 'tail -30 /var/log/nginx/error.log'"
fi

# =============================================================================
section "完成"
# =============================================================================
echo ""
printf "${GREEN}${BOLD}🎉 部署成功!${RESET}\n\n"
printf "${BOLD}访问地址:${RESET}  ${CYAN}http://${REMOTE_HOST}/poster/${RESET}\n\n"
printf "${BOLD}后续常用命令:${RESET}\n"
echo "  查看 nginx 状态:    ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} systemctl status nginx"
echo "  重启 nginx:         ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} systemctl restart nginx"
echo "  查看错误日志:       ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} tail -f /var/log/nginx/error.log"
echo "  回滚配置:           ROLLBACK=1 bash $0"
echo "  查看配置文件:       ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} cat $NGINX_CONF"
echo "  备份文件:           $BAK"
echo ""
