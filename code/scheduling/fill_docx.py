# -*- coding: utf-8 -*-
"""把 analyze.py 的实测结果填回论文：替换表 3-10 ~ 3-15 中的“待测”，用生成的图替换“【图待绘制】”占位段。

用法: python3 fill_docx.py --data <日志目录> --results <analyze 输出目录> --docx <论文.docx> --out <输出.docx>
只接受真实测量结果；数据或结果目录里存在 selftest 标记时拒绝执行。
"""
import argparse
import copy
import os
import re
import sys
import zipfile

import pandas as pd
from lxml import etree

from exp_common import MARKER

W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
NS = '{%s}' % W
R_NS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
A = 'http://schemas.openxmlformats.org/drawingml/2006/main'
WP = 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing'
PKG_REL = 'http://schemas.openxmlformats.org/package/2006/relationships'
EMU_W = 4846320      # 与现有插图同宽
EMU_H_MAX = 3400000  # 图高上限

CAPTIONS = {
    '3-10': '表 3-10 ', '3-11': '表 3-11 ', '3-12': '表 3-12 ', '3-13': '表 3-13 ', '3-14': '表 3-14 ', '3-15': '表 3-15 ',
}
FIGS = {'图 3-8 ': 'fig3_8.png', '图 3-9 ': 'fig3_9.png', '图 3-10 ': 'fig3_10.png', '图 3-11 ': 'fig3_11.png'}
PLACEHOLDER = '待测'


def text(e):
    return ''.join(x.text or '' for x in e.iter(NS + 't')).strip()


def set_cell(tc, val):
    ps = tc.findall(NS + 'p')
    for extra in ps[1:]:
        tc.remove(extra)
    p = ps[0]
    runs = p.findall(NS + 'r')
    for extra in runs[1:]:
        p.remove(extra)
    r = runs[0]
    for br in r.findall(NS + 'br'):
        r.remove(br)
    for t in r.findall(NS + 't')[1:]:
        r.remove(t)
    rpr = r.find(NS + 'rPr')
    for col in rpr.findall(NS + 'color'):
        col.set(NS + 'val', '000000')
    t = r.find(NS + 't')
    t.text = str(val)
    t.set('{http://www.w3.org/XML/1998/namespace}space', 'preserve')


def find_table(body, cap_prefix):
    """题注在表目录里也有同名条目，因此只在题注后紧跟表格时才算命中。"""
    for e in body:
        if e.tag == NS + 'p' and text(e).startswith(cap_prefix):
            nxt = e.getnext()
            if nxt is not None and nxt.tag == NS + 'tbl':
                return nxt
    return None


def fill_table(tbl, df, log, by_scene=False):
    """by_scene=False: 首列是方案名；True: 表 3-13，前两列是 场景(纵向合并)+方案。"""
    df = df.fillna('')
    used, scene = 0, ''
    for tr in tbl.findall(NS + 'tr')[1:]:
        tcs = tr.findall(NS + 'tc')
        if by_scene:
            scene = text(tcs[0]) or scene
            hit = df[(df.iloc[:, 0] == scene) & (df.iloc[:, 1] == text(tcs[1]))]
            vals, cells = (hit.iloc[0].tolist()[2:], tcs[2:]) if len(hit) else ([], [])
        else:
            hit = df[df.iloc[:, 0] == text(tcs[0])]
            vals, cells = (hit.iloc[0].tolist()[1:], tcs[1:]) if len(hit) else ([], [])
        for tc, v in zip(cells, vals):
            if text(tc) == PLACEHOLDER and str(v) != '':
                set_cell(tc, v)
                used += 1
    log.append('%s: 填入 %d 格' % (text(tbl.getprevious())[:24], used))
    return used


def add_drawing(p, tpl_drawing, rid, png, idx):
    from PIL import Image
    with Image.open(png) as im:
        w, h = im.size
    cx = EMU_W
    cy = min(int(cx * h / w), EMU_H_MAX)
    d = copy.deepcopy(tpl_drawing)
    blip = d.find('.//{%s}blip' % A)
    blip.set('{%s}embed' % R_NS, rid)
    for e in d.iter('{%s}extent' % WP):
        e.set('cx', str(cx)); e.set('cy', str(cy))
    for e in d.iter('{%s}ext' % A):
        if e.getparent().tag == '{%s}xfrm' % A and e.getparent().getparent().tag.endswith('spPr'):
            e.set('cx', str(cx)); e.set('cy', str(cy))
    for e in d.iter('{%s}docPr' % WP):
        e.set('id', str(900 + idx)); e.set('name', 'ch3fig%d' % idx)
    for r in p.findall(NS + 'r'):
        p.remove(r)
    r = etree.SubElement(p, NS + 'r')
    r.append(d)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', required=True)
    ap.add_argument('--results', required=True)
    ap.add_argument('--docx', required=True)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    for d in (a.data, a.results):
        if os.path.exists(os.path.join(d, MARKER)):
            sys.exit('拒绝执行：%s 是 selftest（合成样例）目录，不是实测数据。' % d)
    zin = zipfile.ZipFile(a.docx)
    root = etree.fromstring(zin.read('word/document.xml'))
    body = root.find(NS + 'body')
    rels = etree.fromstring(zin.read('word/_rels/document.xml.rels'))
    ct = etree.fromstring(zin.read('[Content_Types].xml'))

    log, total, media, nrel = [], 0, [], 0
    for tn, cap in CAPTIONS.items():
        f = os.path.join(a.results, 'table%s.csv' % tn.replace('-', '_'))
        tbl = find_table(body, cap)
        if not os.path.exists(f) or tbl is None:
            log.append('表 %s: 无结果文件或未找到表，跳过' % tn)
            continue
        total += fill_table(tbl, pd.read_csv(f, encoding='utf-8-sig', dtype=str), log, by_scene=(tn == '3-13'))

    tpl_p = next(p for p in body.iter(NS + 'p') if p.find('.//' + NS + 'drawing') is not None)
    tpl_drawing = tpl_p.find('.//' + NS + 'drawing')
    if not any(e.get('Extension', '').lower() == 'png' for e in ct):
        etree.SubElement(ct, '{%s}Default' % ct.nsmap[None], Extension='png', ContentType='image/png')
    for cap, png in FIGS.items():
        path = os.path.join(a.results, png)
        ph = next((p for p in body.findall(NS + 'p') if text(p).startswith('【图待绘制】')
                   and p.getnext() is not None and text(p.getnext()).startswith(cap)), None)
        if not os.path.exists(path) or ph is None:
            log.append('%s: 无图或未找到占位段，跳过' % cap.strip())
            continue
        nrel += 1
        rid = 'rIdCh3%d' % nrel
        name = 'media/ch3_%s' % png
        rel = etree.SubElement(rels, '{%s}Relationship' % PKG_REL)
        rel.set('Id', rid); rel.set('Type', R_NS + '/image'); rel.set('Target', name)
        add_drawing(ph, tpl_drawing, rid, path, nrel)
        media.append((('word/' + name), open(path, 'rb').read()))
        log.append('%s: 已插入 %s' % (cap.strip(), png))

    left = sum(1 for t in body.iter(NS + 't') if t.text == PLACEHOLDER)
    xml = etree.tostring(root, xml_declaration=True, encoding='UTF-8', standalone=True)
    with zipfile.ZipFile(a.out, 'w', zipfile.ZIP_DEFLATED) as zout:
        for it in zin.infolist():
            data = zin.read(it.filename)
            if it.filename == 'word/document.xml':
                data = xml
            elif it.filename == 'word/_rels/document.xml.rels':
                data = etree.tostring(rels, xml_declaration=True, encoding='UTF-8', standalone=True)
            elif it.filename == '[Content_Types].xml':
                data = etree.tostring(ct, xml_declaration=True, encoding='UTF-8', standalone=True)
            zout.writestr(it, data)
        for n, d in media:
            zout.writestr(n, d)
    print('\n'.join(log))
    print('共填入 %d 格；仍为“待测”的格: %d；输出: %s' % (total, left, a.out))
    if left:
        print('提示: 仍有 %d 个“待测”，说明该场景的日志尚未提供。' % left)


if __name__ == '__main__':
    main()
