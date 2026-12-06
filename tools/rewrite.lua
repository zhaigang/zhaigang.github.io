-- rewrite.lua —— 修正 md → html 后的相对路径
--
-- 为什么需要它：Markdown 源在 doc/，生成的 HTML 在 html_file/，两者不同目录。
-- md 里写 ![](resource/a.png) 在 GitHub 上预览是对的，但直接搬进
-- html_file/x.html 就会变成找 html_file/resource/a.png —— 图全裂。
-- 本过滤器在转换时统一改写，让同一份 md 在「GitHub 预览」和「站点 HTML」里都能显示。
--
-- 规则：
--   resource/a.png        -> ../doc/resource/a.png
--   ./diagram.png         -> ../doc/diagram.png
--   other.md              -> ../html_file/other.html
--   other.md#heading      -> ../html_file/other.html#heading
--   /assets/x.css         -> 不动（站内绝对路径）
--   https://… #… mailto:  -> 不动（外部/锚点）

local function keep_asis(p)
  if p == nil or p == "" then return true end
  if p:match("^https?://") or p:match("^ftp://") then return true end
  if p:match("^mailto:") or p:match("^tel:") then return true end
  if p:match("^#") then return true end
  if p:match("^/") then return true end
  if p:match("^data:") then return true end
  return false
end

-- 拆出 target 里的 #anchor 部分，便于按扩展名改写
local function split_frag(target)
  local base, frag = target:match("^(.-)(#.*)$")
  if base then return base, frag end
  return target, nil
end

-- 相对路径统一挂到 ../doc/ 下（已经是 ../ 开头的尊重作者原意，不动）
local function to_doc(rel)
  rel = rel:gsub("^%./", "")
  if rel:match("^%.%./") then return rel end
  return "../doc/" .. rel
end

function Image(img)
  if not keep_asis(img.src) then
    img.src = to_doc(img.src)
  end
  return img
end

function Link(link)
  if keep_asis(link.target) then return link end
  local base, frag = split_frag(link.target)
  local stem = base:match("^(.-)%.md$") or base:match("^(.-)%.markdown$")
  if stem then
    link.target = "../html_file/" .. stem .. ".html" .. (frag or "")
  else
    link.target = to_doc(base) .. (frag or "")
  end
  return link
end
