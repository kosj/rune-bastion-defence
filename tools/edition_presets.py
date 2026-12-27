"""체험판(WebDemo, WebDemoMobile)과 PC판(Windows, Linux) 내보내기 프리셋을 export_presets.cfg에 씁니다.
체험판에 넣지 않을 에셋은 scripts/data/edition.gd의 "full_only" 한 곳에서 정하고, 여기서 프리셋의
exclude_filter로 옮깁니다. 웹 프리셋의 나머지 설정은 "Web"·"WebMobile"에서 그대로 가져옵니다.

사용:
  edition_presets.py                 프리셋을 다시 씀
  edition_presets.py --check         프리셋이 목록과 같은지 검사(CI)
  edition_presets.py --pack <pck>... 내보낸 체험판 팩에 정식판 에셋이 없는지 검사(청크 팩을 모두 줌)
"""
import fnmatch
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CFG = os.path.join(ROOT, "export_presets.cfg")
MADE = ["WebDemo", "WebDemoMobile", "Windows", "Linux"]

PC_COMMON = '''runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="{exclude}"
export_path="{path}"
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2
'''
PC_OPTIONS = '''custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=0
binary_format/embed_pck=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
shader_baker/enabled=false
binary_format/architecture="x86_64"
ssh_remote_deploy/enabled=false
'''
WINDOWS_OPTIONS = '''codesign/enable=false
application/modify_resources=true
application/icon=""
application/console_wrapper_icon=""
application/icon_interpolation=4
application/file_version="{v}.0"
application/product_version="{v}.0"
application/company_name="Rune Bastion Team"
application/product_name="Rune Bastion"
application/file_description="Rune Bastion"
application/copyright="Rune Bastion Team"
application/trademarks=""
application/export_angle=0
application/export_d3d12=0
application/d3d12_agility_sdk_multiarch=true
'''


def full_only():
    s = open(os.path.join(ROOT, "scripts/data/edition.gd"), encoding="utf-8").read()
    body = s[s.index("# EDITION-JSON-BEGIN") + len("# EDITION-JSON-BEGIN"):s.index("# EDITION-JSON-END")]
    return json.loads("{" + body + "}")["full_only"]


def split(cfg):
    """[(name, head text, options text)] in order."""
    out = []
    for m in re.finditer(r"\[preset\.(\d+)\]\n(.*?)\[preset\.\1\.options\]\n(.*?)(?=\[preset\.\d+\]\n|\Z)", cfg, re.S):
        out.append((re.search(r'^name="([^"]+)"', m.group(2), re.M).group(1), m.group(2).strip("\n"), m.group(3).strip("\n")))
    return out


def build(cfg):
    presets = [p for p in split(cfg) if p[0] not in MADE]
    by = {p[0]: p for p in presets}
    drop = ", ".join(full_only())
    ver = re.search(r'config/version="([^"]+)"', open(os.path.join(ROOT, "project.godot"), encoding="utf-8").read()).group(1)
    for base, name, path in (("Web", "WebDemo", "build/demo/web/index.html"), ("WebMobile", "WebDemoMobile", "build/demo/web_mobile/index.html")):
        head = by[base][1]
        head = head.replace('name="%s"' % base, 'name="%s"' % name, 1).replace("runnable=true", "runnable=false")
        head = head.replace('custom_features=""', 'custom_features="demo"')
        head = re.sub(r'exclude_filter="([^"]*)"', lambda m: 'exclude_filter="%s, %s"' % (m.group(1), drop), head)
        head = re.sub(r'export_path="[^"]*"', 'export_path="%s"' % path, head)
        presets.append((name, head, by[base][2]))
    exclude = re.search(r'exclude_filter="([^"]*)"', by["Web"][1]).group(1)
    for name, plat, path, extra in (("Windows", "Windows Desktop", "build/desktop/windows/RuneBastion.exe", WINDOWS_OPTIONS.format(v=ver)),
                                    ("Linux", "Linux", "build/desktop/linux/RuneBastion.x86_64", "")):
        presets.append((name, 'name="%s"\nplatform="%s"\n' % (name, plat) + PC_COMMON.format(exclude=exclude, path=path).strip("\n"),
                        (PC_OPTIONS + extra).strip("\n")))
    return "\n\n".join("[preset.%d]\n\n%s\n\n[preset.%d.options]\n\n%s" % (i, h.strip("\n"), i, o.strip("\n"))
                       for i, (_, h, o) in enumerate(presets)) + "\n"


def check_pack(paths):
    from split_pck import read_pack
    globs = full_only()
    drop = lambda src: any(fnmatch.fnmatchcase(src, g) for g in globs)  # noqa: E731
    # 임포트된 파일은 폴더 없이 원본 이름만 남습니다: .godot/imported/lich.glb-<md5>.scn
    sold = set()
    for d, _, fs in os.walk(os.path.join(ROOT, "assets")):
        rel = os.path.relpath(d, ROOT).replace(os.sep, "/")
        sold |= {n for n in fs if drop(rel + "/" + n)}
    names, bad = 0, []
    for p in paths:
        for e in read_pack(p)[1]:
            src = e["path"]
            for ext in (".import", ".remap"):
                src = src[:-len(ext)] if src.endswith(ext) else src
            names += 1
            if drop(src) or (src.startswith(".godot/imported/") and re.sub(r"-[0-9a-f]{32}\..*$", "", os.path.basename(src)) in sold):
                bad.append("%s (%s)" % (e["path"], os.path.basename(p)))
    if bad:
        sys.exit("체험판 팩에 정식판 에셋이 있습니다:\n  " + "\n  ".join(bad[:40]))
    print("체험판 팩 %d개, 파일 %d개: 정식판 에셋 없음" % (len(paths), names))


def main():
    if "--pack" in sys.argv:
        return check_pack(sys.argv[sys.argv.index("--pack") + 1:])
    cfg = open(CFG, encoding="utf-8").read()
    want = build(cfg)
    if "--check" in sys.argv:
        if want != cfg:
            sys.exit("export_presets.cfg가 scripts/data/edition.gd와 다릅니다: python3 tools/edition_presets.py")
        print("내보내기 프리셋이 edition.gd와 같습니다")
        return
    open(CFG, "w", encoding="utf-8").write(want)
    print("export_presets.cfg:", ", ".join(p[0] for p in split(want)))


if __name__ == "__main__":
    main()
