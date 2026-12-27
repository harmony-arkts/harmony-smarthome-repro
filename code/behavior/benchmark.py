# -*- coding: utf-8 -*-
"""在独立进程中测量 FP32 / INT8 单样本 CPU 时延与峰值 RSS。"""
from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import numpy as np
import psutil
import torch
from torch import nn

from code.behavior.data import prepare
from code.behavior.models import LSTMDQN

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--seed', type=int, default=22)
    parser.add_argument('--format', choices=['fp32', 'int8'], required=True)
    args = parser.parse_args()
    torch.set_num_threads(1)
    torch.backends.mkldnn.enabled = False
    data, _ = prepare(ROOT / 'data' / 'source', ROOT / 'data' / 'processed' / 'behavior_windows.npz')
    path = ROOT / 'results' / 'behavior' / f'seed{args.seed}' / f'lstm_dqn_{args.format}.pt'
    model = LSTMDQN()
    if args.format == 'fp32':
        model.load_state_dict(torch.load(path, map_location='cpu', weights_only=True))
    else:
        model = torch.quantization.quantize_dynamic(model, {nn.LSTM, nn.Linear}, dtype=torch.qint8)
        model.load_state_dict(torch.load(path, map_location='cpu', weights_only=False))
    model.eval()
    test = data['test']
    process = psutil.Process()
    peak_rss = process.memory_info().rss
    with torch.no_grad():
        for i in range(40):
            model(torch.from_numpy(test['x'][i:i + 1]), torch.from_numpy(test['y'][i:i + 1]))
        times = []
        for i in range(len(test['y'])):
            x = torch.from_numpy(test['x'][i:i + 1])
            y = torch.from_numpy(test['y'][i:i + 1])
            start = time.perf_counter_ns()
            model(x, y)
            times.append((time.perf_counter_ns() - start) / 1e6)
            peak_rss = max(peak_rss, process.memory_info().rss)
    result = {
        'format': args.format,
        'parameter_count': sum(p.numel() for p in LSTMDQN().parameters()),
        'file_bytes': path.stat().st_size,
        'cpu_median_ms': float(np.median(times)),
        'cpu_p95_ms': float(np.percentile(times, 95)),
        'peak_rss_mib': peak_rss / 1048576,
        'samples': len(times),
        'warmup': 40,
        'python': __import__('sys').version.split()[0],
        'torch': torch.__version__,
        'platform': __import__('platform').platform(),
    }
    out = path.parent / f'benchmark_{args.format}.json'
    out.write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
