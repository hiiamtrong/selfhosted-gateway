---
phase: design
title: System Design & Architecture
description: Define the technical architecture, components, and data models
feature: gateway-setup
---

# System Design & Architecture — Gateway Setup

## Architecture Overview

```mermaid
graph TD
    User["User (Browser/Client)"] -->|HTTPS| CF["Cloudflare Edge\n*.hiiamtrong.me"]
    CF -->|"HTTP via Tunnel\n(QUIC/HTTP2)"| CFD["cloudflared\n(Docker Container)"]

    subgraph "Home Server 192.168.1.8"
        subgraph "Docker Network: proxy"
            CFD -->|"http://traefik:80\n(Docker DNS)"| TR["Traefik v3\n(Reverse Proxy)"]
            TR -->|"api@internal\n(built-in)"| TRD["Dashboard UI\n(not a container)"]
            TR -->|route| PT["Portainer CE\n(:9000)"]
            TR -->|route| S1["Future Services\n(e.g. :3000, :8080)"]
        end
    end
```

> **Note:** `traefik.hiiamtrong.me` routes đến `api@internal` — đây là built-in service của Traefik, **không phải container riêng**.
> cloudflared biết forward đến `http://traefik:80` thông qua **Public Hostname config trên Cloudflare Dashboard** (bước manual một lần).

**Technology stack:**
- **Cloudflare Tunnel (cloudflared):** Outbound tunnel, zero port forwarding needed
- **Traefik v3:** Reverse proxy với Docker provider (auto-discover via labels)
- **Portainer CE:** Docker management web UI
- **Docker Compose:** Service orchestration

## Configuration Models

Không có database. Config là các YAML/TOML files:

**Cloudflare Tunnel config** (managed via CF Dashboard):
```
Tunnel ID → Public Hostnames:
  *.hiiamtrong.me → http://traefik:80
```

**Traefik static config** (`traefik/traefik.yml`):
```yaml
entryPoints:
  web: ":80"
providers:
  docker:
    exposedByDefault: false
api:
  dashboard: true
```

**Docker service routing** (via labels):
```yaml
labels:
  traefik.enable: "true"
  traefik.http.routers.{name}.rule: "Host(`{name}.hiiamtrong.me`)"
  traefik.http.services.{name}.loadbalancer.server.port: "{port}"
```

## API Design

Không có custom API. Communication:
- **Cloudflare → cloudflared:** Proprietary Cloudflare Tunnel protocol (QUIC/HTTP2)
- **cloudflared → Traefik:** HTTP/1.1 trên port 80, `Host` header forwarded
- **Traefik → services:** HTTP với `Host` header để route

## Component Breakdown

### cloudflared
- Image: `cloudflare/cloudflared:latest`
- Auth: `TUNNEL_TOKEN` environment variable
- Restart policy: `unless-stopped`
- No ports exposed (outbound only)

### Traefik v3
- Image: `traefik:v3`
- Listens: port 80 — **NOT published to host** (only reachable within `proxy` Docker network)
- Mounts: Docker socket (read-only), `traefik/traefik.yml`
- Dashboard: `api@internal` service, exposed via router with Basic Auth middleware
- Logs: access logs + error logs

### Portainer CE
- Image: `portainer/portainer-ce:latest`
- Internal port: 9000 (HTTP)
- Volumes: `portainer_data` persistent volume, Docker socket
- Routed via Traefik at `portainer.hiiamtrong.me`

## Design Decisions

**1. Cloudflare Tunnel thay vì VPN/port forwarding**
- Không cần static IP, không cần cấu hình router
- Cloudflare làm DDoS protection tự động
- Free tier của Cloudflare Zero Trust đủ dùng

**2. Traefik thay vì Nginx Proxy Manager**
- Auto-discover services qua Docker labels — không cần click UI để thêm route
- Phù hợp hơn cho workflow code/deploy
- Traefik v3 có native Docker provider

**3. Cloudflare SSL (Flexible) thay vì Let's Encrypt trên Traefik**
- Đơn giản hơn — Cloudflare cấp SSL tự động cho `*.hiiamtrong.me`
- Không cần Cloudflare API token trong Traefik
- Tunnel traffic giữa Cloudflare và server được encrypt bởi tunnel protocol

**4. Portainer thay vì SSH + docker commands**
- Web UI trực quan để xem logs, restart containers, inspect networks
- Accessible từ bất kỳ đâu qua browser

**Alternatives considered:**
- Nginx Proxy Manager: cần click UI thủ công, ít automation
- Coolify: all-in-one nhưng opinionated, ít control hơn
- WireGuard VPN: cần cài client, không "just works"

## Non-Functional Requirements

**Performance:**
- Traefik overhead: < 1ms latency per request (benchmark: sub-ms)
- Cloudflare Tunnel: thêm ~5-20ms latency (Cloudflare edge proximity)

**Scalability:**
- Docker network: hỗ trợ 65k+ containers
- Cloudflare Free tier: unlimited requests

**Security:**
- Traefik dashboard: Basic Auth (bcrypt hash)
- Portainer: own auth system
- Docker socket: mount read-only cho Traefik (`/var/run/docker.sock:ro`)
- Không expose port 80/443 trực tiếp ra internet

**Reliability:**
- Restart policy: `unless-stopped` cho tất cả services
- Cloudflare Tunnel: tự reconnect khi mất kết nối
