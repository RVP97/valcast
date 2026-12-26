# Mailroom Pulse (`com.vallepinto.mailroom`)

First-party native Valcast extension (`apiVersion: 1`) for email deliverability, DNS authentication health, and sending queue monitoring.

## Commands

- **`domain-pulse`** (`view`): Queries Mailroom `/v1/domains` for SPF, DKIM, DMARC, 24h bounce & complaint rates, warmup stage, and auto-pause status, automatically grouping domains that need attention first.
- **`queue-pulse`** (`view`): Queries Mailroom `/v1/queues/pulse` for live queue depth, deferred counts, 1h delivery/bounce totals, and p95 delivery latency.
- **`health-ticker`** (`menu-bar`, `5m` refresh, disabled by default): Lightweight menu-bar badge summarizing critical domain or paused-queue alerts.

## Least-Privilege Capabilities

- **Network:** `https://api.mailroom.app` (`GET` only), `allowLocalNetwork: false`
- **Keychain:** `api_token` only
- **Clipboard:** `write-only`
- **Filesystem:** `none`
- **Shell:** `none`
