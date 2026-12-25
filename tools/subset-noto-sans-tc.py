"""由固定版本的 Noto Sans TC 產生網頁與 App 的中文字型。

網頁：介面用到的字放在一個檔案，一定會載入。其餘常用字每 120 字一包，畫面上出現才下載。
App：介面與常用字合成一個可變字重檔。罕用字由裝置的字型補足。
"""

import argparse
from pathlib import Path
import re
import shutil
import subprocess

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[1]
PACK = 120
WEIGHTS = (400, 700)
# 數字字型沒有的符號，一起放進來才不會換成裝置的字型。
SYMBOLS = "‧・‥※→←↑↓↔↕↗↘↙↖⇄⇅▲▼△▽▶◀●○◎■□◆◇★☆✓℃㎡"


COMMENT = re.compile(r"/\*.*?\*/|(?<![^\s;{(,])//[^\n]*", re.S)


def interface_characters(*roots: str) -> set[int]:
    """程式與翻譯裡會顯示的字。註解裡的不算，不然檔案會大三成。"""
    paths = subprocess.run(
        ["git", "ls-files", "-z", "--", *roots],
        cwd=ROOT, check=True, capture_output=True, encoding="utf-8",
    ).stdout.split("\0")
    characters = set(range(0x3000, 0x3040)) | set(range(0xFF00, 0xFFF0)) | {ord(c) for c in SYMBOLS}
    for name in paths:
        path = ROOT / name
        if name.startswith("mobile/lib/generated/") or ".dev." in name or path.suffix not in {".arb", ".dart", ".json", ".ts", ".tsx"} or not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        if path.suffix in {".dart", ".ts", ".tsx"}:
            text = COMMENT.sub("", text)
        characters.update(ord(c) for c in text if 0x3400 <= ord(c) <= 0x9FFF)
    return characters


def common_characters() -> list[int]:
    """常用字，由最常用排起。"""
    lines = (ROOT / "tools/common-hanzi.txt").read_text(encoding="utf-8").splitlines()
    return [ord(c) for line in lines if not line.startswith("#") for c in line]


def cut(source: Path, characters) -> TTFont:
    font = TTFont(source, recalcTimestamp=False)
    options = subset.Options()
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14, 16, 17]
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=characters)
    subsetter.subset(font)
    return instantiateVariableFont(font, {"wght": WEIGHTS})


def ranges(characters) -> str:
    """寫成 CSS 的 unicode-range。"""
    out, start, last = [], None, None
    for c in [*sorted(characters), None]:
        if start is not None and c != last + 1:
            out.append(f"U+{start:X}" if start == last else f"U+{start:X}-{last:X}")
            start = c
        elif start is None:
            start = c
        last = c
    return ", ".join(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", type=Path, help="原始的 NotoSansTC[wght].ttf")
    source = parser.parse_args().source
    # shared/design 有預設分類的名稱，幾乎每個人都會看到。
    interface = interface_characters("app", "components", "lib", "shared/design")
    common = common_characters()

    web = cut(source, interface)
    web.flavor = "woff2"
    web.save(ROOT / "app/fonts/NotoSansTC-UI.woff2")

    folder = ROOT / "app/fonts/tc"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir()
    rest = [c for c in common if c not in interface]
    css = ["/* 由 tools/subset-noto-sans-tc.py 產生，不要手改。介面沒用到的常用字，畫面上出現才下載。 */"]
    for number, at in enumerate(range(0, len(rest), PACK), 1):
        characters = rest[at : at + PACK]
        font = cut(source, characters)
        font.flavor = "woff2"
        font.save(folder / f"{number:02}.woff2")
        css.append(
            f'@font-face {{ font-family: "Noto Sans TC More"; font-style: normal; font-weight: {WEIGHTS[0]} {WEIGHTS[1]}; font-display: swap; '
            f'src: url("./tc/{number:02}.woff2") format("woff2"); unicode-range: {ranges(characters)}; }}'
        )
    (ROOT / "app/fonts/noto-sans-tc-more.css").write_text("\n".join(css) + "\n", encoding="utf-8", newline="\n")

    app = interface | interface_characters("mobile/lib", "shared") | set(common)
    cut(source, app).save(ROOT / "mobile/assets/fonts/NotoSansTC.ttf")


if __name__ == "__main__":
    main()
