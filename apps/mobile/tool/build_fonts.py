#!/usr/bin/env python3
"""Build the phone app's TTF fonts from the web app's self-hosted woff2 files.

The web serves Onest and Geologica as variable woff2 subsets (web/src/fonts);
Flutter needs one TTF per weight. For each weight every subset is pinned to
that weight and the subsets are merged. Nothing is downloaded. Run from the
repository root after a change of web/src/fonts:

    pip install fonttools brotli   # in a throwaway venv
    python3 apps/mobile/tool/build_fonts.py
"""

import pathlib
import shutil
import tempfile

from fontTools.merge import Merger
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = pathlib.Path(__file__).resolve().parents[3]
SOURCE = ROOT / "web" / "src" / "fonts"
TARGET = ROOT / "apps" / "mobile" / "assets" / "fonts"
SUBSETS = ("latin", "latin-ext", "cyrillic", "cyrillic-ext")
FAMILIES = {
    "Onest": {"Regular": 400, "Medium": 500, "SemiBold": 600, "Bold": 700},
    "Geologica": {"Medium": 500, "SemiBold": 600},
}


def main():
    for family, weights in FAMILIES.items():
        for style, weight in weights.items():
            with tempfile.TemporaryDirectory() as scratch:
                parts = []
                for subset in SUBSETS:
                    font = TTFont(
                        SOURCE / f"{family.lower()}-{subset}.woff2",
                        recalcTimestamp=False,
                    )
                    axes = {a.axisTag: a.defaultValue for a in font["fvar"].axes}
                    axes["wght"] = weight
                    static = instantiateVariableFont(font, axes)
                    static.flavor = None
                    # The merger cannot join the variation-era tables.
                    for table in ("STAT", "MVAR", "HVAR", "avar", "fvar", "gvar"):
                        if table in static:
                            del static[table]
                    path = pathlib.Path(scratch) / f"{subset}.ttf"
                    static.save(path)
                    parts.append(str(path))
                merged = Merger().merge(parts)
                merged.recalcTimestamp = False
                merged["OS/2"].usWeightClass = weight
                merged.save(TARGET / f"{family}-{style}.ttf")
        shutil.copyfile(SOURCE / f"OFL-{family}.txt", TARGET / f"OFL-{family}.txt")


if __name__ == "__main__":
    main()
