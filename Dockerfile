# Secure Speech-to-Text - GPU Dockerfile
#
# Two CUDA generations live in this image:
#   - CTranslate2 (runs the Whisper model) is built against CUDA 12. It uses
#     cuBLAS 12 from this base image.
#   - PyTorch (VAD, alignment, diarization) comes from PyPI with its own
#     CUDA 13.2 and cuDNN 9 wheels inside /opt/venv.
# Keep the base on a CUDA 12 runtime until CTranslate2 ships CUDA 13 builds.
# The host needs an NVIDIA driver that supports CUDA 13.
#
# Python target: 3.13 (matches .python-version and Dockerfile.cpu).
#
# This base is ubuntu22.04, whose *system* Python is 3.10. We do not use it --
# 3.13 comes from the deadsnakes PPA below and is made the default via
# update-alternatives. Don't "simplify" this by switching to the ubuntu24.04
# base: it ships Python 3.12, which is further from the 3.13 standard, not
# closer. WhisperX requires >=3.10,<3.14, so 3.13 is the newest usable minor.
FROM nvidia/cuda:12.8.0-cudnn-runtime-ubuntu22.04

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Fix PyTorch 2.6+ weights_only default change (pyannote models need this)
ENV TORCH_FORCE_NO_WEIGHTS_ONLY_LOAD=1

# Install Python 3.13 and system dependencies
RUN apt-get update && apt-get install -y \
    software-properties-common \
    && add-apt-repository ppa:deadsnakes/ppa \
    && apt-get update && apt-get install -y \
    python3.13 \
    python3.13-dev \
    ffmpeg \
    git \
    && rm -rf /var/lib/apt/lists/*

# Set Python 3.13 as default
RUN update-alternatives --install /usr/bin/python python /usr/bin/python3.13 1 \
    && update-alternatives --install /usr/bin/python3 python3 /usr/bin/python3.13 1

# uv installs the locked dependencies. It uses the Python 3.13 installed
# above and must not download its own.
COPY --from=ghcr.io/astral-sh/uv:0.13.17 /uv /uvx /bin/
ENV UV_PYTHON_DOWNLOADS=0 \
    UV_LINK_MODE=copy \
    UV_NO_DEV=1 \
    UV_PROJECT_ENVIRONMENT=/opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# Set working directory
WORKDIR /app

# Install the locked dependencies into /opt/venv. The torch version comes
# from uv.lock (see override-dependencies in pyproject.toml).
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked

# Put the cuDNN 9 wheel that torch installs first on the library path, so
# CTranslate2 loads the same libcudnn.so.9 as torch and not the base image's.
ENV LD_LIBRARY_PATH=/opt/venv/lib/python3.13/site-packages/nvidia/cudnn/lib:$LD_LIBRARY_PATH

# Copy application code
COPY . .

# Create input/output directories
RUN mkdir -p input output

# Set default command
ENTRYPOINT ["python", "secure_speech_to_text.py"]
CMD ["--help"]

