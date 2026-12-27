# -*- coding: utf-8 -*-
"""导出完整的仿真日志到 ../实测日志对照/2_参考日志_完整仿真/，使论文 3.3.3、3.3.4 节的每个数字都能从日志重新算出。

这是仿真器产生的日志，不是原型系统的实测数据，不能当作实验结果；目录带 SELFTEST 标记，fill_docx.py 会拒绝处理。
用法: python3 export_logs.py [--seeds 30]
"""
import argparse
import hashlib
import json
import os
import shutil
import time

import numpy as np
import pandas as pd

import analyze as A
from exp_common import COMMANDS_COLS, MARKER, STRATEGY_ORDER, SWITCHES_COLS, WINDOWS_COLS
from simulate import DECISION_COLS, P, PROBE_COLS, latency_mult, link_latents, simulate_run

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '实测日志对照', '2_参考日志_完整仿真')     # 论文目录下的 实测日志对照/
STATE_COLS = ['scenario', 'seed', 't_s', 'mult_5g', 'mult_2.4g', 'mult_bt', 'loss_5g', 'loss_2.4g', 'loss_bt', 'event']

# (目录, 相对默认参数的改动, 参与的策略, 是否导出逐次探测与决策记录)
# 冷却期为 0 时“本文方法”与“仅阈值切换”完全等价，这类配置只导出后者。
CONFIGS = [
    ('main', {}, STRATEGY_ORDER, True),
    ('sens/theta0.02_c0', dict(theta=0.02, cooldown_s=0.0), ['threshold'], False),
    ('sens/theta0.02_c5', dict(theta=0.02), ['threshold', 'proposed'], False),
    ('sens/theta0.10_c5', dict(theta=0.10), ['threshold', 'proposed'], False),
    ('sens/noise0.5_c0', dict(probe_rtt_sigma=0.5, probe_bw_sigma=0.5, cooldown_s=0.0), ['threshold'], False),
    ('sens/noise0.5_c5', dict(probe_rtt_sigma=0.5, probe_bw_sigma=0.5), ['threshold', 'proposed'], False),
    ('sens/noise1.0_c0', dict(probe_rtt_sigma=1.0, probe_bw_sigma=1.0, cooldown_s=0.0), ['threshold'], False),
    ('sens/noise1.0_c5', dict(probe_rtt_sigma=1.0, probe_bw_sigma=1.0), ['threshold', 'proposed'], False),
    ('sens/twowifi_c5', dict(use_bt=False), ['threshold', 'proposed'], False),
]


def to_num(df):
    for col in ('send_ms', 'latency_ms'):
        df[col] = pd.to_numeric(df[col], errors='coerce')
    df.loc[df.latency_ms > A.LOSS_TIMEOUT_MS, 'latency_ms'] = np.nan      # 与 analyze.load 一致：超过 500 ms 记为丢失
    return df


def run_metrics(cmds, sws, wins):
    c = to_num(pd.DataFrame(cmds, columns=COMMANDS_COLS))
    sw = pd.DataFrame(sws, columns=SWITCHES_COLS)
    win = pd.DataFrame(wins, columns=WINDOWS_COLS)
    return A.per_run(c, sw if len(sw) else None, win if len(win) else None)
    return pr


def dump(rows, cols, path, manifest, note):
    df = pd.DataFrame(rows, columns=cols)
    df.to_csv(path + '.gz', index=False, compression='gzip')
    h = hashlib.md5(open(path + '.gz', 'rb').read()).hexdigest()
    manifest.append('%-28s %9d 行 %4d 列  %7.1f MB  md5 %s  %s' % (
        os.path.relpath(path + '.gz', OUT), len(df), len(cols), os.path.getsize(path + '.gz') / 1e6, h, note))


def link_state(Q, seeds):
    """链路状态的真值（与策略无关）：每个时刻各链路的时延倍数与附加丢包率。"""
    rows = []
    for sc in A.SHORT:
        t = np.arange(int(Q['duration_s'] / Q['step_s'])) * Q['step_s']
        for k in range(1, seeds + 1):
            L = link_latents(np.random.default_rng(k), sc, Q)
            mult, loss, _ = latency_mult(sc, L, Q)
            on = np.zeros(len(t), dtype=bool)
            for s, e in L['windows']:
                on |= (t >= s) & (t < e)
            for i, tt in enumerate(t):
                rows.append([sc, k, round(float(tt), 1), round(float(mult[0, i]), 4), round(float(mult[1, i]), 4), round(float(mult[2, i]), 4),
                             round(float(loss[0, i]), 4), round(float(loss[1, i]), 4), round(float(loss[2, i]), 4),
                             (1 if on[i] else 0) if sc != 'move' else round(float((mult[0, i] - 1) / (Q['move_mult']['5g'] - 1)), 3)])
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seeds', type=int, default=30)
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    for item in [n for n, _, _, _ in CONFIGS] + ['MANIFEST.txt', 'params.json', MARKER]:      # 只清理本脚本生成的内容，保留 README.md 等
        shutil.rmtree(os.path.join(OUT, item), ignore_errors=True)
        if os.path.exists(os.path.join(OUT, item)):
            os.remove(os.path.join(OUT, item))
    open(os.path.join(OUT, MARKER), 'w', encoding='utf-8').write(
        '【仿真日志，非实测数据】本目录全部由 simulate.py 生成，只用于与实测日志对照和复算论文数字，不得作为实验结果写入论文。\n')
    manifest, params = [], {}
    for name, over, strats, full in CONFIGS:
        t0 = time.time()
        d = os.path.join(OUT, name)
        os.makedirs(d)
        Q = dict(P)
        Q.update(over)
        cmds, sws, wins, probes, decisions = [], [], [], [], []
        for sc in A.SHORT:
            for k in range(1, a.seeds + 1):
                for st in strats:
                    log = {'probes': probes, 'decisions': decisions} if full else None
                    c, s, w = simulate_run(sc, st, k, Q, log)
                    cmds += c; sws += s; wins += w
        dump(cmds, COMMANDS_COLS, os.path.join(d, 'commands.csv'), manifest, '每条控制指令一行；latency_ms 为空表示丢失')
        dump(sws, SWITCHES_COLS, os.path.join(d, 'switches.csv'), manifest, '每次链路切换一行')
        dump(wins, WINDOWS_COLS, os.path.join(d, 'windows.csv'), manifest, '每个干扰区间一行（仅周期干扰场景）')
        if full:
            dump(probes, PROBE_COLS, os.path.join(d, 'probes.csv'), manifest, '每个探测周期一行：原始测量值、窗口均值、评分')
            dump(decisions, DECISION_COLS, os.path.join(d, 'decisions.csv'), manifest, '每个探测周期一行：活跃链路、评分、冷却状态、决策')
            dump(link_state(Q, a.seeds), STATE_COLS, os.path.join(d, 'link_state.csv'), manifest, '链路状态真值（与策略无关）')
        pr = run_metrics(cmds, sws, wins)
        pr.to_csv(os.path.join(d, 'per_run_metrics.csv.gz'), index=False, encoding='utf-8-sig', compression='gzip')
        params[name] = dict(params=Q, strategies=strats, seeds=a.seeds, thesis_use={
            'main': '表 3-10、表 3-11、图 3-8、图 3-9、3.3.3 节正文',
            'sens/theta0.02_c0': '3.3.4 节：θ=0.02 时仅阈值切换的切换次数与 P95',
            'sens/theta0.02_c5': '3.3.4 节：θ=0.02 时本文方法的切换次数与 P95',
            'sens/theta0.10_c5': '3.3.4 节：θ=0.1 时的切换次数',
            'sens/noise0.5_c0': '表 3-12：噪声 0.5 的仅阈值切换',
            'sens/noise0.5_c5': '表 3-12：噪声 0.5 的本文方法',
            'sens/noise1.0_c0': '表 3-12：噪声 1.0 的仅阈值切换',
            'sens/noise1.0_c5': '表 3-12：噪声 1.0 的本文方法',
            'sens/twowifi_c5': '3.3.3 节：候选链路仅两个 Wi-Fi 频段时的 P95',
        }[name])
        print('%-22s %d 次仿真，指令 %d 条，切换 %d 次  (%.0fs)' % (name, len(pr), len(cmds), len(sws), time.time() - t0), flush=True)
    json.dump(params, open(os.path.join(OUT, 'params.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1, default=str)
    open(os.path.join(OUT, 'MANIFEST.txt'), 'w', encoding='utf-8').write(
        '仿真日志清单（非实测数据）。由 export_logs.py 生成，seeds=%d。\n\n' % a.seeds + '\n'.join(manifest) + '\n')
    print('输出', OUT)


if __name__ == '__main__':
    main()
