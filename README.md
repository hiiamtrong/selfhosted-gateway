# Dev Server

Home server infrastructure (Ubuntu on Proxmox).

```bash
# Get current LAN IP of the server
hostname -I | awk '{print $1}'

# Get current Tailscale IP of the server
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

> **DB access requires Tailscale** — `redis/postgres/mongodb.yourdomain.com` resolve to the server's Tailscale IP (`tailscale ip -4`).

---

## Fresh Setup

### Prerequisites

- Ubuntu server with Docker + Docker Compose
- Cloudflare account (domain `yourdomain.com` active)
- Tailscale account

### 1. Proxmox CPU Type (Required for MongoDB 5+)

VM → Hardware → Processors → **Type: `host`** (not kvm64).
Without this, MongoDB will crash with "Illegal instruction" due to missing AVX support.

### 2. Cloudflare Tunnel

1. [Zero Trust Dashboard](https://one.dash.cloudflare.com) → Networks → Tunnels → **Create tunnel**
2. Name it `home-server`, copy the **Tunnel Token**
3. **Public Hostnames** tab: add route `*.yourdomain.com` → `http://traefik:80`
4. DNS: add CNAME `*` → `<tunnel-uuid>.cfargotunnel.com` (**Proxied**)

### 3. Tailscale

```bash
# On the server
curl -fsSL https://tailscale.com/install.sh | sudo sh
sudo tailscale up   # open the printed URL, log in via browser
tailscale ip -4     # note this IP, used in step 4
```

```bash
# On dev machine (macOS)
brew install tailscale
sudo tailscale up   # log in with the same account
```

### 4. DNS Records for DBs

```bash
# Get server Tailscale IP
TS_IP=$(tailscale ip -4)
echo "Tailscale IP: $TS_IP"

# Get Zone ID from Cloudflare Dashboard → domain → Overview → Zone ID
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

> **If the IP changes** (Tailscale IPs are stable, but if you need to update):
> ```bash
> # Instead of POST (create), use PUT with the record ID
> # Get record ID: curl .../dns_records?name=redis.yourdomain.com
> # Then: curl -X PUT .../dns_records/<id> --data '{"content":"<new_ip>"}'
> ```

### 5. Deploy Gateway

```bash
# On the server
git clone <repo> ~/gateway
cd ~/gateway

cp .env.example .env
# Fill in .env:
#   TUNNEL_TOKEN=<from step 2>
#   DOMAIN=yourdomain.com
#   TRAEFIK_DASHBOARD_CREDENTIALS=<htpasswd -nb admin yourpassword, escape $ → $$>

docker compose up -d
```

### 6. Deploy Services

```bash
# Redis
cp services/redis/.env.example services/redis/.env
# Fill in REDIS_PASSWORD
cd ~/services/redis && docker compose up -d

# Postgres
cp services/postgres/.env.example services/postgres/.env
# Fill in POSTGRES_USER, POSTGRES_PASSWORD, POSTGRES_DB
cd ~/services/postgres && docker compose up -d

# MongoDB
cp services/mongodb/.env.example services/mongodb/.env
# Fill in MONGO_ROOT_USER, MONGO_ROOT_PASSWORD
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
├── .env.example                # Template for gateway secrets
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

Just add Docker labels — **no DNS changes needed** (wildcard already covers it):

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

1. Add entrypoint to `traefik/traefik.yml`
2. Add port to `docker-compose.yml` (Traefik ports)
3. Add TCP router labels to the service
4. Add A record DNS → `$(tailscale ip -4)` (server's Tailscale IP)

## SSH Access

```
Host home-server
    HostName <server LAN IP, see: hostname -I>
    User ubuntu
    ProxyJump <your-proxmox-jump-host>
    StrictHostKeyChecking no
```

> If you forgot the LAN IP: SSH into Proxmox → check the VM's IP, or check the router admin panel.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `traefik.yourdomain.com` not loading | Cloudflare Tunnel down | `docker logs gateway-cloudflared-1` |
| Portainer blank / no data | CSRF issue | Check `X-Forwarded-Proto` middleware |
| MongoDB crash "Illegal instruction" | Proxmox CPU type kvm64, missing AVX | Change CPU type → `host` in Proxmox |
| DB timeout from outside | Tailscale not connected | `tailscale status` on both machines |
| DNS NXDOMAIN | Negative cache | `dig @1.1.1.1 traefik.yourdomain.com` |
