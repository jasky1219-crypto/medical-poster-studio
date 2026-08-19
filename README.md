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

