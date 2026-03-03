# Dev Server

Home server infrastructure (Ubuntu on Proxmox).

```bash
# Xem LAN IP hiện tại của server
hostname -I | awk '{print $1}'

# Xem Tailscale IP hiện tại của server
tailscale ip -4
```

## Architecture

```
Internet
  │
  ├─ HTTPS ──► Cloudflare Tunnel ──► Traefik ──► web services (portainer...)
  │             (wildcard *.yourdomain.com)
  │
  └─ TCP ───► Tailscale VPN (<tailscale ip -4>) ──► redis:6379 / postgres:5432 / mongodb:27017
```

## Services

| Service | URL / Host | Credentials |
|---|---|---|
| Traefik Dashboard | `traefik.yourdomain.com` | Basic Auth (admin) |
| Portainer | `portainer.yourdomain.com` | Basic Auth (admin) → Portainer login |
| Redis | `redis.yourdomain.com:6379` | password in `services/redis/.env` |
| Postgres | `postgres.yourdomain.com:5432` | user/pass in `services/postgres/.env` |
| MongoDB | `mongodb.yourdomain.com:27017` | user/pass in `services/mongodb/.env` |

> **DB access requires Tailscale** — `redis/postgres/mongodb.yourdomain.com` resolve to Tailscale IP của server (`tailscale ip -4`).

---

## Fresh Setup

### Prerequisites

- Ubuntu server with Docker + Docker Compose
- Cloudflare account (domain `yourdomain.com` active)
- Tailscale account

### 1. Proxmox CPU Type (Required for MongoDB 5+)

VM → Hardware → Processors → **Type: `host`** (không phải kvm64).
Thiếu bước này MongoDB sẽ crash với "Illegal instruction" vì thiếu AVX.

### 2. Cloudflare Tunnel

1. [Zero Trust Dashboard](https://one.dash.cloudflare.com) → Networks → Tunnels → **Create tunnel**
2. Đặt tên `home-server`, copy **Tunnel Token**
3. Tab **Public Hostnames**: thêm route `*.yourdomain.com` → `http://traefik:80`
4. DNS: thêm CNAME `*` → `<tunnel-uuid>.cfargotunnel.com` (**Proxied**)

### 3. Tailscale

```bash
# Trên server
curl -fsSL https://tailscale.com/install.sh | sudo sh
sudo tailscale up   # mở URL in ra, đăng nhập browser
tailscale ip -4     # ghi lại IP này, dùng ở bước 4
```

```bash
# Trên máy dev (macOS)
brew install tailscale
sudo tailscale up   # đăng nhập cùng account
```

### 4. DNS Records cho DB

```bash
# Lấy Tailscale IP của server
TS_IP=$(tailscale ip -4)
echo "Tailscale IP: $TS_IP"

# Lấy Zone ID từ Cloudflare Dashboard → domain → Overview → Zone ID
CF_TOKEN="<api_token>"   # My Profile → API Tokens → Edit zone DNS
ZONE_ID="<zone_id>"

for sub in redis postgres mongodb; do
  curl -s -X POST "https://api.cloudflare.com/client/v4/zones/${ZONE_ID}/dns_records" \
    -H "Authorization: Bearer ${CF_TOKEN}" \
    -H "Content-Type: application/json" \
    --data "{\"type\":\"A\",\"name\":\"${sub}.yourdomain.com\",\"content\":\"${TS_IP}\",\"ttl\":1,\"proxied\":false}" \
    | python3 -c "import sys,json; r=json.load(sys.stdin); print('${sub}:', 'OK' if r['success'] else r['errors'])"
done
```

> **Nếu IP đổi** (Tailscale IP thực ra ổn định, nhưng nếu cần cập nhật):
> ```bash
> # Thay vì POST (tạo mới), dùng PUT với record ID
> # Lấy record ID: curl .../dns_records?name=redis.yourdomain.com
> # Sau đó: curl -X PUT .../dns_records/<id> --data '{"content":"<new_ip>"}'
> ```

### 5. Deploy Gateway

```bash
# Trên server
git clone <repo> ~/gateway
cd ~/gateway

cp .env.example .env
# Điền vào .env:
#   TUNNEL_TOKEN=<từ bước 2>
#   DOMAIN=yourdomain.com
#   TRAEFIK_DASHBOARD_CREDENTIALS=<htpasswd -nb admin yourpassword, escape $ → $$>

docker compose up -d
```

### 6. Deploy Services

```bash
# Redis
cp services/redis/.env.example services/redis/.env
# Điền REDIS_PASSWORD
cd ~/services/redis && docker compose up -d

# Postgres
cp services/postgres/.env.example services/postgres/.env
# Điền POSTGRES_USER, POSTGRES_PASSWORD, POSTGRES_DB
cd ~/services/postgres && docker compose up -d

# MongoDB
cp services/mongodb/.env.example services/mongodb/.env
# Điền MONGO_ROOT_USER, MONGO_ROOT_PASSWORD
cd ~/services/mongodb && docker compose up -d
```

### 7. Verify

```bash
bash scripts/smoke-test.sh
# Expected: 12/12 PASS
```

---

## File Structure

```
.
├── docker-compose.yml          # Gateway: cloudflared + traefik + portainer
├── traefik/
│   └── traefik.yml             # Traefik static config (entrypoints, docker provider)
├── .env.example                # Template cho gateway secrets
├── .gitignore                  # .env gitignored
├── scripts/
│   └── smoke-test.sh           # 12 automated test cases
└── services/
    ├── redis/
    │   ├── docker-compose.yml
    │   └── .env.example
    ├── postgres/
    │   ├── docker-compose.yml
    │   └── .env.example
    └── mongodb/
        ├── docker-compose.yml
        └── .env.example
```

## Adding a New HTTP Service

Chỉ cần thêm Docker labels — **không cần thay đổi DNS** (wildcard đã cover):

```yaml
services:
  myapp:
    image: myapp:latest
    networks:
      - proxy
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.myapp.rule=Host(`myapp.yourdomain.com`)"
      - "traefik.http.services.myapp.loadbalancer.server.port=3000"

networks:
  proxy:
    external: true
```

## Adding a New TCP Service

1. Thêm entrypoint vào `traefik/traefik.yml`
2. Thêm port vào `docker-compose.yml` (Traefik ports)
3. Thêm TCP router labels vào service
4. Thêm A record DNS → `$(tailscale ip -4)` (Tailscale IP của server)

## SSH Access

```
Host home-server
    HostName <LAN IP của server, xem: hostname -I>
    User ubuntu
    ProxyJump <your-proxmox-jump-host>
    StrictHostKeyChecking no
```

> Nếu không nhớ LAN IP: SSH vào Proxmox → xem IP của VM, hoặc check router admin panel.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `traefik.yourdomain.com` không load | Cloudflare Tunnel down | `docker logs gateway-cloudflared-1` |
| Portainer blank / no data | CSRF issue | Kiểm tra `X-Forwarded-Proto` middleware |
| MongoDB crash "Illegal instruction" | Proxmox CPU type kvm64, thiếu AVX | Đổi CPU type → `host` trong Proxmox |
| DB timeout từ ngoài | Tailscale chưa kết nối | `tailscale status` trên cả 2 máy |
| DNS NXDOMAIN | Negative cache | `dig @1.1.1.1 traefik.yourdomain.com` |
