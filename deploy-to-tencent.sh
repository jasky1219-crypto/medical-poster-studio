#!/usr/bin/env bash
# =============================================================================
# 体检海报工坊 · 一键部署到腾讯云 122.51.56.247
# 目标 URL: http://122.51.56.247/poster/
#
# 用法:
#   bash deploy-poster.sh              # 正常部署
#   DRY_RUN=1 bash deploy-poster.sh    # 只看不执行
#   ROLLBACK=1 bash deploy-poster.sh   # 回滚到上次备份
#
# 可覆盖环境变量:
#   REMOTE_HOST, REMOTE_USER, REMOTE_PORT, REMOTE_DIR, SSH_KEY, REPO
# =============================================================================
set -euo pipefail

# ------------------- 默认配置 -------------------
REMOTE_HOST="${REMOTE_HOST:-122.51.56.247}"
REMOTE_USER="${REMOTE_USER:-ubuntu}"
REMOTE_PORT="${REMOTE_PORT:-22}"
REMOTE_DIR="${REMOTE_DIR:-/var/www/poster}"
# 远端从 GitHub 拉取文件,可改成自己的仓库
REPO="${REPO:-jasky1219-crypto/medical-poster-studio}"
REPO_BRANCH="${REPO_BRANCH:-main}"
# 远端实际部署哪些文件(只 index.html 是必需的)
DEPLOY_FILES=(index.html)

# 优先用 ~/.ssh/tencent_server,其次 ~/.ssh/id_ed25519,最后 ~/.ssh/id_rsa
if [[ -z "${SSH_KEY:-}" ]]; then
  for k in "$HOME/.ssh/tencent_server" "$HOME/.ssh/id_ed25519" "$HOME/.ssh/id_rsa"; do
    [[ -f "$k" ]] && SSH_KEY="$k" && break
  done
fi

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

# 检查是否需要 sudo(非 root 用户)
check_sudo() {
  if [[ "$REMOTE_USER" == "root" ]]; then
    SUDO=""
    return 0
  fi
  if ssh_run "sudo -n true" >/dev/null 2>&1; then
    SUDO="sudo -n"
    ok "免密 sudo 可用 (用户: $REMOTE_USER)"
  else
    err "用户 ${REMOTE_USER} 无法免密执行 sudo。请先配置:"
    echo "    1) SSH 进服务器:  ssh -i $SSH_KEY ${REMOTE_USER}@${REMOTE_HOST}"
    echo "    2) 编辑 sudoers:  sudo visudo"
    echo "    3) 添加:          ${REMOTE_USER} ALL=(ALL) NOPASSWD:ALL"
    echo "    或者把当前用户加到 sudo 组:  sudo usermod -aG sudo $REMOTE_USER"
    exit 1
  fi
}

# 需要 sudo 包裹的命令
ssh_sudo() {
  ssh_run "$SUDO bash -c '$*'"
}

# =============================================================================
section "前置检查"
# =============================================================================

# 1. SSH 密钥
if [[ -n "${SSH_KEY:-}" ]]; then
  [[ -f "$SSH_KEY" ]] || { err "SSH 密钥不存在: $SSH_KEY"; exit 1; }
  chmod 600 "$SSH_KEY" 2>/dev/null || true
  ok "SSH 密钥: $SSH_KEY"
else
  warn "未指定 SSH 密钥,将使用 ssh-agent / 默认配置"
fi

# 2. 回滚模式
if [[ "${ROLLBACK:-0}" == "1" ]]; then
  section "回滚模式"
  LATEST=$(ssh_run "ls -1t /etc/nginx/conf.d/*.bak.* /etc/nginx/sites-enabled/*.bak.* 2>/dev/null | head -1")
  if [[ -z "$LATEST" ]]; then
    err "找不到备份文件,无法回滚"; exit 1
  fi
  ok "找到最新备份: $LATEST"
  info "恢复配置..."
  ssh_run "$SUDO cp '$LATEST' '${LATEST%.bak.*}' && $SUDO nginx -t && $SUDO systemctl reload nginx"
  ok "回滚完成"
  exit 0
fi

# 3. SSH 连通性
info "测试 SSH 连通性 ${REMOTE_USER}@${REMOTE_HOST}:${REMOTE_PORT} ..."
if ! ssh_run "whoami && uname -a" >/dev/null 2>&1; then
  err "SSH 连接失败。请确认:"
  echo "    1) 服务器 ${REMOTE_HOST} 状态正常"
  echo "    2) 腾讯云控制台 → 安全组 已放行 TCP ${REMOTE_PORT}"
  echo "    3) 密钥 $SSH_KEY 已加入服务器的 ~/.ssh/authorized_keys"
  exit 1
fi
REMOTE_OS=$(ssh_run "cat /etc/os-release 2>/dev/null | grep -E '^ID=' | head -1 | cut -d= -f2 | tr -d '\"'")
ok "SSH 正常,远端 OS: ${REMOTE_OS:-未知}"

# 4. sudo 检查
check_sudo

# =============================================================================
section "探测现有 Web 服务"
# =============================================================================
info "查找已安装的 Web 服务器..."
WEBSERVER=$(ssh_run "
  for s in nginx apache2 httpd caddy; do
    command -v \$s >/dev/null 2>&1 && { echo \$s; break; }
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
    ssh_run "$SUDO DEBIAN_FRONTEND=noninteractive apt-get update -y && $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y nginx" || {
      err "apt 安装 nginx 失败"; exit 1;
    }
  elif [[ "$REMOTE_OS" == "centos" || "$REMOTE_OS" == "rhel" || "$REMOTE_OS" == "rocky" || "$REMOTE_OS" == "almalinux" ]]; then
    ssh_run "$SUDO yum install -y nginx || $SUDO dnf install -y nginx" || {
      err "yum/dnf 安装 nginx 失败"; exit 1;
    }
    ssh_run "$SUDO systemctl enable nginx" || true
  else
    err "无法识别的系统: $REMOTE_OS,请手动安装 nginx 后重试"
    exit 1
  fi
  WEBSERVER=nginx
  ok "nginx 安装完成"
else
  info "nginx 已存在,跳过安装"
fi

# 防火墙放行 80
info "放行本机 80 端口..."
ssh_run "
  if command -v ufw >/dev/null 2>&1; then
    $SUDO ufw allow 80/tcp >/dev/null 2>&1 || true
  elif command -v firewall-cmd >/dev/null 2>&1; then
    $SUDO firewall-cmd --permanent --add-service=http >/dev/null 2>&1 || true
    $SUDO firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  if command -v iptables >/dev/null 2>&1; then
    $SUDO iptables -I INPUT -p tcp --dport 80 -j ACCEPT 2>/dev/null || true
  fi
" 2>/dev/null || true
ok "本机端口已放行(腾讯云控制台安全组需另行放行 80)"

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
ssh_run "$SUDO cp '$NGINX_CONF' '$BAK'"
ok "已备份: $BAK"

# =============================================================================
section "注入 /poster/ 路由"
# =============================================================================
info "上传注入脚本到远端..."
INJECT_SCRIPT='
import re, sys, os
CONF = "/etc/nginx/conf.d/default.conf"
for cand in ["/etc/nginx/conf.d/default.conf", "/etc/nginx/sites-enabled/default"]:
    if os.path.exists(cand) and re.search(r"listen[^;\n]*80", open(cand).read()):
        CONF = cand
        break
with open(CONF, "r", encoding="utf-8") as f:
    content = f.read()
if "auto-injected-poster" in content:
    print("already-injected")
    sys.exit(0)
block = """
    # >>> auto-injected-poster >>>
    location /poster/ {
        alias /var/www/poster/;
        index index.html;
        try_files $uri $uri/ =404;
    }
    # <<< auto-injected-poster <<<
"""
# 注入在第一个 server { 块的 listen 之后
new = re.sub(
    r"(server\s*\{[^}]*?listen[^\n]*\n)",
    lambda m: m.group(1) + block,
    content, count=1, flags=re.DOTALL
)
if new == content:
    # fallback: 简单替换第一个 server {
    new = content.replace("server {", "server {" + block, 1)
if new == content:
    print("FAIL: 找不到 server { 块")
    sys.exit(1)
with open(CONF, "w", encoding="utf-8") as f:
    f.write(new)
print("OK")
'

# 写入临时文件并上传
TMPFILE=$(mktemp /tmp/_poster_inject.XXXXXX.py)
trap "rm -f '$TMPFILE' /tmp/_poster_inject.*.py" EXIT
printf '%s\n' "$INJECT_SCRIPT" > "$TMPFILE"

# 用 scp 上传(用户是 ubuntu 时,可能需要 sudo 写 /tmp —— 直接 scp 到 ~/ 即可)
if [[ "${DRY_RUN:-0}" == "1" ]]; then
  printf "${YELLOW}[DRY-RUN scp]${RESET} %s -> %s\n" "$TMPFILE" "/tmp/_poster_inject.py"
  INJECT_RESULT="OK"
else
  scp "${SSH_OPTS[@]}" -P "$REMOTE_PORT" "$TMPFILE" "${REMOTE_USER}@${REMOTE_HOST}:/tmp/_poster_inject.py"
  INJECT_RESULT=$(ssh_run "$SUDO python3 /tmp/_poster_inject.py 2>&1 || $SUDO python /tmp/_poster_inject.py 2>&1")
  ssh_run "rm -f /tmp/_poster_inject.py"
fi

case "$INJECT_RESULT" in
  OK)                ok "已注入 location /poster/ 块" ;;
  already-injected)  ok "检测到已有注入,跳过" ;;
  *)
    err "注入失败:$INJECT_RESULT"
    warn "正在回滚..."
    ssh_run "$SUDO cp '$BAK' '$NGINX_CONF'"
    exit 1
    ;;
esac

# =============================================================================
section "验证 nginx 配置"
# =============================================================================
info "运行 nginx -t ..."
if ! ssh_run "$SUDO nginx -t 2>&1"; then
  err "nginx -t 失败,正在回滚..."
  ssh_run "$SUDO cp '$BAK' '$NGINX_CONF'"
  ssh_run "$SUDO nginx -t" || true
  exit 1
fi
ok "配置语法正确"

# =============================================================================
section "下载项目文件到服务器"
# =============================================================================
info "创建远端目录 $REMOTE_DIR ..."
ssh_run "$SUDO mkdir -p '$REMOTE_DIR'"
ssh_run "$SUDO chown -R ${REMOTE_USER}:${REMOTE_USER} '$REMOTE_DIR'"
ok "目录就绪"

info "从 GitHub 拉取 ${DEPLOY_FILES[*]} ..."
for f in "${DEPLOY_FILES[@]}"; do
  URL="https://raw.githubusercontent.com/${REPO}/${REPO_BRANCH}/${f}"
  info "  $f"
  if ! ssh_run "curl -fsSL -o '$REMOTE_DIR/$f' '$URL'"; then
    err "下载失败: $URL"
    exit 1
  fi
done
ssh_run "$SUDO chmod 644 '$REMOTE_DIR'/*"
ok "文件已就位"

# =============================================================================
section "重载 nginx"
# =============================================================================
info "systemctl reload nginx ..."
ssh_run "$SUDO systemctl reload nginx 2>&1 || $SUDO nginx -s reload 2>&1"
ok "nginx 已重载"

# =============================================================================
section "部署验证"
# =============================================================================
sleep 1
info "探测 http://127.0.0.1/poster/ ..."
HTTP_CODE=$(ssh_run "curl -sS -o /tmp/_check.html -w '%{http_code}' --max-time 8 http://127.0.0.1/poster/ 2>&1 || echo 'curl-failed'")
REMOTE_FILE_SIZE=$(ssh_run "stat -c '%s' '$REMOTE_DIR/index.html' 2>/dev/null || stat -f '%z' '$REMOTE_DIR/index.html'")

if [[ "$HTTP_CODE" == "200" ]]; then
  ok "HTTP 200 · 远端 index.html 大小 ${REMOTE_FILE_SIZE} bytes"
else
  warn "HTTP ${HTTP_CODE} · 请检查 nginx error log"
  warn "  ssh ${REMOTE_USER}@${REMOTE_HOST} 'sudo tail -30 /var/log/nginx/error.log'"
fi

# =============================================================================
section "完成"
# =============================================================================
echo ""
printf "${GREEN}${BOLD}🎉 部署成功!${RESET}\n\n"
printf "${BOLD}访问地址:${RESET}  ${CYAN}http://${REMOTE_HOST}/poster/${RESET}\n\n"
printf "${BOLD}后续常用命令:${RESET}\n"
echo "  查看 nginx 状态:    ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} 'sudo systemctl status nginx'"
echo "  重启 nginx:         ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} 'sudo systemctl restart nginx'"
echo "  查看错误日志:       ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} 'sudo tail -f /var/log/nginx/error.log'"
echo "  回滚配置:           ROLLBACK=1 bash $0"
echo "  查看配置文件:       ssh ${SSH_KEY:+-i $SSH_KEY }${REMOTE_USER}@${REMOTE_HOST} 'sudo cat $NGINX_CONF'"
echo "  备份文件:           $BAK"
echo ""
