"""Chatterbox emits zero speech tokens for some very short texts ("Co?", "R.").

Without attention maps, a text-length token window ends runaway speech.

The engine retries once with a leading dash (measured to fix every such case
on the model), then falls back to short silence; any other error stays fatal.
The graphs are faked: these tests load no model.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
import pytest

from sufler_tts import chatterbox_engine
from sufler_tts.chatterbox_engine import (
    EMPTY_SPEECH,
    PAUSE_TOKENS,
    ChatterboxEngine,
    punc_norm,
    token_window,
)
from sufler_tts.engine import SAMPLE_RATE
from sufler_tts.sampling import STOP_SPEECH
from sufler_tts.voices import Voice, get_voice


class FakeEngine(ChatterboxEngine):
    """No graphs: `_speech_tokens` is empty for every text in `fails`."""

    def __init__(self, fails: set[str], error: Exception | None = None) -> None:
        self.fails, self.error, self.asked = fails, error, list[str]()
        self._conds = {}

    def _use_base(self, voice: Voice) -> chatterbox_engine.Conditionals:
        del voice
        empty = np.zeros((1, 0), dtype=np.float32)
        return chatterbox_engine.Conditionals(
            empty, np.zeros((1, 0), dtype=np.int64), empty, empty
        )

    def _speech_tokens(self, text: str, *_args: object) -> np.ndarray:
        self.asked.append(text)
        if self.error is not None:
            raise self.error
        return np.array([] if text in self.fails else [1, 2, 3], dtype=np.int64)

    def _vocode(self, *_args: object) -> np.ndarray:
        return np.ones(2400, dtype=np.float32)


def test_short_text_retries_with_a_leading_dash() -> None:
    engine = FakeEngine({"Co?"})
    audio = engine.synthesize("Co?", get_voice("narrator"), 1)
    assert engine.asked == ["Co?", "\u2013 Co?"]
    assert audio.shape == (2400,)


def test_falls_back_to_silence_when_the_retry_is_empty_too() -> None:
    engine = FakeEngine({"R.", "\u2013 R."})
    audio = engine.synthesize("R.", get_voice("narrator"), 1)
    assert len(audio) == round(EMPTY_SPEECH * SAMPLE_RATE)
    assert not audio.any()


def test_errors_stay_fatal() -> None:
    engine = FakeEngine(set(), MemoryError("out of memory"))
    with pytest.raises(MemoryError, match="out of memory"):
        engine.synthesize("Tak!", get_voice("narrator"), 1)
    assert engine.asked == ["Tak!"]


def test_runs_on_the_cpu_only() -> None:
    with pytest.raises(ValueError, match="only the CPU"):
        ChatterboxEngine("cuda")


def test_missing_graphs_fail_loudly(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    monkeypatch.setattr(chatterbox_engine, "WEIGHTS", tmp_path)
    with pytest.raises(FileNotFoundError, match="ONNX graphs"):
        ChatterboxEngine()


@pytest.mark.parametrize(
    ("text", "want"),
    [
        ("tak", "Tak."),
        ("Co?", "Co?"),
        ("A wiec\u2026  no:  dobrze", "A wiec,  no, dobrze."),
        ("\u201eJuż\u201d \u2013 rzekł", '\u201eJuż" - rzekł.'),
        ("", "You need to add some text for me to talk."),
    ],
)
def test_punc_norm_matches_chatterbox(text: str, want: str) -> None:
    assert punc_norm(text) == want


class ScriptedEngine(ChatterboxEngine):
    """No graphs: T3 emits `script` in order, one token per step."""

    def __init__(self, script: list[int]) -> None:
        self.script, self.steps = script, 0
        self.tokenizer = None  # type: ignore[assignment]

    def _prefill(self, *_args: object) -> np.ndarray:
        return np.zeros((2, 1, 1), dtype=np.float32)

    def _run(self, graph: str, **_inputs: object) -> list[np.ndarray]:
        if graph == "embed_tokens":
            return [np.zeros((1, 1, 1), dtype=np.float32)]
        logits = np.zeros((2, 1, STOP_SPEECH + 1), dtype=np.float32)
        logits[:, 0, self.script[self.steps]] = 100.0
        self.steps += 1
        present = np.zeros((2, 1, 0, 1), dtype=np.float32)
        return [logits] + [present] * (2 * chatterbox_engine.LAYERS)


def _tokens(script: list[int], monkeypatch: pytest.MonkeyPatch) -> list[int]:
    monkeypatch.setattr(
        chatterbox_engine, "text_ids", lambda *_: np.zeros((1, 3), dtype=np.int64)
    )
    engine = ScriptedEngine(script)
    conds = FakeEngine(set())._use_base(get_voice("narrator"))
    tokens = engine._speech_tokens("Co?", get_voice("narrator"), 1, conds)
    return [int(t) for t in tokens]


def test_token_window_scales_with_text_length() -> None:
    assert token_window("Co?") == (5, 26)
    floor, cap = token_window("x" * 57)
    assert (floor, cap) == (89, 139)


def test_a_pause_ends_speech_only_after_the_floor(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    pause = min(PAUSE_TOKENS)
    script = [1, 2, pause, 3, 4, 5, pause, 7, 8]
    assert _tokens(script, monkeypatch) == [1, 2, pause, 3, 4, 5, pause]


def test_speech_without_a_pause_stops_at_the_cap(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    script = list(range(100, 200))
    assert _tokens(script, monkeypatch) == script[: token_window("Co?")[1]]
