# 体检海报工坊 · 多模板版

一个单文件、纯前端、离线可用的体检/医疗场景海报设计工具。

## 特性

- 🎨 **8 套模板**：票据通知风 / 活动好礼风 / 信息详尽风 / 简约大图风 / 清新绿意风 / 现代卡片风 / 通用海报·AI 背景 / 自由版画布
- 🌐 **中英双语** UI
- 🤖 **AI 背景生成**：默认 OpenAI gpt-image-2，支持智谱 CogView、DeepSeek、Kimi、Qwen 等 OpenAI 兼容端点
- ✍️ **AI 文案 / 整版排版 / AI 生成模板 / 识图成模板**
- 🧰 **品牌套件**：LOGO + 主色 + 强调色 + 字体一键应用到全部模板
- 🧩 **自由版画布**：标题、文本、图片、二维码、图标、色块、折卡、分隔线自由摆放
- 📤 **导出**：PNG/JPG（2×/3×/4×）、PDF（带出血）、多页 PDF
- 💾 **本地存储**：自动保存到 `localStorage`，支持多草稿槽位 + JSON 文件备份
- 📷 **离线二维码生成器**：内置 Nayuki 公有领域算法

## 使用

直接用浏览器打开 `index.html` 即可，**无需服务器、无需联网**（除非使用 AI 功能）。

```bash
# macOS
open index.html

# 或启动一个本地服务器（可选）
python3 -m http.server 8000
# 然后访问 http://localhost:8000
```

## 技术栈

- 纯原生 HTML / CSS / JavaScript（无任何框架）
- 内联 `html2canvas 1.4.1`（用于导出图片）
- 内置 QR 码生成器（Nayuki 算法，版本 1–40）
- 内置 SVG 角色生成器（医生 / 护士 / 吉祥物）
- 字体：自托管 Noto Sans SC、Noto Serif SC、站酷系列；未部署时自动回退 CDN

## 自定义字体（可选）

如果需要本地托管字体（推荐，避免 CDN 依赖），在仓库根目录创建：

```
fonts/fonts.css
fonts/NotoSansSC-*.woff2
fonts/NotoSerifSC-*.woff2
```

然后在 `index.html` 内联字体加载脚本（约第 33-53 行）已经默认指向相对路径 `fonts/fonts.css`，无需修改。

## 数据隐私

- 所有内容（草稿、LOGO、二维码、配置）只保存在你**本地浏览器**的 `localStorage` 中
- AI 功能需要你提供 API Key，**也仅存于本地**，不会上传到任何服务器
- 整个项目可以完全离线运行（除 AI 调用）

## License

请根据你的使用场景自行添加开源协议（建议 MIT 或 Apache-2.0）。


## 部署到腾讯云

项目自带一键部署脚本 `deploy-to-tencent.sh`，适用于腾讯云轻量应用服务器 / CVM。

### 前置要求

- 服务器 IP：`122.51.56.247`
- 已在服务器 `~/.ssh/authorized_keys` 添加本机的 SSH 公钥
- 腾讯云控制台**安全组**已放行 TCP 80 / 22
- 本机有 SSH 密钥 `~/.ssh/tencent_server`（也可用其他密钥，通过环境变量 `SSH_KEY` 指定）

### 一键部署

```bash
cd repo
bash deploy-to-tencent.sh
```

脚本会自动完成：
1. 检测 SSH 连通性
2. 检测系统类型（Ubuntu/Debian/CentOS/RHEL）
3. 安装 nginx（如未安装）
4. 备份现有 nginx 配置
5. 向默认 server 块注入 `location /poster/`
6. 用 `nginx -t` 校验，失败自动回滚
7. SCP 推送 `index.html` / `README.md` / `.gitignore`
8. `systemctl reload nginx`
9. 用 `curl` 探测 `http://127.0.0.1/poster/`

### 高级用法

```bash
# 只看不改，预演整个流程
DRY_RUN=1 bash deploy-to-tencent.sh

# 部署后回滚到上一次备份
ROLLBACK=1 bash deploy-to-tencent.sh

# 自定义服务器 / 端口 / 用户
REMOTE_HOST=1.2.3.4 REMOTE_USER=ubuntu REMOTE_PORT=2222 \
  bash deploy-to-tencent.sh

# 使用非默认 SSH 密钥
SSH_KEY=~/.ssh/id_ed25519 bash deploy-to-tencent.sh
```

### 访问地址

部署成功后，浏览器打开：

```
http://122.51.56.247/poster/
```

### 手动部署（脚本失败时的备用方案）

如果自动脚本因环境差异失败，可手动操作：

```bash
# 1. SSH 登录服务器
ssh root@122.51.56.247

# 2. 安装 nginx（按系统）
apt update && apt install -y nginx         # Ubuntu/Debian
yum install -y nginx                       # CentOS

# 3. 创建站点目录
mkdir -p /var/www/poster

# 4. 退出服务器，回到本地
exit

# 5. SCP 上传文件
scp index.html README.md .gitignore root@122.51.56.247:/var/www/poster/

# 6. 编辑 nginx 配置（路径因发行版而异）
ssh root@122.51.56.247
vim /etc/nginx/conf.d/default.conf   # 或 /etc/nginx/sites-enabled/default

# 7. 在已有 server { } 块中添加:
location /poster/ {
    alias /var/www/poster/;
    index index.html;
    try_files $uri $uri/ =404;
}

# 8. 校验并重载
nginx -t && systemctl reload nginx
```
