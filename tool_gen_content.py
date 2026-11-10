#!/usr/bin/env python3
"""Generate lib/content.dart from content_src.json.

English is the fallback; zh is hand-written; zh_Hant is produced from zh with
OpenCC (s2tw) at generation time. The generated Dart file is committed, so
OpenCC is only needed when content changes. Run with an interpreter that has
opencc installed:  /tmp/ocenv/bin/python tool_gen_content.py
"""
import json
from opencc import OpenCC

cc = OpenCC('s2tw')


def q(s):
    assert '$' not in s and '\\' not in s, f'unsafe string for Dart literal: {s!r}'
    return json.dumps(s, ensure_ascii=False)


def ltext(en, zh):
    return f"LText({q(en)}, {q(zh)}, {q(cc.convert(zh))})"


def main():
    with open('content_src.json', encoding='utf-8') as f:
        src = json.load(f)
    out = []
    out.append('// GENERATED from content_src.json by tool_gen_content.py - do not edit by hand.')
    out.append('// Content layer: tips, education articles, DHI questionnaire (record-only).')
    out.append('// English fallback; zh hand-written; zh_Hant machine-converted (OpenCC s2tw),')
    out.append('// native proofread scheduled with the other locales before release.')
    out.append('')
    out.append('class LText {')
    out.append('  final String en, zh, zhHant;')
    out.append('  const LText(this.en, this.zh, this.zhHant);')
    out.append("  String pick(String code) => code == 'zh' ? zh : code == 'zh_Hant' ? zhHant : en;")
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
        out.append(f"  Tip({q(t['id'])}, {ltext(t['title']['en'], t['title']['zh'])}, "
                   f"{ltext(t['body']['en'], t['body']['zh'])}),")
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
        paras = ', '.join(ltext(p_en, p_zh) for p_en, p_zh
                          in zip(a['paras']['en'], a['paras']['zh']))
        assert len(a['paras']['en']) == len(a['paras']['zh']), a['id']
        out.append(f"  Article({q(a['id'])}, {ltext(a['title']['en'], a['title']['zh'])}, [{paras}]),")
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
        out.append(f'  {ltext(en, zh)},')
    out.append('];')
    out.append('')
    with open('lib/content.dart', 'w', encoding='utf-8') as f:
        f.write('\n'.join(out))
    print(f"content.dart written: {len(src['tips'])} tips, "
          f"{len(src['articles'])} articles, {len(dhi['items_en'])} DHI items")


if __name__ == '__main__':
    main()
