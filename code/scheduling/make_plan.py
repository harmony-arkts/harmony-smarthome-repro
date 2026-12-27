# -*- coding: utf-8 -*-
"""生成测试顺序表 run_plan.csv：每轮内五种策略随机排序，三种场景各 30 轮，另加 24 小时长测。
用法: python3 make_plan.py [--rounds 30] [--seed 2026] [--out run_plan.csv]
"""
import argparse
import csv
import datetime
import random

from exp_common import SCENARIOS, STRATEGIES, STRATEGY_ORDER

SHORT_MIN = 3
LONG_H = 24


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--rounds', type=int, default=30)
    ap.add_argument('--seed', type=int, default=2026)
    ap.add_argument('--out', default='run_plan.csv')
    ap.add_argument('--start', default='', help='开始时间，如 "2026-12-01 09:00"')
    a = ap.parse_args()
    rng = random.Random(a.seed)
    rows = []
    for k in range(1, a.rounds + 1):
        for sc in ['stable', 'interf', 'move']:
            order = STRATEGY_ORDER[:]
            rng.shuffle(order)
            for st in order:
                rows.append([sc, st, k, '%s_%s_%02d' % (sc, st, k), SHORT_MIN * 60])
    for st in ['fixed', 'greedy', 'proposed']:
        rows.append(['long', st, 1, 'long_%s_01' % st, LONG_H * 3600])
    t = datetime.datetime.strptime(a.start, '%Y-%m-%d %H:%M') if a.start else None
    out = []
    for sc, st, k, rid, sec in rows:
        out.append([rid, sc, SCENARIOS[sc], st, STRATEGIES[st], k,
                    (t.strftime('%Y-%m-%d %H:%M') if t else ''), sec // 60])
        if t:
            t += datetime.timedelta(minutes=max(1, sec // 60) + 1)
    with open(a.out, 'w', newline='', encoding='utf-8-sig') as f:
        w = csv.writer(f)
        w.writerow(['run_id', 'scenario', '场景', 'strategy', '策略', '轮次', '计划开始', '预计耗时(分钟)'])
        w.writerows(out)
    print('已生成 %s：%d 次短测（约 %.1f 小时）+ 3 次 24 小时长测' % (
        a.out, len(rows) - 3, (len(rows) - 3) * SHORT_MIN / 60.0))


if __name__ == '__main__':
    main()
