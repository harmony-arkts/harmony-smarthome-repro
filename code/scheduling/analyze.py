# -*- coding: utf-8 -*-
"""第三章多链路调度对比实验：读取设备端日志，计算各表指标、Wilcoxon 检验，绘制图 3-8 ~ 3-11。
用法:
  python3 analyze.py --data <目录> --out <输出目录>      # 处理真实测量日志
  python3 analyze.py --selftest                          # 用合成样例验证脚本本身能否跑通（输出带“非实测”标记）
"""
import argparse
import os
import sys
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from exp_common import (SCENARIOS, STRATEGIES, STRATEGY_ORDER, LINKS, LINK_ORDER,
                        LOSS_TIMEOUT_MS, STABLE_AFTER_S, INTERF_BASELINE_S, INTERF_RECOVER_RATIO,
                        FILES, COMMANDS_COLS, SWITCHES_COLS, WINDOWS_COLS, RSSI_COLS, MARKER,
                        wilcoxon_signed_rank, fmt_p)
plt.rcParams['font.sans-serif'] = ['Heiti SC', 'Arial Unicode MS', 'Hiragino Sans GB', 'SimHei', 'Microsoft YaHei']
plt.rcParams['axes.unicode_minus'] = False
COLORS = {'fixed': '#8c8c8c', 'roundrobin': '#c98a3d', 'greedy': '#b04a4a', 'threshold': '#4a8f5a', 'proposed': '#2f5fa8'}
LINK_COLORS = {'5g': '#2f5fa8', '2.4g': '#c98a3d', 'bt': '#b04a4a'}
SHORT = ['stable', 'interf', 'move']

# ---------------- 读取 ----------------
def _derive(v, idx):
    return v.rsplit('_', 1)[0].rsplit('_', 1)[idx] if isinstance(v, str) else np.nan

def _read_any(data_dir, name, dtype):
    """读取 name（或其 gzip 版 name.gz）；都没有时，把设备端按次生成的 *_<name> / *_<name>.gz 分散文件拼接起来。"""
    p = os.path.join(data_dir, name)
    for q in (p, p + '.gz'):
        if os.path.exists(q):
            return pd.read_csv(q, dtype=dtype, encoding='utf-8-sig')
    parts = sorted(f for f in os.listdir(data_dir) if f.endswith('_' + name) or f.endswith('_' + name + '.gz')) if os.path.isdir(data_dir) else []
    if not parts:
        return None
    return pd.concat([pd.read_csv(os.path.join(data_dir, f), dtype=dtype, encoding='utf-8-sig') for f in parts], ignore_index=True)

def _derive_switches(c):
    """未提供 switches.csv 时由指令日志推得：相邻两条指令所用链路不同即记为一次切换，时刻取新链路首条指令的发出时间。"""
    rows = []
    for rid, g in c.groupby('run_id', sort=False):
        g = g.sort_values(['seq', 'send_ms'])
        prev = None
        for link, ts in zip(g.link, g.send_ms):
            if prev is not None and link != prev:
                rows.append([rid, int(ts), prev, link])
            prev = link
    return pd.DataFrame(rows, columns=SWITCHES_COLS)


def load(data_dir):
    c = _read_any(data_dir, FILES['commands'], {'run_id': str, 'scenario': str, 'strategy': str, 'link': str})
    if c is None:
        sys.exit('找不到 %s（或 *_%s）' % (os.path.join(data_dir, FILES['commands']), FILES['commands']))
    miss = [k for k in COMMANDS_COLS if k not in c.columns]
    if miss:
        sys.exit('commands.csv 缺少列: %s' % miss)
    c = c[COMMANDS_COLS].copy()
    if c.scenario.isna().any():
        c['scenario'] = [v if isinstance(v, str) else _derive(r, 0) for v, r in zip(c.scenario, c.run_id)]
    if c.strategy.isna().any():
        c['strategy'] = [v if isinstance(v, str) else _derive(r, 1) for v, r in zip(c.strategy, c.run_id)]
    c['rep'] = pd.to_numeric(c.rep, errors='coerce')
    c['seq'] = pd.to_numeric(c.seq, errors='coerce')
    c['send_ms'] = pd.to_numeric(c.send_ms, errors='coerce')
    c['latency_ms'] = pd.to_numeric(c.latency_ms, errors='coerce')   # 空 = 未收到确认 = 丢失
    bad_s = sorted(set(c.scenario.dropna()) - set(SCENARIOS))
    bad_t = sorted(set(c.strategy.dropna()) - set(STRATEGIES))
    bad_l = sorted(set(c.link.dropna()) - set(LINKS))
    if bad_s or bad_t or bad_l:
        sys.exit('未知代码 场景%s 策略%s 链路%s（见 exp_common.py）' % (bad_s, bad_t, bad_l))
    if c.send_ms.isna().any():
        sys.exit('send_ms 存在空值')
    if c.duplicated(['run_id', 'seq']).any():
        print('警告: 存在重复的 (run_id, seq)，重复行已去掉')
        c = c.drop_duplicates(['run_id', 'seq'])
    if (c.latency_ms > LOSS_TIMEOUT_MS).any():
        print('警告: %d 条指令时延超过 %d ms，按丢失处理' % ((c.latency_ms > LOSS_TIMEOUT_MS).sum(), LOSS_TIMEOUT_MS))
        c.loc[c.latency_ms > LOSS_TIMEOUT_MS, 'latency_ms'] = np.nan
    def opt(key, cols):
        d = _read_any(data_dir, FILES[key], {'run_id': str, 'from_link': str, 'to_link': str})
        if d is None:
            print('提示: 未提供 %s，相关指标留空' % FILES[key])
            return None
        return d[[k for k in cols if k in d.columns]]
    sw = _read_any(data_dir, FILES['switches'], {'run_id': str, 'from_link': str, 'to_link': str})
    sw = sw[[k for k in SWITCHES_COLS if k in sw.columns]] if sw is not None else None
    if sw is None:                                   # 切换记录可由指令日志推得，因此不是必需的
        sw = _derive_switches(c)
        print('提示: 未提供 switches.csv，已由指令日志推得切换记录（%d 次）' % len(sw))
    return c, sw, opt('windows', WINDOWS_COLS), opt('rssi', RSSI_COLS)

# ---------------- 单次测试指标 ----------------
def _pct(s, q):
    return float(np.percentile(s, q)) if len(s) else np.nan

def switch_stats(c, sw):
    c = c.sort_values('send_ms')
    if sw is None or len(sw) == 0:
        return dict(n_switch=0, n_valid=0, mean_inter=np.nan)
    sw = sw.sort_values('ts_ms').reset_index(drop=True)
    n_valid, inter = 0, []
    for _, s in sw.iterrows():
        ts = s.ts_ms
        nxt = sw[(sw.ts_ms > ts) & (sw.ts_ms <= ts + STABLE_AFTER_S * 1000)]
        if not (nxt.to_link == s.from_link).any():
            n_valid += 1
        after = c[(c.send_ms > ts) & (c.link == s.to_link)].dropna(subset=['latency_ms'])
        if after.empty:
            continue
        t_ack = after.iloc[0].send_ms + after.iloc[0].latency_ms
        lost = c[c.latency_ms.isna() & (c.send_ms >= ts - 1000) & (c.send_ms <= after.iloc[0].send_ms)]
        inter.append(t_ack - lost.iloc[0].send_ms if len(lost) else 0.0)
    return dict(n_switch=len(sw), n_valid=n_valid,
                mean_inter=float(np.mean(inter)) if inter else np.nan)

def interf_stats(c, win):
    if win is None or len(win) == 0:
        return dict(in_p95=np.nan, recover_s=np.nan, n_unrecovered=0)
    t = c.send_ms.values
    m = np.zeros(len(c), dtype=bool)
    for _, w in win.iterrows():
        m |= (t >= w.start_ms) & (t < w.end_ms)
    in_p95 = _pct(c.latency_ms[m].dropna(), 95)
    rec, n_unrec = [], 0
    for _, w in win.iterrows():
        base = c[(c.send_ms >= w.start_ms - INTERF_BASELINE_S * 1000) & (c.send_ms < w.start_ms)].latency_ms.mean()
        if np.isnan(base):
            continue
        seg = c[(c.send_ms >= w.start_ms) & (c.send_ms < w.end_ms)].dropna(subset=['latency_ms'])
        if seg.empty:
            rec.append(np.nan)
            continue
        grid = np.arange(w.start_ms, w.end_ms - 1000, 100.0)
        means = np.array([seg[(seg.send_ms >= g) & (seg.send_ms < g + 1000)].latency_ms.mean() for g in grid])
        thr = INTERF_RECOVER_RATIO * base
        hi = np.where(means > thr)[0]
        if len(hi) == 0:
            rec.append(0.0)
            continue
        lo = np.where(means[hi[0]:] <= thr)[0]
        if len(lo):
            rec.append((grid[hi[0] + lo[0]] - w.start_ms) / 1000.0)
        else:   # 到干扰结束仍未回落到阈值以内，记为整个干扰时长并计数
            rec.append((w.end_ms - w.start_ms) / 1000.0)
            n_unrec += 1
    rec = np.array(rec, dtype=float)
    return dict(in_p95=in_p95, recover_s=float(np.mean(rec)) if len(rec) else np.nan, n_unrecovered=n_unrec)

def run_metrics(c, sw, win):
    c = c.sort_values('send_ms').reset_index(drop=True)
    lat = c.latency_ms.dropna()
    m = dict(scenario=c.scenario.iloc[0], strategy=c.strategy.iloc[0], rep=c.rep.iloc[0],
             n_cmd=len(c), n_lost=int(c.latency_ms.isna().sum()),
             loss_pct=100.0 * c.latency_ms.isna().mean() if len(c) else np.nan,
             mean=lat.mean() if len(lat) else np.nan, p50=_pct(lat, 50), p95=_pct(lat, 95), p99=_pct(lat, 99),
             jitter=lat.std(ddof=1) if len(lat) > 1 else np.nan,
             duration_s=(c.send_ms.max() - c.send_ms.min()) / 1000.0 if len(c) else np.nan)
    if len(c):
        half = c.send_ms.median()
        a = c[c.send_ms < half].latency_ms.dropna()
        b = c[c.send_ms >= half].latency_ms.dropna()
        m['drift_pct'] = 100.0 * (_pct(b, 95) - _pct(a, 95)) / _pct(a, 95) if len(a) and len(b) and _pct(a, 95) else np.nan
    else:
        m['drift_pct'] = np.nan
    m.update(switch_stats(c, sw))
    m.update(interf_stats(c, win))
    return m

def per_run(c, sw, win):
    rows = []
    for rid, g in c.groupby('run_id'):
        rows.append(dict(run_id=rid, **run_metrics(
            g, sw[sw.run_id == rid] if sw is not None else None, win[win.run_id == rid] if win is not None else None)))
    return pd.DataFrame(rows)

# ---------------- 汇总 ----------------
def _ms(x):
    return '%.1f ± %.1f' % (x.mean(), x.std(ddof=1)) if len(x) > 1 else ('%.1f' % x.mean() if len(x) else '')

def _mean(x):
    return '%.2f ± %.2f' % (x.mean(), x.std(ddof=1)) if len(x) > 1 else ('%.2f' % x.mean() if len(x) else '')

def _one(x, f='%.1f'):
    return f % x.iloc[0] if len(x) else ''

def build_tables(pr):
    """返回 {表号: DataFrame}，单元格为字符串。"""
    T = {}
    spec = {
        '3-10': ('stable', [('p50', 'P50 时延（ms）', _ms), ('p95', 'P95 时延（ms）', _ms), ('p99', 'P99 时延（ms）', _ms),
                            ('jitter', '抖动（ms）', _ms), ('loss_pct', '丢包率（%）', _mean)]),
        '3-12': ('move', [('p50', 'P50 时延（ms）', _ms), ('p95', 'P95 时延（ms）', _ms), ('p99', 'P99 时延（ms）', _ms),
                          ('jitter', '抖动（ms）', _ms), ('loss_pct', '丢包率（%）', _mean)]),
        '3-11': ('interf', [('p50', 'P50 时延（ms）', _ms), ('p95', 'P95 时延（ms）', _ms), ('p99', 'P99 时延（ms）', _ms),
                            ('loss_pct', '丢包率（%）', _mean), ('in_p95', '干扰期 P95 时延（ms）', _ms),
                            ('recover_s', '干扰恢复时间（s）', _mean)]),
    }
    for tn, (sc, cols) in spec.items():
        rows = []
        for st in STRATEGY_ORDER:
            g = pr[(pr.scenario == sc) & (pr.strategy == st)]
            if not len(g):
                continue
            rows.append([STRATEGIES[st]] + [f(g[c].dropna()) for c, _, f in cols])
        T[tn] = pd.DataFrame(rows, columns=['调度方案'] + [h for _, h, _ in cols])
    rows = []
    for sc in SHORT:
        for st in STRATEGY_ORDER:
            g = pr[(pr.scenario == sc) & (pr.strategy == st)]
            if not len(g):
                continue
            ns, nv = g.n_switch.sum(), g.n_valid.sum()
            mi = g.mean_inter.dropna()
            rows.append([SCENARIOS[sc], STRATEGIES[st], '%.1f' % g.n_switch.mean(), '%.1f' % g.n_valid.mean(),
                         _one(mi) if len(mi) and ns else '—', '%.1f' % (100.0 * nv / ns) if ns else '—'])
    T['3-13'] = pd.DataFrame(rows, columns=['场景', '调度方案', '切换次数', '有效切换次数', '平均中断时长（ms）', '有效切换占比（%）'])
    rows = []
    for st in STRATEGY_ORDER[:-1]:
        row = [STRATEGIES[st]]
        for sc in SHORT:
            a = pr[(pr.scenario == sc) & (pr.strategy == 'proposed')][['rep', 'p95']]
            b = pr[(pr.scenario == sc) & (pr.strategy == st)][['rep', 'p95']]
            mg = a.merge(b, on='rep', suffixes=('_a', '_b')).dropna()
            row.append(fmt_p(wilcoxon_signed_rank(mg.p95_a, mg.p95_b)[0]) if len(mg) else '')
        rows.append(row)
    T['3-14'] = pd.DataFrame(rows, columns=['对照方案', '稳定负载场景 p 值', '周期干扰场景 p 值', '设备移动场景 p 值'])
    rows = []
    for st in ['fixed', 'greedy', 'proposed']:
        g = pr[(pr.scenario == 'long') & (pr.strategy == st)]
        if not len(g):
            continue
        rows.append([STRATEGIES[st], _one(g['mean']), _one(g.p95), _one(g.p99), _one(g.loss_pct, '%.2f'),
                     _one(g.n_switch, '%d'), _one(g.drift_pct)])
    T['3-15'] = pd.DataFrame(rows, columns=['调度方案', '平均时延（ms）', 'P95 时延（ms）', 'P99 时延（ms）', '丢包率（%）',
                                            '切换次数', '后 12 小时 P95 漂移率（%）'])
    return T

def facts(pr, T):
    """供撰写结果分析用的数字，全部由实测日志计算得到。"""
    L = []
    def v(sc, st, c):
        g = pr[(pr.scenario == sc) & (pr.strategy == st)]
        return g[c].mean() if len(g) else np.nan
    for sc in SHORT:
        L.append('【%s】重复次数: %s' % (SCENARIOS[sc], ', '.join(
            '%s=%d' % (STRATEGIES[s], len(pr[(pr.scenario == sc) & (pr.strategy == s)])) for s in STRATEGY_ORDER)))
        for st in STRATEGY_ORDER[:-1]:
            a, b = v(sc, 'proposed', 'p95'), v(sc, st, 'p95')
            la, lb = v(sc, 'proposed', 'loss_pct'), v(sc, st, 'loss_pct')
            L.append('  本文方法 vs %s: P95 %.1f vs %.1f ms（%+.1f%%）；丢包率 %.2f%% vs %.2f%%；切换 %.1f vs %.1f 次' % (
                STRATEGIES[st], a, b, 100 * (a - b) / b if b else np.nan, la, lb,
                v(sc, 'proposed', 'n_switch'), v(sc, st, 'n_switch')))
        if sc == 'interf':
            for st in STRATEGY_ORDER:
                L.append('  %s: 干扰期 P95 %.1f ms，恢复时间 %.2f s' % (STRATEGIES[st], v(sc, st, 'in_p95'), v(sc, st, 'recover_s')))
    if '3-14' in T:
        L.append('【显著性】Bonferroni 校正后显著性水平 0.0125')
        L.append(T['3-14'].to_string(index=False))
    if '3-15' in T:
        L.append('【24 小时长测】')
        L.append(T['3-15'].to_string(index=False))
    return '\n'.join(L)

# ---------------- 绘图 ----------------
def _save(fig, path, note):
    if note:
        fig.suptitle(note, fontsize=15, color='red')
    fig.savefig(path, dpi=200, bbox_inches='tight')
    plt.close(fig)

def _rel(c):
    """时间统一为“本次测试开始后的秒数”，同一轮的各策略因此对齐。"""
    c = c.copy()
    c['t'] = (c.send_ms - c.groupby('run_id').send_ms.transform('min')) / 1000.0
    return c.sort_values('send_ms')

def _rolling(c, win=1.0, step=0.1):
    g = np.arange(0, c.t.max() - win, step)
    m = [c[(c.t >= x) & (c.t < x + win)].latency_ms.mean() for x in g]
    return g, np.array(m)

def _median_rep(pr, sc, c):
    g = pr[(pr.scenario == sc) & (pr.strategy == 'proposed')].dropna(subset=['p95'])
    if not len(g):
        return None
    g = g.sort_values('p95').reset_index(drop=True)
    row = g.iloc[len(g) // 2]
    return int(row.rep), row.run_id      # 轮次，以及本文方法在该轮的 run_id（时间以它为基准）

def fig_cdf(c, path, note):
    fig, ax = plt.subplots(figsize=(7.2, 4.2))
    for st in STRATEGY_ORDER:
        s = c[(c.scenario == 'stable') & (c.strategy == st)].latency_ms.dropna().values
        if not len(s):
            continue
        s = np.sort(s)
        ax.step(s, np.arange(1, len(s) + 1) / len(s), where='post', color=COLORS[st],
                lw=2.2 if st == 'proposed' else 1.3, label=STRATEGIES[st])
    ax.axvline(10, color='k', ls='--', lw=1)
    ax.text(10 * 1.05, 0.06, '目标 10 ms', fontsize=10)
    ax.set_xscale('log')
    ax.set_xlim(left=max(0.1, c[c.scenario == 'stable'].latency_ms.min() * 0.9))
    ax.set_ylim(0, 1.02)
    ax.set_xlabel('端到端时延（ms，对数坐标）')
    ax.set_ylabel('累积概率')
    ax.grid(alpha=0.3)
    ax.legend(fontsize=10, loc='lower right')
    ax.set_title('稳定负载场景下各方案端到端时延的累积分布曲线', fontsize=13)
    _save(fig, path, note)

def fig_interf(cr, sw, win, path, note):
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(7.2, 6.0), sharex=True, gridspec_kw={'height_ratios': [2.2, 1]}, layout='constrained')
    t0 = cr[cr.strategy == 'proposed'].send_ms.min()   # 干扰区间以本文方法这一轮的起点计时
    if win is not None:
        for _, w in win.iterrows():
            for ax in (a1, a2):
                ax.axvspan((w.start_ms - t0) / 1000.0, (w.end_ms - t0) / 1000.0, color='0.85', zorder=0)
    for st in STRATEGY_ORDER:
        g = _rel(cr[cr.strategy == st])
        if not len(g):
            continue
        ok = g.dropna(subset=['latency_ms'])
        a1.scatter(ok.t, ok.latency_ms, s=3, color=COLORS[st], alpha=0.25, linewidths=0)
        x, m = _rolling(ok)
        a1.plot(x, m, color=COLORS[st], lw=2.2 if st == 'proposed' else 1.2, label=STRATEGIES[st])
    a1.set_yscale('log')
    a1.set_ylabel('时延（ms）')
    a1.grid(alpha=0.3)
    a1.set_title('(a) 各方案端到端时延（散点为单条指令，曲线为 1 s 滑动均值）', fontsize=11)
    fig.legend(*a1.get_legend_handles_labels(), fontsize=9, ncol=5, loc='outside lower center')
    g = _rel(cr[cr.strategy == 'proposed'])
    if len(g):
        a2.step(g.t, [LINK_ORDER.index(x) for x in g.link], where='post', color=COLORS['proposed'], lw=1.6)
        if sw is not None:
            for _, s in sw.iterrows():
                a2.plot((s.ts_ms - t0) / 1000.0, LINK_ORDER.index(s.to_link), marker='v', color='#b04a4a', ms=7)
    a2.set_yticks(range(len(LINK_ORDER)))
    a2.set_yticklabels([LINKS[x] for x in LINK_ORDER])
    a2.set_ylabel('活跃链路')
    a2.set_xlabel('时间（s）')
    a2.grid(alpha=0.3, axis='x')
    a2.set_title('(b) 本文方法的活跃链路与切换时刻（▼），灰色为干扰区间', fontsize=11)
    _save(fig, path, note)

def fig_move(cr, rssi, path, note):
    rep = cr.rep.iloc[0] if len(cr) else None
    fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(7.2, 6.6), sharex=True,
                                     gridspec_kw={'height_ratios': [1, 1.3, 1.6]}, layout='constrained')
    t0 = cr[cr.strategy == 'proposed'].send_ms.min()   # 以本文方法这一轮的开始时刻为时间零点
    if rssi is not None and len(rssi):
        for key, col in [('5g', 'rssi_5g'), ('2.4g', 'rssi_2g'), ('bt', 'rssi_bt')]:
            a1.plot((rssi.ts_ms - t0) / 1000.0, rssi[col], lw=1.4, color=LINK_COLORS[key], label=LINKS[key])
        a1.legend(fontsize=9, ncol=3, loc='lower right')
        a1.set_ylabel('RSSI（dBm）')
    else:
        a1.text(0.5, 0.5, '未提供 rssi.csv', transform=a1.transAxes, ha='center', va='center')
    a1.grid(alpha=0.3)
    a1.set_title('(a) 三条链路的接收信号强度', fontsize=11)
    for i, st in enumerate(STRATEGY_ORDER):
        g = _rel(cr[cr.strategy == st])
        if not len(g):
            continue
        y = len(STRATEGY_ORDER) - 1 - i
        seg_start, cur = g.t.iloc[0], g.link.iloc[0]
        for t, lk in zip(g.t.iloc[1:], g.link.iloc[1:]):
            if lk != cur:
                a2.broken_barh([(seg_start, t - seg_start)], (y - 0.35, 0.7), color=LINK_COLORS[cur])
                seg_start, cur = t, lk
        a2.broken_barh([(seg_start, g.t.iloc[-1] - seg_start)], (y - 0.35, 0.7), color=LINK_COLORS[cur])
    a2.set_yticks(range(len(STRATEGY_ORDER)))
    a2.set_yticklabels([STRATEGIES[s] for s in STRATEGY_ORDER[::-1]], fontsize=9)
    a2.grid(alpha=0.3, axis='x')
    a2.set_title('(b) 各方案所选链路', fontsize=11)
    for st in ['fixed', 'proposed']:
        g = _rel(cr[cr.strategy == st]).dropna(subset=['latency_ms'])
        a3.scatter(g.t, g.latency_ms, s=4, color=COLORS[st], alpha=0.5, linewidths=0, label=STRATEGIES[st])
    a3.set_yscale('log')
    a3.set_ylabel('时延（ms）')
    a3.set_xlabel('时间（s）')
    a3.grid(alpha=0.3)
    a3.legend(fontsize=9)
    a3.set_title('(c) 端到端时延', fontsize=11)
    _save(fig, path, note)

def fig_summary(pr, path, note):
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(7.2, 4.0), layout='constrained')
    x = np.arange(len(SHORT))
    w = 0.16
    for i, st in enumerate(STRATEGY_ORDER):
        for ax, col in ((a1, 'p95'), (a2, 'loss_pct')):
            g = [pr[(pr.scenario == sc) & (pr.strategy == st)][col].dropna() for sc in SHORT]
            ax.bar(x + (i - 2) * w, [s.mean() if len(s) else 0 for s in g], w, yerr=[s.std(ddof=1) if len(s) > 1 else 0 for s in g],
                   color=COLORS[st], label=STRATEGIES[st], capsize=2, alpha=0.9 if st == 'proposed' else 0.75)
    a1.set_xticks(x)
    a1.set_xticklabels([SCENARIOS[s] for s in SHORT])
    a1.set_ylabel('P95 时延（ms，均值 ± 标准差）')
    a2.set_xticks(x)
    a2.set_xticklabels([SCENARIOS[s] for s in SHORT])
    a2.set_ylabel('丢包率（%，均值 ± 标准差）')
    for ax in (a1, a2):
        ax.grid(alpha=0.3, axis='y')
    fig.legend(*a1.get_legend_handles_labels(), fontsize=8.5, ncol=5, loc='outside lower center')
    _save(fig, path, note)

def make_figures(c, sw, win, rssi, pr, out, note):
    make = [('fig3_8.png', lambda p: fig_cdf(c, p, note))]
    r = _median_rep(pr, 'interf', c)
    if r is not None:
        k, rid = r
        cr = c[(c.scenario == 'interf') & (c.rep == k)]
        swr = sw[sw.run_id == rid] if sw is not None else None
        wnr = win[win.run_id == rid] if win is not None else None
        make.append(('fig3_9.png', lambda p, cr=cr, swr=swr, wnr=wnr: fig_interf(cr, swr, wnr, p, note)))
    r = _median_rep(pr, 'move', c)
    if r is not None:
        k, rid = r
        cr = c[(c.scenario == 'move') & (c.rep == k)]
        rr = rssi[rssi.run_id == rid] if rssi is not None else None
        make.append(('fig3_10.png', lambda p, cr=cr, rr=rr: fig_move(cr, rr, p, note)))
    if any((pr.scenario == s).any() for s in SHORT):
        make.append(('fig3_11.png', lambda p: fig_summary(pr, p, note)))
    done = []
    for name, fn in make:
        try:
            fn(os.path.join(out, name))
            done.append(name)
        except Exception as e:  # 数据不全时跳过该图
            print('跳过 %s: %s' % (name, e))
    return done

# ---------------- 自检用合成样例（不是实验数据） ----------------
def make_selftest(d):
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, MARKER), 'w').write('selftest：以下 CSV 由随机数生成，只用于验证脚本，不是实验数据，不得写入论文。\n')
    rng = np.random.default_rng(1)
    cmds, sws, wins, rss = [], [], [], []
    base = {'5g': 3.0, '2.4g': 6.0, 'bt': 12.0}
    for sc in SHORT:
        for st in STRATEGY_ORDER:
            for k in (1, 2, 3):
                rid = '%s_%s_%02d' % (sc, st, k)
                t = 1.7e12 + rng.integers(0, 10 ** 6)
                on = {'stable': '5g', 'interf': '5g', 'move': '5g'}[sc]
                t0 = t
                for i in range(1800):
                    ts = t + i * 100
                    pert = base[on]
                    if sc == 'interf' and 30 <= (ts - t0) / 1000 % 60 < 60:
                        pert *= 4 if on == '5g' else 1
                    if sc == 'move':
                        ph = (ts - t0) / 1000 / 40.0
                        pert = base[on] * (1 + 3 * max(0.0, np.sin(2 * np.pi * ph))) if on == '5g' else pert
                    if st == 'roundrobin':
                        cur = LINK_ORDER[int((ts - t0) // 30000) % 3]
                        if i % 300 == 0 and i:
                            sws.append([rid, ts, LINK_ORDER[int((ts - t0) // 30000 - 1) % 3], cur])
                    elif st == 'fixed':
                        cur = on
                    else:   # 仅用于自检：劣化时换到 2.4g，贪心方案来回抖动
                        bad = pert > base[on] * 1.5 and (st != 'greedy' or i % 2 == 0 or pert > base[on] * 3)
                        cur = '2.4g' if bad else '5g'
                        if cur != prev:
                            sws.append([rid, ts, prev, cur])
                    prev = cur
                    eff = pert if cur == on else base[cur] * (1 + 0.3 * (pert / base[on] - 1))
                    lat = eff * rng.lognormal(0, 0.35)
                    if rng.random() < (0.01 if (sc != 'stable' and st == 'fixed') else 0.001):
                        lat = np.nan
                    cmds.append([rid, sc, st, k, i, ts, '' if np.isnan(lat) else round(lat, 3), cur])
                    if sc == 'move' and i % 10 == 0:
                        rss.append([rid, ts, -50 + 15 * max(0, np.sin(2 * np.pi * (ts - t0) / 40000)),
                                    -55 + 5 * np.sin(2 * np.pi * (ts - t0) / 40000), -70])
                if sc == 'interf':
                    for a in range(30, 180, 60):   # 干扰: 第 30~60 s、90~120 s、150~180 s
                        wins.append([rid, t0 + a * 1000, t0 + (a + 30) * 1000])
    pd.DataFrame(cmds, columns=COMMANDS_COLS).to_csv(os.path.join(d, FILES['commands']), index=False)
    pd.DataFrame(sws, columns=SWITCHES_COLS).to_csv(os.path.join(d, FILES['switches']), index=False)
    pd.DataFrame(wins, columns=WINDOWS_COLS).to_csv(os.path.join(d, FILES['windows']), index=False)
    pd.DataFrame(rss, columns=RSSI_COLS).to_csv(os.path.join(d, FILES['rssi']), index=False)

# ---------------- 主流程 ----------------
def analyze(data_dir, out, note=''):
    os.makedirs(out, exist_ok=True)
    if note:
        open(os.path.join(out, MARKER), 'w').write('selftest 输出：非实测数据。\n')
    c, sw, win, rssi = load(data_dir)
    pr = per_run(c, sw, win)
    pr.to_csv(os.path.join(out, 'per_run_metrics.csv'), index=False, encoding='utf-8-sig')
    T = build_tables(pr)
    with open(os.path.join(out, 'tables.md'), 'w', encoding='utf-8') as f:
        for tn in sorted(T):
            T[tn].to_csv(os.path.join(out, 'table%s.csv' % tn.replace('-', '_')), index=False, encoding='utf-8-sig')
            f.write('表 %s\n\n%s\n\n' % (tn, T[tn].to_string(index=False)))
    with open(os.path.join(out, 'facts.txt'), 'w', encoding='utf-8') as f:
        f.write(facts(pr, T) + '\n')
    figs = make_figures(c, sw, win, rssi, pr, out, note)
    print('每次测试的指标行数:', len(pr))
    for sc in SHORT + ['long']:
        print('  %s: %s' % (SCENARIOS[sc], {STRATEGIES[s]: int(((pr.scenario == sc) & (pr.strategy == s)).sum()) for s in STRATEGY_ORDER}))
    print('表格:', ', '.join('表 ' + k for k in sorted(T)))
    print('图:', ', '.join(figs))
    return pr, T

if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--data', help='设备端日志目录')
    ap.add_argument('--out', help='输出目录')
    ap.add_argument('--selftest', action='store_true', help='用合成样例验证脚本')
    a = ap.parse_args()
    if a.selftest:
        print('>>> selftest：以下数据由随机数合成，不是实验数据，不能写入论文 <<<')
        d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'selftest', 'data')
        make_selftest(d)
        analyze(d, os.path.join(os.path.dirname(d), 'out'), note='SELFTEST 合成样例 · 非实测数据')
    elif a.data and a.out:
        analyze(a.data, a.out)
    else:
        ap.print_help()
