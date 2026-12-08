"""Build local Traditional Chinese UI fonts from the pinned Google Fonts source."""

import argparse
from pathlib import Path
import subprocess

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont


def shipped_characters(root: Path) -> set[int]:
    paths = subprocess.run(
        [
            "git", "ls-files", "-z", "--",
            "app", "components", "lib", "mobile/lib", "shared/i18n",
        ],
        cwd=root,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.split("\0")
    characters = set(range(0x3000, 0x3040))
    characters.update(range(0xFF00, 0xFFF0))
    for name in paths:
        if name.startswith("mobile/lib/generated/"):
            continue
        path = root / name
        if path.suffix in {".arb", ".dart", ".ts", ".tsx"}:
            characters.update(
                ord(character)
                for character in path.read_text(encoding="utf-8")
                if 0x3400 <= ord(character) <= 0x9FFF
            )
    return characters


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Upstream NotoSansTC[wght].ttf")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    font = TTFont(args.source, recalcTimestamp=False)
    options = subset.Options()
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14, 16, 17]
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=shipped_characters(root))
    subsetter.subset(font)

    font.flavor = "woff2"
    font.save(root / "app/fonts/NotoSansTC-UI.woff2")
    font.flavor = None
    for weight in (400, 500, 700):
        instance = instantiateVariableFont(font, {"wght": weight}, updateFontNames=True)
        instance.save(root / f"mobile/assets/fonts/NotoSansTC-UI-{weight}.ttf")


if __name__ == "__main__":
    main()
