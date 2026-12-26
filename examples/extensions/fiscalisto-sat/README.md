# Fiscalisto SAT (`com.vallepinto.fiscalisto`)

First-party native Valcast extension (`apiVersion: 1`) for Mexican SAT compliance and CFDI 4.0 workflows.

## Commands

- **`sat-status`** (`view`): Queries Fiscalisto `/v1/status` for Opinión 32-D, Lista Negra 69-B (EFOS), e.firma expiry countdown, and CFDI sync health.
- **`validate-rfc`** (`no-view`): Offline Mexican RFC syntax, calendar date, and SAT Anexo 20 mod-11 check digit validator with instant Valcast HUD feedback.
- **`search-cfdi`** (`view`): Searches synced CFDI 4.0 invoices with exact centavo tax breakdowns (Subtotal, IVA 16%, Retenciones, Total), native Quick Look PDF preview, and Send-to-Shelf handoff.

## Least-Privilege Capabilities

- **Network:** `https://api.fiscalisto.mx` (`GET`, `POST`), `allowLocalNetwork: false`
- **Keychain:** `api_token` only (never persisted in plaintext storage or backups)
- **Clipboard:** `write-only`
- **Filesystem:** `picker` (user-picked or Shelf-dropped `.xml` / `.pdf` files only)
- **Shell:** `none`
