#!/usr/bin/env bash
# Gateway Smoke Test — run after deploy or restart
# Usage: bash scripts/smoke-test.sh
# Requires: SSH access via 'home-server' alias

set -euo pipefail

DOMAIN="${DOMAIN:-yourdomain.com}"
CF_IP="${CF_IP:-}"   # Cloudflare proxy IP — set via env: CF_IP=x.x.x.x bash scripts/smoke-test.sh
PASS=0
FAIL=0

ok()   { echo "  ✓ $1"; PASS=$((PASS+1)); }
fail() { echo "  ✗ $1"; FAIL=$((FAIL+1)); }
info() { echo ""; echo "── $1"; }

# ─── Integration Tests ───────────────────────────────────────────────────────

info "Integration: Container State"

for container in gateway-traefik-1 gateway-portainer-1 gateway-cloudflared-1; do
  status=$(ssh home-server "docker inspect $container --format '{{.State.Status}}'" 2>/dev/null)
  if [ "$status" = "running" ]; then
    ok "$container: running"
  else
    fail "$container: $status (expected: running)"
  fi
done

info "Integration: Restart Policies"

for container in gateway-traefik-1 gateway-portainer-1 gateway-cloudflared-1; do
  policy=$(ssh home-server "docker inspect $container --format '{{.HostConfig.RestartPolicy.Name}}'" 2>/dev/null)
  if [ "$policy" = "unless-stopped" ]; then
    ok "$container: restart=unless-stopped"
  else
    fail "$container: restart=$policy (expected: unless-stopped)"
  fi
done

info "Integration: Cloudflare Tunnel Connections"

connections=$(ssh home-server "docker logs gateway-cloudflared-1 2>&1 | grep -c 'Registered tunnel'" 2>/dev/null || echo 0)
if [ "$connections" -ge 4 ]; then
  ok "cloudflared: $connections tunnel connections"
else
  fail "cloudflared: only $connections connections (expected >=4)"
fi

info "Integration: Docker Socket Security"

traefik_sock_rw=$(ssh home-server "docker inspect gateway-traefik-1 --format '{{range .Mounts}}{{if eq .Destination \"/var/run/docker.sock\"}}{{.RW}}{{end}}{{end}}'" 2>/dev/null)
if [ "$traefik_sock_rw" = "false" ]; then
  ok "Traefik docker.sock: read-only (RW=false)"
else
  fail "Traefik docker.sock: RW=$traefik_sock_rw (expected: false)"
fi

info "Integration: Traefik Port NOT Published to Host"

traefik_ports=$(ssh home-server "docker inspect gateway-traefik-1 --format '{{json .HostConfig.PortBindings}}'" 2>/dev/null)
if [ "$traefik_ports" = "{}" ]; then
  ok "Traefik: no ports published to host"
else
  fail "Traefik: ports published: $traefik_ports"
fi

# ─── E2E Tests ───────────────────────────────────────────────────────────────

info "E2E: HTTP Endpoints"

# Use --resolve to bypass local DNS negative cache
http_traefik=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
  --resolve "traefik.$DOMAIN:443:$CF_IP" \
  "https://traefik.$DOMAIN" 2>/dev/null || echo "000")
if [ "$http_traefik" = "401" ]; then
  ok "traefik.$DOMAIN: HTTP 401 (basic auth = working)"
else
  fail "traefik.$DOMAIN: HTTP $http_traefik (expected: 401)"
fi

http_portainer=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
  --resolve "portainer.$DOMAIN:443:$CF_IP" \
  "https://portainer.$DOMAIN" 2>/dev/null || echo "000")
if [ "$http_portainer" = "200" ]; then
  ok "portainer.$DOMAIN: HTTP 200"
else
  fail "portainer.$DOMAIN: HTTP $http_portainer (expected: 200)"
fi

info "E2E: Dynamic Service Routing"

# Deploy temp test service
ssh home-server "docker rm -f smoke-test-whoami 2>/dev/null; \
  docker run -d --name smoke-test-whoami \
    --network proxy \
    --label 'traefik.enable=true' \
    --label 'traefik.http.routers.smoke-whoami.rule=Host(\`smoke-test.$DOMAIN\`)' \
    --label 'traefik.http.services.smoke-whoami.loadbalancer.server.port=80' \
    traefik/whoami" > /dev/null 2>&1

sleep 5  # wait for Traefik to discover

http_whoami=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
  --resolve "smoke-test.$DOMAIN:443:$CF_IP" \
  "https://smoke-test.$DOMAIN" 2>/dev/null || echo "000")
if [ "$http_whoami" = "200" ]; then
  ok "smoke-test.$DOMAIN: HTTP 200 (dynamic routing works)"
else
  fail "smoke-test.$DOMAIN: HTTP $http_whoami (expected: 200)"
fi

# Cleanup
ssh home-server "docker rm -f smoke-test-whoami" > /dev/null 2>&1

# ─── Summary ─────────────────────────────────────────────────────────────────

echo ""
echo "══════════════════════════════════"
echo "  Results: $PASS passed, $FAIL failed"
echo "══════════════════════════════════"

[ "$FAIL" -eq 0 ] && exit 0 || exit 1
