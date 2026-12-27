# -*- coding: utf-8 -*-
"""事件级 CASAS 数据与虚拟家庭抽样。"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from code.behavior.data import ARUBA_MAP, MILAN_MAP, SENSORS, parse_time


def event_features(parts: list[str]) -> np.ndarray:
    sensor = np.zeros(3, dtype=np.float32)
    sensor[SENSORS.get(parts[2][0], 2)] = 1.0
    dt = parse_time(' '.join(parts[:2]))
    hour_angle = 2 * np.pi * (dt.hour + dt.minute / 60 + dt.second / 3600) / 24
    week_angle = 2 * np.pi * dt.weekday() / 7
    value = parts[3]
    if value == 'ON' or value == 'OPEN':
        numeric = 1.0
    elif value == 'OFF' or value == 'CLOSE':
        numeric = 0.0
    else:
        try:
            numeric = float(value) / 30.0
        except ValueError:
            numeric = 0.0
    return np.array([*sensor, np.sin(hour_angle), np.cos(hour_angle),
                     np.sin(week_angle), np.cos(week_angle), numeric], dtype=np.float32)


def load_house(raw_path: Path, house: str, cache: Path | None = None) -> dict:
    if cache and cache.exists():
        z = np.load(cache)
        return {k: z[k] for k in z.files}
    mapping = ARUBA_MAP if house == 'aruba' else MILAN_MAP
    features, labels = [], []
    current = 9
    with raw_path.open(errors='ignore') as f:
        for line in f:
            parts = line.split()
            if len(parts) < 4:
                continue
            marker = parts[-1] if len(parts) >= 6 else ''
            if marker == 'begin':
                current = mapping.get(parts[-2], 9)
            elif marker == 'end':
                current = 9
            features.append(event_features(parts))
            labels.append(current)
    features = np.asarray(features, dtype=np.float32)
    labels = np.asarray(labels, dtype=np.int64)
    split = int(len(labels) * 0.8)
    result = {}
    for name, start, end in [('train', 0, split), ('test', split, len(labels))]:
        count = end - start - 10
        x = np.zeros((count, 10, 8), dtype=np.float32)
        y = np.zeros((count, 10), dtype=np.int64)
        target = np.zeros(count, dtype=np.int64)
        target_feature = np.zeros((count, 8), dtype=np.float32)
        for i in range(count):
            j = start + i
            x[i] = features[j:j + 10]
            y[i] = labels[j:j + 10]
            target[i] = labels[j + 10]
            target_feature[i] = features[j + 10]
        result[f'{name}_x'] = x
        result[f'{name}_y'] = y
        result[f'{name}_target'] = target
        result[f'{name}_target_feature'] = target_feature
    if cache:
        cache.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(cache, **result)
    return result


def load_all(raw_dir: Path, cache_dir: Path) -> dict:
    return {house: load_house(raw_dir / house / 'data', house, cache_dir / f'{house}_events.npz')
            for house in ['aruba', 'milan']}


def dirichlet(rng: np.random.Generator, alpha: float, classes: int = 10) -> np.ndarray:
    return rng.dirichlet(np.full(classes, alpha))


def make_families(data: dict, count: int, median_samples: int, test_samples: int,
                  alpha: float, seed: int) -> list[dict]:
    rng = np.random.default_rng(seed)
    pools = {}
    test_pools = {}
    for house in ['aruba', 'milan']:
        target = data[house]['train_target']
        test_target = data[house]['test_target']
        pools[house] = [np.flatnonzero(target == c) for c in range(10)]
        test_pools[house] = [np.flatnonzero(test_target == c) for c in range(10)]
    families = []
    for k in range(count):
        house = 'aruba' if k % 2 == 0 else 'milan'
        weights = dirichlet(rng, alpha)
        local_count = max(20, int(round(rng.lognormal(np.log(median_samples), 0.5))))
        indices = []
        for c in range(10):
            take = int(round(local_count * weights[c]))
            pool = pools[house][c]
            if take and len(pool):
                indices.append(rng.choice(pool, size=take, replace=True))
        train_idx = np.concatenate(indices) if indices else np.array([], dtype=np.int64)
        rng.shuffle(train_idx)
        # 本地测试遵循该家庭的类别比例，避免把非 IID 的训练分布误当作 IID 测试分布
        test_indices = []
        for c in range(10):
            take = int(round(test_samples * weights[c]))
            pool = test_pools[house][c]
            if take and len(pool):
                test_indices.append(rng.choice(pool, size=take, replace=True))
        test_idx = np.concatenate(test_indices) if test_indices else rng.choice(len(data[house]['test_target']), size=test_samples, replace=True)
        families.append({
            'id': k, 'house': house, 'train_idx': train_idx,
            'test_idx': test_idx, 'n': len(train_idx), 'participated': False,
        })
    return families


def family_batch(data: dict, family: dict, split: str, device: torch.device) -> tuple:
    import torch
    house = data[family['house']]
    idx = family['train_idx'] if split == 'train' else family['test_idx']
    x = torch.from_numpy(house[f'{split}_x'][idx]).to(device)
    y = torch.from_numpy(house[f'{split}_y'][idx]).to(device)
    target = torch.from_numpy(house[f'{split}_target'][idx]).to(device)
    target_feature = torch.from_numpy(house[f'{split}_target_feature'][idx]).to(device)
    return x, y, target, target_feature
