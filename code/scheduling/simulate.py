# -*- coding: utf-8 -*-
"""第三章 3.3.3 节：多链路调度策略的离散事件仿真。

这是真实运行的仿真程序：输出是仿真结果，不是原型系统的实测数据，论文中按“仿真”表述。
参数在 P 中一次给定；同一随机种子下，五种策略共用同一组链路随机量（公共随机数），结果构成配对样本。

用法: python3 simulate.py --out sim_out [--seeds 30]
输出（与 analyze.py 的日志格式一致）: commands.csv / switches.csv / windows.csv
"""
import argparse
import os
from collections import deque

import numpy as np
import pandas as pd

from exp_common import COMMANDS_COLS, SWITCHES_COLS, WINDOWS_COLS, STRATEGY_ORDER, LINKS

# ---------------- 仿真参数（运行前一次给定，不按结果回调） ----------------
P = dict(
    step_s=0.1,            # 指令周期 100 ms，每步一条指令
    duration_s=180,        # 单次仿真时长
    probe_s=0.2,           # 探测周期（沿用 3.2.2 节）
    base_ms={'5g': 4.5, '2.4g': 6.5, 'bt': 20.0},   # 基准时延中位数；5 GHz 取自 3.3.2 节实测，其余为假设
    base_sigma=0.30,       # 基准时延对数标准差
    spike_prob=0.01,       # 随机竞争导致时延尖峰的概率
    spike_mult=4.0,
    base_loss=0.002,       # 基准丢包率 0.2%
    walk_sd=0.15,          # 稳定场景：时延倍数的随机游动标准差（对数域）
    walk_phi=0.95,         # 游动的自回归系数（每秒）
    interf_mult=12.0,      # 周期干扰：5 GHz 时延倍数
    interf_sigma=0.60,
    interf_loss=0.04,      # 周期干扰：5 GHz 附加丢包率 4%
    interf_on_s=30.0, interf_off_s=30.0, interf_jitter_s=2.0,
    move_period_s=60.0,    # 设备移动：往返一趟 60 s，一半时间在墙体遮挡后
    move_mult={'5g': 10.0, '2.4g': 2.5, 'bt': 1.0},   # 完全遮挡时的时延倍数
    move_loss={'5g': 0.03, '2.4g': 0.005, 'bt': 0.0},
    bw_max={'5g': 600.0, '2.4g': 200.0, 'bt': 1.0},    # Mbps
    p_norm={'5g': 1.0, '2.4g': 0.9, 'bt': 0.3},        # 归一化功耗（假设）
    t_th_ms=10.0,          # 时延阈值 T_th：取表 3-1“局域网控制时延 < 10 ms”的目标值
    r_th=0.10,             # 丢包率阈值
    probe_rtt_sigma=0.20,  # 探测测量噪声（对数标准差）
    probe_bw_sigma=0.15,
    win=8, alpha=0.5,      # 滑动窗口长度（沿用 3.2.2 节）、EWMA 平滑系数（3.1.3 节）
    theta=0.05,            # 切换阈值 θ
    cooldown_s=5.0,        # 冷却期：切换后被弃用的旧链路在该时长内不再被选中（3.2.3 节）
    switch_ms=150.0,       # 一次切换的会话同步附加时延（假设）
    loss_win=25,            # 丢包率统计窗口：最近 5 s（25 次）探测
    roundrobin_s=30.0,     # 轮询切换周期
    use_bt=True,           # 蓝牙是否作为正常工作时的候选链路（False 时候选链路只有两个 Wi-Fi 频段）
)
LINKS_ = ['5g', '2.4g', 'bt']
# 日志列（export_logs.py 使用）
PROBE_COLS = (['run_id', 'probe_idx', 'ts_ms'] + ['rtt_%s' % k for k in LINKS_] + ['bw_%s' % k for k in LINKS_]
              + ['probe_lost_%s' % k for k in LINKS_] + ['win_rtt_%s' % k for k in LINKS_] + ['win_bw_%s' % k for k in LINKS_]
              + ['est_loss_%s' % k for k in LINKS_] + ['raw_score_%s' % k for k in LINKS_] + ['score_%s' % k for k in LINKS_])
DECISION_COLS = (['run_id', 'probe_idx', 'ts_ms', 'active'] + ['score_%s' % k for k in LINKS_]
                 + ['top_link', 'gap'] + ['cooling_%s' % k for k in LINKS_] + ['action', 'target'])
SCEN = ['stable', 'interf', 'move']


# ---------------- 链路状态的随机量（与策略无关） ----------------
def link_latents(rng, scenario, P):
    n = int(P['duration_s'] / P['step_s'])
    out = {}
    walk = np.zeros((3, n))
    phi_step = P['walk_phi'] ** P['step_s']
    innov = P['walk_sd'] * np.sqrt(1 - phi_step ** 2)   # 使平稳标准差等于 walk_sd（自回归系数按每秒计）
    for l in range(3):
        x = 0.0
        for t in range(n):
            x = phi_step * x + rng.normal(0, innov)
            walk[l, t] = x
    out['walk'] = walk
    out['z'] = rng.normal(0, 1, (3, n))              # 指令时延噪声
    out['spike'] = np.where(rng.random((3, n)) < P['spike_prob'], P['spike_mult'], 1.0)
    out['u'] = rng.random((3, n))                     # 指令是否丢失
    m = int(P['duration_s'] / P['probe_s'])
    out['pz'] = rng.normal(0, 1, (3, m))              # 探测时延噪声
    out['pbz'] = rng.normal(0, 1, (3, m))             # 探测带宽噪声
    out['pu'] = rng.random((3, m))                    # 探测报文是否丢失
    windows = []
    if scenario == 'interf':
        a = 0.0
        while a < P['duration_s']:
            s = a + rng.uniform(0, P['interf_jitter_s'])
            windows.append((s, min(s + P['interf_on_s'], P['duration_s'])))
            a += P['interf_on_s'] + P['interf_off_s']
    out['windows'] = windows
    return out


def latency_mult(scenario, L, P):
    """返回 (3, n) 的时延倍数与 (3, n) 的附加丢包率，按每条指令的时刻计算。"""
    n = L['walk'].shape[1]
    t = np.arange(n) * P['step_s']
    mult = np.exp(L['walk']).copy()
    loss = np.zeros((3, n))
    sigma = np.full((3, n), P['base_sigma'])
    if scenario == 'interf':
        on = np.zeros(n, dtype=bool)
        for s, e in L['windows']:
            on |= (t >= s) & (t < e)
        mult[0, on] *= P['interf_mult']
        loss[0, on] += P['interf_loss']
        sigma[0, on] = P['interf_sigma']
    elif scenario == 'move':
        w = np.maximum(0.0, np.sin(2 * np.pi * t / P['move_period_s'])) ** 2   # 墙体遮挡程度 0~1
        for i, lk in enumerate(LINKS_):
            mult[i] *= 1 + (P['move_mult'][lk] - 1) * w
            loss[i] += P['move_loss'][lk] * w
    return mult, loss, sigma


def simulate_run(scenario, strategy, seed, P, log=None):
    """一次仿真。log 为 dict 时按下述键追加逐次记录（不改变任何随机量与结果）：
    log['probes']    每个探测周期一行：三条链路的原始测量值、窗口均值与评分（PROBE_COLS）
    log['decisions'] 每个探测周期一行：当时的活跃链路、评分、冷却状态与决策（DECISION_COLS）"""
    rng = np.random.default_rng(seed)
    L = link_latents(rng, scenario, P)
    mult, loss, sigma = latency_mult(scenario, L, P)
    t0 = int(1.7e12)
    step_ms = P['step_s'] * 1000
    probe_every = int(round(P['probe_s'] / P['step_s']))
    rtt_deque = [deque(maxlen=P['win']) for _ in range(3)]   # 各链路最近 8 次探测的往返时延
    bw_deque = [deque(maxlen=P['win']) for _ in range(3)]    # 各链路最近 8 次探测的带宽
    pl_deque = [deque(maxlen=P['loss_win']) for _ in range(3)]   # 各链路最近 5 s 探测的丢失标志
    s_ewma = [None] * 3
    active = 0                                   # 下标 0 = 5g
    cool_until = [-1.0] * 3                       # 各链路的冷却期截止时刻（仅 proposed 使用）
    busy_until = -1.0
    next_rr = P['roundrobin_s']
    cmds, sws = [], []
    base = np.array([P['base_ms'][k] for k in LINKS_])
    bw_max = np.array([P['bw_max'][k] for k in LINKS_])
    pn = np.array([P['p_norm'][k] for k in LINKS_])
    n = mult.shape[1]
    CAND = [0, 1, 2] if P['use_bt'] else [0, 1]          # 候选链路下标
    probe_i = 0
    for t in range(n):
        now = t * P['step_s']
        # ---- 探测与评估（每 probe_every 步一次，三条链路同时探测）----
        if t % probe_every == 0 and probe_i < L['pz'].shape[1]:
            j = probe_i
            probe_i += 1
            rec = [[] for _ in range(7)] if log is not None else None
            for i in range(3):
                # 指令时延按“发出至执行端确认返回”的往返时间计，探测往返时延与之同口径
                rtt = base[i] * mult[i, t] * np.exp(P['probe_rtt_sigma'] * L['pz'][i, j])
                bw = bw_max[i] / np.sqrt(max(mult[i, t], 1e-6)) * np.exp(P['probe_bw_sigma'] * L['pbz'][i, j])
                pl = min(1.0, P['base_loss'] + loss[i, t])
                # 第一级（3.2.2 节）：原始测量值取长度为 8 的滑动窗口均值；丢包率取统计窗口内的比例
                rtt_deque[i].append(rtt)
                bw_deque[i].append(bw)
                pl_deque[i].append(1.0 if L['pu'][i, j] < pl else 0.0)
                m_rtt, m_bw, l_est = float(np.mean(rtt_deque[i])), float(np.mean(bw_deque[i])), float(np.mean(pl_deque[i]))
                # 综合评分（3.1.2 节）：权重 0.4/0.3/0.2/0.1，负向指标取 1 减归一化值
                raw = (0.4 * min(m_bw / bw_max[i], 1.0) + 0.3 * (1 - min(m_rtt / P['t_th_ms'], 1.0))
                       + 0.2 * (1 - min(l_est / P['r_th'], 1.0)) + 0.1 * (1 - pn[i]))
                # 第二级（3.1.3 节）：对评分做 EWMA
                s_ewma[i] = raw if s_ewma[i] is None else P['alpha'] * raw + (1 - P['alpha']) * s_ewma[i]
                if log is not None:
                    for k, v in enumerate((rtt, bw, 1.0 if L['pu'][i, j] < pl else 0.0, m_rtt, m_bw, l_est, raw)):
                        rec[k].append(v)
            if log is not None:
                log['probes'].append([None, j, t0 + int(now * 1000)] + [round(v, 3) for r in rec for v in r] + [round(x, 4) for x in s_ewma])
            scores = [x if x is not None else -1 for x in s_ewma]
            scores = [scores[i] if i in CAND else -1.0 for i in range(3)]
            # ---- 策略决策 ----
            was_busy, target, best = now < busy_until, None, None      # was_busy 供日志使用
            if not was_busy:
                if strategy == 'greedy':
                    best = max(CAND, key=lambda i: scores[i])
                    if best != active:
                        target = best
                elif strategy in ('threshold', 'proposed'):
                    # 候选链路不含处于冷却期的旧链路（3.2.3 节：冷却期内禁止该链路再次被选中）
                    cand = [i for i in CAND if scores[i] >= 0 and not (strategy == 'proposed' and now < cool_until[i])]
                    best = max(cand, key=lambda i: scores[i])
                    if best != active and scores[best] - scores[active] > P['theta']:
                        target = best
                elif strategy == 'roundrobin' and now >= next_rr:
                    target = CAND[(CAND.index(active) + 1) % len(CAND)]
                    next_rr = now + P['roundrobin_s']
                if target is not None:
                    sws.append([None, t0 + int(now * 1000), LINKS_[active], LINKS_[target]])
                    prev, active = active, target
                    busy_until = now + P['switch_ms'] / 1000.0
                    if strategy == 'proposed':
                        cool_until[prev] = now + P['cooldown_s']     # 被弃用的旧链路进入冷却期
            if log is not None:
                top = max(CAND, key=lambda i: scores[i])
                log['decisions'].append([None, j, t0 + int(now * 1000), LINKS_[active]]
                                        + [round(scores[i], 4) for i in range(3)]
                                        + [LINKS_[top], round(scores[top] - scores[active], 4)]
                                        + [int(now < cool_until[i]) for i in range(3)]
                                        + ['busy' if was_busy else ('switch' if target is not None else 'stay'),
                                           LINKS_[target] if target is not None else ''])
        # ---- 发出一条指令 ----
        i = active
        lat = base[i] * mult[i, t] * np.exp(sigma[i, t] * L['z'][i, t]) * L['spike'][i, t]
        lost = L['u'][i, t] < min(1.0, P['base_loss'] + loss[i, t])
        if now < busy_until:
            lat += (busy_until - now) * 1000.0
        cmds.append([None, scenario, strategy, None, t, t0 + t * step_ms,
                     '' if lost else round(lat, 3), LINKS_[i]])
    rid = '%s_%s_%02d' % (scenario, strategy, seed)
    for c in cmds:
        c[0] = rid; c[3] = seed
    for s in sws:
        s[0] = rid
    wins = [[rid, t0 + int(s * 1000), t0 + int(e * 1000)] for s, e in L['windows']]
    if log is not None:
        for key in ('probes', 'decisions'):
            start = log.setdefault('_start_' + key, 0)      # 只给本次新增的记录写 run_id，不能覆盖之前的
            for r in log[key][start:]:
                r[0] = rid
            log['_start_' + key] = len(log[key])
    return cmds, sws, wins


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default='sim_out')
    ap.add_argument('--seeds', type=int, default=30)
    ap.add_argument('--override', default='', help='敏感性分析用：key=value,key=value，例如 theta=0.1,cooldown_s=0')
    a = ap.parse_args()
    for kv in filter(None, a.override.split(',')):
        k, v = kv.split('=')
        assert k in P and not isinstance(P[k], dict), '不可覆盖的参数 %s' % k
        P[k] = type(P[k])(float(v))
    os.makedirs(a.out, exist_ok=True)
    cmds, sws, wins = [], [], []
    for sc in SCEN:
        for k in range(1, a.seeds + 1):
            for st in STRATEGY_ORDER:
                c, s, w = simulate_run(sc, st, k, P)
                cmds += c; sws += s; wins += w
        print('%s 完成' % sc)
    pd.DataFrame(cmds, columns=COMMANDS_COLS).to_csv(os.path.join(a.out, 'commands.csv'), index=False)
    pd.DataFrame(sws, columns=SWITCHES_COLS).to_csv(os.path.join(a.out, 'switches.csv'), index=False)
    pd.DataFrame(wins, columns=WINDOWS_COLS).to_csv(os.path.join(a.out, 'windows.csv'), index=False)
    with open(os.path.join(a.out, 'SIMULATION.txt'), 'w', encoding='utf-8') as f:
        f.write('本目录由 simulate.py 生成，是离散事件仿真的结果，不是原型系统实测数据。\n参数:\n')
        for k, v in P.items():
            f.write('  %s = %s\n' % (k, v))
    print('指令记录 %d 条，切换 %d 次，输出目录 %s' % (len(cmds), len(sws), a.out))


if __name__ == '__main__':
    main()
