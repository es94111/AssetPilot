# /// script
# requires-python = ">=3.9"
# dependencies = ["defusedxml==0.7.1"]
# ///

"""Render Android and iOS launcher sources from the Web logo using rsvg-convert."""

import copy
import subprocess
from pathlib import Path

from defusedxml import ElementTree as ET

SVG = "http://www.w3.org/2000/svg"
SIZE = 1024
MOBILE = Path(__file__).resolve().parents[1]
OUTPUT = MOBILE / "assets" / "icon"


def render(source, filename):
    subprocess.run(
        [
            "rsvg-convert",
            f"--width={SIZE}",
            f"--height={SIZE}",
            f"--output={OUTPUT / filename}",
        ],
        input=ET.tostring(source, encoding="utf-8"),
        check=True,
    )


def main():
    logo = ET.parse(MOBILE.parent / "public" / "logo.svg", forbid_dtd=True).getroot()
    definitions = logo.find(f"{{{SVG}}}defs")
    background, frame = logo.findall(f"{{{SVG}}}rect")[:2]
    if definitions is None or background.get("fill") != "url(#kawaiiLogoBg)":
        raise ValueError("The Web logo is missing its expected background layers")

    OUTPUT.mkdir(parents=True, exist_ok=True)
    render(logo, "app_icon.png")

    square_background = copy.deepcopy(background)
    square_background.attrib.pop("rx", None)
    square_logo = copy.copy(logo)
    square_logo[:] = [square_background if node is background else node for node in logo]
    render(square_logo, "app_icon_ios.png")

    adaptive_background = copy.copy(logo)
    adaptive_background[:] = [definitions, square_background]
    render(adaptive_background, "ic_bg.png")

    adaptive_foreground = copy.copy(logo)
    adaptive_foreground[:] = [node for node in logo if node not in (background, frame)]
    render(adaptive_foreground, "ic_fg.png")


if __name__ == "__main__":
    main()
