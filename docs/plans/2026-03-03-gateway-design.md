# Gateway Design: Cloudflare Tunnel + Traefik + Portainer

**Date:** 2026-03-03
**Status:** Approved

## Context

Home server tại `192.168.1.8` (Ubuntu) không có public static IP và đứng sau NAT. Cần một gateway để:
- Expose services ra internet qua domain `hiiamtrong.me`
- Tự động routing theo domain, không cần sửa config khi thêm service mới
- Quản lý Docker containers qua web UI

**Constraint chính:** Không có static IP → bắt buộc dùng outbound tunnel (Cloudflare Tunnel).

---

## Architecture

```
Internet (HTTPS)
      ↓
Cloudflare Edge  ← *.hiiamtrong.me (SSL termination)
      ↓ HTTP (encrypted tunnel)
cloudflared (Docker container)
      ↓
Traefik (:80) — Docker socket, auto-discover services via labels
      ├── traefik.hiiamtrong.me   → Traefik Dashboard (basic auth)
      └── portainer.hiiamtrong.me → Portainer UI
      └── *.hiiamtrong.me         → any future service
```

---

## Components

| Component | Image | Role |
|---|---|---|
| `cloudflared` | `cloudflare/cloudflared` | Outbound tunnel → Cloudflare, no port forwarding needed |
| `traefik` | `traefik:v3` | Internal reverse proxy, auto-discover via Docker labels |
| `portainer` | `portainer/portainer-ce` | Web UI to manage Docker containers |

---

## File Structure

```
devserver/
├── docker-compose.yml        # all core services
├── .env.example              # template for secrets
├── .env                      # actual secrets (gitignored)
└── traefik/
    └── traefik.yml           # Traefik static config
```

> `cloudflared` config is managed via Cloudflare Dashboard (Zero Trust → Tunnels),
> credentials injected as `TUNNEL_TOKEN` env var.

---

## Docker Network

- Network name: `proxy`
- All services that need to be routed by Traefik join this network
- Traefik reads Docker socket to discover services

---

## Adding a New Service (Workflow)

No config file changes needed — just add Docker labels:

```yaml
services:
  myapp:
    image: myapp:latest
    networks:
      - proxy
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.myapp.rule=Host(`myapp.hiiamtrong.me`)"
      - "traefik.http.services.myapp.loadbalancer.server.port=3000"
```

Then update Cloudflare Tunnel routing to send `myapp.hiiamtrong.me` → `http://traefik:80`.

---

## SSL Strategy

- **Cloudflare → User:** Full HTTPS (managed by Cloudflare, free)
- **Cloudflare → Server:** HTTP via encrypted Cloudflare Tunnel (Flexible SSL mode)
- No Let's Encrypt needed — Cloudflare handles it

---

## Security

- Traefik dashboard: protected with HTTP Basic Auth middleware
- Portainer: protected with Portainer's own authentication
- Databases (future Redis/Postgres): NOT exposed directly, accessed via web UIs or SSH tunnel

---

## Environment Variables Required

| Variable | Description |
|---|---|
| `TUNNEL_TOKEN` | Cloudflare Tunnel token (from Zero Trust dashboard) |
| `TRAEFIK_DASHBOARD_CREDENTIALS` | bcrypt hash for basic auth `user:hash` |
| `DOMAIN` | Base domain, e.g. `hiiamtrong.me` |

---

## Pre-requisites (Manual Steps)

1. Cloudflare account với domain `hiiamtrong.me`
2. Tạo Tunnel trong Cloudflare Zero Trust → Access → Tunnels
3. Lấy Tunnel Token
4. Cấu hình Public Hostname trong tunnel:
   - `*.hiiamtrong.me` → `http://traefik:80`  _(wildcard route)_
   - hoặc từng subdomain cụ thể

---

## Verification

1. SSH vào server, chạy `docker compose up -d`
2. Truy cập `traefik.hiiamtrong.me` → thấy Traefik dashboard (login bằng basic auth)
3. Truy cập `portainer.hiiamtrong.me` → thấy Portainer setup page
4. Thêm 1 test service với label → verify domain routing hoạt động
