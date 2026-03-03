---
phase: implementation
title: Implementation Guide
description: Technical implementation notes, patterns, and code guidelines
feature: gateway-setup
---

# Implementation Guide — Gateway Setup

## Development Setup

**Prerequisites trên server:**
```bash
# Check Docker
docker --version          # >= 24.x
docker compose version    # >= 2.x

# Install Docker nếu chưa có (Ubuntu)
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
newgrp docker
```

**Prerequisites local (để generate bcrypt):**
```bash
# macOS
brew install httpd        # cài htpasswd

# Ubuntu/Debian
sudo apt install apache2-utils
```

## Code Structure

```
devserver/
├── docker-compose.yml          # Core services: cloudflared, traefik, portainer
├── .env.example                # Template — commit vào git
├── .env                        # Actual secrets — gitignored
├── .gitignore
└── traefik/
    └── traefik.yml             # Traefik static configuration
```

## Implementation Notes

### `traefik/traefik.yml` — Traefik Static Config

```yaml
api:
  dashboard: true

entryPoints:
  web:
    address: ":80"

providers:
  docker:
    endpoint: "unix:///var/run/docker.sock"
    exposedByDefault: false
    network: proxy

log:
  level: INFO

accessLog: {}
```

### `docker-compose.yml` — Core Services

```yaml
version: "3.8"

networks:
  proxy:
    external: false

volumes:
  portainer_data:

services:
  cloudflared:
    image: cloudflare/cloudflared:latest
    restart: unless-stopped
    command: tunnel --no-autoupdate run
    environment:
      - TUNNEL_TOKEN=${TUNNEL_TOKEN}
    networks:
      - proxy

  traefik:
    image: traefik:v3
    restart: unless-stopped
    networks:
      - proxy
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - ./traefik/traefik.yml:/etc/traefik/traefik.yml:ro
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.dashboard.rule=Host(`traefik.${DOMAIN}`)"
      - "traefik.http.routers.dashboard.service=api@internal"
      - "traefik.http.routers.dashboard.middlewares=auth"
      - "traefik.http.middlewares.auth.basicauth.users=${TRAEFIK_DASHBOARD_CREDENTIALS}"

  portainer:
    image: portainer/portainer-ce:latest
    restart: unless-stopped
    networks:
      - proxy
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - portainer_data:/data
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.portainer.rule=Host(`portainer.${DOMAIN}`)"
      - "traefik.http.services.portainer.loadbalancer.server.port=9000"
```

### `.env.example`

```env
# Cloudflare Tunnel Token
# Get from: Cloudflare Dashboard → Zero Trust → Networks → Tunnels → your-tunnel → Overview
TUNNEL_TOKEN=

# Base domain (without subdomain)
DOMAIN=hiiamtrong.me

# Traefik Dashboard Basic Auth
# Generate: htpasswd -nb admin yourpassword
# Example output: admin:$apr1$...
TRAEFIK_DASHBOARD_CREDENTIALS=admin:$$apr1$$...
```

> **Note:** Trong docker-compose, `$` trong `.env` cần escape thành `$$`

### Thêm service mới

```yaml
# Trong docker-compose.yml hoặc file compose riêng
services:
  myapp:
    image: containous/whoami  # example
    restart: unless-stopped
    networks:
      - proxy                 # PHẢI join proxy network
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.myapp.rule=Host(`myapp.${DOMAIN}`)"
      - "traefik.http.services.myapp.loadbalancer.server.port=80"
```

## Integration Points

**Cloudflare Tunnel → Traefik:**
- Cloudflare Dashboard: Public Hostname `*.hiiamtrong.me` → Service: `http://traefik:80`
- `traefik` hostname resolved via Docker internal DNS (cùng `proxy` network)

**Traefik → Services:**
- Docker provider poll Docker socket mỗi vài giây
- Khi container mới start với `traefik.enable=true` → tự động add route
- Route dựa trên `Host()` header từ Cloudflare

## Error Handling

**cloudflared không connect được:**
```bash
docker logs cloudflared
# Check: TUNNEL_TOKEN có đúng không
# Check: server có outbound internet không
```

**Traefik không nhận service:**
```bash
docker logs traefik
# Check: container có join "proxy" network không
# Check: labels có đúng syntax không
# Access dashboard: traefik.hiiamtrong.me
```

**404 Not Found từ Cloudflare:**
- Check CF Tunnel Public Hostname configuration
- Check tunnel status: CF Dashboard → Zero Trust → Tunnels → health

## Security Notes

**Docker socket:**
```yaml
volumes:
  - /var/run/docker.sock:/var/run/docker.sock:ro  # READ-ONLY cho Traefik
```

**Traefik dashboard:**
- Protected bằng HTTP Basic Auth (bcrypt)
- Chỉ accessible qua Cloudflare Tunnel (không trực tiếp)

**Portainer:**
- Lần đầu truy cập: tạo admin account ngay (timeout 5 phút)
- Mount Docker socket read-write (cần để Portainer quản lý containers)

**`.env` file:**
```bash
# gitignore
echo ".env" >> .gitignore
chmod 600 .env  # chỉ owner đọc được
```
