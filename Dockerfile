# =============================================================================
# Stream Server Dockerfile (libtorrent + Jellyfin FFmpeg)
#
# Requires: Rust ≥ 1.85 (edition 2024), glibc ≥ 2.36 (Debian bookworm+)
# Build:   docker build -t stream-server .
# Run:     docker run -d -p 11470:11470 --name stream-server stream-server
# =============================================================================

# --------------- Stage 1: Build ---------------
# Rust 1.85+ required: server/enginefs/libtorrent-sys/async-rar use edition 2024
FROM rust:1.85-bookworm AS builder

# ── Build-time system libraries ──
# Core:
#   pkg-config, libssl-dev        : locate headers / OpenSSL
#   g++ (build-essential)         : C++17 compiler for cxx-build + autocxx + cc
#   git                           : build.rs embeds git SHA
#   libclang-dev                  : autocxx/bindgen (async-rar, async-sevenz need libclang)
#
# Torrent:
#   libtorrent-rasterbar-dev      : C++ torrent engine (pkg-config >= 2.0)
#   libboost-dev                  : Boost headers (libtorrent dependency)
#
# Desktop/tray (tao + tray-icon):
#   libgtk-3-dev                  : GTK3 headers/libs (tao windowing backend on Linux)
#   libayatana-appindicator3-dev  : system tray icon support
#
# Note: libfuse2 is only needed for AppImage building, not Docker.
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    pkg-config \
    libssl-dev \
    git \
    libclang-dev \
    libtorrent-rasterbar-dev \
    libboost-dev \
    libgtk-3-dev \
    libayatana-appindicator3-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src

# --- Layer cache: copy manifests first, then source ---
COPY Cargo.toml Cargo.lock ./
COPY server/Cargo.toml server/Cargo.toml
COPY enginefs/Cargo.toml enginefs/Cargo.toml
COPY stremio-runtime-stub/Cargo.toml stremio-runtime-stub/Cargo.toml
COPY updater-helper/Cargo.toml updater-helper/Cargo.toml
COPY settings-gui/Cargo.toml settings-gui/Cargo.toml
COPY bindings/async-rar/Cargo.toml bindings/async-rar/Cargo.toml
COPY bindings/libtorrent-sys/Cargo.toml bindings/libtorrent-sys/Cargo.toml
COPY bindings/async-sevenz/Cargo.toml bindings/async-sevenz/Cargo.toml

COPY . .

# Build release binary (default features = libtorrent backend)
RUN cargo build --release --bin server

# --------------- Stage 2: Runtime ---------------
FROM debian:bookworm-slim AS runtime

# ── Runtime shared libraries ──
# Torrent engine:
#   libtorrent-rasterbar2.0      : shared .so for libtorrent
#   libboost-*1.74.0             : Boost runtime (libtorrent needs these)
#
# Crypto:
#   libssl3                      : OpenSSL runtime
#
# Desktop/tray (tao + tray-icon linked into binary):
#   libgtk-3-0                   : GTK3 runtime
#   libglib2.0-0                 : GLib (GTK dependency)
#   libayatana-appindicator3-1   : tray icon runtime
#
# Utilities:
#   curl                         : healthcheck endpoint
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    libssl3 \
    libtorrent-rasterbar2.0 \
    libboost-system1.74.0 \
    libboost-filesystem1.74.0 \
    libboost-chrono1.74.0 \
    libboost-atomic1.74.0 \
    libgtk-3-0 \
    libglib2.0-0 \
    libayatana-appindicator3-1 \
    curl \
    && rm -rf /var/lib/apt/lists/*

# ── Jellyfin FFmpeg 7.x ──
# Same build Stremio server.js uses. Extra codecs (HEVC/VP9/AV1),
# HLS optimizations. Installs to /usr/lib/jellyfin-ffmpeg/.
ARG JELLYFIN_FFMPEG_VERSION=7.1.4-3
RUN apt-get update \
    && apt-get install -y --no-install-recommends wget \
    && wget -q "https://repo.jellyfin.org/files/ffmpeg/debian/latest-7.x/amd64/jellyfin-ffmpeg7_${JELLYFIN_FFMPEG_VERSION}-bookworm_amd64.deb" \
        -O /tmp/jellyfin-ffmpeg.deb \
    && dpkg -i /tmp/jellyfin-ffmpeg.deb || apt-get install -fy --no-install-recommends \
    && rm -f /tmp/jellyfin-ffmpeg.deb \
    && apt-get purge -y wget && apt-get autoremove -y \
    && rm -rf /var/lib/apt/lists/*

# Symlink so ffmpeg/ffprobe are in PATH (stream-server shells out to them)
RUN ln -sf /usr/lib/jellyfin-ffmpeg/ffmpeg   /usr/local/bin/ffmpeg \
    && ln -sf /usr/lib/jellyfin-ffmpeg/ffprobe  /usr/local/bin/ffprobe \
    && ln -sf /usr/lib/jellyfin-ffmpeg/ffplay   /usr/local/bin/ffplay

# ── Non-root user ──
RUN groupadd -r streamserver && useradd -r -g streamserver -d /app -s /sbin/nologin streamserver

WORKDIR /app

COPY --from=builder /src/target/release/server /app/stream-server

RUN mkdir -p /app/data /tmp/stream-server \
    && chown -R streamserver:streamserver /app /tmp/stream-server

EXPOSE 11470

USER streamserver

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -sf http://localhost:11470/heartbeat || exit 1

ENTRYPOINT ["/app/stream-server"]
