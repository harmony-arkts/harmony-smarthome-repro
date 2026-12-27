# -*- coding: utf-8 -*-
from __future__ import annotations

import copy

import torch
from torch import nn


class SmallLSTMDQN(nn.Module):
    """4 维行为嵌入 + 12 维事件输入 + 8 隐藏单元，共 834 个参数。"""

    def __init__(self, dropout: float = 0.5):
        super().__init__()
        self.embedding = nn.Embedding(10, 4)
        self.lstm = nn.LSTM(input_size=12, hidden_size=8, batch_first=True)
        self.dropout = nn.Dropout(dropout)
        self.fc = nn.Linear(8, 10)

    def forward(self, x: torch.Tensor, labels: torch.Tensor) -> torch.Tensor:
        sequence = torch.cat([self.embedding(labels), x], dim=-1)
        output, _ = self.lstm(sequence)
        return self.fc(self.dropout(output[:, -1]))


def parameter_count(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters())


def clone_model(model: nn.Module) -> nn.Module:
    return copy.deepcopy(model)
