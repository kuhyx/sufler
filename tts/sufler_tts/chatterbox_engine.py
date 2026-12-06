"""Chatterbox Multilingual on ONNX Runtime's CPU kernels. Engine child only.

No torch (every x86_64 torch wheel links Intel MKL) and no CUDA: the
onnx-community export's four graphs run on onnxruntime's own MLAS kernels,
glued together with numpy, following chatterbox-tts 0.1.7 (`mtl_tts.py`,
`t3.py`), which this replaced:

- `speech_encoder`: 24 kHz voice prompt -> T3 conditioning (speaker +
  perceiver), prompt speech tokens, S3Gen x-vector and mel features.
- `embed_tokens` + `language_model`: the T3 Llama, decoded token by token
  with a KV cache; classifier-free guidance is a batch of two whose second
  row has the text embeddings zeroed (positions kept), as in `T3`.
- `conditional_decoder`: S3Gen flow matching + HiFi-GAN -> 24 kHz audio.

Resemble's Perth watermark is not applied: its only implementation needs torch.
"""

from __future__ import annotations

import logging
import unicodedata
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
import onnxruntime as ort
from numpy.typing import NDArray
from tokenizers import Tokenizer

from sufler_tts.assets import WEIGHTS, prompt_path
from sufler_tts.audio import decode
from sufler_tts.engine import SAMPLE_RATE, Audio, chatterbox_name
from sufler_tts.sampling import START_SPEECH, STOP_SPEECH, Sampling, next_token
from sufler_tts.voices import Voice

LANGUAGE = "pl"
# Very short texts ("Co?", "R.") can make T3 stop before any speech token.
# A leading dash fixed every such case measured on the torch model; silence
# of this length is the last resort.
EMPTY_SPEECH = 0.3
_RETRY_PREFIX = "\u2013 "
MAX_NEW_TOKENS = 1000
# Without the attention maps chatterbox's `AlignmentStreamAnalyzer` read, T3
# sometimes talks on past the text ("Co?" -> 8.8 s of babble). Two guards,
# fitted to seed-11 token dumps: once `chars / MIN_CHARS_PER_S` seconds have
# passed, a pause token ends speech (6405 and 4218 closed every utterance
# dumped; 4299 is chatterbox's S3GEN_SIL); and speech never runs past
# `chars / CAP_CHARS_PER_S + CAP_SLACK_S` seconds (measured 15-20 chars/s).
TOKENS_PER_S = 25
PAUSE_TOKENS = frozenset({4218, 4299, 6405})
MIN_CHARS_PER_S = 16
CAP_CHARS_PER_S, CAP_SLACK_S = 12, 0.8
PROMPT_SECONDS = 10  # chatterbox's DEC_COND_LEN: the reference clip S3Gen sees
LAYERS, KV_HEADS, HEAD_DIM = 30, 16, 64
# `text_pos_emb.weight` (2050 x 1024 float32) inside the pinned, sha256-checked
# embed_tokens.onnx_data: the CFG row needs text positions without the tokens.
TEXT_POS_OFFSET, TEXT_POS_ROWS, MODEL_DIM = 43_200_512, 2050, 1024
GRAPHS = ("speech_encoder", "embed_tokens", "language_model", "conditional_decoder")
log = logging.getLogger(__name__)

Ids = NDArray[np.int64]


@dataclass(frozen=True)
class Conditionals:
    """What `speech_encoder` derives from one voice prompt."""

    t3: Audio  # (1, 33, 1024): speaker embedding + perceiver-resampled prompt
    prompt_tokens: Ids  # (1, n): S3 speech tokens of the prompt
    xvector: Audio  # (1, 192): CAMPPlus speaker embedding for S3Gen
    features: Audio  # (1, frames, 80): prompt mel for S3Gen


def punc_norm(text: str) -> str:
    """Chatterbox's `punc_norm`: tidy punctuation, end with a full stop."""
    if not text:
        return "You need to add some text for me to talk."
    if text[0].islower():
        text = text[0].upper() + text[1:]
    text = " ".join(text.split())
    for old, new in (
        ("...", ", "), ("\u2026", ", "), (":", ","), (" - ", ", "), (";", ", "),
        ("\u2014", "-"), ("\u2013", "-"), (" ,", ","), ("\u201c", '"'),
        ("\u201d", '"'), ("\u2018", "'"), ("\u2019", "'"),
    ):  # fmt: skip
        text = text.replace(old, new)
    text = text.rstrip(" ")
    if not text.endswith((".", "!", "?", "-", ",", "\u3001", "\uff0c", "\u3002")):
        text += "."
    return text


def text_ids(tokenizer: Tokenizer, text: str, language: str = LANGUAGE) -> Ids:
    """(1, n): <exaggeration> <sot> [lang] graphemes <eot> <sos> <sos>.

    The export's tokenizer adds the specials and maps spaces to [SPACE];
    lower-casing and NFKD are the torch tokenizer's preprocessing.
    """
    prepared = f"[{language}]" + unicodedata.normalize("NFKD", punc_norm(text).lower())
    return np.array([tokenizer.encode(prepared).ids], dtype=np.int64)


def token_window(text: str) -> tuple[int, int]:
    """(minimum speech tokens before a pause may end speech, hard cap)."""
    chars = len(text)
    floor = round(TOKENS_PER_S * chars / MIN_CHARS_PER_S)
    cap = round(TOKENS_PER_S * (chars / CAP_CHARS_PER_S + CAP_SLACK_S))
    return floor, min(cap, MAX_NEW_TOKENS)


def _session(path: Path) -> ort.InferenceSession:
    options = ort.SessionOptions()
    options.log_severity_level = 3  # no per-node warnings on stderr
    return ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])


class ChatterboxEngine:
    """Loads the graphs on construction; one set of conditionals per voice base."""

    def __init__(self, device: str | None = None) -> None:
        """Open the pinned ONNX directory (fetched by install_tts.sh)."""
        if device not in {None, "cpu"}:
            raise ValueError(f"only the CPU is supported, not {device}")
        self.device = "cpu"
        onnx = WEIGHTS / "onnx"
        missing = [g for g in GRAPHS if not (onnx / f"{g}.onnx").is_file()]
        if missing:
            raise FileNotFoundError(f"no Chatterbox ONNX graphs in {WEIGHTS}")
        self.tokenizer = Tokenizer.from_file(str(WEIGHTS / "tokenizer.json"))
        self.sessions = {g: _session(onnx / f"{g}.onnx") for g in GRAPHS}
        self.text_pos = np.fromfile(
            onnx / "embed_tokens.onnx_data",
            dtype="<f4",
            count=TEXT_POS_ROWS * MODEL_DIM,
            offset=TEXT_POS_OFFSET,
        ).reshape(TEXT_POS_ROWS, MODEL_DIM)
        self._conds: dict[str, Conditionals] = {}

    @property
    def name(self) -> str:
        """`chatterbox-multilingual@onnx-<revision>`."""
        return chatterbox_name()

    @property
    def sample_rate(self) -> int:
        """S3Gen output rate."""
        return SAMPLE_RATE

    def _run(self, graph: str, **inputs: Any) -> list[Any]:
        out: list[Any] = self.sessions[graph].run(None, inputs)
        return out

    def _encode(self, wav24k: Audio) -> Conditionals:
        audio = wav24k[: PROMPT_SECONDS * SAMPLE_RATE][np.newaxis, :]
        t3, tokens, xvector, features = self._run(
            "speech_encoder", audio_values=audio.astype(np.float32)
        )
        return Conditionals(t3, tokens.astype(np.int64), xvector, features)

    def _use_base(self, voice: Voice) -> Conditionals:
        if voice.base not in self._conds:
            path = prompt_path(voice.base) or WEIGHTS / "default_voice.wav"
            if not path.is_file():
                raise FileNotFoundError(f"no voice prompt for {voice.base}")
            self._conds[voice.base] = self._encode(decode(path, SAMPLE_RATE))
        return self._conds[voice.base]

    def synthesize(self, text: str, voice: Voice, seed: int) -> Audio:
        """One generation, seeded so a re-render reproduces the clip.

        No speech tokens: retry once with a leading dash, then return
        `EMPTY_SPEECH` s of silence (logged); every error propagates.
        """
        conds = self._use_base(voice)
        for attempt in (text, _RETRY_PREFIX + text):
            tokens = self._speech_tokens(attempt, voice, seed, conds)
            if tokens.size:
                return self._vocode(tokens, seed, conds)
            log.warning("no speech tokens for %r", attempt)
        log.warning("silence for %r", text)
        return np.zeros(round(EMPTY_SPEECH * SAMPLE_RATE), dtype=np.float32)

    def _prefill(self, ids: Ids, voice: Voice, conds: Conditionals) -> Audio:
        """(2, cond + n, dim): conditional row, then the text-less CFG row."""
        positions = np.where(ids >= START_SPEECH, 0, np.arange(ids.shape[1]) - 1)
        exaggeration = np.array([voice.exaggeration], dtype=np.float32)
        (embeds,) = self._run(
            "embed_tokens",
            input_ids=ids,
            position_ids=positions.astype(np.int64),
            exaggeration=exaggeration,
        )
        uncond = embeds.copy()
        text = ids[0] < START_SPEECH  # <sot> .. <eot>
        uncond[0, text] = self.text_pos[positions[0, text]]
        rows = np.concatenate([embeds, uncond])
        t3 = np.repeat(conds.t3, 2, axis=0)
        return np.concatenate([t3, rows], axis=1).astype(np.float32)

    def _speech_tokens(
        self, text: str, voice: Voice, seed: int, conds: Conditionals
    ) -> Ids:
        """T3: sample speech tokens until end of speech (or the length cap)."""
        rng = np.random.default_rng(seed)
        knobs = Sampling(voice.cfg_weight, voice.temperature)
        exaggeration = np.array([voice.exaggeration], dtype=np.float32)
        ids = text_ids(self.tokenizer, text, LANGUAGE)
        embeds = self._prefill(ids, voice, conds)
        past = {
            f"past_key_values.{layer}.{kv}": np.zeros(
                (2, KV_HEADS, 0, HEAD_DIM), dtype=np.float32
            )
            for layer in range(LAYERS)
            for kv in ("key", "value")
        }
        mask = np.ones((2, embeds.shape[1]), dtype=np.int64)
        generated = [START_SPEECH]
        floor, cap = token_window(text)
        for step in range(cap):
            logits, *present = self._run(
                "language_model", inputs_embeds=embeds, attention_mask=mask, **past
            )
            token = next_token(logits[:, -1, :], generated, knobs, rng)
            if token == STOP_SPEECH:
                break
            generated.append(token)
            if step >= floor and token in PAUSE_TOKENS:
                break
            (embed,) = self._run(
                "embed_tokens",
                input_ids=np.array([[token]], dtype=np.int64),
                position_ids=np.array([[step + 1]], dtype=np.int64),
                exaggeration=exaggeration,
            )
            embeds = np.repeat(embed, 2, axis=0)
            mask = np.ones((2, mask.shape[1] + 1), dtype=np.int64)
            past = dict(zip(past, present, strict=True))
        speech = np.array(generated[1:], dtype=np.int64)
        return speech[speech < START_SPEECH]

    def _vocode(self, tokens: Ids, seed: int, conds: Conditionals) -> Audio:
        """S3Gen: prompt + generated speech tokens -> 24 kHz samples."""
        ort.set_seed(seed)  # the flow's noise and HiFi-GAN's phases
        (wav,) = self._run(
            "conditional_decoder",
            speech_tokens=np.concatenate([conds.prompt_tokens, tokens[np.newaxis]], 1),
            speaker_embeddings=conds.xvector,
            speaker_features=conds.features,
        )
        return np.asarray(wav[0], dtype=np.float32)

    def speaker_embedding(self, wav24k: Audio) -> Audio:
        """S3Gen's CAMPPlus x-vector (unit norm) of 24 kHz audio."""
        emb = self._encode(wav24k).xvector[0]
        return np.asarray(emb / np.linalg.norm(emb), dtype=np.float32)

    def close(self) -> None:
        """Drop the sessions; the process exit returns the memory."""
        self._conds.clear()
        self.sessions.clear()
