"""Build the web's Barlow fonts: Latin letters, digits, punctuation and currency signs only.

uv run --no-project --with 'fonttools[woff]==4.69.1' python tools/subset-barlow.py /path/to/Barlow
"""

import argparse
from pathlib import Path

from fontTools import subset
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

WEIGHTS = {"Regular": 400, "Medium": 500, "SemiBold": 600, "Bold": 700}
WON = 0x20A9
CHARACTERS = {
    *range(0x20, 0x7F),  # 英數與標點
    *range(0xA0, 0x100),  # ¥ £ × ÷ · 與西歐字母
    *range(0x2010, 0x2028),  # 連字號、破折號、引號、刪節號
    0x2030, 0x2032, 0x2033, 0x2039, 0x203A,
    WON, 0x20AC, 0x2122, 0x2212, 0x2248, 0x2260, 0x2264, 0x2265,
}  # fmt: skip


def rectangle(pen, x0, y0, x1, y1):
    pen.moveTo((x0, y0))
    pen.lineTo((x0, y1))
    pen.lineTo((x1, y1))
    pen.lineTo((x1, y0))
    pen.closePath()


def add_won(font):
    """Barlow 沒有 ₩：用它自己的 W 加兩條橫線，線的粗細與減號相同。"""
    cmap, glyphs = font.getBestCmap(), font.getGlyphSet()
    bounds = lambda name: (pen := BoundsPen(glyphs), glyphs[name].draw(pen))[0].bounds
    left, _, right, height = bounds(cmap[ord("W")])
    _, bottom, _, top = bounds(cmap[0x2212])
    bar = round((top - bottom) * 0.8)
    pen = TTGlyphPen(glyphs)
    glyphs[cmap[ord("W")]].draw(pen)
    for middle in (0.34, 0.56):
        y = round(height * middle)
        rectangle(pen, round(left), y - bar // 2, round(right), y - bar // 2 + bar)
    glyph = pen.glyph()
    glyph.flags[0] |= 0x40  # 線和字母重疊，告訴繪圖程式不要挖空
    font.setGlyphOrder([*font.getGlyphOrder(), "won"])
    font["glyf"]["won"] = glyph
    font["hmtx"]["won"] = font["hmtx"][cmap[ord("W")]]
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap[WON] = "won"


def use_tabular_digits(font):
    """數字預設就等寬，不必每個地方都記得寫 tabular-nums。proportional-nums 仍可換回。"""
    lookups = font["GSUB"].table.LookupList.Lookup
    swaps = {}
    for record in font["GSUB"].table.FeatureList.FeatureRecord:
        if record.FeatureTag == "tnum":
            for index in record.Feature.LookupListIndex:
                for table in lookups[index].SubTable:
                    swaps.update(getattr(table, "ExtSubTable", table).mapping)
    for table in font["cmap"].tables:
        if table.isUnicode():
            for code in range(ord("0"), ord("9") + 1):
                table.cmap[code] = swaps.get(table.cmap[code], table.cmap[code])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="放 Barlow-Regular.ttf 等四個檔案的資料夾")
    source = parser.parse_args().source
    output = Path(__file__).resolve().parents[1] / "app/fonts"
    for style, weight in WEIGHTS.items():
        font = TTFont(source / f"Barlow-{style}.ttf", recalcTimestamp=False)
        add_won(font)
        use_tabular_digits(font)
        options = subset.Options()
        options.layout_features = ["kern", "mark", "mkmk", "ccmp", "locl", "tnum", "pnum"]
        options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14, 16, 17]
        subsetter = subset.Subsetter(options=options)
        subsetter.populate(unicodes=CHARACTERS)
        subsetter.subset(font)
        cmap, widths = font.getBestCmap(), font["hmtx"]
        missing = [chr(code) for code in CHARACTERS - {0xAD, 0x2011} if code not in cmap]
        digits = {widths[cmap[code]][0] for code in range(ord("0"), ord("9") + 1)}
        if len(digits) != 1:
            raise SystemExit(f"{style} 的數字不等寬：{sorted(digits)}")
        required = set("−¥₩€£%,.+-") - {chr(code) for code in cmap}
        if required:
            raise SystemExit(f"{style} 缺少 {required}")
        font.flavor = "woff2"
        path = output / f"Barlow-{weight}.woff2"
        font.save(path)
        print(f"{path.name}：{len(cmap)} 字，{path.stat().st_size / 1024:.1f} KB，數字寬 {digits.pop()}，沒有的字 {''.join(missing)!r}")


if __name__ == "__main__":
    main()
