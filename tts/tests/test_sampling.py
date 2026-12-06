"""T3 next-token choice: CFG, repetition penalty, min-p and the repeat guard."""

from __future__ import annotations

import numpy as np

from sufler_tts.sampling import (
    START_SPEECH,
    STOP_SPEECH,
    Sampling,
    guided,
    next_token,
    penalize,
)

VOCAB = 8194


def _logits(
    cond: dict[int, float], uncond: dict[int, float] | None = None
) -> np.ndarray:
    rows = np.full((2, VOCAB), -10.0, dtype=np.float32)
    for row, peaks in enumerate((cond, uncond or {})):
        for token, value in peaks.items():
            rows[row, token] = value
    return rows


def test_guidance_pushes_away_from_the_textless_row() -> None:
    out = guided(_logits({1: 2.0, 2: 2.0}, {1: 4.0, 2: 0.0}), 0.5)
    assert out[1] == 1.0  # 2 + 0.5 * (2 - 4)
    assert out[2] == 3.0  # 2 + 0.5 * (2 - 0)


def test_penalty_shrinks_positive_and_grows_negative_scores_once() -> None:
    scores = np.array([4.0, -4.0, 4.0], dtype=np.float32)
    assert penalize(scores, [0, 1, 0]).tolist() == [2.0, -8.0, 4.0]


def test_greedy_at_zero_temperature() -> None:
    rng = np.random.default_rng(0)
    knobs = Sampling(cfg_weight=0.0, temperature=0.0)
    assert next_token(_logits({7: 5.0}), [START_SPEECH], knobs, rng) == 7


def test_min_p_drops_unlikely_tokens_and_seeds_reproduce() -> None:
    logits = _logits({3: 5.0, 4: 4.9, 5: -5.0})
    knobs = Sampling(cfg_weight=0.5, temperature=0.8)

    def draws(seed: int) -> list[int]:
        rng = np.random.default_rng(seed)
        return [next_token(logits, [START_SPEECH], knobs, rng) for _ in range(200)]

    assert set(draws(1)) == {3, 4}
    assert draws(1) == draws(1)


def test_a_token_twice_in_a_row_ends_speech() -> None:
    rng = np.random.default_rng(0)
    knobs = Sampling(cfg_weight=0.5, temperature=0.8)
    assert (
        next_token(_logits({9: 9.0}), [START_SPEECH, 9, 9], knobs, rng) == STOP_SPEECH
    )
    assert next_token(_logits({9: 9.0}), [START_SPEECH, 9], knobs, rng) == 9
