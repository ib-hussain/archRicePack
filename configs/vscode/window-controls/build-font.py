"""Build the three colour glyphs for the VS Code product icon theme (fontTools 4)."""
from pathlib import Path

from fontTools.colorLib.builder import buildCOLR, buildCPAL
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

# The active 16px GTK titlebutton assets have a 14px disc and a 1px inset.
# Use a single outline with a separate palette entry for each action.
colours = {"minimize": "f1ae1b", "maximize": "59c837", "close": "e9524a"}
font = FontBuilder(1024, isTTF=True)
order = [".notdef", "disc", *colours]
font.setupGlyphOrder(order)
font.setupCharacterMap(dict(enumerate(colours, 0xE001)))

pen = TTGlyphPen(None)
pen.moveTo((512, 768))
pen.qCurveTo((698, 768), (960, 506), (960, 320))
pen.qCurveTo((960, 134), (698, -128), (512, -128))
pen.qCurveTo((326, -128), (64, 134), (64, 320))
pen.qCurveTo((64, 506), (326, 768), (512, 768))
pen.closePath()
disc = pen.glyph()
font.setupGlyf({name: disc for name in order} | {".notdef": TTGlyphPen(None).glyph()})
font.setupHorizontalMetrics({name: (1024, 64) for name in order})
font.setupHorizontalHeader(ascent=832, descent=-192)
font.setupNameTable({"familyName": "MacTahoe Controls", "styleName": "Regular",
                     "fullName": "MacTahoe Controls", "psName": "MacTahoeControls"})
font.setupOS2(sTypoAscender=832, sTypoDescender=-192, usWinAscent=832, usWinDescent=192)
font.setupPost()
font.font["COLR"] = buildCOLR({name: [("disc", i)] for i, name in enumerate(colours)}, version=0)
palette = [tuple(v / 255 for v in bytes.fromhex(rgb)) + (1.0,) for rgb in colours.values()]
font.font["CPAL"] = buildCPAL([palette])
font.font["head"].created = font.font["head"].modified = 3800000000
font.font.recalcTimestamp = False
font.save(Path(__file__).with_name("controls.ttf"))
