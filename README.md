# The `sufler` app helps you learn your lines

**We do not use this app now (`2026-12-31`).**
You can read this repo, but no one works on it.

This app helps you learn your lines.
You give the app a play as a PDF, `DOCX`, `ODT`, or `TXT` file.
The app also takes a Google Docs link.
You pick the role that you play.
Then you pick a scene or a song and start to drill it.
The app reads each line of the other roles out loud in Polish.
Then the app gives you time to say your own line.
The app can also save the same cue → line pairs as an Anki deck.

You can run the app on Android and on the desktop.
The desktop build shows a web app in a Chrome app window.
The PC makes the voice of each role on its CPU.
The PC runs Chatterbox Multilingual (MIT) as ONNX graphs on `onnxruntime` (MIT).
That path needs no `torch` and no MKL.
The phone takes the Polish voice of its OS in place of those.
The PC hears your speech and times your lines on its GPU.
For that, the PC runs `whisper.cpp` through Vulkan (MIT).
Arch gives you those parts with the `whisper-cpp` and `ggml-vulkan` packs.
That path needs no CUDA code.

The [DOCS-contract.md](DOCS-contract.md) file holds the data contract.
