"""PC판 폴더를 마무리하고(안내문, 라이선스, itch 앱 실행 정보) ZIP으로 묶습니다.
사용: package_desktop.py <windows|linux> <내보낸 폴더> <out.zip>

ZIP 안에는 폴더 하나(RuneBastion/)만 둡니다. 리눅스 실행 파일의 실행 권한은 ZIP에 함께 적습니다
(itch 앱과 unzip은 지키고, 일부 파일 관리자는 지키지 않아서 README에 chmod도 적어 둠)."""
import fnmatch
import os
import re
import shutil
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_presets import full_only  # noqa: E402
from split_pck import read_pack  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def main():
    system, folder, out = sys.argv[1:4]
    exe = "RuneBastion.exe" if system == "windows" else "RuneBastion.x86_64"
    entries = {e["path"] for e in read_pack(os.path.join(folder, "RuneBastion.pck"))[1]}
    absent = [g for g in full_only() if not any(fnmatch.fnmatchcase(p[:-7], g) for p in entries if p.endswith(".import"))
              and not any(fnmatch.fnmatchcase(p, g) for p in entries)]
    if absent:
        sys.exit("정식판 팩에 빠진 에셋이 있습니다: " + ", ".join(absent))
    ver = re.search(r'config/version="([^"]+)"', open(os.path.join(ROOT, "project.godot"), encoding="utf-8").read()).group(1)
    text = open(os.path.join(ROOT, "packaging", "README_%s.txt" % system), encoding="utf-8").read().replace("$VERSION", ver)
    # 메모장에서도 줄이 나뉘게 윈도우판은 CRLF, 한글이 깨지지 않게 BOM
    with open(os.path.join(folder, "README.txt"), "w", encoding="utf-8-sig" if system == "windows" else "utf-8",
              newline="\r\n" if system == "windows" else "\n") as f:
        f.write(text)
    shutil.copy(os.path.join(ROOT, "build", "desktop", "LICENSES.txt"), os.path.join(folder, "LICENSES.txt"))
    shutil.copy(os.path.join(ROOT, "packaging", "itch_%s.toml" % system), os.path.join(folder, ".itch.toml"))
    os.chmod(os.path.join(folder, exe), 0o755)
    if os.path.exists(out):
        os.remove(out)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in sorted(os.listdir(folder)):
            p = os.path.join(folder, name)
            zi = zipfile.ZipInfo.from_file(p, "RuneBastion/" + name)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.create_system = 3
            zi.external_attr = ((0o100755 if name == exe else 0o100644) << 16)
            with open(p, "rb") as f:
                z.writestr(zi, f.read(), compresslevel=9)
    raw = sum(os.path.getsize(os.path.join(folder, n)) for n in os.listdir(folder))
    print("%s: %d개 파일, 풀면 %.0f MB, ZIP %.0f MB" % (out, len(os.listdir(folder)), raw / 1e6, os.path.getsize(out) / 1e6))


if __name__ == "__main__":
    main()
