#!/usr/bin/env python3
"""docs/itch의 글(.md)을 한 화면에 모아 docs/itch/preview.html로 만듭니다.
"HTML 복사"를 누르면 itch.io 편집기의 HTML 보기에 붙여 넣을 코드가 복사됩니다. 그림 자리는
[ 파일 이름 ]으로 나오니 itch.io에서 그 자리에 올립니다.
--check: preview.html이 글과 같은지만 봅니다."""
import html
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "docs", "itch")
PAGES = [("page_en", "상점 페이지 (영어)"), ("page_ko", "상점 페이지 (한국어)")] + [
    ("devlog/%s_%s" % (n, lang), "Devlog %s (%s)" % (t, k))
    for n, t in [("01_launch", "1 출시"), ("02_regions", "2 지역 설계"), ("03_browser", "3 브라우저 로딩")]
    for lang, k in [("en", "영어"), ("ko", "한국어")]]


def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)", lambda m: '<img src="%s" alt="%s">' % (m[2].replace("../", ""), m[1]), s)
    s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    return re.sub(r"\*([^*]+)\*", r"<em>\1</em>", s)


def convert(md):
    out, lines, i = [], md.strip().split("\n"), 0
    while i < len(lines):
        ln = lines[i]
        if not ln.strip():
            i += 1
        elif ln.startswith("#"):
            n = len(ln) - len(ln.lstrip("#"))
            out.append("<h%d>%s</h%d>" % (n, inline(ln[n:].strip()), n))
            i += 1
        elif ln.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")])
                i += 1
            body = [r for k, r in enumerate(rows) if k != 1]
            out.append("<table>" + "".join("<tr>" + "".join("<%s>%s</%s>" % (t, inline(c), t) for c in r) + "</tr>"
                                             for k, r in enumerate(body) for t in ["td" if k else "th"]) + "</table>")
        elif re.match(r"(- |\d+\. )", ln):
            items = []
            while i < len(lines) and re.match(r"(- |\d+\. )", lines[i]):
                items.append("<li>%s</li>" % inline(re.sub(r"^(- |\d+\. )", "", lines[i])))
                i += 1
            out.append("<ul>%s</ul>" % "".join(items))
        else:
            para = []
            while i < len(lines) and lines[i].strip() and not re.match(r"(#|\||- |\d+\. )", lines[i]):
                para.append(lines[i])
                i += 1
            out.append("<p>%s</p>" % inline(" ".join(para)))
    return "\n".join(out)


HEAD = """<!doctype html>
<html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Rune Bastion itch.io 글 미리보기</title>
<!-- tools/promo/itch_preview.py가 만든 파일입니다. 글은 .md를 고칩니다. -->
<style>
body{margin:0;background:#eef0f4;color:#22252d;font:16px/1.6 system-ui,"Noto Sans KR",sans-serif}
main{max-width:760px;margin:0 auto;padding:24px 16px 80px}
nav{display:flex;flex-wrap:wrap;gap:8px 16px;margin:0 0 24px}
section{background:#fff;border-radius:10px;padding:8px 28px 24px;margin:0 0 32px}
header{display:flex;justify-content:space-between;align-items:center;gap:12px;border-bottom:1px solid #d9dde5;padding:12px 0;margin-bottom:8px;color:#5a6070}
button{font:inherit;padding:6px 14px;border:0;border-radius:6px;background:#2f5fd0;color:#fff;cursor:pointer}
img{max-width:100%;border-radius:6px}a{color:#2f5fd0}
table{border-collapse:collapse;display:block;overflow-x:auto}td,th{border:1px solid #d9dde5;padding:6px 10px;text-align:left}
h1{font-size:26px;line-height:1.3}h2{font-size:20px;margin-top:28px}.kind{color:#5a6070}code{background:#eef0f4;padding:1px 5px;border-radius:4px}
</style><main>
"""
TAIL = """</main><script>
document.querySelectorAll("button").forEach(b=>b.onclick=async()=>{
  const c=b.closest("section").querySelector("article").cloneNode(true);
  c.querySelectorAll("img").forEach(i=>i.replaceWith("[ "+i.getAttribute("src").split("/").pop()+" ]"));
  const t=c.innerHTML.trim();
  try{await navigator.clipboard.writeText(t)}catch(e){const a=document.createElement("textarea");a.value=t;document.body.append(a);a.select();document.execCommand("copy");a.remove()}
  b.textContent="복사했습니다";setTimeout(()=>b.textContent="HTML 복사",1500)})
</script></html>
"""


def build():
    s = HEAD + "<nav>" + "".join('<a href="#%s">%s</a>' % (p.replace("/", "-"), t) for p, t in PAGES) + "</nav>\n"
    for p, t in PAGES:
        md = open(os.path.join(ROOT, p + ".md"), encoding="utf-8").read()
        # Devlog의 제목과 글 종류는 itch.io에서 따로 넣는 칸이라 복사할 본문에서 뺍니다
        top = ""
        if md.startswith("# "):
            title, kind, md = md.split("\n\n", 2)
            top = "<h1>%s</h1><p class=\"kind\">%s</p>" % (inline(title[2:]), inline(kind))
        s += '<section id="%s"><header><span>%s</span><button>HTML 복사</button></header>%s<article>\n%s\n</article></section>\n' % (p.replace("/", "-"), t, top, convert(md))
    return s + TAIL


out = os.path.join(ROOT, "preview.html")
new = build()
if "--check" in sys.argv:
    if not os.path.exists(out) or open(out, encoding="utf-8").read() != new:
        sys.exit("docs/itch/preview.html이 글과 다릅니다: python3 tools/promo/itch_preview.py")
    print("preview.html이 글과 같습니다")
else:
    open(out, "w", encoding="utf-8").write(new)
    print("docs/itch/preview.html: 글 %d편" % len(PAGES))
