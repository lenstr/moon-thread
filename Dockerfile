# syntax=docker/dockerfile:1
# The final stage exports the static site. No image is pushed to a registry.
FROM scratch AS downloads
ADD --unpack=true --checksum=sha256:36c2132109d8edefa142736e6d1cce12b7dcf590c46bbe48c9a8e5da890de598 \
    https://github.com/jdx/mise/releases/download/v2026.12.14/mise-v2026.12.14-linux-x64.tar.xz /
ADD --unpack=true --checksum=sha256:5ef099434875a9c9178db4c6d058b829f9b0619aaf9258ee38dec848acc216b9 \
    https://github.com/astral-sh/uv/releases/download/0.14.0/uv-x86_64-unknown-linux-gnu.tar.gz /
ADD --unpack=true --checksum=sha256:93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5 \
    https://download-mirror.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz /
ADD --unpack=true --checksum=sha256:e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564 \
    https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz /

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS tools
RUN test "$(dpkg --print-architecture)" = amd64 \
    && apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates clang gcc libjpeg-dev libpng-dev libsdl3-dev lld \
        make pkg-config xz-utils zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# Match the font metrics and WebP encoder used to verify the game on Mac.
RUN --mount=from=downloads,source=/freetype-2.15.0,target=/tmp/freetype,rw \
    cd /tmp/freetype \
    && ./configure --disable-static --without-harfbuzz \
    && make -j4 \
    && make install
RUN --mount=from=downloads,source=/libwebp-1.6.0,target=/tmp/webp,rw \
    cd /tmp/webp \
    && ./configure --disable-static --disable-dependency-tracking \
        --enable-libwebpmux --enable-libwebpdemux \
    && make -j4 \
    && make install \
    && ldconfig

COPY --from=downloads /mise/bin/mise /uv-x86_64-unknown-linux-gnu/uv /usr/local/bin/
WORKDIR /game
ENV UV_PYTHON=3.15.3 \
    UV_NO_BINARY_PACKAGE=pillow \
    UV_LINK_MODE=copy
COPY mise.toml ./
RUN mise trust && mise install && uv python install "$UV_PYTHON"

COPY tools/prepare.py tools/hud.py tools/pages.py tools/
RUN mise run setup \
    && uv sync --script tools/hud.py \
    && uv sync --script tools/pages.py

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Prepare the same scalar libopus used on Mac before the offline build.
COPY tools/web_audio.py tools/
RUN uv run --script tools/web_audio.py

FROM tools AS game
ENV MISE_OFFLINE=1 UV_OFFLINE=1
COPY tools/ tools/
COPY src/ src/
COPY web/ web/
COPY pwa/ pwa/
# Discard generated meshes and build intermediates when the step ends.
RUN --network=none \
    --mount=type=bind,source=assets,target=/game/assets,rw \
    --mount=type=tmpfs,target=/game/build \
    mise run test \
    && mise run pages \
    && cp -R build/pages /site

FROM scratch AS site
# BuildKit writes provenance at the export root, outside the public directory.
COPY --from=game /site/ /pages/
