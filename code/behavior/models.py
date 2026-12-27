# -*- coding: utf-8 -*-
from __future__ import annotations

import copy

import torch
from torch import nn


class LSTMDQN(nn.Module):
    """8 维行为嵌入 + 16 维逐步输入 + 64 隐藏单元 + 10 类 Q 值。"""

    def __init__(self, dropout: float = 0.5):
        super().__init__()
        self.embedding = nn.Embedding(10, 8)
        self.lstm = nn.LSTM(input_size=16, hidden_size=64, batch_first=True)
        self.dropout = nn.Dropout(dropout)
        self.fc = nn.Linear(64, 10)

    def forward(self, x: torch.Tensor, labels: torch.Tensor) -> torch.Tensor:
        embedded = self.embedding(labels)
        sequence = torch.cat([embedded, x], dim=-1)
        output, _ = self.lstm(sequence)
        return self.fc(self.dropout(output[:, -1]))


class MeanDQN(nn.Module):
    """均值与末状态编码替代 LSTM，用于消融时序编码。"""

    def __init__(self, dropout: float = 0.5):
        super().__init__()
        self.embedding = nn.Embedding(10, 8)
        self.encoder = nn.Linear(32, 64)
        self.dropout = nn.Dropout(dropout)
        self.fc = nn.Linear(64, 10)

    def forward(self, x: torch.Tensor, labels: torch.Tensor) -> torch.Tensor:
        embedded = self.embedding(labels)
        sequence = torch.cat([embedded, x], dim=-1)
        z = torch.cat([sequence.mean(dim=1), sequence[:, -1]], dim=-1)
        return self.fc(self.dropout(torch.relu(self.encoder(z))))


def parameter_count(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters())


def target_copy(model: nn.Module) -> nn.Module:
    target = copy.deepcopy(model)
    for p in target.parameters():
        p.requires_grad_(False)
    return target
