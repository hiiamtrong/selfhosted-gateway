---
phase: testing
title: Testing Strategy
description: Define testing approach, test cases, and quality assurance
feature: gateway-setup
---

# Testing Strategy — Gateway Setup

## Test Coverage Goals

Infrastructure setup — không có unit tests. Testing tập trung vào:
- **Integration tests:** Verify các components kết nối đúng với nhau
- **End-to-end tests:** Verify traffic flow từ internet → service
- **Smoke tests:** Quick checks sau mỗi lần deploy

## Smoke Test Script

```bash
bash scripts/smoke-test.sh
```

Tự động hóa 12 test cases. Run sau mỗi lần deploy hoặc restart.

## Integration Tests

- [x] **IT-1: cloudflared ↔ Cloudflare** — 4+ tunnel connections, config `*.hiiamtrong.me → http://traefik:80`
- [x] **IT-2: Traefik internal** — listening port 80, API secured (8080 NOT exposed)
- [x] **IT-3: proxy network** — tất cả 3 containers joined `proxy` network
- [x] **IT-4: Docker socket security** — Traefik mounts docker.sock `:ro` (RW=false)
- [x] **IT-5: Traefik no host ports** — PortBindings = {} (không publish ra host)
- [x] **IT-6: Restart policies** — `unless-stopped` trên tất cả containers

```bash
# Manual check cloudflared config
docker logs gateway-cloudflared-1 2>&1 | grep "Updated to new configuration"
# Expected: *.hiiamtrong.me → http://traefik:80
```

## End-to-End Tests

- [x] **E2E 1: Traefik Dashboard accessible**
  - `https://traefik.hiiamtrong.me` → **HTTP 401** (basic auth prompt)
  - HTTPS lock icon = Cloudflare SSL ✅

- [x] **E2E 2: Portainer accessible**
  - `https://portainer.hiiamtrong.me` → **HTTP 200** ✅

- [x] **E2E 3: Dynamic service routing**
  - Deploy service với Docker labels → HTTP 200 trong ~5 giây
  - Network phải là `proxy` (không phải `devserver_proxy`)

  ```bash
  docker run -d --name whoami \
    --network proxy \
    --label "traefik.enable=true" \
    --label "traefik.http.routers.whoami.rule=Host(\`whoami.hiiamtrong.me\`)" \
    --label "traefik.http.services.whoami.loadbalancer.server.port=80" \
    traefik/whoami
  ```

- [x] **E2E 4: Service discovery tự động**
  - Stop container → **HTTP 404** (Traefik removes router entirely, NOT 503)
  - Start container → **HTTP 200** (route restored trong ~5 giây)
  - **Note:** Traefik Docker provider removes route khi container stop, nên 404 là đúng (không phải 503)

## Smoke Tests (sau restart)

```bash
# Restart all services
cd ~/gateway && docker compose restart && sleep 15

# All containers running?
docker compose ps

# Cloudflared reconnected?
docker logs gateway-cloudflared-1 2>&1 | grep -c "Registered tunnel"
# Expected: >=4

# Endpoints (từ machine có DNS đúng):
curl --resolve "traefik.hiiamtrong.me:443:172.67.160.204" https://traefik.hiiamtrong.me
# Expected: HTTP 401

curl --resolve "portainer.hiiamtrong.me:443:172.67.160.204" https://portainer.hiiamtrong.me
# Expected: HTTP 200
```

> **Note DNS:** Wildcard CNAME `*.hiiamtrong.me` có thể bị negative-cache trên local machine.
> Dùng `--resolve host:443:<cloudflare-ip>` hoặc `dig @8.8.8.8 traefik.hiiamtrong.me` để bypass.

## Manual Testing Checklist

- [x] HTTPS certificate valid — Cloudflare SSL, no browser warning
- [x] Traefik dashboard accessible with basic auth
- [x] Portainer shows running containers
- [x] Restart → tất cả services auto-recover (unless-stopped)

## Performance Baseline

Measured 2026-03-03:
- cloudflared: 4 connections đến Cloudflare HKG (hkg01, hkg09, hkg10, hkg11)
- Tunnel protocol: QUIC (primary), HTTP/2 (fallback)
- Portainer response: < 200ms TTFB

## Bug Tracking

| Issue | Check |
|---|---|
| 502 Bad Gateway | cloudflared → Traefik connection; check `proxy` network |
| 404 Not Found | Traefik router labels; container stopped (normal behavior) |
| 503 Service Unavailable | Không xảy ra với Traefik Docker provider — router bị remove |
| SSL/Certificate warning | Cloudflare SSL mode; check CNAME record active |
| Traefik dashboard 401 loop | Basic auth credentials format (double `$$` in .env) |
| DNS NXDOMAIN | Negative cache — dùng `dig @8.8.8.8` hoặc `--resolve` trong curl |
| Traefik API 8080 refused | Đúng — API chỉ accessible qua authenticated router |

## Test Results Log

| Date | Script | Result | Notes |
|---|---|---|---|
| 2026-03-03 | `scripts/smoke-test.sh` | **12/12 PASS** | Initial deploy |
