# -*- coding: utf-8 -*-
"""多家庭协同训练：集中、独立、联邦与客户端级差分隐私。"""
from __future__ import annotations

import argparse
import json
import math
import re
import time
from dataclasses import asdict, dataclass
from pathlib import Path

import dp_accounting.dp_event as dp_event
import numpy as np
import torch
from dp_accounting.rdp import RdpAccountant
from sklearn.metrics import precision_recall_fscore_support
from torch import nn

from code.scale.data import family_batch, load_all, make_families
from code.scale.models import SmallLSTMDQN, clone_model, parameter_count

ROOT = Path(__file__).resolve().parents[2]
ORDERS = [2, 4, 8, 16, 32, 64]


@dataclass
class Config:
    name: str
    mode: str = 'fed'
    families: int = 1000
    online: int = 100
    epsilon: float = -1
    alpha: float = 0.5
    rounds: int = 30
    correlated_dropout: bool = False
    include_no_dp: bool = False


def sigma_for(epsilon: float, q: float, rounds: int, delta: float = 1e-3) -> float:
    if epsilon <= 0:
        return 0.0
    lo, hi = 0.0, 100.0
    for _ in range(50):
        sigma = (lo + hi) / 2
        accountant = RdpAccountant(ORDERS)
        accountant.compose(dp_event.PoissonSampledDpEvent(q, dp_event.GaussianDpEvent(sigma)), rounds)
        if accountant.get_epsilon(delta) > epsilon:
            lo = sigma
        else:
            hi = sigma
    return (lo + hi) / 2


def next_batch(x: torch.Tensor, y: torch.Tensor, target: torch.Tensor,
               target_feature: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
    next_x = torch.cat([x[:, 1:], target_feature.unsqueeze(1)], dim=1)
    next_y = torch.cat([y[:, 1:], target.unsqueeze(1)], dim=1)
    return next_x, next_y


def fit_local(model: SmallLSTMDQN, batch: tuple, target_model: SmallLSTMDQN,
              optimizer: torch.optim.Optimizer, epochs: int = 2, joint: bool = True,
              state: dict | None = None) -> float:
    x, y, target, target_feature = batch
    next_x, next_y = next_batch(x, y, target, target_feature)
    ce_fn = nn.CrossEntropyLoss()
    td_fn = nn.MSELoss()
    last_loss = 0.0
    for _ in range(epochs):
        model.train()
        optimizer.zero_grad()
        q = model(x, y)
        loss = ce_fn(q, target)
        if joint:
            with torch.no_grad():
                bootstrap = 0.95 * target_model(next_x, next_y).max(dim=1).values
            true_td = td_fn(q.gather(1, target.unsqueeze(1)).squeeze(1), 1 + bootstrap)
            pred = q.argmax(dim=1)
            wrong = pred != target
            wrong_td = td_fn(q[wrong].gather(1, pred[wrong].unsqueeze(1)).squeeze(1),
                             -1 + bootstrap[wrong]) if wrong.any() else torch.tensor(0.0, device=q.device)
            loss = loss + 0.2 * (true_td + wrong_td)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 5.0)
        optimizer.step()
        if state is not None:
            state['step'] = state.get('step', 0) + 1
            if state['step'] % 50 == 0:
                target_model.load_state_dict(model.state_dict())
        last_loss = float(loss.detach())
    return last_loss


def optimizer_for(model: SmallLSTMDQN) -> torch.optim.Optimizer:
    return torch.optim.Adam(model.parameters(), lr=0.001, weight_decay=1e-4)


def per_family_metrics(true: np.ndarray, pred: np.ndarray) -> tuple[float, float]:
    accuracy = float((true == pred).mean()) if len(true) else 0.0
    _, _, f1, _ = precision_recall_fscore_support(true, pred, labels=list(range(10)),
                                                   average='macro', zero_division=0)
    return accuracy, float(f1)


def evaluate(model: SmallLSTMDQN, data: dict, families: list[dict], device: torch.device,
             include_loss: bool = False) -> dict:
    model.eval()
    accuracies, f1s = [], []
    all_true, all_pred = [], []
    train_losses, test_losses = [], []
    with torch.no_grad():
        for family in families:
            batch = family_batch(data, family, 'test', device)
            q = model(batch[0], batch[1])
            true = batch[2].cpu().numpy()
            pred = q.argmax(dim=1).cpu().numpy()
            acc, f1 = per_family_metrics(true, pred)
            accuracies.append(acc)
            f1s.append(f1)
            all_true.extend(true.tolist())
            all_pred.extend(pred.tolist())
            if include_loss:
                test_losses.append(float(nn.CrossEntropyLoss()(q, batch[2]).item()))
                train_batch = family_batch(data, family, 'train', device)
                train_q = model(train_batch[0], train_batch[1])
                train_losses.append(float(nn.CrossEntropyLoss()(train_q, train_batch[2]).item()))
    result = {
        'accuracy': float(np.mean(accuracies)), 'macro_f1': float(np.mean(f1s)),
        'family_accuracies': accuracies, 'family_f1': f1s,
        'global_metrics': per_family_metrics(np.array(all_true), np.array(all_pred)),
    }
    if include_loss:
        result['train_losses'] = train_losses
        result['test_losses'] = test_losses
    return result


def balanced_attack(member: list[float], nonmember: list[float]) -> float | None:
    if len(member) < 8 or len(nonmember) < 8:
        return None
    member, nonmember = np.array(member), np.array(nonmember)
    threshold = float(np.median(np.concatenate([member[:len(member) // 2], nonmember[:len(nonmember) // 2]])))

    def score(low_better: bool) -> float:
        tp = np.mean(member[len(member) // 2:] < threshold) if low_better else np.mean(member[len(member) // 2:] > threshold)
        tn = np.mean(nonmember[len(nonmember) // 2:] >= threshold) if low_better else np.mean(nonmember[len(nonmember) // 2:] <= threshold)
        return float((tp + tn) / 2)

    return max(score(True), score(False))


def attack_report(result: dict, families: list[dict]) -> dict:
    sample = balanced_attack(result['train_losses'], result['test_losses'])
    participants = [f for f in families if f['participated']]
    nonparticipants = [f for f in families if not f['participated']]
    member_loss = [np.mean(result['train_losses'][f['id']]) for f in participants]
    nonmember_loss = [np.mean(result['test_losses'][f['id']]) for f in nonparticipants]
    return {'sample_level': sample, 'family_level': balanced_attack(member_loss, nonmember_loss),
            'nonparticipant_families': len(nonparticipants)}


def train_central(data: dict, families: list[dict], config: Config, seed: int, device: torch.device) -> SmallLSTMDQN:
    torch.manual_seed(seed)
    model = SmallLSTMDQN().to(device)
    target_model = clone_model(model)
    optimizer = optimizer_for(model)
    state = {'step': 0}
    for epoch in range(config.rounds * 2):
        order = np.random.default_rng(seed * 1000 + epoch).permutation(len(families))
        for start in range(0, len(order), 32):
            xs, ys, ts, fs = [], [], [], []
            for family_id in order[start:start + 32]:
                family = families[int(family_id)]
                batch = family_batch(data, family, 'train', device)
                xs.append(batch[0]); ys.append(batch[1]); ts.append(batch[2]); fs.append(batch[3])
            fit_local(model, (torch.cat(xs), torch.cat(ys), torch.cat(ts), torch.cat(fs)),
                      target_model, optimizer, epochs=1, state=state)
    return model


def train_independent(data: dict, families: list[dict], config: Config, seed: int,
                      device: torch.device) -> tuple[SmallLSTMDQN, dict]:
    # 各家庭模型保留在列表中，评估后按家庭指标汇总，不构造伪全局模型
    models = {}
    for family in families:
        torch.manual_seed(seed + family['id'])
        model = SmallLSTMDQN().to(device)
        target_model = clone_model(model)
        optimizer = optimizer_for(model)
        batch = family_batch(data, family, 'train', device)
        fit_local(model, batch, target_model, optimizer, epochs=config.rounds * 2, state={'step': 0})
        models[family['id']] = model
    return models, {}


def train_federated(data: dict, families: list[dict], config: Config, seed: int,
                    device: torch.device) -> tuple[SmallLSTMDQN, list, int]:
    torch.manual_seed(seed)
    global_model = SmallLSTMDQN().to(device)
    target_model = clone_model(global_model)
    rng = np.random.default_rng(seed)
    q = min(1.0, config.online / config.families)
    sigma = sigma_for(config.epsilon, q, config.rounds)
    history = []
    online_total = 0
    state = {'step': 0}
    for round_index in range(config.rounds):
        online_n = min(config.families, config.online)
        if config.correlated_dropout and rng.random() < 0.2:
            online_n = max(1, online_n // 2)
        selected = rng.choice(config.families, size=online_n, replace=False)
        deltas, weights = [], []
        for family_id in selected:
            family = families[int(family_id)]
            family['participated'] = True
            online_total += 1
            local_model = clone_model(global_model)
            local_target = clone_model(target_model)
            optimizer = optimizer_for(local_model)
            before = {k: v.detach().cpu().clone() for k, v in local_model.state_dict().items()}
            fit_local(local_model, family_batch(data, family, 'train', device), local_target, optimizer, epochs=2, state=state)
            after = local_model.state_dict()
            delta = torch.cat([(after[k].detach().cpu() - before[k]).reshape(-1) for k in before])
            norm = float(delta.norm())
            if norm > 0:
                delta = delta / norm
            delta = delta.clamp(-0.5, 0.5)
            if sigma > 0:
                delta = delta + torch.randn(delta.shape, generator=torch.Generator().manual_seed(seed + round_index * 1000 + family['id'])) * (0.5 * sigma)
            deltas.append(delta)
            weights.append(family['n'])
        weights_t = torch.tensor(weights, dtype=torch.float32)
        weights_t = weights_t / weights_t.sum()
        mean_delta = torch.stack(deltas).mul(weights_t.unsqueeze(1)).sum(dim=0)
        new_state = {}
        offset = 0
        for key, value in global_model.state_dict().items():
            count = value.numel()
            new_state[key] = value.detach().cpu() + mean_delta[offset:offset + count].reshape(value.shape)
            offset += count
        global_model.load_state_dict(new_state)
        if (round_index + 1) % 50 == 0:
            target_model.load_state_dict(global_model.state_dict())
        if (round_index + 1) % 5 == 0 or round_index + 1 == config.rounds:
            metrics = evaluate(global_model, data, families[:min(100, len(families))], device)
            history.append({'round': round_index + 1, 'accuracy': metrics['accuracy'], 'macro_f1': metrics['macro_f1']})
            print(f"seed={seed} {config.name} round={round_index + 1}/{config.rounds} acc={metrics['accuracy']:.3f}", flush=True)
    return global_model, history, online_total


def run_one(config: Config, seed: int, data: dict, device: torch.device) -> dict:
    started = time.time()
    families = make_families(data, config.families, 800, 50, config.alpha, seed)
    if config.mode == 'central':
        model = train_central(data, families, config, seed, device)
        history = []
        online_total = 0
    elif config.mode == 'independent':
        model, history = train_independent(data, families, config, seed, device)
        online_total = 0
    else:
        model, history, online_total = train_federated(data, families, config, seed, device)
    if config.mode == 'independent':
        # 独立训练按家庭分别评估
        accuracies, f1s, train_losses, test_losses = [], [], [], []
        for family in families:
            local_model = model[family['id']]
            result = evaluate(local_model, data, [family], device, include_loss=True)
            accuracies.extend(result['family_accuracies'])
            f1s.extend(result['family_f1'])
            train_losses.extend(result['train_losses'])
            test_losses.extend(result['test_losses'])
        result = {'accuracy': float(np.mean(accuracies)), 'macro_f1': float(np.mean(f1s)),
                  'family_accuracies': accuracies, 'family_f1': f1s,
                  'train_losses': train_losses, 'test_losses': test_losses}
    else:
        result = evaluate(model, data, families, device, include_loss=True)
    result['attack'] = attack_report(result, families)
    result['config'] = asdict(config)
    result['seed'] = seed
    result['parameter_count'] = 834
    result['uplink_mib'] = online_total * 834 * 4 / 1048576
    result['online_uploads'] = online_total
    result['sigma'] = sigma_for(config.epsilon, min(1.0, config.online / config.families), config.rounds)
    result['history'] = history
    result['seconds'] = time.time() - started
    return result


def configs() -> list[Config]:
    result = [Config('集中式训练（K=400）', mode='central', families=400),
              Config('各家庭独立训练（K=400）', mode='independent', families=400),
              Config('联邦平均（无保护，K=1000）', epsilon=-1)]
    result += [Config(f'联邦平均＋差分隐私 ε={e}', epsilon=e) for e in [8, 4, 2, 1, 0.5]]
    result += [Config(f'在线率 q={q}', families=400, online=round(400 * q)) for q in [1.0, 0.5, 0.25, 0.1]]
    result += [Config('在线率 q=0.5＋相关性掉线', families=400, online=200, correlated_dropout=True)]
    for alpha in [20, 0.5, 0.05]:
        result.append(Config(f'α={alpha}（无保护）', families=400, alpha=alpha))
        result.append(Config(f'α={alpha}（ε=2）', families=400, alpha=alpha, epsilon=2))
    result += [Config(f'参与规模 K={k}（ε=2）', families=k, online=100, epsilon=2, include_no_dp=True)
               for k in [100, 200, 400]]
    return result


def safe_name(name: str) -> str:
    return re.sub(r'[\\/:*?"<>|＋（）()=%. ]+', '_', name)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--seed', type=int, default=22)
    parser.add_argument('--only', default='', help='按名称子串筛选配置')
    parser.add_argument('--device', default='mps' if torch.backends.mps.is_available() else 'cpu')
    args = parser.parse_args()
    device = torch.device(args.device)
    data = load_all(ROOT / 'data' / 'source', ROOT / 'data' / 'processed')
    out = ROOT / 'results' / 'scale' / f'seed{args.seed}'
    out.mkdir(parents=True, exist_ok=True)
    for config in configs():
        if args.only and args.only not in config.name:
            continue
        print('START', config.name, flush=True)
        result = run_one(config, args.seed, data, device)
        (out / f'{safe_name(config.name)}.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
        print('DONE', config.name, result['accuracy'], result['macro_f1'], result['attack'], 'seconds', round(result['seconds'], 1), flush=True)
        if config.include_no_dp:
            no_dp = Config(config.name.replace('（ε=2）', '（无保护）'), families=config.families,
                           online=config.online, epsilon=-1, alpha=config.alpha)
            other = run_one(no_dp, args.seed, data, device)
            (out / f'{safe_name(no_dp.name)}.json').write_text(json.dumps(other, ensure_ascii=False, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
