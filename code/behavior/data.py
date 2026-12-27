# -*- coding: utf-8 -*-
"""CASAS Aruba/Milan 原始事件流预处理。

数据源：https://github.com/dbouchabou/Fully-Convolutional-Network-Smart-Homes
原始文件不随本仓库分发，由 scripts/download_data.sh 下载。
"""
from __future__ import annotations

import hashlib
import json
from collections import Counter
from datetime import datetime
from pathlib import Path

import numpy as np

CLASSES = ['烹饪', '用餐', '休闲', '工作', '睡眠', '洗漱', '出入', '家务', '服药', '其他']
ARUBA_MAP = {
    'Meal_Preparation': 0, 'Eating': 1, 'Relax': 2, 'Work': 3, 'Sleeping': 4,
    'Bed_to_Toilet': 5, 'Enter_Home': 6, 'Leave_Home': 6,
    'Housekeeping': 7, 'Wash_Dishes': 7, 'Respirate': 8, 'Resperate': 8,
}
MILAN_MAP = {
    'Kitchen_Activity': 0, 'Dining_Rm_Activity': 1,
    'Watch_TV': 2, 'Read': 2, 'Meditate': 2,
    'Desk_Activity': 3, 'Sleep': 4, 'Master_Bedroom_Activity': 4,
    'Guest_Bathroom': 5, 'Master_Bathroom': 5,
    'Leave_Home': 6, 'Chores': 7, 'Morning_Meds': 8, 'Eve_Meds': 8,
}
SENSORS = {'M': 0, 'D': 1, 'T': 2}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def parse_time(line: str) -> datetime:
    p = line.split()
    return datetime.fromisoformat(p[0] + 'T' + p[1])


def make_segment(raw_label: str, events: list[str], mapping: dict[str, int]) -> dict:
    start, end = parse_time(events[0]), parse_time(events[-1])
    return {
        'label': mapping.get(raw_label, 9),
        'raw_label': raw_label,
        'start': start,
        'end': end,
        'sensor': SENSORS.get(events[-1].split()[2][0], 2),
        'duration': max(0.0, (end - start).total_seconds()),
    }


def build_segments(raw_path: Path, house: str) -> list[dict]:
    """按 begin/end 标记切分行为段；标记事件不进入段内，空段不计。"""
    mapping = ARUBA_MAP if house == 'aruba' else MILAN_MAP
    segments: list[dict] = []
    current = 'Other'
    events: list[str] = []
    with raw_path.open(errors='ignore') as f:
        for line in f:
            parts = line.split()
            if len(parts) < 4:
                continue
            marker = parts[-1] if len(parts) >= 6 else ''
            if marker == 'begin':
                new_label = parts[-2]
            elif marker == 'end':
                new_label = 'Other'
            else:
                new_label = current
            if new_label != current:
                if events:
                    segments.append(make_segment(current, events, mapping))
                current = new_label
                events = []
            if marker not in ('begin', 'end'):
                events.append(line)
    if events:
        segments.append(make_segment(current, events, mapping))
    return segments


def segment_features(seg: dict) -> np.ndarray:
    start: datetime = seg['start']
    sensor = np.zeros(3, dtype=np.float32)
    sensor[seg['sensor']] = 1.0
    hour_angle = 2 * np.pi * (start.hour + start.minute / 60 + start.second / 3600) / 24
    week_angle = 2 * np.pi * start.weekday() / 7
    return np.concatenate([
        sensor,
        [np.sin(hour_angle), np.cos(hour_angle), np.sin(week_angle), np.cos(week_angle)],
        [np.log1p(seg['duration']) / 10.0],
    ]).astype(np.float32)


def windows(segments: list[dict]) -> list[tuple[list[dict], dict]]:
    """最近 10 段预测下一段；末尾不能形成完整窗口的候选不计。"""
    return [(segments[i - 10:i], segments[i]) for i in range(10, len(segments) - 1)]


def split_windows(ws: list) -> tuple[list, list, list]:
    n = len(ws)
    train_n = round(n * 0.64)
    cal_n = round(n * 0.16)
    return ws[:train_n], ws[train_n:train_n + cal_n], ws[train_n + cal_n:]


def arrays(ws: list) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    x = np.zeros((len(ws), 10, 8), dtype=np.float32)
    labels = np.zeros((len(ws), 10), dtype=np.int64)
    targets = np.zeros(len(ws), dtype=np.int64)
    next_x = np.zeros((len(ws), 10, 8), dtype=np.float32)
    for i, (history, target) in enumerate(ws):
        for j, seg in enumerate(history):
            x[i, j] = segment_features(seg)
            labels[i, j] = seg['label']
        targets[i] = target['label']
        next_x[i, 1:] = x[i, :-1]
        next_x[i, -1] = segment_features(target)
    return x, labels, targets, next_x


def prepare(raw_dir: Path, cache_path: Path | None = None) -> tuple[dict, dict]:
    """返回 train/cal/test 数据与可复核元数据。"""
    if cache_path and cache_path.exists():
        z = np.load(cache_path)
        data = {k: {a: z[f'{k}_{a}'] for a in ['x', 'y', 'target', 'next_x']} for k in ['train', 'cal', 'test']}
        metadata = json.loads(str(z['metadata']))
        return data, metadata

    result: dict[str, dict] = {'train': {}, 'cal': {}, 'test': {}}
    arrays_by_split: dict[str, list] = {'train': [], 'cal': [], 'test': []}
    metadata: dict = {'houses': {}, 'window': 10, 'classes': CLASSES, 'splits': {}}
    for house in ['aruba', 'milan']:
        raw_path = raw_dir / house / 'data'
        segments = build_segments(raw_path, house)
        ws = windows(segments)
        train, cal, test = split_windows(ws)
        metadata['houses'][house] = {
            'raw_events': sum(1 for _ in raw_path.open(errors='ignore')),
            'segments': len(segments),
            'segment_labels': dict(Counter(s['raw_label'] for s in segments)),
            'samples': len(ws),
            'sha256': sha256(raw_path),
        }
        for name, subset in [('train', train), ('cal', cal), ('test', test)]:
            arrays_by_split[name].append(arrays(subset))
        metadata['splits'][house] = {'train': len(train), 'cal': len(cal), 'test': len(test)}
    for name in ['train', 'cal', 'test']:
        result[name] = {
            'x': np.concatenate([a[0] for a in arrays_by_split[name]]),
            'y': np.concatenate([a[1] for a in arrays_by_split[name]]),
            'target': np.concatenate([a[2] for a in arrays_by_split[name]]),
            'next_x': np.concatenate([a[3] for a in arrays_by_split[name]]),
        }
        metadata['splits'][name] = len(result[name]['y'])
    metadata['test_class_counts'] = dict(Counter(result['test']['target'].tolist()))
    metadata['train_class_counts'] = dict(Counter(result['train']['target'].tolist()))
    if cache_path:
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(cache_path, metadata=json.dumps(metadata, ensure_ascii=False),
                            **{f'{k}_{a}': result[k][a] for k in result for a in result[k]})
    return result, metadata
