# -*- coding: utf-8 -*-
"""第三章多链路调度对比实验：公共定义（场景、策略、记录格式、统计检验）。"""

SCENARIOS = {
    'stable': '稳定负载',
    'interf': '周期干扰',
    'move': '设备移动',
    'long': '长时运行',
}
STRATEGIES = {
    'fixed': '固定单链路',
    'roundrobin': '轮询切换',
    'greedy': '贪心择优',
    'threshold': '仅阈值切换',
    'proposed': '本文方法',
}
STRATEGY_ORDER = list(STRATEGIES)
LINKS = {'5g': '5 GHz Wi-Fi', '2.4g': '2.4 GHz Wi-Fi', 'bt': '蓝牙'}
LINK_ORDER = ['5g', '2.4g', 'bt']

LOSS_TIMEOUT_MS = 500        # 发出后超过该时长未确认记为丢失
STABLE_AFTER_S = 10          # 切换后 10 s 内未切回原链路记为有效切换
INTERF_BASELINE_S = 5       # 干扰开始前取 5 s 作为基线
INTERF_RECOVER_RATIO = 1.2  # 1 s 滑动均值回落到基线的 1.2 倍以内记为恢复
CMD_PERIOD_MS = 100

# selftest（合成样例）目录标记：带此文件的目录不是实测数据，fill_docx.py 拒绝处理
MARKER = 'SELFTEST_NOT_REAL_DATA.txt'

# 设备端导出的四个文件（UTF-8，含表头，时间为控制端本地毫秒时间戳）
COMMANDS_COLS = ['run_id', 'scenario', 'strategy', 'rep', 'seq', 'send_ms', 'latency_ms', 'link']
SWITCHES_COLS = ['run_id', 'ts_ms', 'from_link', 'to_link']
WINDOWS_COLS = ['run_id', 'start_ms', 'end_ms']
RSSI_COLS = ['run_id', 'ts_ms', 'rssi_5g', 'rssi_2g', 'rssi_bt']
FILES = {'commands': 'commands.csv', 'switches': 'switches.csv',
         'windows': 'windows.csv', 'rssi': 'rssi.csv'}


def run_id(scenario, strategy, rep):
    return '%s_%s_%02d' % (scenario, strategy, int(rep))


# ---------------- 统计 ----------------
def _rankdata(a):
    import numpy as np
    a = np.asarray(a, dtype=float)
    order = np.argsort(a, kind='mergesort')
    ranks = np.empty(len(a), dtype=float)
    sa = a[order]
    i = 0
    while i < len(a):
        j = i
        while j + 1 < len(a) and sa[j + 1] == sa[i]:
            j += 1
        ranks[order[i:j + 1]] = (i + j) / 2.0 + 1.0
        i = j + 1
    return ranks


def wilcoxon_signed_rank(x, y):
    """配对 Wilcoxon 符号秩检验的双侧 p 值（正态近似，含结校正与连续性校正，与 scipy 默认 approx 一致）。
    返回 (p, 有效配对数)。"""
    import math
    import numpy as np
    d = np.asarray(x, dtype=float) - np.asarray(y, dtype=float)
    d = d[~np.isnan(d)]
    d = d[d != 0]
    n = len(d)
    if n == 0:
        return 1.0, 0
    r = _rankdata(np.abs(d))
    w_plus = float(r[d > 0].sum())
    w_minus = float(r[d < 0].sum())
    _, cnt = np.unique(np.abs(d), return_counts=True)
    tie = float((cnt ** 3 - cnt).sum())
    mean = n * (n + 1) / 4.0
    var = n * (n + 1) * (2 * n + 1) / 24.0 - tie / 48.0
    if var <= 0:
        return 1.0, n
    t = min(w_plus, w_minus)
    z = (t - mean + 0.5) / math.sqrt(var)
    if z > 0:
        z = 0.0
    p = math.erfc(-z / math.sqrt(2.0))  # = 2 * (1 - Phi(|z|))
    return min(1.0, p), n


def fmt_p(p):
    return '<0.001' if p < 0.001 else ('%.3f' % p)
