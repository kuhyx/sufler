"""uv.lock pulls no proprietary wheel: no torch stack, no NVIDIA/CUDA.

The FOSS audit bans torch, torchvision, torchaudio and triton (every x86_64
torch wheel, the CPU-only ones included, statically links Intel MKL) and
every `nvidia-*` / `cuda-*` wheel. Chatterbox runs on onnxruntime instead.
"""

from __future__ import annotations

import tomllib
from pathlib import Path

LOCK = Path(__file__).resolve().parent.parent / "uv.lock"
BANNED = {"torch", "torchvision", "torchaudio", "triton"}
BANNED_PREFIXES = ("nvidia-", "cuda-")


def _packages() -> list[dict[str, object]]:
    with LOCK.open("rb") as fh:
        packages: list[dict[str, object]] = tomllib.load(fh)["package"]
    return packages


def test_lock_has_no_torch_stack() -> None:
    assert [p["name"] for p in _packages() if p["name"] in BANNED] == []


def test_lock_has_no_nvidia_or_cuda_package() -> None:
    names = [str(p["name"]) for p in _packages()]
    assert [n for n in names if n.startswith(BANNED_PREFIXES)] == []


def test_lock_uses_no_pytorch_index() -> None:
    assert "download.pytorch.org" not in LOCK.read_text()


def test_onnxruntime_comes_from_pypi() -> None:
    (ort,) = [p for p in _packages() if p["name"] == "onnxruntime"]
    assert ort["source"] == {"registry": "https://pypi.org/simple"}
