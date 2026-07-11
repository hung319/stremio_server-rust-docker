# Stream Server — Docker

Docker image cho [perpetus/stream-server](https://github.com/perpetus/stream-server) — open-source torrent streaming engine thay thế Stremio server.js.

## Features

- **libtorrent backend** (C++ FFI, battle-tested)
- **Jellyfin FFmpeg 7.x** (HEVC/VP9/AV1, HLS optimizations)
- Multi-stage build (build ~800MB, runtime ~250MB)
- Non-root user
- Health check endpoint

## Quick Start

```bash
docker build -t stream-server .
docker run -d -p 11470:11470 --name stream-server stream-server
```

## Docker Compose

```bash
docker-compose up -d
```

## Endpoints

| Endpoint | Description |
|----------|-------------|
| `http://localhost:11470` | Main API |
| `http://localhost:11470/heartbeat` | Health check |
| `http://localhost:11470/stats.json` | Server stats |

## Build Args

| Arg | Default | Description |
|-----|---------|-------------|
| `REPO_URL` | `https://github.com/perpetus/stream-server.git` | Source repo |
| `REPO_BRANCH` | `master` | Branch to build |
| `RUST_VERSION` | `1.85` | Rust toolchain version |
| `JELLYFIN_FFMPEG_VERSION` | `7.1.4-3` | Jellyfin FFmpeg version |

## Persistent Data

Torrent cache và settings lưu tại `/app/data`. Sử dụng volume:

```bash
docker run -d -p 11470:11470 \
  -v stream-data:/app/data \
  --name stream-server \
  stream-server
```

## Dependencies

### Build (inside Docker)
- Rust ≥ 1.85 (edition 2024)
- libtorrent-rasterbar-dev (≥ 2.0)
- libboost-dev
- libclang-dev (autocxx)
- libgtk-3-dev (tao windowing)
- libayatana-appindicator3-dev (tray icon)
- g++ (C++17)

### Runtime (inside Docker)
- libtorrent-rasterbar2.0
- libboost-*1.74.0
- libgtk-3-0, libglib2.0-0
- libayatana-appindicator3-1
- libssl3
- Jellyfin FFmpeg 7.x
