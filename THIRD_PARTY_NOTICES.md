# Third-party components

The installer archive contains scripts, configuration and a self-contained web client, not third-party binaries or weights. The following are downloaded at setup time. All upstream names and marks belong to their respective owners. This project is not endorsed by them.

| Component | Source / licensing reference |
|---|---|
| Basalt (default v0.8.0) | [Repository](https://github.com/jesdga95/basalt), [license at tag](https://github.com/jesdga95/basalt/blob/v0.8.0/LICENSE) — upstream repository identifies MIT; preserve bundled notices. |
| NVIDIA cuBLAS 13.11.0.59 | [Redistributable archive directory](https://developer.download.nvidia.com/compute/cuda/redist/libcublas/windows-x86_64/), [CUDA terms](https://docs.nvidia.com/cuda/eula/index.html) — proprietary, subject to applicable package terms. Installer copies license/notice files found in the archive. |
| uv | [Repository](https://github.com/astral-sh/uv), [license policy](https://github.com/astral-sh/uv/blob/main/docs/reference/policies/license.md) — MIT OR Apache-2.0. |
| Python standalone builds | [Repository](https://github.com/astral-sh/python-build-standalone), [license](https://github.com/astral-sh/python-build-standalone/blob/main/LICENSE), [CPython terms](https://docs.python.org/3/license.html) — multiple applicable notices; consult actual distribution. |
| Python dependencies | Basalt's upstream lockfile, installed by `uv sync --locked`; individual packages have separate licenses. |
| Model catalogue | [Model repository](https://huggingface.co/florian862-art/Qwen4-35B-A3B-STQ-Basalt) — supplied model-page metadata identifies Apache-2.0; confirm exact revision and base-model terms before use or redistribution. |

This is a source and attribution inventory, not a complete legal audit or a grant of rights to redistribute downloaded files. Do not include runtime folders, model weights, downloaded archives or binaries in the GitHub repository or release assets. The proposed project license applies only to publisher-owned code, not to upstream components. Review exact downloaded terms and any copied code before release.
