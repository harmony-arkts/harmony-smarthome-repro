# -*- coding: utf-8 -*-
"""敏感性分析：阈值 θ、冷却期、探测噪声、候选链路对调度结果的影响。全部结果如实输出，不挑选。
用法: python3 sensitivity.py [--seeds 30] [--out sensitivity]
"""
import argparse
import os
import time

import numpy as np
import pandas as pd

import analyze as A
from simulate import P, simulate_run
from exp_common import SCENARIOS, STRATEGIES, STRATEGY_ORDER

ap = argparse.ArgumentParser()
ap.add_argument('--seeds', type=int, default=30)
ap.add_argument('--out', default='sensitivity')
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)


def run(over, strat=('threshold', 'proposed'), seeds=a.seeds):
    """在参数覆盖下跑所有场景，返回每次仿真的 P95 与切换次数。"""
    Q = dict(P); Q.update(over)
    rows = []
    for sc in A.SHORT:
        for k in range(1, seeds + 1):
            for st in strat:
                cmds, sws, wins = simulate_run(sc, st, k, Q)
                c = pd.DataFrame(cmds, columns=A.COMMANDS_COLS)
                for col in ('send_ms', 'latency_ms'):        # 与 analyze.load 一致：丢失指令的时延为空
                    c[col] = pd.to_numeric(c[col], errors='coerce')
                pr = A.per_run(c, pd.DataFrame(sws, columns=A.SWITCHES_COLS),
                               pd.DataFrame(wins, columns=A.WINDOWS_COLS) if wins else None)
                r = pr.iloc[0]
                rows.append([sc, st, k, float(r.p95), float(r.p99), float(r.n_switch), float(r.loss_pct)])
    return pd.DataFrame(rows, columns=['scenario', 'strategy', 'rep', 'p95', 'p99', 'n_switch', 'loss_pct'])


def summarise(df, tag):
    g = df.groupby(['scenario', 'strategy']).agg(p95=('p95', 'mean'), p95_sd=('p95', 'std'), p99=('p99', 'mean'),
                                                 sw=('n_switch', 'mean'), loss=('loss_pct', 'mean')).reset_index()
    g.insert(0, 'config', tag)
    return g


out, detail = [], []
grids = [('θ 与冷却期（候选链路含蓝牙）', True, ('theta',), 'cooldown_s', [0.02, 0.05, 0.10, 0.20], [0, 2.5, 5.0, 10.0]),
         ('θ 与冷却期（候选链路仅两个 Wi-Fi 频段）', False, ('theta',), 'cooldown_s', [0.02, 0.05, 0.10, 0.20], [0, 2.5, 5.0, 10.0]),
         ('探测噪声与冷却期（仅两个 Wi-Fi 频段，θ=0.05）', False, ('probe_rtt_sigma', 'probe_bw_sigma'), 'cooldown_s', [0.2, 0.5, 1.0], [0, 5.0]),
         ('探测噪声与冷却期（含蓝牙，θ=0.05）', True, ('probe_rtt_sigma', 'probe_bw_sigma'), 'cooldown_s', [0.2, 0.5, 1.0], [0, 5.0])]
for title, use_bt, xkeys, ckey, xs, cs in grids:
    print('==', title, flush=True)
    for x in xs:
        for c in cs:
            over = {k: x for k in xkeys}
            over.update({ckey: c, 'use_bt': use_bt})
            assert all(k in P for k in over), over
            t = time.time()
            df = run(over)
            tag = '%s 蓝牙=%s' % (', '.join('%s=%g' % (k.replace('_sigma', '_σ'), x) for k in xkeys) + (', %s=%g' % (ckey, c) if ckey else ''), '是' if use_bt else '否')
            s = summarise(df, tag); out.append(s)
            df.insert(0, 'config', tag); detail.append(df)
            line = s[s.strategy == 'proposed'].set_index('scenario')
            base = s[s.strategy == 'threshold'].set_index('scenario')
            print('  %-44s' % tag + '  '.join('%s: P95 本文 %.1f / 仅阈值 %.1f，切换 %.1f / %.1f' % (
                SCENARIOS[k][:2], line.loc[k, 'p95'], base.loc[k, 'p95'], line.loc[k, 'sw'], base.loc[k, 'sw']) for k in A.SHORT)
                  + '  (%.0fs)' % (time.time() - t), flush=True)
S = pd.concat(out, ignore_index=True)
S['scenario'] = S.scenario.map(SCENARIOS); S['strategy'] = S.strategy.map(STRATEGIES)
S.to_csv(os.path.join(a.out, 'summary.csv'), index=False, encoding='utf-8-sig')
pd.concat(detail, ignore_index=True).to_csv(os.path.join(a.out, 'per_run.csv'), index=False)
print('写出', a.out)
