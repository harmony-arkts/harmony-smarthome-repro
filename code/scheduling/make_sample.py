# -*- coding: utf-8 -*-
"""生成一套“日志样例”，供在原型系统上实测时对照格式。

样例由 simulate.py 的仿真器产生，按设备端的写法拆成“每次测试一组 CSV”，另附信号强度样例。
全部是仿真/合成的数据，不是实测，不能写入论文：目录里带标记文件，fill_docx.py 会拒绝处理。

用法: python3 make_sample.py
输出: ../实测日志对照/1_参考日志样例/（日志样例）及其下的 分析结果示例/（用 analyze.py 处理样例得到的结果）
"""
import os
import shutil

import numpy as np
import pandas as pd

import analyze as A
from exp_common import COMMANDS_COLS, MARKER, RSSI_COLS, STRATEGY_ORDER, SWITCHES_COLS, WINDOWS_COLS
from simulate import P, simulate_run

HERE = os.path.dirname(os.path.abspath(__file__))
LOGS = os.path.join(HERE, '..', '实测日志对照', '1_参考日志样例')            # 论文目录下的 实测日志对照/
RES = os.path.join(LOGS, '分析结果示例')
REP = 1                      # 样例只取第 1 轮：3 种场景 × 5 种策略 = 15 次测试
T0 = 1793600400000           # 样例用的时间基准（毫秒时间戳）


def write(df, rid, kind, cols):
    """按设备端写法：每次测试一个文件 <run_id>_<kind>.csv；没有记录的文件不写。"""
    d = df[df.run_id == rid]
    if len(d):
        d[cols].to_csv(os.path.join(LOGS, '%s_%s.csv' % (rid, kind)), index=False)


def main():
    for d in (LOGS, RES):
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(d)
    open(os.path.join(LOGS, MARKER), 'w', encoding='utf-8').write(
        '【样例，非实测数据】本目录的 CSV 由仿真器生成，只用于说明日志格式和对照，不是实验结果，不得写入论文。\n')
    np.random.seed(1)

    frames = []
    for sc in A.SHORT:          # stable / interf / move
        for st in STRATEGY_ORDER:
            cmds, sws, wins = simulate_run(sc, st, REP, P)
            c = pd.DataFrame(cmds, columns=COMMANDS_COLS)
            off = T0 - int(c.send_ms.min())            # 时间统一平移到样例基准
            c['send_ms'] = (c.send_ms + off).astype('int64')
            rid = c.run_id.iloc[0]
            write(c, rid, 'commands', COMMANDS_COLS)
            frames.append(c)
            if len(sws):
                s = pd.DataFrame(sws, columns=SWITCHES_COLS)
                s['ts_ms'] = (s.ts_ms + off).astype('int64')
                write(s, rid, 'switches', SWITCHES_COLS)
            if len(wins):
                w = pd.DataFrame(wins, columns=WINDOWS_COLS)
                w['start_ms'] = (w.start_ms + off).astype('int64')
                w['end_ms'] = (w.end_ms + off).astype('int64')
                write(w, rid, 'windows', WINDOWS_COLS)
    c = pd.concat(frames, ignore_index=True)

    # 信号强度样例（仅设备移动场景）：每秒一条。形状由固定单链路方案同一时刻的时延倍数反推，属于示意。
    fixed = c[(c.scenario == 'move') & (c.strategy == 'fixed')].copy()
    sec = (fixed.send_ms // 1000 * 1000).astype(int)
    lat = pd.to_numeric(fixed.latency_ms, errors='coerce')          # 丢失的指令时延为空，不参与
    mult = (lat.groupby(sec).median() / P['base_ms']['5g']).clip(1.0, P['move_mult']['5g'])
    rss = []
    for rid, g in c[c.scenario == 'move'].groupby('run_id', sort=False):
        for ts in range(T0, T0 + int(P['duration_s'] * 1000), 1000):
            m = float(mult.get(ts, 1.0))
            m2 = 1 + (m - 1) * (P['move_mult']['2.4g'] - 1) / (P['move_mult']['5g'] - 1)
            rss.append([rid, ts, round(-45 - 12 * np.log10(m) + np.random.normal(0, 1.5), 1),
                        round(-57 - 12 * np.log10(m2) + np.random.normal(0, 1.5), 1),
                        round(-68 + np.random.normal(0, 1.5), 1)])
    r = pd.DataFrame(rss, columns=RSSI_COLS)
    for rid, g in r.groupby('run_id', sort=False):
        write(g, rid, 'rssi', RSSI_COLS)

    A.analyze(LOGS, RES, note='样例数据（非实测）')
    print('日志样例 %s：%d 个文件，指令记录 %d 条' % (os.path.relpath(LOGS, HERE), len(os.listdir(LOGS)), len(c)))
    print('分析结果示例 %s' % os.path.relpath(RES, HERE))


if __name__ == '__main__':
    main()
