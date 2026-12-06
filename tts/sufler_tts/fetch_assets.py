"""Fetch model weights and build the synthetic voice prompts (idempotent).

    python -m sufler_tts.fetch_assets weights [FILE ...]
    python -m sufler_tts.fetch_assets whisper [FILE ...]
    python -m sufler_tts.fetch_assets piper [VOICE ...]
    python -m sufler_tts.fetch_assets prompts

Downloads are plain stdlib HTTP from revision-pinned Hugging Face URLs, each
verified against a pinned sha256 (see `sufler_tts.download`).

Prompts are Piper TTS output (synthetic), never a human recording: Chatterbox
takes its timbre from them for the voices whose base is `piper-<name>`.
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
from pathlib import Path

from sufler_tts import download
from sufler_tts.assets import (
    CHATTERBOX_REPO,
    CHATTERBOX_REVISION,
    PIPER_MODELS,
    PIPER_PREFIX,
    PROMPTS,
    WHISPERCPP_DIR,
    prompt_path,
)
from sufler_tts.assets import WEIGHTS as WEIGHTS_DIR
from sufler_tts.voices import BANK

HF = "https://huggingface.co"
# name -> sha256 at CHATTERBOX_REVISION (the LFS oid, or the hash of the blob).
# The fp32 language model: q4/fp16 variants trade quality for speed. 3.3 GB.
WEIGHTS = {
    "tokenizer.json": (
        "29d48c4a178f6af3ad5130097c34744639e9294847b38a7b912c8c68027cb819"
    ),
    "default_voice.wav": (
        "3ebc531cdaba358a327099c1c4f0448026719957bcf4d8e9868767f227e02f4e"
    ),
    "onnx/speech_encoder.onnx": (
        "8f1c8a0f89b77bf9cd5dd8f2e034eb2c79dc00fe70d41196b28c257643b00ccb"
    ),
    "onnx/speech_encoder.onnx_data": (
        "92f8f290fc9720e169bc2412c507209e20b03f6564bc3243739e25c56f7dfb8f"
    ),
    "onnx/embed_tokens.onnx": (
        "f785819ca4f6271262d5bb8971d62796c3a909e3b031982c113dbe83a4c3b854"
    ),
    "onnx/embed_tokens.onnx_data": (
        "2a15f7dd73b2ee47f6edf87740324011594b5a528ed6471ae55e327ed6cad68c"
    ),
    "onnx/language_model.onnx": (
        "861a34585605e8ad671051788afc495dcbeaee833a41523a1b33aded9c3babc7"
    ),
    "onnx/language_model.onnx_data": (
        "b3556d41085196c122b7197e4d44ec4475b6d7cfe0971a70faa95caa38ad787a"
    ),
    "onnx/conditional_decoder.onnx": (
        "1656d0d31332bae1854839959a3139300ebb67c178651dfa3f8c5fbfa5351351"
    ),
    "onnx/conditional_decoder.onnx_data": (
        "51d58345a272747665ec9d5bb61e01835258a940e321a288582ac4c18cf01b5a"
    ),
}
# whisper.cpp files: name -> (repo@revision, sha256 of the bytes). 1.6 GB.
WHISPER = {
    "ggml-large-v3-turbo.bin": (
        "ggerganov/whisper.cpp@5359861c739e955e79d9a303bcbc70fb988958b1",
        "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69",
    ),
    "ggml-silero-v5.1.2.bin": (
        "ggml-org/whisper-vad@9ffd54a1e1ee413ddf265af9913beaf518d1639b",
        "29940d98d42b91fbd05ce489f3ecf7c72f0a42f027e4875919a28fb4c04ea2cf",
    ),
}
PIPER_REVISION = "5041a7a49ae5b3a0f30e6837769eb03fdbb231bd"
PIPER_URL = f"{HF}/rhasspy/piper-voices/resolve/{PIPER_REVISION}/pl/pl_PL"
PIPER_QUALITY = {"darkman": "medium", "gosia": "medium", "mc_speech": "medium"}
# (voice, extension) -> sha256 at PIPER_REVISION.
PIPER_SHA256 = {
    ("darkman", ".onnx"): (
        "db505438a5364e8e2e0242c4324130a873ed660dfbe8d9689cef428ffb1b645f"
    ),
    ("darkman", ".onnx.json"): (
        "70f999f11fa8ad13d3ef779041ee93c9f38be5abdbacdfad42449712fe91c81b"
    ),
    ("gosia", ".onnx"): (
        "38f66464240ed74f186e6b7dc13c6e3b22e023426299f25c2b3cc9dfa9373fbc"
    ),
    ("gosia", ".onnx.json"): (
        "1aefb31a9d53ffe44a8163ff73ec833acb7a6253848f6bb0403d8a66f9c7510d"
    ),
    ("mc_speech", ".onnx"): (
        "a6b043358bc81e6c111a5140606a21959ce7f34969b8b7207f62869787cc3907"
    ),
    ("mc_speech", ".onnx.json"): (
        "b8bb11228e15c505219846a88fdc129e93f57e774ed7f9bac263156d1aa3d324"
    ),
}
PROMPT_TEXT = (
    "Dzień dobry. Czytam kwestie innych postaci, żeby aktor mógł spokojnie "
    "ćwiczyć swoją rolę. Mówię wyraźnie, w naturalnym tempie, "
    "a potem robię krótką pauzę."
)


def fetch_weights(files: list[str]) -> None:
    """Download the Chatterbox Multilingual ONNX graphs into `assets.WEIGHTS`."""
    base = f"{HF}/{CHATTERBOX_REPO}/resolve/{CHATTERBOX_REVISION}"
    for name in files or list(WEIGHTS):
        dest = WEIGHTS_DIR / name
        if download.fetch(f"{base}/{name}", dest, WEIGHTS[name]):
            print(dest)


def fetch_whisper(files: list[str]) -> None:
    """Download the whisper.cpp model + VAD into `assets.WHISPERCPP_DIR`."""
    for name in files or list(WHISPER):
        repo, _, revision = WHISPER[name][0].partition("@")
        dest = WHISPERCPP_DIR / name
        url = f"{HF}/{repo}/resolve/{revision}/{name}"
        if download.fetch(url, dest, WHISPER[name][1]):
            print(dest)


def _piper_files(voice: str) -> list[tuple[str, Path, str]]:
    stem = f"pl_PL-{voice}-{PIPER_QUALITY[voice]}"
    url = f"{PIPER_URL}/{voice}/{PIPER_QUALITY[voice]}/{stem}"
    return [
        (f"{url}{ext}", PIPER_MODELS / f"{stem}{ext}", PIPER_SHA256[voice, ext])
        for ext in (".onnx", ".onnx.json")
    ]


def fetch_piper(voices: list[str]) -> None:
    """Download Polish Piper voices (verified files are skipped)."""
    for voice in voices or sorted(PIPER_QUALITY):
        for url, dest, sha256 in _piper_files(voice):
            if download.fetch(url, dest, sha256):
                print(dest)


def build_prompts() -> None:
    """Render one synthetic prompt WAV per `piper-*` base used by the bank."""
    piper = shutil.which("piper") or str(Path.home() / ".local/bin/piper")
    PROMPTS.mkdir(parents=True, exist_ok=True)
    for base in sorted({v.base for v in BANK if v.base.startswith(PIPER_PREFIX)}):
        out = prompt_path(base)
        if out is None or out.is_file():
            continue
        model = _piper_files(base.removeprefix(PIPER_PREFIX))[0][1]
        tmp = out.with_suffix(".part.wav")
        cmd = [piper, "-m", str(model), "-f", str(tmp)]
        subprocess.run(cmd, input=PROMPT_TEXT, text=True, check=True)
        tmp.replace(out)
        print(out)


def main(argv: list[str] | None = None) -> None:
    """CLI entry point."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("what", choices=["weights", "whisper", "piper", "prompts"])
    parser.add_argument("names", nargs="*")
    args = parser.parse_args(argv)
    sets: dict[str, set[str]] = {
        "weights": set(WEIGHTS),
        "whisper": set(WHISPER),
        "piper": set(PIPER_QUALITY),
    }
    known = sets.get(args.what, set())
    if unknown := [n for n in args.names if n not in known]:
        parser.error(f"unknown {args.what}: {', '.join(unknown)}")
    if args.what == "weights":
        fetch_weights(args.names)
    elif args.what == "whisper":
        fetch_whisper(args.names)
    elif args.what == "piper":
        fetch_piper(args.names)
    else:
        build_prompts()


if __name__ == "__main__":
    main()
