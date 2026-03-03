---
phase: requirements
title: Requirements & Problem Understanding
description: Clarify the problem space, gather requirements, and define success criteria
feature: gateway-setup
---

# Requirements & Problem Understanding — Gateway Setup

## Problem Statement
**What problem are we solving?**

- Home server tại `192.168.1.8` (Ubuntu, chạy trên Proxmox) không có public static IP và đứng sau NAT của ISP nhà
- Không có cách direct access từ internet mà không phải dùng SSH tunnel thủ công
- Khi muốn deploy thêm service (Redis, Postgres, web app...), phải cấu hình thủ công từng service để accessible
- Không có cơ chế routing tự động theo domain

## Goals & Objectives
**What do we want to achieve?**

**Primary goals:**
- Deploy một gateway layer cho phép expose services ra internet qua domain `hiiamtrong.me`
- Services mới có thể được add bằng cách đơn giản (chỉ cần Docker labels)
- Có web UI để quản lý Docker containers

**Secondary goals:**
- SSL/HTTPS tự động (không cần cấu hình cert thủ công)
- Dashboard để monitor routing

**Non-goals:**
- CI/CD pipeline (nằm ngoài scope lần này)
- Kubernetes orchestration
- Multi-server cluster
- Expose raw TCP (Redis/Postgres trực tiếp) — sẽ access qua SSH tunnel hoặc web UI sau này

## User Stories & Use Cases
**How will users interact with the solution?**

- As a developer, I want to deploy a new service and access it via `myservice.hiiamtrong.me` within minutes, without editing nginx config
- As a developer, I want to manage all running containers via web UI at `portainer.hiiamtrong.me` without SSH-ing in
- As a developer, I want HTTPS to work automatically without managing SSL certs manually
- As a developer, I want to view Traefik routing dashboard to debug routing issues
- As a developer, I want to add a new service without downtime to existing services (Traefik hot-reload)
- As a developer, I want to recover quickly if `TUNNEL_TOKEN` is leaked or expired (rotate without full rebuild)

## Success Criteria
**How will we know when we're done?**

- [ ] `traefik.hiiamtrong.me` accessible từ internet với basic auth
- [ ] `portainer.hiiamtrong.me` accessible từ internet, Portainer UI hiển thị
- [ ] Thêm 1 test service mới với Docker label → accessible qua domain trong < 1 phút
- [ ] All traffic là HTTPS (Cloudflare SSL)
- [ ] Server restart → services tự start lại

## Constraints & Assumptions
**What limitations do we need to work within?**

**Technical constraints:**
- Không có public static IP → bắt buộc dùng Cloudflare Tunnel
- Server: Ubuntu 22.04/24.04 trên Proxmox, **16GB RAM, 4 CPU cores**
- Domain: `hiiamtrong.me` quản lý trên Cloudflare

**Assumptions:**
- Docker và Docker Compose đã được cài trên server
- Cloudflare account có quyền tạo Tunnel trong Zero Trust dashboard
- Router/ISP không cần cấu hình gì vì dùng outbound tunnel

## Questions & Open Items
**What do we still need to clarify?**

- [x] RAM của server: **16GB RAM, 4 cores** — thoải mái chạy nhiều services đồng thời
- [ ] Cloudflare Access authentication cho Traefik/Portainer? (nếu không → chỉ Basic Auth cho Traefik, Portainer tự có auth)
- [x] Subdomain routing: **wildcard** (`*.hiiamtrong.me`) — 1 route duy nhất trong CF Tunnel, không cần add thủ công mỗi service

## Decisions Made

- **Tunnel routing:** Wildcard `*.hiiamtrong.me → http://traefik:80` — 1 route duy nhất, thêm service mới chỉ cần Docker labels (zero CF dashboard config)
- **RAM:** 16GB / 4 cores — không có resource constraint, có thể chạy Redis, Postgres, nhiều services đồng thời
- **Token rotation:** Nếu `TUNNEL_TOKEN` cần rotate → xóa tunnel cũ trên CF Dashboard, tạo mới, update `.env`, restart cloudflared
- **Docker prerequisite:** Verify Docker installed là bước đầu tiên của planning phase (task 1.1)
