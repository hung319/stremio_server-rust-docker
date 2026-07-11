# =============================================================================
# Stream Server — Docker Image (libtorrent + Jellyfin FFmpeg)
#
# Tự clone source từ GitHub, build từ source, chạy headless server.
#
# Build:   docker build -t stream-server .
# Run:     docker run -d -p 11470:11470 --name stream-server stream-server
# Compose: docker-compose up -d
# =============================================================================

# ── Build args (tùy chỉnh repo/branch nếu cần) ──
ARG REPO_URL=https://github.com/perpetus/stream-server.git
ARG REPO_BRANCH=master
ARG RUST_VERSION=1.85

# ============== Stage 1: Build ==============
FROM rust:${RUST_VERSION}-bookworm AS builder

ARG REPO_URL
ARG REPO_BRANCH

# ── System deps ──
# Core:
#   build-essential (g++)        C++17 compiler cho cxx-build, autocxx, cc
#   pkg-config                   locate headers
#   libssl-dev                   OpenSSL (TORRENT_USE_OPENSSL)
#   git                          build.rs embed git SHA
#   libclang-dev                 autocxx/bindgen (async-rar, async-sevenz)
# Torrent:
#   libtorrent-rasterbar-dev     C++ torrent engine (pkg-config >= 2.0)
#   libboost-dev                 Boost headers (libtorrent dep)
# Desktop/tray:
#   libgtk-3-dev                 tao windowing backend on Linux
#   libayatana-appindicator3-dev system tray icon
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

# ── Clone source ──
WORKDIR /src
RUN git clone --depth 1 --branch ${REPO_BRANCH} ${REPO_URL} .

# ── Build ──
# Default features = libtorrent backend (C++ FFI via cxx)
RUN cargo build --release --bin server

# ============== Stage 2: Runtime ==============
FROM debian:bookworm-slim AS runtime

# ── Runtime shared libs ──
# Torrent:
#   libtorrent-rasterbar2.0      shared .so
#   libboost-*1.74.0             Boost runtime
# Crypto:
#   libssl3                      OpenSSL runtime
# Desktop/tray (linked into binary by tao + tray-icon):
#   libgtk-3-0                   GTK3
#   libglib2.0-0                 GLib
#   libayatana-appindicator3-1   tray icon
# Util:
#   curl                         healthcheck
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
# HLS optimizations. Installed to /usr/lib/jellyfin-ffmpeg/.
ARG JELLYFIN_FFMPEG_VERSION=7.1.4-3
RUN apt-get update \
    && apt-get install -y --no-install-recommends wget \
    && wget -q "https://repo.jellyfin.org/files/ffmpeg/debian/latest-7.x/amd64/jellyfin-ffmpeg7_${JELLYFIN_FFMPEG_VERSION}-bookworm_amd64.deb" \
        -O /tmp/jellyfin-ffmpeg.deb \
    && dpkg -i /tmp/jellyfin-ffmpeg.deb || apt-get install -fy --no-install-recommends \
    && rm -f /tmp/jellyfin-ffmpeg.deb \
    && apt-get purge -y wget && apt-get autoremove -y \
    && rm -rf /var/lib/apt/lists/*

# Symlink ffmpeg/ffprobe into PATH (stream-server shells out to them)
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
