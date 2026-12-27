import os, sys, itertools
import numpy as np
import pandas as pd

T = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, T)
import analyze as A
import simulate as SM
from simulate import P, simulate_run

OUT = '/tmp/ch3/recheck'
c, sw, win, _ = A.load(OUT)
pr = A.per_run(c, sw, win)


def show(name, got, thesis):
    print('  %-40s 重跑=%-24s 论文=%s' % (name, got, thesis))


print('== A. 干扰开始时正在使用 5 GHz 的情形：离开该链路的时延')
delays, back = [], []
in5_total = in5_all = 0
for rid, w in win[win.run_id.str.startswith('interf_proposed')].groupby('run_id'):
    g = sw[sw.run_id == rid].sort_values('ts_ms')
    cmds = c[c.run_id == rid].sort_values('send_ms')
    for _, x in w.sort_values('start_ms').iterrows():
        before = cmds[cmds.send_ms < x.start_ms]
        if len(before) == 0 or before.iloc[-1].link != '5g':
            continue
        after = g[(g.ts_ms >= x.start_ms) & (g.from_link == '5g')]
        if len(after):
            delays.append((after.iloc[0].ts_ms - x.start_ms) / 1000.0)
        b = g[(g.ts_ms >= x.end_ms) & (g.to_link == '5g')]
        if len(b):
            back.append((b.iloc[0].ts_ms - x.end_ms) / 1000.0)
show('离开 5 GHz 的平均时延', '%.2f s（n=%d）' % (np.mean(delays), len(delays)), '0.26 s')
for rid, w in win[win.run_id.str.startswith('interf_proposed')].groupby('run_id'):
    cmds = c[c.run_id == rid]
    for _, x in w.iterrows():
        sub = cmds[(cmds.send_ms >= x.start_ms) & (cmds.send_ms < x.end_ms)]
        in5_total += int((sub.link == '5g').sum())
        in5_all += len(sub)
show('干扰区间内仍经 5 GHz 发出的指令占比', '%.2f%%' % (100 * in5_total / in5_all), '不足 1%')

print('== B. 探测日志：2.4 GHz 窗口时延超过阈值的比例')
log = {'probes': [], 'decisions': []}
for sc in ['interf', 'move']:
    for k in range(1, 31):
        simulate_run(sc, 'proposed', k, P, log)
prb = pd.DataFrame(log['probes'], columns=SM.PROBE_COLS)
print('   行数', len(prb), '；列名含 2.4g:', [x for x in prb.columns if '2.4' in x])
print('   run_id 前缀统计', prb.run_id.str.split('_').str[0].value_counts().to_dict())
col = 'win_rtt_2.4g'
print('   该列非空比例 %.3f，最小 %.2f 最大 %.2f' % (prb[col].notna().mean(), prb[col].min(), prb[col].max()))
for sc, th in [('interf', '0.6%'), ('move', '31.1%')]:
    d = prb[prb.run_id.str.startswith(sc)]
    show(sc + ' 窗口时延>10ms 占比（含探测初期）', '%.1f%%（n=%d）' % (100 * (d[col] > 10).mean(), len(d)), th)
    d2 = d[d.probe_idx >= 8]      # 去掉窗口尚未填满的初期
    show(sc + ' 去掉前 8 次探测后', '%.1f%%' % (100 * (d2[col] > 10).mean()), th)

print('== C. 贪心择优：触发切换时的真实评分差')
log2 = {'probes': [], 'decisions': []}
for k in range(1, 31):
    simulate_run('stable', 'greedy', k, P, log2)
dec = pd.DataFrame(log2['decisions'], columns=SM.DECISION_COLS)
gaps = []
prev_active = '5g'
for _, r in dec.iterrows():
    if r.action == 'switch':
        cur = r['score_' + prev_active]
        gaps.append(float(r['score_' + r.top_link]) - float(cur))
        prev_active = r.target
    elif r.action == 'stay':
        prev_active = r.active
show('评分差中位数', '%.4f（n=%d）' % (np.median(gaps), len(gaps)), '0.005')

print('== D. 精确符号秩检验（零差值剔除后枚举所有符号组合）')
for sc, th in [('stable', '0.064'), ('interf', '0.670'), ('move', '0.625')]:
    a = pr[(pr.scenario == sc) & (pr.strategy == 'proposed')][['rep', 'p95']]
    b = pr[(pr.scenario == sc) & (pr.strategy == 'threshold')][['rep', 'p95']]
    mg = a.merge(b, on='rep', suffixes=('_a', '_b'))
    d = (mg.p95_a - mg.p95_b).values
    nz = d[d != 0]
    ranks = A._rankdata(np.abs(nz)) if hasattr(A, '_rankdata') else None
    if ranks is None:
        from exp_common import _rankdata
        ranks = _rankdata(np.abs(nz))
    n = len(nz)
    tot = ranks.sum()
    w_obs = ranks[nz > 0].sum()
    if n <= 22:
        w = 0.0
        cnt = 0
        extreme = 0
        for signs in itertools.product([0, 1], repeat=n):
            s = float(np.dot(ranks, signs))
            cnt += 1
            if abs(s - tot / 2) >= abs(w_obs - tot / 2) - 1e-9:
                extreme += 1
        p = extreme / cnt
    else:
        p = float('nan')
    show(sc + ' 精确 p 值', '%.3f（n=%d）' % (p, n), th)
    show(sc + ' 差值中位数/均值/非零配对', '%.2f / %+.2f / %d' % (np.median(d), d.mean(), n),
         {'stable': '0 / +0.06 / 10', 'interf': '0 / +0.11 / 14', 'move': '0 / -0.01 / 4'}[sc])
