# whisper.cpp builds for Juiced

[whisper.cpp](https://github.com/ggml-org/whisper.cpp) publishes no Linux GPU builds. This
repository builds each whisper.cpp release, unchanged, for Linux x86-64 and publishes the
builds as a GitHub release with the same tag. [Juiced](https://github.com/Nulifyer/Juiced)
installs whisper.cpp from these releases and offers newer ones as engine updates, so a new
whisper.cpp release reaches Juiced without a Juiced release.

## What a release contains

| Asset | Runs on |
|---|---|
| `whisper-<tag>-linux-cpu-x86_64.tar.gz` | Any x86-64 CPU |
| `whisper-<tag>-linux-vulkan-x86_64.tar.gz` | Vulkan GPUs, falling back to the CPU |
| `whisper-<tag>-linux-rocm-<target>.tar.gz` | AMD GPUs: `gfx110X` (RDNA 3), `gfx1150`, `gfx1151` (Strix), `gfx120X` (RDNA 4) |

Each archive unpacks to one directory with `whisper-server`, `whisper-cli`, their libraries
and `licenses/`. Backends load at runtime, and the CPU backend ships one library per x86-64
feature level so whisper.cpp uses the best one the processor has. ROCm builds bundle the
ROCm libraries they use (ROCm version in `ROCM_VERSION` of the workflow) and the rocBLAS and
hipBLASLt kernel databases. Binaries need glibc 2.39 or newer and `libgomp1`.

`SHA256SUMS` lists every archive's digest, and GitHub records each asset's digest, which
Juiced checks before it installs.

## How builds happen

[`release.yml`](.github/workflows/release.yml) runs daily. When whisper.cpp's latest release
has no release here yet, it builds every variant with
[`scripts/build-linux.sh`](scripts/build-linux.sh) on Ubuntu 24.04 and publishes them
together. To build a specific release:

```sh
gh workflow run release.yml --repo Nulifyer/whisper.cpp-builds -f tag=v1.9.6
```

GitHub disables scheduled workflows in a repository with no commits for 60 days. If daily
builds stop, re-enable the workflow from the Actions tab.

To build one variant locally (the ROCm variant needs a TheRock tarball under `ROCM_PATH`):

```sh
git clone --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp src
scripts/build-linux.sh cpu v1.9.6 src
```

## Licenses

whisper.cpp and ggml are MIT licensed; ROCm components keep their own licenses. Each archive
carries the licenses it needs in `licenses/`. The scripts and workflow here are under the
Apache License 2.0 ([LICENSE](LICENSE)).
