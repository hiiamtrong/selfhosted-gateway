---
phase: planning
title: Project Planning & Task Breakdown
description: Break down work into actionable tasks and estimate timeline
feature: gateway-setup
---

# Project Planning & Task Breakdown — Gateway Setup

## Milestones

- [x] **M1: Cloudflare Tunnel hoạt động** — 4 connections đến Cloudflare HKG via QUIC
- [x] **M2: Traefik routing hoạt động** — `traefik.hiiamtrong.me` accessible (DNS → Cloudflare IPs)
- [x] **M3: Portainer accessible** — `portainer.hiiamtrong.me` hiển thị UI
- [ ] **M4: End-to-end verified** — thêm test service và verify domain routing

## Task Breakdown

### Phase 1: Prerequisites (Server-side)

- [x] **1.1** Verify Docker + Docker Compose đã installed trên server — Docker 29.0.0, Compose v2.40.3
- [x] **1.2** Tạo thư mục project trên server — `~/gateway/`
- [x] **1.3** Cloudflare: Tạo Tunnel `home-server` trong Zero Trust Dashboard
- [x] **1.4** Cloudflare: Cấu hình wildcard route `*.hiiamtrong.me` → `http://traefik:80`

### Phase 2: Config Files

- [x] **2.1** Tạo `traefik/traefik.yml` — Traefik static config
- [x] **2.2** Tạo `docker-compose.yml` — cloudflared + traefik + portainer
- [x] **2.3** Tạo `.env.example` — template cho secrets
- [x] **2.gitignore** Tạo `.gitignore` — gitignore `.env`
- [x] **2.4** Tạo `.env` trên server với TUNNEL_TOKEN, DOMAIN, TRAEFIK_DASHBOARD_CREDENTIALS
- [x] **2.5** Generate bcrypt hash: `htpasswd -nb admin <yourpassword>` — escape `$` → `$$` khi paste vào `.env`

### Phase 3: Deploy

- [x] **3.1** Copy files lên server — docker-compose.yml, traefik/traefik.yml, .env.example
- [x] **3.2** `docker compose up -d` — 3 containers started: cloudflared, traefik, portainer
- [x] **3.3** Verify cloudflared: 4 tunnel connections đến Cloudflare HKG (QUIC protocol)
- [x] **3.4** Verify Traefik: Docker provider + traefik provider running

### Phase 4: Verification

- [x] **4.1** Truy cập `traefik.hiiamtrong.me` → basic auth → dashboard OK
- [x] **4.2** Truy cập `portainer.hiiamtrong.me` → Portainer UI accessible
- [ ] **4.3** Thêm test service (ví dụ `whoami`) với Traefik labels
- [ ] **4.4** Verify `whoami.hiiamtrong.me` accessible từ internet
- [ ] **4.5** Test restart: `docker compose restart` → confirm tất cả auto-recover

## Dependencies

```
1.3 (CF Tunnel token) → 2.4 (.env) → 3.2 (docker compose up)
2.1 (traefik.yml) ──────────────────↗
2.2 (compose file) ─────────────────↗
```

**External dependencies:**
- Cloudflare account với Zero Trust access
- Domain `hiiamtrong.me` đang active trên Cloudflare
- Server có internet outbound (để cloudflared kết nối ra Cloudflare)

## Risks & Mitigation

| Risk | Likelihood | Mitigation |
|---|---|---|
| ISP block outbound kết nối Cloudflare | Low | Cloudflare Tunnel dùng HTTPS port 443, hiếm bị block |
| Docker socket security | Medium | Mount read-only cho Traefik: `/var/run/docker.sock:ro` |
| Portainer bị exposed mà không có auth | Medium | Portainer tự có authentication system khi setup lần đầu |
| Tunnel token leaked | Medium | Store trong `.env`, gitignore `.env`, rotate token nếu cần |

## Resources Needed

- **Tools:** Docker, Docker Compose, `htpasswd` (apache2-utils) cho bcrypt
- **Services:** Cloudflare account (free tier đủ dùng)
- **Access:** SSH vào server `ubuntu@192.168.1.8`
