"""T3 next-token choice in numpy: CFG, repetition penalty, temperature, min-p.

A port of the sampling chatterbox-tts 0.1.7 ran in `T3.inference` (with
`repetition_penalty=2.0, min_p=0.05, top_p=1.0`, its multilingual defaults),
plus the one rule of its `AlignmentStreamAnalyzer` that needs no attention
maps: the same speech token twice in a row forces end of speech.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from numpy.typing import NDArray

START_SPEECH = 6561
STOP_SPEECH = 6562
REPETITION_PENALTY = 2.0
MIN_P = 0.05

Logits = NDArray[np.float32]


@dataclass(frozen=True)
class Sampling:
    """Per-voice knobs (`Voice.cfg_weight`, `Voice.temperature`)."""

    cfg_weight: float
    temperature: float


def guided(logits: Logits, cfg_weight: float) -> Logits:
    """Classifier-free guidance: row 0 conditional, row 1 text-less."""
    cond, uncond = logits[0], logits[1]
    return np.asarray(cond + cfg_weight * (cond - uncond), dtype=np.float32)


def penalize(logits: Logits, generated: list[int]) -> Logits:
    """Make every already generated token less likely (CTRL-style)."""
    out = logits.copy()
    ids = np.unique(np.asarray(generated, dtype=np.int64))
    seen = out[ids]
    out[ids] = np.where(seen < 0, seen * REPETITION_PENALTY, seen / REPETITION_PENALTY)
    return out


def _softmax(x: Logits) -> NDArray[np.float64]:
    z = np.exp(x.astype(np.float64) - np.max(x))
    return np.asarray(z / z.sum(), dtype=np.float64)


def next_token(
    logits: Logits, generated: list[int], knobs: Sampling, rng: np.random.Generator
) -> int:
    """Pick the next speech token from the (2, vocab) logits of one step.

    `generated` starts with the start-of-speech token. Two equal tokens in a
    row end the utterance (the reference's token-repetition guard).
    """
    if len(generated) >= 3 and generated[-1] == generated[-2]:
        return STOP_SPEECH
    scores = penalize(guided(logits, knobs.cfg_weight), generated)
    if knobs.temperature <= 0:
        return int(np.argmax(scores))
    scores = scores / np.float32(knobs.temperature)
    probs = _softmax(scores)
    probs[probs < MIN_P * probs.max()] = 0.0
    cdf = np.cumsum(probs)
    pick = int(np.searchsorted(cdf, rng.random() * cdf[-1], side="right"))
    return min(pick, len(cdf) - 1)
