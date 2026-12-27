# -*- coding: utf-8 -*-
"""汇总三个种子的真实结果并生成图表。"""
from __future__ import annotations

import csv
import json
from pathlib import Path

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
MODEL_NAMES = {
    'rule': '时段规则', 'context': '变阶上下文', 'mean_dqn': '均值编码＋DQN',
    'lstm': '单一 LSTM', 'lstm_dqn': '本文 LSTM-DQN',
}
plt.rcParams['font.sans-serif'] = ['Heiti SC', 'Arial Unicode MS', 'PingFang SC']
plt.rcParams['axes.unicode_minus'] = False


def main():
    seeds = [22, 23, 24]
    all_results = {name: [] for name in MODEL_NAMES}
    for seed in seeds:
        summary = json.loads((ROOT / 'results' / 'behavior' / f'seed{seed}' / 'summary.json').read_text())
        for name in MODEL_NAMES:
            all_results[name].append(summary[name])
    aggregate = {}
    for name, items in all_results.items():
        aggregate[name] = {}
        for metric in ['accuracy', 'precision_macro', 'recall_macro', 'f1_macro']:
            values = np.array([item['metrics'][metric] for item in items])
            aggregate[name][metric + '_mean'] = float(values.mean())
            aggregate[name][metric + '_std'] = float(values.std(ddof=1))
        aggregate[name]['seconds'] = [item['seconds'] for item in items]
        aggregate[name]['parameter_count'] = items[0]['parameter_count']
    out = ROOT / 'results' / 'behavior'
    (out / 'aggregate.json').write_text(json.dumps(aggregate, ensure_ascii=False, indent=2), encoding='utf-8')
    with (out / 'aggregate.csv').open('w', newline='', encoding='utf-8-sig') as f:
        writer = csv.writer(f)
        writer.writerow(['模型', '准确率均值(%)', '准确率样本标准差', '宏精确率', '宏召回率', '宏F1均值', '宏F1样本标准差'])
        for name, a in aggregate.items():
            writer.writerow([MODEL_NAMES[name], a['accuracy_mean'] * 100, a['accuracy_std'],
                             a['precision_macro_mean'], a['recall_macro_mean'], a['f1_macro_mean'], a['f1_macro_std']])

    names = list(MODEL_NAMES)
    acc = [aggregate[n]['accuracy_mean'] * 100 for n in names]
    err = [aggregate[n]['accuracy_std'] * 100 for n in names]
    f1 = [aggregate[n]['f1_macro_mean'] for n in names]
    x = np.arange(len(names))
    fig, axes = plt.subplots(1, 2, figsize=(10.5, 4.3))
    f1_err = [aggregate[n]['f1_macro_std'] for n in names]
    for ax, values, errors, title, color in [
        (axes[0], acc, err, '准确率 (%)', '#4472C4'),
        (axes[1], f1, f1_err, '宏平均 F1', '#ED7D31')]:
        ax.bar(x, values, 0.55, yerr=errors, capsize=4, color=color)
        ax.set_xticks(x)
        ax.set_xticklabels([MODEL_NAMES[n].replace('＋', '\n＋') for n in names], fontsize=8)
        ax.set_title(title)
        ax.grid(axis='y', alpha=0.3)
        ax.set_axisbelow(True)
        for xx, value in zip(x, values):
            ax.text(xx, value, f'{value:.3f}' if title.startswith('宏') else f'{value:.1f}',
                    ha='center', va='bottom', fontsize=8)
    axes[0].set_ylim(0, max(acc) * 1.15)
    axes[1].set_ylim(0, max(f1) * 1.25)
    fig.tight_layout()
    (out / 'figures').mkdir(exist_ok=True)
    fig.savefig(out / 'figures' / 'behavior_accuracy.png', dpi=300)
    plt.close(fig)

    fig, axes = plt.subplots(1, 2, figsize=(10, 4))
    for kind, color in [('mean_dqn', '#ED7D31'), ('lstm', '#4472C4'), ('lstm_dqn', '#C0504D')]:
        history = json.loads((out / 'seed22' / f'{kind}_history.json').read_text())
        epochs = [h['epoch'] for h in history]
        axes[0].plot(epochs, [h['accuracy'] * 100 for h in history], marker='o', label=MODEL_NAMES[kind], color=color)
        axes[1].plot(epochs, [h['f1_macro'] for h in history], marker='o', label=MODEL_NAMES[kind], color=color)
    axes[0].set_title('校准集准确率')
    axes[1].set_title('校准集宏平均 F1')
    for ax in axes:
        ax.set_xlabel('训练轮次')
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(out / 'figures' / 'behavior_training.png', dpi=300)
    plt.close(fig)

    thresholds = json.loads((out / 'seed22' / 'thresholds.json').read_text())
    x = [r['threshold'] for r in thresholds]
    fig, ax = plt.subplots(figsize=(6.5, 4))
    ax.plot(x, [r['coverage'] * 100 for r in thresholds], 'o-', label='预执行覆盖率 (%)')
    ax.plot(x, [r['error_rate'] * 100 for r in thresholds], 's-', label='误执行率 (%)')
    ax.set_xlabel('置信度门限 τ')
    ax.set_ylabel('比例 (%)')
    ax.set_xticks(x)
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(out / 'figures' / 'behavior_thresholds.png', dpi=300)
    plt.close(fig)
    print(json.dumps(aggregate, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
