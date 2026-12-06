#!/usr/bin/env bash
# qdoc.sh —— 把 doc/*.md 转换成 html_file/*.html（在 Docker 容器里跑 pandoc，宿主机不装）
#
# 用法：
#   qdoc.sh                 # 转换 doc/ 下全部 md
#   qdoc.sh 某篇.md          # 只转一篇（可给相对/绝对路径，也可省略 .md）
#   qdoc.sh check           # 只体检：front matter、H1 重复、图片是否真的存在
#   qdoc.sh clean           # 删掉 html_file/ 下生成的 html（移到 .qdoc-trash/，不物理删除）
#
# 约定：
#   md 必须带 YAML front matter：title / date / summary（tags 可选）
#   正文不要再写 `# 一级标题`，标题由 front matter 渲染，正文从 `## 小节` 开始
#   md 里引用图片写相对路径 resource/xxx.png —— 过滤器会自动改写成 ../doc/resource/xxx.png
#
# 生成物 html_file/*.html 是要提交的（Pages 不做构建），md 源同时保留作为下载件。
set -euo pipefail

IMAGE="${QDOC_IMAGE:-pandoc/core:3}"
SITE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOC="$SITE/doc"
OUT="$SITE/html_file"
TOOLS="$SITE/tools"
BUILD="$SITE/.build"

mkdir -p "$OUT" "$BUILD"

# 刚加入 docker 组时老会话没权限，自动降级，免得脚本一跑就 permission denied
if ! docker ps >/dev/null 2>&1; then
  if sg docker -c "docker ps" >/dev/null 2>&1; then
    docker() { sg docker -c "docker $(printf '%q ' "$@")"; }
  else
    docker() { sudo docker "$@"; }
  fi
fi

# 从 front matter 取字段值
fm_get() {  # $1=file $2=key
  awk -v key="$2" '
    NR==1 && $0 ~ /^---[[:space:]]*$/ { infm=1; next }
    infm && $0 ~ /^---[[:space:]]*$/  { exit }
    infm {
      if ($0 ~ "^"key"[[:space:]]*:") {
        sub("^[^:]*:[[:space:]]*", ""); gsub(/^["'"'"']|["'"'"']$/, ""); print; exit
      }
    }' "$1"
}

# 生成单篇的头部导航（含 md 下载链接）与页脚
snippets() {  # $1=md 文件名（不含目录）
  local nav="$BUILD/nav-$1.html" foot="$BUILD/foot-$1.html"
  cat > "$nav" <<EOF
<div class="doc-nav">
  <a href="/index.html">&larr; Gunther Zhai</a>
  <a href="/html_file/">全部文章</a>
  <span class="spacer"></span>
  <a href="/doc/$1" download>下载 Markdown 原版</a>
  <a href="#" onclick="window.print();return false">打印 / PDF</a>
</div>
EOF
  cat > "$foot" <<EOF
<footer class="doc-foot">
  本文源文件：<a href="/doc/$1" download>$1</a>（Markdown，可直接投 ATS 或二次编辑）。
  <span class="noprint">排版由 pandoc 生成，内容与 Markdown 原版一致。</span>
</footer>
EOF
  echo "$nav $foot"
}

convert_one() {  # $1 = md 路径
  local md="$1" base stem title date summary tags nav foot
  base="$(basename "$md")"; stem="${base%.md}"

  title="$(fm_get "$md" title)"; date="$(fm_get "$md" date)"; summary="$(fm_get "$md" summary)"
  [[ -n "$title" ]] || { echo "跳过 $base：front matter 缺 title" >&2; return 1; }

  read -r nav foot <<< "$(snippets "$base")"
  tags=()
  [[ -n "$date" ]] && tags+=(--metadata "date=$date")
  [[ -n "$summary" ]] && tags+=(--metadata "description=$summary")

  # 注意：pandoc/core 镜像的 ENTRYPOINT 已经是 pandoc，命令里不能再写一遍 pandoc
  if docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
      -v "$SITE:/site" -w /site "$IMAGE" \
    "doc/$base" \
      -f "markdown+east_asian_line_breaks+yaml_metadata_block" \
      -t html5 --standalone --toc --toc-depth 3 \
      --metadata "title=$title" \
      --metadata "lang=zh-Hans" \
      --metadata "author=Gunther Zhai" \
      "${tags[@]}" \
      --css=/assets/article.css \
      --lua-filter=/site/tools/rewrite.lua \
      --include-before-body="/site/${nav#$SITE/}" \
      --include-after-body="/site/${foot#$SITE/}" \
      --output "html_file/$stem.html" 1>&2; then
    # 真正确认产物落地才算成功，避免"命令返回 0 但文件不存在"的假阳性
    if [[ -s "$OUT/$stem.html" ]]; then
      echo "  ✓ doc/$base  ->  html_file/$stem.html ($(wc -c < "$OUT/$stem.html") bytes)"
    else
      echo "  ✗ pandoc 返回成功但没有生成 $stem.html" >&2; return 1
    fi
  else
    echo "  ✗ 转换失败: doc/$base (pandoc 退出码非 0)" >&2; return 1
  fi
}

# 体检：front matter 完整性、正文重复 H1、图片引用是否指向真实文件
check() {
  local fail=0 md base stem line target
  for md in "$DOC"/*.md; do
    [[ -e "$md" ]] || continue
    base="$(basename "$md")"; stem="${base%.md}"
    for k in title date summary; do
      [[ -n "$(fm_get "$md" $k)" ]] || { echo "  ✗ $base 缺 front matter: $k"; fail=1; }
    done
    # YAML 值里出现 ": " 必须整体加引号，否则 pandoc 解析 front matter 直接失败
    while read -r badline; do
      [[ -z "$badline" ]] && continue
      echo "  ✗ $base front matter 的值含 ': '，需要加引号 -> $badline"; fail=1
    done < <(awk '/^---[[:space:]]*$/{c++; next}
                 c==1 && /^[A-Za-z_]+:/ && !/^[A-Za-z_]+:[[:space:]]*["'"'"']/ && /: .*: /' "$md")
    if grep -qn '^# ' "$md"; then
      echo "  ! $base 正文里有 '# 一级标题'，会和 front matter 的 title 重复显示两次"
    fi
    # 抽取 ![](...) 里的相对资源路径，逐个验证文件存在
    while read -r target; do
      [[ -z "$target" ]] && continue
      case "$target" in http*|/*|data:*) continue ;; esac
      [[ -f "$DOC/${target#./}" ]] || { echo "  ✗ $base 引用了不存在的资源: doc/${target}"; fail=1; }
    done < <(grep -oE '\!\[[^]]*\]\([^)]+\)' "$md" | sed -E 's/.*\(([^) ]+).*/\1/')
    if [[ $fail -eq 0 ]]; then echo "  ✓ $base 体检通过"; fi
  done
  if [[ $fail -ne 0 ]]; then echo "体检发现问题，见上方 ✗ 标记" >&2; fi
  return $fail
}

# 生成文章列表页 html_file/index.html（Pages 关了 Jekyll，不给目录索引，必须自己生成）
build_index() {
  local out="$OUT/index.html" list="" pair d f base stem title date summary
  while IFS='|' read -r d f; do
    [[ -z "$f" ]] && continue
    base="$(basename "$f")"; stem="${base%.md}"
    # 只把真正生成成功的文章放进列表，否则列表里会出现死链
    if [[ ! -f "$OUT/$stem.html" ]]; then
      echo "  ! 列表跳过 $stem：html_file/$stem.html 不存在（该篇没转换成功）" >&2
      continue
    fi
    title="$(fm_get "$f" title)"; date="$(fm_get "$f" date)"; summary="$(fm_get "$f" summary)"
    list+="      <li class=\"post\">
        <h2><a href=\"/html_file/$stem.html\">${title:-$stem}</a></h2>
        <p class=\"post-meta\"><time>${date}</time> · <a href=\"/doc/$base\" download>Markdown 原版</a></p>
        <p class=\"post-sum\">${summary}</p>
      </li>
"
  done < <(for f in "$DOC"/*.md; do [[ -e "$f" ]] || continue; printf '%s|%s\n' "$(fm_get "$f" date)" "$f"; done | sort -r)

  cat > "$out" <<HEAD
<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Writing — Gunther Zhai</title>
<meta name="description" content="Notes on test automation, CI/CD and release engineering.">
<link rel="canonical" href="/html_file/">
<link rel="stylesheet" href="/assets/article.css">
<style>
.post { list-style: none; margin: 0 0 2.2rem; padding: 0 0 2.2rem; border-bottom: 1px solid var(--line); }
.post h2 { margin: 0 0 .3rem; font-size: 1.25rem; padding: 0; }
.post h2 a { text-decoration: none; }
.post-meta { font-size: .85rem; color: var(--ink-faint); margin: 0 0 .6rem; }
.post-sum { margin: 0; color: var(--ink-soft); }
ul.posts { padding: 0; margin: 2rem 0 0; }
</style>
</head>
<body>
<div class="doc-nav">
  <a href="/index.html">&larr; Gunther Zhai</a>
</div>
<main>
<h1>Writing</h1>
<p class="doc-meta">每篇都保留 Markdown 源文件，点「Markdown 原版」即可下载带走。</p>
<ul class="posts">
$list</ul>
</main>
</body>
</html>
HEAD
  echo "  ✓ 文章列表  ->  html_file/index.html ($(grep -c 'class=\"post\"' "$out") 篇)"
}

case "${1:-all}" in
  check) check ;;
  clean)
    mkdir -p "$SITE/.qdoc-trash"
    shopt -s nullglob
    for f in "$OUT"/*.html; do mv -n "$f" "$SITE/.qdoc-trash/"; echo "  已移入 .qdoc-trash/: $(basename "$f")"; done
    ;;
  all)
    shopt -s nullglob
    files=("$DOC"/*.md)
    [[ ${#files[@]} -gt 0 ]] || { echo "doc/ 下没有 md 文件"; exit 0; }
    echo "转换 ${#files[@]} 篇文档："
    rc=0; for md in "${files[@]}"; do convert_one "$md" || rc=1; done
    build_index
    exit $rc
    ;;
  *)
    f="$1"; [[ "$f" != *.md ]] && f="$f.md"
    [[ -f "$f" ]] || f="$DOC/$f"
    [[ -f "$f" ]] || { echo "找不到文件: $1" >&2; exit 1; }
    convert_one "$f" && build_index
    ;;
esac
