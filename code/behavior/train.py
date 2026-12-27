# -*- coding: utf-8 -*-
"""训练并评估行为转移模型：规则、变阶上下文、均值 DQN、LSTM、LSTM-DQN。"""
from __future__ import annotations

import argparse
import json
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import torch
from sklearn.metrics import precision_recall_fscore_support
from torch import nn

from code.behavior.data import CLASSES, prepare
from code.behavior.models import LSTMDQN, MeanDQN, parameter_count, target_copy

ROOT = Path(__file__).resolve().parents[2]


def metrics(y_true: np.ndarray, y_pred: np.ndarray) -> dict:
    p, r, f, support = precision_recall_fscore_support(
        y_true, y_pred, labels=list(range(10)), average=None, zero_division=0)
    pm, rm, fm, _ = precision_recall_fscore_support(
        y_true, y_pred, labels=list(range(10)), average='macro', zero_division=0)
    return {
        'accuracy': float((y_true == y_pred).mean()),
        'precision_macro': float(pm), 'recall_macro': float(rm), 'f1_macro': float(fm),
        'per_class_recall': r.tolist(), 'per_class_precision': p.tolist(),
        'per_class_f1': f.tolist(), 'support': support.tolist(),
    }


def evaluate(model: nn.Module, data: dict) -> tuple[dict, np.ndarray, np.ndarray]:
    model.eval()
    with torch.no_grad():
        q = model(torch.from_numpy(data['x']), torch.from_numpy(data['y']))
        pred = q.argmax(dim=1).numpy()
    true = data['target']
    return metrics(true, pred), q.numpy(), pred


def train_neural(kind: str, seed: int, data: dict, epochs: int = 12) -> tuple[nn.Module, list, dict]:
    torch.manual_seed(seed)
    model = LSTMDQN() if kind in ('lstm', 'lstm_dqn') else MeanDQN()
    target = target_copy(model)
    optimizer = torch.optim.Adam(model.parameters(), lr=0.001, weight_decay=1e-4)
    ce_fn = nn.CrossEntropyLoss()
    td_fn = nn.MSELoss()
    train = data['train']
    n = len(train['y'])
    history = []
    global_step = 0
    for epoch in range(epochs):
        model.train()
        g = torch.Generator().manual_seed(seed * 1000 + epoch)
        order = torch.randperm(n, generator=g)
        for start in range(0, n, 128):
            idx = order[start:start + 128].numpy()
            x = torch.from_numpy(train['x'][idx])
            labels = torch.from_numpy(train['y'][idx])
            y = torch.from_numpy(train['target'][idx])
            next_x = torch.from_numpy(train['next_x'][idx])
            next_labels = torch.cat([labels[:, 1:], y.unsqueeze(1)], dim=1)
            optimizer.zero_grad()
            q = model(x, labels)
            loss = ce_fn(q, y)
            if kind != 'lstm':
                with torch.no_grad():
                    next_q = target(next_x, next_labels)
                    bootstrap = 0.95 * next_q.max(dim=1).values
                true_td = td_fn(q.gather(1, y.unsqueeze(1)).squeeze(1), 1.0 + bootstrap)
                pred = q.argmax(dim=1)
                wrong = pred != y
                if wrong.any():
                    wrong_q = q[wrong].gather(1, pred[wrong].unsqueeze(1)).squeeze(1)
                    wrong_td = td_fn(wrong_q, -1.0 + bootstrap[wrong])
                else:
                    wrong_td = torch.tensor(0.0)
                loss = loss + 0.2 * (true_td + wrong_td)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            optimizer.step()
            global_step += 1
            if global_step % 50 == 0:
                target.load_state_dict(model.state_dict())
        cal_metrics, _, _ = evaluate(model, data['cal'])
        history.append({'epoch': epoch + 1, 'loss': float(loss.detach()), **cal_metrics})
        print(f'{kind} seed={seed} epoch={epoch + 1}/{epochs} cal_acc={cal_metrics["accuracy"]:.4f} cal_f1={cal_metrics["f1_macro"]:.4f}', flush=True)
    test_metrics, q, pred = evaluate(model, data['test'])
    return model, history, {'metrics': test_metrics, 'q': q, 'pred': pred}


def rule_baseline(data: dict) -> dict:
    train, test = data['train'], data['test']
    tables = [defaultdict(Counter) for _ in range(4)]
    current = defaultdict(Counter)
    global_counts = Counter()
    for i, labels in enumerate(train['y']):
        bucket = time_bucket(train['x'][i, -1])
        target = int(train['target'][i])
        tables[bucket][int(labels[-2])][target] += 1
        current[int(labels[-2])][target] += 1
        global_counts[target] += 1
    pred = []
    for i, labels in enumerate(test['y']):
        bucket = time_bucket(test['x'][i, -1])
        cur = int(labels[-2])
        counts = tables[bucket].get(cur) or current.get(cur) or global_counts
        pred.append(counts.most_common(1)[0][0])
    return {'metrics': metrics(test['target'], np.array(pred)), 'pred': np.array(pred)}


def time_bucket(feature: np.ndarray) -> int:
    angle = np.arctan2(feature[3], feature[4]) % (2 * np.pi)
    return int(angle / (2 * np.pi) * 4) % 4


def context_baseline(data: dict, kappa: float = 2.0) -> dict:
    tables = [defaultdict(Counter) for _ in range(4)]
    for index, labels in enumerate(data['train']['y']):
        target = int(data['train']['target'][index])
        for order in (1, 2, 3):
            tables[order][tuple(labels[-order - 1:-1].tolist())][target] += 1
    global_counts = Counter(int(target) for target in data['train']['target'])

    def distribution(counts: Counter, fallback: np.ndarray) -> np.ndarray:
        total = sum(counts.values())
        result = np.full(10, fallback, dtype=float)
        for action, count in counts.items():
            result[action] += count
        return result / (total + kappa)

    global_dist = np.array([global_counts[i] for i in range(10)], dtype=float)
    global_dist /= global_dist.sum()
    pred = []
    for labels in data['test']['y']:
        dist = global_dist
        for order in (1, 2, 3):
            counts = tables[order].get(tuple(labels[-order - 1:-1].tolist()))
            if counts:
                dist = distribution(counts, dist)
        pred.append(int(dist.argmax()))
    return {'metrics': metrics(data['test']['target'], np.array(pred)), 'pred': np.array(pred)}


def calibrate(model: nn.Module, data: dict) -> tuple[float, np.ndarray, dict, list]:
    model.eval()
    x, labels = torch.from_numpy(data['x']), torch.from_numpy(data['y'])
    true = torch.from_numpy(data['target'])
    with torch.no_grad():
        q = model(x, labels)
    log_t = torch.nn.Parameter(torch.zeros(1))
    optimizer = torch.optim.Adam([log_t], lr=0.02)
    for _ in range(250):
        optimizer.zero_grad()
        loss = nn.CrossEntropyLoss()(q / log_t.exp(), true)
        loss.backward()
        optimizer.step()
    temperature = float(log_t.exp().item())
    with torch.no_grad():
        logits = (q / log_t.exp()).numpy()
    before = ece(true.numpy(), softmax(q.numpy()))
    after = ece(true.numpy(), softmax(logits))
    return temperature, logits, {'temperature': temperature, 'ece_before': before, 'ece_after': after}, threshold_report(true.numpy(), logits)


def softmax(z: np.ndarray) -> np.ndarray:
    z = z - z.max(axis=1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(axis=1, keepdims=True)


def ece(y: np.ndarray, probs: np.ndarray, bins: int = 15) -> float:
    conf = probs.max(axis=1)
    correct = probs.argmax(axis=1) == y
    result = 0.0
    for lo, hi in zip(np.linspace(0, 1, bins + 1)[:-1], np.linspace(0, 1, bins + 1)[1:]):
        mask = (conf >= lo) & (conf < hi if hi < 1 else conf <= hi)
        if mask.any():
            result += mask.mean() * abs(correct[mask].mean() - conf[mask].mean())
    return float(result)


def threshold_report(y: np.ndarray, logits: np.ndarray) -> list:
    probs = softmax(logits)
    conf, pred = probs.max(axis=1), probs.argmax(axis=1)
    rows = []
    for threshold in [0.3, 0.5, 0.7, 0.9]:
        selected = conf >= threshold
        correct = (pred == y) & selected
        rows.append({
            'threshold': threshold,
            'coverage': float(selected.mean()),
            'pre_accuracy': float((pred[selected] == y[selected]).mean()) if selected.any() else None,
            'error_rate': float((pred[selected] != y[selected]).mean()) if selected.any() else None,
            'correct_pre_execution_ratio': float(correct.mean()),
        })
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--seed', type=int, default=22)
    parser.add_argument('--epochs', type=int, default=12)
    parser.add_argument('--models', default='rule,context,mean_dqn,lstm,lstm_dqn')
    args = parser.parse_args()
    data, metadata = prepare(ROOT / 'data' / 'source', ROOT / 'data' / 'processed' / 'behavior_windows.npz')
    out = ROOT / 'results' / 'behavior' / f'seed{args.seed}'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'metadata.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding='utf-8')
    summary = {}
    for kind in args.models.split(','):
        start = time.time()
        if kind == 'rule':
            result = rule_baseline(data)
        elif kind == 'context':
            result = context_baseline(data)
        else:
            model, history, result = train_neural(kind, args.seed, data, args.epochs)
            (out / f'{kind}_history.json').write_text(json.dumps(history, indent=2), encoding='utf-8')
            if kind == 'lstm_dqn':
                torch.save(model.state_dict(), out / 'lstm_dqn_fp32.pt')
                temperature, logits, calibration, thresholds = calibrate(model, data['cal'])
                (out / 'calibration.json').write_text(json.dumps(calibration, indent=2), encoding='utf-8')
                (out / 'thresholds.json').write_text(json.dumps(thresholds, indent=2), encoding='utf-8')
                try:
                    quantized = torch.quantization.quantize_dynamic(model, {nn.LSTM, nn.Linear}, dtype=torch.qint8)
                    torch.save(quantized.state_dict(), out / 'lstm_dqn_int8.pt')
                except Exception as exc:
                    (out / 'quantization_error.txt').write_text(str(exc), encoding='utf-8')
        result['seconds'] = time.time() - start
        result['parameter_count'] = parameter_count(model) if kind in ('lstm', 'lstm_dqn', 'mean_dqn') else None
        result.pop('q', None)
        np.save(out / f'{kind}_predictions.npy', result.pop('pred'))
        summary[kind] = result
        print('DONE', kind, result['metrics'], flush=True)
    (out / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
