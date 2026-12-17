# Basalt Portable Installer & Local AI Chat

**Windows x64 · NVIDIA Blackwell · v2.6.2 Public Beta**

An independent portable installer and browser-based chat client for the [Basalt inference engine](https://github.com/jesdga95/basalt). Provided by [Jakob Rohrbach](https://www.jakobrohrbach.ch/). Not an official Basalt product or a fork of the engine.

## Download and quick start

Open the repository's **Releases** tab and download `Basalt-Portable-Installer-v2.6.2.zip` (not the update ZIP for a first installation). Verify its SHA-256 against `SHA256SUMS.txt` from the same release. Extract to a dedicated folder, inspect the scripts if desired, and run `Setup.cmd` as a normal user. Select writable installation and model directories, engine version, free API/web ports, a model and context size. Start immediately or later using `Start.cmd`. Use `Stop.cmd` to stop the runtime.

The installer downloads the engine, NVIDIA cuBLAS, uv, Python and the engine's locked Python dependencies. Model download is optional. Internet is required for installation; the default local chat does not require a cloud service. No third-party binaries or model weights are bundled. An appropriate NVIDIA driver must already be installed.

## Features

- Hardware checks, separate model directory, configurable loopback ports (8080 API / 8081 web by default).
- Model catalogue, local files and custom HTTPS model URLs, resumable downloads and model header validation; catalogue SHA-256 verification.
- Local conversation history, Markdown and code highlighting, streaming, search, chat branching, response comparison.
- Text/code attachments (UTF-8, up to 256 KiB per request), JSON import/export, Markdown and standalone HTML export, browser print / Save as PDF.
- Hidden / Compact / Detailed performance statistics, optional statistics in document exports, model-specific request settings.
- Local web server with no-cache headers; no external web libraries or CDN assets.

## Requirements

| Component | Installer requirement |
|---|---|
| OS | Native Windows x64, build 18362 or newer (use a supported Windows version) |
| GPU | NVIDIA Blackwell, compute capability 12.0 |
| VRAM | At least 7800 MiB (8 GB class); model-dependent |
| RAM | At least 30 GiB (32 GB class); 24 GiB free recommended |
| Storage | Space for runtime, archives, model and partial downloads |
| Network | HTTPS access to upstream download services during setup |

These are installer policies, not universal Basalt requirements. Other GPU architectures, Linux and macOS are not supported by this installer. The default engine tag is v0.8.0; uv is selected from its latest release, Python from the 3.13 series. Versions can therefore vary.

### Included model catalogue

| Variant | Approx. file size | Minimum VRAM policy |
|---|---:|---:|
| Qwen4-35B-A3B STQ 2.500 bpw | 24.68 GiB | 7800 MiB |
| Qwen4-35B-A3B STQ 2.750 bpw | 25.62 GiB | 11700 MiB |
| Qwen4-35B-A3B STQ 3.000 bpw | 26.56 GiB | 15600 MiB |

Catalogue source: [florian862-art/Qwen4-35B-A3B-STQ-Basalt](https://huggingface.co/florian862-art/Qwen4-35B-A3B-STQ-Basalt). Only single-file Basalt V2 format is supported by installer validation; multipart/V3 packs are not supported. Catalogue URLs track `main` while hashes pin specific content: a changed upstream file will fail verification rather than silently update. Older revisions may be rejected.

## Updating

For an installed v2.6.1, stop the runtime, back up configuration and export important chats, extract `Basalt-Update-v2.6.2.zip` into the installed directory, overwrite the three updated files and run `Start.cmd`. The update is not a cumulative upgrade from older versions. For earlier versions use the full package and consult `README.txt`; back up before upgrading.

## Privacy and security

Chats, attachments and settings are stored in browser localStorage, not encrypted by this application. Export important chats before clearing site data or changing browser, port, installation path or model. JSON backups can contain prompts, reasoning and statistics. Do not publish private chat exports or logs. Attachments are sent as text to the configured API. Changing the API URL may transmit prompts to another host. Default servers listen on 127.0.0.1; do not expose them to a network without a separate security design. Localhost is not an authentication boundary.

Downloads use HTTPS. Catalogue hashes are checked, but the NVIDIA archive hash is currently unset, release digests depend on upstream availability, and signed release verification is not implemented. Unknown models receive structural checks, not authenticity verification. Review scripts and third-party terms before running. The project is unsigned and provided as a beta; no formal security audit has been performed.

## Reference hardware and testing

Development testing included a Dell Pro Max 16 Premium with Intel Core Ultra 9 285H, NVIDIA RTX PRO 3000 Blackwell Laptop GPU (12 GB) and 64 GB-class RAM. The maintainer reported successful operation of earlier 2.5.1/2.6 releases on this hardware. v2.6.2 is a small About/website update; full Windows regression and testing across other GPUs remain outstanding. No performance guarantees or comparative benchmark claims are made for this release.

See [test checklist](docs/TESTING.md), [changelog](CHANGELOG.md), [security policy](SECURITY.md), [third-party notices](THIRD_PARTY_NOTICES.md) and the detailed [installer manual](README.txt).

## Support and licensing

Use Issues for reproducible installer/web-client problems. Engine-specific issues belong upstream after reproduction independently of this installer. Website: https://www.jakobrohrbach.ch/. See the repository license, once selected by the publisher, and the separate terms of downloaded components.
