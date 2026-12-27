import os, shutil, sys, subprocess
import numpy as np
import pandas as pd

T = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, T)
OUT = '/tmp/ch3/recheck'
shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(OUT)
print('重跑主实验（5 策略 × 3 场景 × 30 种子）…', flush=True)
subprocess.run([sys.executable, os.path.join(T, 'simulate.py'), '--out', OUT, '--seeds', '30'], check=True,
               stdout=subprocess.DEVNULL)
import analyze as A
from simulate import P, simulate_run
from exp_common import wilcoxon_signed_rank

c, sw, win, _ = A.load(OUT)
pr = A.per_run(c, sw, win)
c = c.copy()
c['t'] = (c.send_ms - c.groupby('run_id').send_ms.transform('min')) / 1000.0
win = win.copy()
win['t0'] = (win.start_ms - win.groupby('run_id').start_ms.transform('min')) / 1000.0


def show(name, got, thesis):
    print('  %-38s 重跑=%-22s 论文=%s' % (name, got, thesis))


print('== 1. 聚合结果')
for sc, st, col, th in [('interf', 'fixed', 'p95', '117.7'), ('interf', 'fixed', 'loss_pct', '2.22'),
                        ('interf', 'fixed', 'p99', '197.6'), ('interf', 'roundrobin', 'p95', '76.2'),
                        ('interf', 'roundrobin', 'loss_pct', '0.87'), ('move', 'fixed', 'p95', '51.1')]:
    g = pr[(pr.scenario == sc) & (pr.strategy == st)][col]
    show('%s/%s %s' % (sc, st, col), '%.1f ± %.1f' % (g.mean(), g.std(ddof=1)), th)

print('== 2. 精确 Wilcoxon（若本机有 scipy）')
try:
    from scipy.stats import wilcoxon as swx
    for sc, th in [('stable', '0.064'), ('interf', '0.670'), ('move', '0.625')]:
        a = pr[(pr.scenario == sc) & (pr.strategy == 'proposed')][['rep', 'p95']]
        b = pr[(pr.scenario == sc) & (pr.strategy == 'threshold')][['rep', 'p95']]
        mg = a.merge(b, on='rep', suffixes=('_a', '_b'))
        d = mg.p95_a - mg.p95_b
        nz = d[d != 0]
        try:
            p_exact = swx(mg.p95_a, mg.p95_b, method='exact').pvalue
        except Exception as e:
            p_exact = float('nan')
        p_approx = swx(mg.p95_a, mg.p95_b, method='approx').pvalue
        show(sc + ' p 值', 'exact %.3f / approx %.3f' % (p_exact, p_approx), th)
        show(sc + ' 差值中位数/均值/非零配对', '%.2f / %+.2f / %d' % (d.median(), d.mean(), len(nz)),
             '0 / %s / %s' % ({'stable': '+0.06', 'interf': '+0.11', 'move': '-0.01'}[sc],
                             {'stable': '10', 'interf': '14', 'move': '4'}[sc]))
except ImportError:
    print('  本机无 scipy，跳过')

print('== 3. 固定单链路：干扰区间内外的丢包率')
f = c[(c.scenario == 'interf') & (c.strategy == 'fixed')].merge(win, on='run_id', how='left')
inw = np.zeros(len(f), dtype=bool)
for rid, g in f.groupby('run_id'):
    w = win[win.run_id == rid]
    m = np.zeros(len(g), dtype=bool)
    for _, r in w.iterrows():
        m |= (g.send_ms >= r.start_ms) & (g.send_ms < r.end_ms)
    inw[f.run_id == rid] = m
lost = f.latency_ms.isna()
show('区间内丢包率', '%.2f%%' % (100 * lost[inw].mean()), '4.23%')
show('区间外丢包率', '%.2f%%' % (100 * lost[~inw].mean()), '0.21%')

print('== 4. 轮询切换在干扰区间内的表现')
r = c[(c.scenario == 'interf') & (c.strategy == 'roundrobin')].merge(win, on='run_id', how='left')
inw2 = np.zeros(len(r), dtype=bool)
for rid, g in r.groupby('run_id'):
    w = win[win.run_id == rid]
    m = np.zeros(len(g), dtype=bool)
    for _, x in w.iterrows():
        m |= (g.send_ms >= x.start_ms) & (g.send_ms < x.end_ms)
    inw2[r.run_id == rid] = m
sub = r[inw2]
show('区间内经 5 GHz 发出的指令占比', '%.1f%%' % (100 * (sub.link == '5g').mean()), '33.3%')
show('区间内丢包率', '%.2f%%' % (100 * sub.latency_ms.isna().mean()), '1.53%')

print('== 5. 本文方法：离开/切回 5 GHz 的时延')
onsets, backs = [], []
for rid, g in sw[(sw.run_id.str.startswith('interf_proposed'))].groupby('run_id'):
    w = win[win.run_id == rid].sort_values('start_ms')
    g = g.sort_values('ts_ms')
    for _, x in w.iterrows():
        after = g[(g.ts_ms >= x.start_ms) & (g.from_link == '5g')]
        if len(after):
            onsets.append((after.iloc[0].ts_ms - x.start_ms) / 1000.0)
        back = g[(g.ts_ms >= x.end_ms) & (g.to_link == '5g')]
        if len(back):
            backs.append((back.iloc[0].ts_ms - x.end_ms) / 1000.0)
show('干扰开始后离开 5 GHz 的平均时延', '%.2f s（n=%d）' % (np.mean(onsets), len(onsets)), '0.26 s')
show('干扰结束后切回 5 GHz 的中位时延', '%.1f s（n=%d）' % (np.median(backs), len(backs)), '3.3 s')

print('== 6. 种子 22 的一次仿真')
for st, th in [('proposed', '12 次'), ('greedy', '54 次')]:
    rid = 'interf_%s_22' % st
    g = sw[sw.run_id == rid]
    w = win[win.run_id == rid]
    inwin = 0
    for _, s in g.iterrows():
        if ((w.start_ms <= s.ts_ms) & (s.ts_ms < w.end_ms)).any():
            inwin += 1
    show(rid + ' 切换次数', '%d（干扰区间内 %d）' % (len(g), inwin), th)
g = sw[sw.run_id == 'interf_proposed_22'].sort_values('ts_ms')
w = win[win.run_id == 'interf_proposed_22'].sort_values('start_ms')
onset22, back22 = [], []
for _, x in w.iterrows():
    after = g[(g.ts_ms >= x.start_ms) & (g.from_link == '5g')]
    if len(after):
        onset22.append((after.iloc[0].ts_ms - x.start_ms) / 1000.0)
    back = g[(g.ts_ms >= x.end_ms) & (g.to_link == '5g')]
    if len(back):
        back22.append((back.iloc[0].ts_ms - x.end_ms) / 1000.0)
show('种子22 三次干扰后的切换时延', ' '.join('%.2f' % v for v in onset22), '约 0.30 s')
show('种子22 三次切回时延', ' '.join('%.1f' % v for v in back22), '2.1 / 4.5 / 2.9 s')

print('== 7. 评分与触发差值（重跑带日志的仿真）')
log = {'probes': [], 'decisions': []}
for sc in ['interf', 'move']:
    for k in range(1, 31):
        simulate_run(sc, 'proposed', k, P, log)
prb = pd.DataFrame(log['probes'], columns=__import__('simulate').PROBE_COLS)
dec = pd.DataFrame(log['decisions'], columns=__import__('simulate').DECISION_COLS)
for sc, th_med in [('interf', '0.6%'), ('move', '31.1%')]:
    d = prb[prb.run_id.str.startswith(sc)]
    show(sc + ' 2.4 GHz 窗口时延>10ms 的探测占比', '%.1f%%' % (100 * (d['win_rtt_2.4g'] > 10).mean()), th_med)
show('蓝牙评分中位数/上限', '%.3f / %.3f' % (prb.score_bt.median(), prb.score_bt.max()), '0.665 / 约 0.67')
show('2.4 GHz 评分中位数/范围', '%.3f / %.2f~%.2f' % (prb['score_2.4g'].median(), prb['score_2.4g'].min(), prb['score_2.4g'].max()),
     '0.686 / 0.48~0.75')
log2 = {'probes': [], 'decisions': []}
for k in range(1, 31):
    simulate_run('stable', 'greedy', k, P, log2)
dec2 = pd.DataFrame(log2['decisions'], columns=__import__('simulate').DECISION_COLS)
gaps = dec2[dec2.action == 'switch'].gap
show('贪心稳定场景触发切换时评分差中位数', '%.4f' % gaps.median(), '0.005')
g = pr[(pr.scenario == 'stable') & (pr.strategy == 'greedy')]
show('贪心稳定场景 切换/有效/往复', '%.1f / %.1f / %.1f' % (g.n_switch.mean(), g.n_valid.mean(), (g.n_switch - g.n_valid).mean()),
     '23.1 / 21.1% / 18.2')
print('完成。临时数据在', OUT)
