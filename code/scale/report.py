# -*- coding: utf-8 -*-
"""汇总 22 组配置 × 3 个种子的规模化结果并绘图。"""
from __future__ import annotations

import csv
import json
from pathlib import Path

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SEEDS = [22, 23, 24]
plt.rcParams['font.sans-serif'] = ['Heiti SC', 'Arial Unicode MS', 'PingFang SC']
plt.rcParams['axes.unicode_minus'] = False


def load_all() -> dict:
    runs = {}
    for seed in SEEDS:
        for path in (ROOT / 'results' / 'scale' / f'seed{seed}').glob('*.json'):
            result = json.loads(path.read_text())
            runs.setdefault(result['config']['name'], {})[seed] = result
    return runs


def aggregate(runs: dict) -> dict:
    output = {}
    for name, seed_results in runs.items():
        items = list(seed_results.values())
        record = {
            'seeds': sorted(seed_results),
            'accuracy_mean': float(np.mean([r['accuracy'] for r in items])),
            'accuracy_std': float(np.std([r['accuracy'] for r in items], ddof=1)),
            'macro_f1_mean': float(np.mean([r['macro_f1'] for r in items])),
            'macro_f1_std': float(np.std([r['macro_f1'] for r in items], ddof=1)),
            'sample_attack_mean': float(np.mean([r['attack']['sample_level'] for r in items if r['attack']['sample_level'] is not None])) if any(r['attack']['sample_level'] is not None for r in items) else None,
            'family_attack_mean': float(np.mean([r['attack']['family_level'] for r in items if r['attack']['family_level'] is not None])) if any(r['attack']['family_level'] is not None for r in items) else None,
            'uplink_mib_mean': float(np.mean([r['uplink_mib'] for r in items])),
            'sigma_mean': float(np.mean([r['sigma'] for r in items])),
            'seconds': [r['seconds'] for r in items],
            'config': items[0]['config'],
        }
        rounds = sorted({h['round'] for r in items for h in r['history']})
        record['history'] = [{'round': n,
                              'accuracy': float(np.mean([h['accuracy'] for r in items for h in r['history'] if h['round'] == n])),
                              'macro_f1': float(np.mean([h['macro_f1'] for r in items for h in r['history'] if h['round'] == n]))}
                             for n in rounds]
        output[name] = record
    return output


def write_csv(aggregate: dict, out: Path):
    with (out / 'main_results.csv').open('w', newline='', encoding='utf-8-sig') as f:
        writer = csv.writer(f)
        writer.writerow(['配置', '准确率均值(%)', '准确率标准差', '宏F1均值', '宏F1标准差', '样本级攻击(%)', '家庭级攻击(%)', '上行MiB', 'σ'])
        for name, a in aggregate.items():
            writer.writerow([name, a['accuracy_mean'] * 100, a['accuracy_std'], a['macro_f1_mean'], a['macro_f1_std'],
                             '' if a['sample_attack_mean'] is None else a['sample_attack_mean'] * 100,
                             '' if a['family_attack_mean'] is None else a['family_attack_mean'] * 100,
                             a['uplink_mib_mean'], a['sigma_mean']])


def plot(aggregate: dict, out: Path):
    fig, axes = plt.subplots(2, 3, figsize=(11, 7.2))
    # 在线率
    ax = axes[0, 0]
    for q in [1.0, 0.5, 0.25, 0.1]:
        a = aggregate[f'在线率 q={q}']
        ax.plot([h['round'] for h in a['history']], [h['accuracy'] * 100 for h in a['history']], marker='o', label=f'q={q}')
    a = aggregate['在线率 q=0.5＋相关性掉线']
    ax.plot([h['round'] for h in a['history']], [h['accuracy'] * 100 for h in a['history']], '--', label='q=0.5＋相关性掉线')
    ax.set_title('(a) 在线率对收敛的影响（K=400）')
    ax.set_xlabel('轮次'); ax.set_ylabel('准确率 (%)'); ax.legend(fontsize=7)
    # 隐私预算
    ax = axes[0, 1]
    eps = [8, 4, 2, 1, 0.5]
    acc = [aggregate[f'联邦平均＋差分隐私 ε={e}']['accuracy_mean'] * 100 for e in eps]
    err = [aggregate[f'联邦平均＋差分隐私 ε={e}']['accuracy_std'] * 100 for e in eps]
    f1 = [aggregate[f'联邦平均＋差分隐私 ε={e}']['macro_f1_mean'] * 100 for e in eps]
    x = np.arange(len(eps))
    ax.errorbar(x, acc, yerr=err, fmt='o-', label='准确率', capsize=4)
    ax.plot(x, f1, 's-', label='宏平均 F1')
    no_dp = aggregate['联邦平均（无保护，K=1000）']['accuracy_mean'] * 100
    ax.axhline(no_dp, ls=':', color='black', label='无保护')
    ax.set_xticks(x); ax.set_xticklabels(eps); ax.set_xlabel('隐私预算 ε')
    ax.set_title('(b) 隐私预算与模型效用（K=1000）'); ax.legend(fontsize=7)
    # 非 IID
    ax = axes[0, 2]
    alphas = [20, 0.5, 0.05]
    no = [aggregate[f'α={a}（无保护）']['accuracy_mean'] * 100 for a in alphas]
    dp = [aggregate[f'α={a}（ε=2）']['accuracy_mean'] * 100 for a in alphas]
    x = np.arange(3)
    ax.bar(x - 0.18, no, 0.36, label='无保护')
    ax.bar(x + 0.18, dp, 0.36, label='ε=2')
    ax.set_xticks(x); ax.set_xticklabels([f'α={a}' for a in alphas]); ax.set_title('(c) 非独立同分布的影响（K=400）')
    ax.legend(fontsize=7)
    # 攻击
    ax = axes[1, 0]
    names = ['联邦平均（无保护，K=1000）'] + [f'联邦平均＋差分隐私 ε={e}' for e in eps]
    sample = [aggregate[n]['sample_attack_mean'] * 100 for n in names]
    family = [aggregate[n]['family_attack_mean'] * 100 for n in names]
    x = np.arange(len(names))
    ax.bar(x - 0.18, sample, 0.36, label='样本级')
    ax.bar(x + 0.18, family, 0.36, label='家庭级')
    ax.axhline(50, ls=':', color='black')
    ax.set_xticks(x); ax.set_xticklabels(['∞', 8, 4, 2, 1, 0.5]); ax.set_title('(d) 成员推理攻击平衡准确率')
    ax.set_ylim(40, 100); ax.legend(fontsize=7)
    # 规模效用
    ax = axes[1, 1]
    ks = [100, 200, 400, 1000]
    dp = [aggregate[f'参与规模 K={k}（ε=2）']['accuracy_mean'] * 100 for k in ks[:3]] + [aggregate['联邦平均＋差分隐私 ε=2']['accuracy_mean'] * 100]
    no = [aggregate[f'参与规模 K={k}（无保护）']['accuracy_mean'] * 100 for k in ks[:3]] + [aggregate['联邦平均（无保护，K=1000）']['accuracy_mean'] * 100]
    x = np.arange(4)
    ax.plot(x, no, 's-', label='无保护')
    ax.plot(x, dp, 'o-', label='ε=2')
    ax.set_xticks(x); ax.set_xticklabels(ks); ax.set_title('(e) 参与规模与准确率'); ax.legend(fontsize=7)
    # 噪声乘子
    ax = axes[1, 2]
    sigma = [aggregate[f'参与规模 K={k}（ε=2）']['sigma_mean'] for k in ks[:3]] + [aggregate['联邦平均＋差分隐私 ε=2']['sigma_mean']]
    ax.plot(x, sigma, 'o-', color='#C0504D')
    ax.set_xticks(x); ax.set_xticklabels(ks); ax.set_title('(f) 参与规模与噪声乘子')
    ax.set_xlabel('参与家庭总数 K（每轮在线 100 户）')
    for ax in axes.flat:
        ax.grid(alpha=0.3); ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(out / 'scale_results.png', dpi=300)
    plt.close(fig)


def main():
    runs = load_all()
    summary = aggregate(runs)
    out = ROOT / 'results' / 'scale'
    (out / 'aggregate.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')
    write_csv(summary, out)
    plot(summary, out)
    # 逐家庭效用损失
    losses = {}
    for e in [8, 4, 2, 1, 0.5]:
        values = []
        for seed in SEEDS:
            no = runs['联邦平均（无保护，K=1000）'][seed]['family_accuracies']
            dp = runs[f'联邦平均＋差分隐私 ε={e}'][seed]['family_accuracies']
            values.extend([(a - b) * 100 for a, b in zip(no, dp)])
        losses[str(e)] = {'mean': float(np.mean(values)), 'median': float(np.median(values)), 'p90': float(np.percentile(values, 90))}
    (out / 'family_losses.json').write_text(json.dumps(losses, indent=2), encoding='utf-8')
    print('configs', len(runs), 'result files', sum(len(v) for v in runs.values()))


if __name__ == '__main__':
    main()
