# Build the subset CJK font embedded in the visit-report PDF.
# Charset: GB2312 (all decodable hanzi) + every character used by the
# app's own zh / zh_Hant strings + ASCII + CJK punctuation/fullwidth.
# Arbitrary user note text with rare characters outside this set will
# fall back to tofu in the PDF only (the app UI uses system fonts).
#
# The source TTC is CFF-flavoured OpenType; the Dart `pdf` package
# only reads TrueType (glyf) fonts, so the subset is converted
# CFF -> glyf with cu2qu before saving. Regeneration needs a venv
# with fonttools + cu2qu (e.g. /tmp/fontenv).
import json, sys
from fontTools.ttLib import TTFont, newTable
from fontTools import subset
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.cu2quPen import Cu2QuPen

chars = set()
# GB2312 hanzi + symbols
for hi in range(0xA1, 0xF8):
    for lo in range(0xA1, 0xFF):
        try:
            ch = bytes([hi, lo]).decode('gb2312')
            chars.add(ch)
        except Exception:
            pass
# Big5 common set (traditional coverage for zh_Hant users' notes)
for hi in range(0xA1, 0xC7):
    for lo in list(range(0x40, 0x7F)) + list(range(0xA1, 0xFF)):
        try:
            ch = bytes([hi, lo]).decode('big5')
            chars.add(ch)
        except Exception:
            pass
# App's own strings (guaranteed coverage)
for path in ['lib/l10n/app_zh.arb', 'lib/l10n/app_zh_Hant.arb', 'content_src.json']:
    try:
        txt = open(path, encoding='utf-8').read()
        chars.update(txt)
    except FileNotFoundError:
        print('skip', path)
# ASCII printable + key punctuation + digits already in GB set
for cp in range(0x20, 0x7F):
    chars.add(chr(cp))
chars.update('，。、；：？！·…—「」『』﹝﹞（）【】％℃°→←↑↓●○×±≥≤')
unicodes = sorted({ord(c) for c in chars if len(c) == 1})
print('charset size:', len(unicodes))

src = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'
# Find the SC face inside the TTC
face = None
for i in range(8):
    try:
        f = TTFont(src, fontNumber=i, lazy=True)
    except Exception:
        break
    names = ' '.join(
        str(n) for n in f['name'].names if n.nameID in (1, 4, 16))
    print('face', i, names[:80])
    if ' SC' in names or names.rstrip().endswith('SC'):
        face = i
        break
if face is None:
    sys.exit('SC face not found')
font = TTFont(src, fontNumber=face)
opts = subset.Options()
opts.flavor = None
opts.layout_features = '*'
opts.name_IDs = []
opts.notdef_outline = True
sub = subset.Subsetter(options=opts)
sub.populate(unicodes=unicodes)
sub.subset(font)

# --- CFF -> glyf conversion (the pdf package cannot read CFF) ---
glyphOrder = font.getGlyphOrder()
charStrings = font['CFF '].cff.topDictIndex[0].CharStrings
glyf = newTable('glyf')
glyf.glyphOrder = glyphOrder
glyf.glyphs = {}
for name in glyphOrder:
    pen = TTGlyphPen(None)
    cu2qu = Cu2QuPen(pen, 1.0, reverse_direction=True)
    charStrings[name].draw(cu2qu)
    g = pen.glyph()
    g.recalcBounds(glyf)  # maxp.recalc below reads glyph bounds
    glyf.glyphs[name] = g
font['glyf'] = glyf
# A CFF font has no loca table object; fontTools will not create one
# on save, and a glyf font without loca is unreadable (glyphs pile up
# at zero advance in renderers). Register an empty one - glyf compile
# fills it.
font['loca'] = newTable('loca')
for tag in ('CFF ', 'VORG'):
    if tag in font:
        del font[tag]
font.sfntVersion = '\x00\x01\x00\x00'
# The CFF source carries a v0.5 maxp; a glyf font needs v1.0, whose
# extra fields have no source data - fill the inert ones, recalc rest.
_mp = font['maxp']
_mp.tableVersion = 0x00010000
for _f, _v in [('maxZones', 2), ('maxTwilightPoints', 0), ('maxStorage', 0),
               ('maxFunctionDefs', 0), ('maxInstructionDefs', 0),
               ('maxStackElements', 0), ('maxComponentElements', 0),
               ('maxSizeOfInstructions', 0)]:
    if not hasattr(_mp, _f):
        setattr(_mp, _f, _v)
_mp.recalc(font)
font['post'].formatType = 3.0  # source post is nameless; cmap is what matters
font.save('assets/fonts/NotoSansCJK-Subset.ttf')
import os
print('written', os.path.getsize('assets/fonts/NotoSansCJK-Subset.ttf'), 'bytes')
