# 个人主页 / 简历

静态站点，无框架、无部署期构建。推到 `main` 即生效（GitHub Pages 发布源 = `main` / `(root)`）。

## 目录结构

```
index.html              英文简历（首页）
zh.html                 中文简历
assets/site.css         简历页样式
assets/article.css      文章页样式
doc/                    Markdown 源（同时作为可下载原件）
doc/resource/           文章引用的图片与附件
html_file/              由 doc/ 生成的 HTML，含自动生成的列表页 index.html
tools/rewrite.lua       pandoc 过滤器：改写 md→html 后的相对资源路径
qdoc.sh                 转换入口（容器内跑 pandoc，宿主机不装）
.nojekyll               关闭 Jekyll 处理管线
```

## 日常流程

1. 往 `doc/` 放一篇 md，带 front matter：`title` / `date` / `summary` 必填。
   正文不要再写 `# 一级标题`（会与 title 重复显示），小节用 `##`。
2. 转换：

   ```sh
   ./qdoc.sh check     # 体检：front matter、重复 H1、图片引用是否指向真实文件
   ./qdoc.sh           # 全量转换 + 重新生成 html_file/index.html
   ./qdoc.sh 某篇       # 只转一篇（可省 .md 后缀）
   ./qdoc.sh clean     # 生成物移入 .qdoc-trash/
   ```

3. **把 md 和生成的 html 一起提交**。Pages 不做构建，漏提交 `html_file/*.html` 等于文章不存在。

## 已知的坑

- md 里写 `![](resource/a.png)`，生成到 `html_file/` 后路径会失效，`tools/rewrite.lua`
  负责改写成 `../doc/resource/a.png`；跨文档的 `.md` 链接同样改写成 `.html`。
- 站内链接是 `/assets/...` 这类绝对路径，前提是站点挂在域名根目录。若改成 project page
  子路径（`/xxx/`），需要全部改为相对路径。
- `docker.io` 不含 compose 插件；`qdoc.sh` 只用 `docker run`，不依赖 compose。
- 刚被加进 `docker` 组时老会话没有权限，脚本已自动降级到 `sg docker` / `sudo docker`。
- GitHub Pages 走 Fastly，`max-age=600`：push 后等约十分钟或强刷再判断是否生效。

## 隐私约定

公开页只放邮箱、GitHub、省份级位置与时区。**不放**手机号、出生日期、性别、籍贯、邮编、
详细住址，也不放证件照——照片 EXIF 里的 GPS 会把住址精度直接送出去。
