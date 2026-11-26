#!/usr/bin/env python3
"""Generate lib/content.dart from content_src.json.

Content layer covers all 11 app locales: en, zh, zh_Hant, de, es, fr, it,
ja, ko, pt, ru. English is the final fallback; zh is hand-written; zh_Hant
is produced from zh with OpenCC (s2tw) at generation time; de/es/fr/it/ja/
ko/pt/ru translations are stored in content_src.json, bound to the same
content ids as the zh/en source (retranslate only the entries whose source
changed). The DHI questionnaire is record-only and intentionally NOT
translated here (validated-scale wording is handled separately); its
entries carry null for the eight added locales and fall back to English.

The generated Dart file is committed, so OpenCC is only needed when content
changes. Run with an interpreter that has opencc installed:
  /tmp/ocenv/bin/python tool_gen_content.py
"""
import json
from opencc import OpenCC

cc = OpenCC('s2tw')

EXTRA_LOCALES = ['de', 'es', 'fr', 'it', 'ja', 'ko', 'pt', 'ru']
ALL_SOURCE_LOCALES = ['en', 'zh'] + EXTRA_LOCALES


def q(s):
    assert '$' not in s and '\\' not in s, f'unsafe string for Dart literal: {s!r}'
    return json.dumps(s, ensure_ascii=False)


def ltext(d, require_all=True):
    """Emit an LText(...) literal from a locale dict.

    d maps locale -> text and must always carry 'en' and 'zh'. For tips and
    articles (require_all) every locale in ALL_SOURCE_LOCALES must be
    present and non-empty; for DHI entries the eight added locales are
    omitted and generated as null (pick() falls back to English).
    """
    if require_all:
        for loc in ALL_SOURCE_LOCALES:
            assert d.get(loc), f'missing/empty locale {loc} in {d.get("zh", "?")[:20]}'
    args = [q(d['en']), q(d['zh']), q(cc.convert(d['zh']))]
    for loc in EXTRA_LOCALES:
        args.append(q(d[loc]) if d.get(loc) else 'null')
    return f"LText({', '.join(args)})"


def main():
    with open('content_src.json', encoding='utf-8') as f:
        src = json.load(f)
    out = []
    out.append('// GENERATED from content_src.json by tool_gen_content.py - do not edit by hand.')
    out.append('// Content layer: tips, education articles, DHI questionnaire (record-only).')
    out.append('// All 11 app locales: en, zh hand-written; zh_Hant machine-converted (OpenCC s2tw);')
    out.append('// de/es/fr/it/ja/ko/pt/ru translations bound to content ids in content_src.json;')
    out.append('// English remains the final fallback. DHI items are intentionally not translated')
    out.append('// (validated-scale wording handled separately) and fall back to English.')
    out.append('')
    out.append('class LText {')
    out.append('  final String en, zh, zhHant;')
    out.append('  final String? de, es, fr, it, ja, ko, pt, ru;')
    out.append('  const LText(this.en, this.zh, this.zhHant,')
    out.append('      [this.de, this.es, this.fr, this.it, this.ja, this.ko, this.pt, this.ru]);')
    out.append('  String pick(String code) {')
    out.append('    switch (code) {')
    out.append("      case 'zh':")
    out.append('        return zh;')
    out.append("      case 'zh_Hant':")
    out.append('        return zhHant;')
    for loc in EXTRA_LOCALES:
        out.append(f"      case '{loc}':")
        out.append(f'        return {loc} ?? en;')
    out.append('      default:')
    out.append('        return en;')
    out.append('    }')
    out.append('  }')
    out.append('}')
    out.append('')
    out.append('class Tip {')
    out.append('  final String id;')
    out.append('  final LText title, body;')
    out.append('  const Tip(this.id, this.title, this.body);')
    out.append('}')
    out.append('')
    out.append('const tips = <Tip>[')
    for t in src['tips']:
        out.append(f"  Tip({q(t['id'])}, {ltext(t['title'])}, {ltext(t['body'])}),")
    out.append('];')
    out.append('')
    out.append('class Article {')
    out.append('  final String id;')
    out.append('  final LText title;')
    out.append('  final List<LText> paras;')
    out.append('  const Article(this.id, this.title, this.paras);')
    out.append('}')
    out.append('')
    out.append('const rehabArticles = <Article>[')
    for a in src['articles']:
        counts = {len(a['paras'][loc]) for loc in ALL_SOURCE_LOCALES}
        assert len(counts) == 1, f"paras length mismatch across locales: {a['id']}"
        n = counts.pop()
        paras = ', '.join(
            ltext({loc: a['paras'][loc][i] for loc in ALL_SOURCE_LOCALES})
            for i in range(n))
        out.append(f"  Article({q(a['id'])}, {ltext(a['title'])}, [{paras}]),")
    out.append('];')
    out.append('')
    dhi = src['dhi']
    assert len(dhi['items_en']) == len(dhi['items_zh']) == len(dhi['subs']) == 25
    out.append('// Dizziness Handicap Inventory - RECORD ONLY in this app: answers and the')
    out.append('// total score are stored and may be attached to the visit report; the app')
    out.append('// does not interpret the score or show severity bands.')
    out.append(f"// Source: {dhi['source']}")
    out.append('const dhiSubs = <String>[' + ', '.join(q(s) for s in dhi['subs']) + '];')
    out.append('const dhiItems = <LText>[')
    for en, zh in zip(dhi['items_en'], dhi['items_zh']):
        out.append(f"  {ltext({'en': en, 'zh': zh}, require_all=False)},")
    out.append('];')
    out.append('')
    with open('lib/content.dart', 'w', encoding='utf-8') as f:
        f.write('\n'.join(out))
    print(f"content.dart written: {len(src['tips'])} tips, "
          f"{len(src['articles'])} articles, {len(dhi['items_en'])} DHI items, "
          f"locales: en/zh/zh_Hant + {len(EXTRA_LOCALES)} translated")


if __name__ == '__main__':
    main()
