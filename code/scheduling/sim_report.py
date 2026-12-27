# -*- coding: utf-8 -*-
"""把 simulate.py + analyze.py 的仿真结果整理成论文 3.3.3 节用的两张表和两张图。
用法: python3 sim_report.py --results sim_out
"""
import argparse
import os

import pandas as pd

import analyze as A
from exp_common import SCENARIOS, STRATEGIES, STRATEGY_ORDER

SHORT = ['stable', 'interf', 'move']


def ms(x):
    return '%.1f ± %.1f' % (x.mean(), x.std(ddof=1))


def pct(x):
    return '%.2f ± %.2f' % (x.mean(), x.std(ddof=1))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--results', default='sim_out')
    a = ap.parse_args()
    pr = pd.read_csv(os.path.join(a.results, 'per_run_metrics.csv'))
    rows = []
    for sc in SHORT:
        for st in STRATEGY_ORDER:
            g = pr[(pr.scenario == sc) & (pr.strategy == st)]
            rows.append([SCENARIOS[sc], STRATEGIES[st], ms(g.p50), ms(g.p95), ms(g.p99), pct(g.loss_pct), '%.1f' % g.n_switch.mean()])
    pd.DataFrame(rows, columns=['场景', '调度方案', 'P50 时延（ms）', 'P95 时延（ms）', 'P99 时延（ms）', '丢包率（%）', '切换次数']).to_csv(
        os.path.join(a.results, 'sim_table_results.csv'), index=False, encoding='utf-8-sig')
    T = A.build_tables(pr)
    T['3-14'].to_csv(os.path.join(a.results, 'sim_table_p.csv'), index=False, encoding='utf-8-sig')
    c, sw, win, _ = A.load(a.results)
    pr2 = A.per_run(c, sw, win)
    A.fig_summary(pr2, os.path.join(a.results, 'fig_sim_summary.png'), '')
    k, rid = A._median_rep(pr2, 'interf', c)
    A.fig_interf(c[(c.scenario == 'interf') & (c.rep == k)], sw[sw.run_id == rid], win[win.run_id == rid],
                 os.path.join(a.results, 'fig_sim_timeline.png'), '')
    # 有效切换占比，供正文引用
    g = pr.groupby(['scenario', 'strategy'])[['n_switch', 'n_valid']].sum()
    ratio = (100 * g.n_valid / g.n_switch).round(1)
    ratio.to_csv(os.path.join(a.results, 'sim_valid_ratio.csv'), encoding='utf-8-sig')
    print(rows and pd.DataFrame(rows, columns=['场景', '方案', 'P50', 'P95', 'P99', '丢包', '切换']).to_string(index=False))
    print(T['3-14'].to_string(index=False))
    print(ratio.unstack().to_string())


if __name__ == '__main__':
    main()
