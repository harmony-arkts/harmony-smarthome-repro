# -*- coding: utf-8 -*-
"""从 ../实测日志对照/2_参考日志_完整仿真/ 的日志重新计算论文 3.3.3、3.3.4 节的表格、正文数字和插图，并与论文逐项比对。
用法: python3 verify_thesis.py <论文.docx>
"""
import copy
import io
import os
import re
import sys
import zipfile

import numpy as np
import pandas as pd
from lxml import etree
from PIL import Image

import analyze as A
from exp_common import SCENARIOS, STRATEGIES, STRATEGY_ORDER, fmt_p, wilcoxon_signed_rank

W = '{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
A_NS = '{http://schemas.openxmlformats.org/drawingml/2006/main}'
R_ATTR = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}embed'
HERE = os.path.dirname(os.path.abspath(__file__))
LOGS = os.path.join(HERE, '..', '实测日志对照', '2_参考日志_完整仿真')
docx_path = sys.argv[1]

# ---------------- 读论文 ----------------
z = zipfile.ZipFile(docx_path)
root = etree.fromstring(z.read('word/document.xml'))
body = root.find(W + 'body')
relmap = {r.get('Id'): r.get('Target') for r in etree.fromstring(z.read('word/_rels/document.xml.rels'))}


def text(e):
    return ''.join(x.text or '' for x in e.iter(W + 't'))


def cap(prefix):
    return [p for p in body.findall(W + 'p') if text(p).startswith(prefix) and p.find(W + 'bookmarkStart') is not None][0]


def table(prefix):
    return [[text(tc).strip() for tc in tr.findall(W + 'tc')] for tr in cap(prefix).getnext().findall(W + 'tr')][1:]


THESIS = '\n'.join(text(p) for p in body.iter(W + 'p'))
REPORT = []


def check(name, got, want):
    ok = got == want
    REPORT.append((ok, name, str(got), str(want)))
    return ok


def in_thesis(name, s):
    ok = s in THESIS
    REPORT.append((ok, name, s, '正文中出现' if ok else '正文中未找到'))
    return ok


# ---------------- 读日志 ----------------
CACHE = {}


def cfg(name):
    if name not in CACHE:
        CACHE[name] = A.load(os.path.join(LOGS, name))
    return CACHE[name]


def pr_of(name):
    c, sw, win, _ = cfg(name)
    return A.per_run(c, sw, win)


PR = {}
for name in ['main', 'sens/theta0.02_c5', 'sens/theta0.10_c5', 'sens/noise0.5_c0', 'sens/noise0.5_c5', 'sens/noise1.0_c0', 'sens/noise1.0_c5', 'sens/twowifi_c5']:
    PR[name] = pr_of(name)
main = PR['main']
c_main = cfg('main')[0]


def m(pr, sc, st, col):
    return pr[(pr.scenario == sc) & (pr.strategy == st)][col]


def ms(x):      # 与论文表格相同的格式：均值 ± 标准差
    return '%.1f ± %.1f' % (x.mean(), x.std(ddof=1))


def mm(x):
    return '%.2f ± %.2f' % (x.mean(), x.std(ddof=1))


def drop(a, b):
    return 100.0 * (b - a) / b


# ---------------- 1. 表 3-10 ----------------
t10 = table('表 3-10 ')
k = 0
for sc in A.SHORT:
    for st in STRATEGY_ORDER:
        cells = t10[k]
        k += 1
        check('表3-10 %s/%s P95' % (SCENARIOS[sc], STRATEGIES[st]), cells[2], ms(m(main, sc, st, 'p95')))
        check('表3-10 %s/%s P99' % (SCENARIOS[sc], STRATEGIES[st]), cells[3], ms(m(main, sc, st, 'p99')))
        check('表3-10 %s/%s 丢包率' % (SCENARIOS[sc], STRATEGIES[st]), cells[4], mm(m(main, sc, st, 'loss_pct')))
        check('表3-10 %s/%s 切换次数' % (SCENARIOS[sc], STRATEGIES[st]), cells[5], '%.1f' % m(main, sc, st, 'n_switch').mean())

# ---------------- 2. 表 3-11：Wilcoxon 检验 ----------------
t11 = {r[0]: r[1:] for r in table('表 3-11 ')}
for st in STRATEGY_ORDER[:-1]:
    for j, sc in enumerate(A.SHORT):
        a = m(main, sc, 'proposed', 'p95')
        b = m(main, sc, st, 'p95')
        check('表3-11 %s/%s p 值' % (SCENARIOS[sc], STRATEGIES[st]), t11[STRATEGIES[st]][j], fmt_p(wilcoxon_signed_rank(a, b)[0]))

# ---------------- 3. 表 3-12：探测噪声与冷却期 ----------------
t12 = table('表 3-12 ')
rows12 = [('0.2 / 0.15', 'threshold', 'main', 'threshold'), ('0.2 / 0.15', 'proposed', 'main', 'proposed'),
          ('0.5 / 0.5', 'threshold', 'sens/noise0.5_c0', 'threshold'), ('0.5 / 0.5', 'proposed', 'sens/noise0.5_c5', 'proposed'),
          ('1.0 / 1.0', 'threshold', 'sens/noise1.0_c0', 'threshold'), ('1.0 / 1.0', 'proposed', 'sens/noise1.0_c5', 'proposed')]
for r, (noise, st, src, st_src) in zip(t12, rows12):
    check('表3-12 %s/%s 行标签' % (noise, STRATEGIES[st]), '%s|%s' % (r[0], r[1]), '%s|%s' % (noise, STRATEGIES[st]))
    for j, sc in enumerate(A.SHORT):
        check('表3-12 %s/%s %s P95' % (noise, STRATEGIES[st], SCENARIOS[sc]), r[2 + 2 * j], '%.1f' % m(PR[src], sc, st_src, 'p95').mean())
        check('表3-12 %s/%s %s 切换' % (noise, STRATEGIES[st], SCENARIOS[sc]), r[3 + 2 * j], '%.1f' % m(PR[src], sc, st_src, 'n_switch').mean())

# ---------------- 4. 正文引用的数字 ----------------
mean_of = lambda sc, st, col: m(main, sc, st, col).mean()
g = main.groupby(['scenario', 'strategy'])[['n_switch', 'n_valid']].sum()
ratio = lambda sc, st: 100.0 * g.loc[(sc, st), 'n_valid'] / g.loc[(sc, st), 'n_switch']
share = (100 * c_main.groupby(['scenario', 'strategy', 'link']).size() / c_main.groupby(['scenario', 'strategy']).size())
in_thesis('稳定：固定单链路 P95', '%.1f 毫秒，本文方法为 %.1f 毫秒' % (mean_of('stable', 'fixed', 'p95'), mean_of('stable', 'proposed', 'p95')))
in_thesis('稳定：贪心切换次数与有效占比', '平均切换 %.1f 次，其中有效切换仅占 %.1f%%' % (mean_of('stable', 'greedy', 'n_switch'), ratio('stable', 'greedy')))
in_thesis('稳定：贪心 P99', 'P99 时延升至 %s 毫秒' % ('%.1f' % mean_of('stable', 'greedy', 'p99')))
in_thesis('稳定：仅阈值切换次数与有效占比', '切换次数降至 %s 次，有效切换占比升至 %.1f%%' % ('%.1f' % mean_of('stable', 'threshold', 'n_switch'), ratio('stable', 'threshold')))
in_thesis('稳定：仅阈值 P95/P99', '分别回落至 %.1f 与 %.1f 毫秒' % (mean_of('stable', 'threshold', 'p95'), mean_of('stable', 'threshold', 'p99')))
d_i, d_m = drop(mean_of('interf', 'proposed', 'p95'), mean_of('interf', 'fixed', 'p95')), drop(mean_of('move', 'proposed', 'p95'), mean_of('move', 'fixed', 'p95'))
in_thesis('干扰：固定与本文的 P95、丢包率', 'P95 时延为 %.1f 毫秒，丢包率为 %.2f%%；本文方法将二者降至 %.1f 毫秒与 %.2f%%' % (
    mean_of('interf', 'fixed', 'p95'), mean_of('interf', 'fixed', 'loss_pct'), mean_of('interf', 'proposed', 'p95'), mean_of('interf', 'proposed', 'loss_pct')))
in_thesis('干扰：下降幅度', '分别下降约 %.1f%% 与 %.0f%%' % (d_i, 100 * (1 - mean_of('interf', 'proposed', 'loss_pct') / mean_of('interf', 'fixed', 'loss_pct'))))
in_thesis('移动：下降幅度与丢包率', '下降 %.1f%%，丢包率由 %.2f%% 降至 %.2f%%' % (d_m, mean_of('move', 'fixed', 'loss_pct'), mean_of('move', 'proposed', 'loss_pct')))
in_thesis('相对贪心的 P95 降幅', 'P95 时延分别下降 %.1f%% 与 %.1f%%' % (
    drop(mean_of('interf', 'proposed', 'p95'), mean_of('interf', 'greedy', 'p95')), drop(mean_of('move', 'proposed', 'p95'), mean_of('move', 'greedy', 'p95'))))
in_thesis('相对贪心的 P99', '（%.1f 对 %.1f 毫秒、%.1f 对 %.1f 毫秒）' % (
    mean_of('interf', 'proposed', 'p99'), mean_of('interf', 'greedy', 'p99'), mean_of('move', 'proposed', 'p99'), mean_of('move', 'greedy', 'p99')))
in_thesis('轮询干扰场景 P95', '其 P95 时延为 %.1f 毫秒' % mean_of('interf', 'roundrobin', 'p95'))
in_thesis('经蓝牙传输的指令占比', '分别有 %.1f%% 与 %.1f%% 的指令经蓝牙链路传输' % (share[('interf', 'proposed', 'bt')], share[('move', 'proposed', 'bt')]))
tw = PR['sens/twowifi_c5']
in_thesis('仅两个 Wi-Fi 频段的 P95', 'P95 时延分别为 %.1f 毫秒与 %.1f 毫秒' % (m(tw, 'interf', 'proposed', 'p95').mean(), m(tw, 'move', 'proposed', 'p95').mean()))
pv = [fmt_p(wilcoxon_signed_rank(m(main, sc, 'proposed', 'p95'), m(main, sc, 'threshold', 'p95'))[0]) for sc in A.SHORT]
in_thesis('相对仅阈值的 p 值', 'p 值分别为 %s、%s 与 %s' % tuple(pv))
in_thesis('本文与仅阈值的切换次数', '%.1f 对 %.1f、%.1f 对 %.1f、%.1f 对 %.1f 次' % tuple(
    v for sc in A.SHORT for v in (mean_of(sc, 'proposed', 'n_switch'), mean_of(sc, 'threshold', 'n_switch'))))
t02, t10c = PR['sens/theta0.02_c5'], PR['sens/theta0.10_c5']
in_thesis('θ=0.1 的切换次数', '周期干扰场景降至 %.1f 次' % m(t10c, 'interf', 'proposed', 'n_switch').mean())
in_thesis('θ=0.02 的切换次数', '切换次数由 %.1f 次降至 %.1f 次' % (m(t02, 'interf', 'threshold', 'n_switch').mean(), m(t02, 'interf', 'proposed', 'n_switch').mean()))
in_thesis('θ=0.02 的 P95', 'P95 时延由 %.1f 毫秒升至 %.1f 毫秒' % (m(t02, 'interf', 'threshold', 'p95').mean(), m(t02, 'interf', 'proposed', 'p95').mean()))
n1t, n1p, n5t, n5p = PR['sens/noise1.0_c0'], PR['sens/noise1.0_c5'], PR['sens/noise0.5_c0'], PR['sens/noise0.5_c5']
in_thesis('噪声 1.0 的切换次数与 P95', '切换次数由 %.1f 次降至 %.1f 次，P95 时延由 %.1f 毫秒降至 %.1f 毫秒' % (
    m(n1t, 'stable', 'threshold', 'n_switch').mean(), m(n1p, 'stable', 'proposed', 'n_switch').mean(),
    m(n1t, 'stable', 'threshold', 'p95').mean(), m(n1p, 'stable', 'proposed', 'p95').mean()))
in_thesis('噪声 0.5 的切换次数与 P95', '（%.1f 次对 %.1f 次），但稳定负载场景的 P95 时延反而由 %.1f 毫秒升至 %.1f 毫秒' % (
    m(n5p, 'stable', 'proposed', 'n_switch').mean(), m(n5t, 'stable', 'threshold', 'n_switch').mean(),
    m(n5t, 'stable', 'threshold', 'p95').mean(), m(n5p, 'stable', 'proposed', 'p95').mean()))
in_thesis('摘要/小结/第六章的降幅', '下降 %.1f%% 至 %.1f%%' % (d_m, d_i))
in_thesis('摘要的降幅下限', '下降 %.1f%% 以上' % d_m)
in_thesis('英文摘要的降幅下限', 'by more than %.1f%%' % d_m)

# ---------------- 5. 插图：由日志重画后与论文中的图逐字节比较 ----------------
def trim(data):
    im = Image.open(io.BytesIO(data))
    im = im.convert('RGB') if im.mode not in ('RGBA', 'LA', 'P') else Image.alpha_composite(Image.new('RGBA', im.size, (255, 255, 255, 255)), im.convert('RGBA')).convert('RGB')
    w, h = im.size
    l, t, r, b = Image.eval(im.convert('L'), lambda v: 255 if v < 250 else 0).getbbox()
    px, py = max(4, int(w * 0.006)), max(4, int(h * 0.006))
    buf = io.BytesIO()
    im.crop((max(0, l - px), max(0, t - py), min(w, r + px), min(h, b + py))).save(buf, format='PNG', optimize=True)
    return buf.getvalue()


tmp = os.path.join(LOGS, '_fig_from_logs')
os.makedirs(tmp, exist_ok=True)
c, sw, win, _ = cfg('main')
A.fig_summary(main, os.path.join(tmp, 'summary.png'), '')
kk, rid = A._median_rep(main, 'interf', c)
A.fig_interf(c[(c.scenario == 'interf') & (c.rep == kk)], sw[sw.run_id == rid], win[win.run_id == rid], os.path.join(tmp, 'timeline.png'), '')
for capname, f in (('图 3-8 ', 'summary.png'), ('图 3-9 ', 'timeline.png')):
    blip = cap(capname).getprevious().find('.//' + A_NS + 'blip')
    in_docx = z.read('word/' + relmap[blip.get(R_ATTR)])
    REPORT.append((in_docx == trim(open(os.path.join(tmp, f), 'rb').read()), capname.strip() + ' 与日志重画结果一致', '论文内嵌图', '由参考日志重画的图（裁边后）'))
for f in os.listdir(tmp):
    os.remove(os.path.join(tmp, f))
os.rmdir(tmp)

# ---------------- 报告 ----------------
n_ok = sum(1 for r in REPORT if r[0])
lines = ['核对对象：%s' % docx_path, '共 %d 项，通过 %d 项，不一致 %d 项' % (len(REPORT), n_ok, len(REPORT) - n_ok), '']
for ok, name, got, want in REPORT:
    lines.append('%s %s：日志算得 %s ｜ 论文 %s' % ('通过' if ok else '不一致', name, got, want))
open(os.path.join(LOGS, 'VERIFY_REPORT.txt'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('\n'.join(lines[:2]))
for l in lines[3:]:
    if not l.startswith('通过'):
        print(l)
print('完整报告：实测日志对照/2_参考日志_完整仿真/VERIFY_REPORT.txt')
