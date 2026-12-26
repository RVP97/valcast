# Banxico FX & UDI (`com.vallepinto.banxico`)

First-party native Valcast extension (`apiVersion: 1`) for official Banco de México (SIE API) exchange rates, UDI values, TIIE 28d, and CETES 28d.

## Commands

- **`rates`** (`view`): Fetches official Banxico SIE series (`SF43718` FIX, `SF60653` DOF, `SP68257` UDI, `SF43783` TIIE 28d, `SF43936` CETES 28d) with exact `BigInt` integer/centavo USD ↔ MXN and UDI ↔ MXN conversion and graceful offline fallback formatting.
- **`copy-fix`** (`no-view`): Copies the latest official USD/MXN FIX rate and shows a Valcast HUD pill.
- **`menu-ticker`** (`menu-bar`, `30m` refresh, disabled by default): Minimal menu-bar ticker showing the latest official FIX rate.

## Least-Privilege Capabilities

- **Network:** `https://www.banxico.org.mx` (`GET` only), `allowLocalNetwork: false`
- **Keychain:** `sie_api_token` only (passed as `Bmx-Token` header)
- **Clipboard:** `write-only`
- **Filesystem:** `none`
- **Shell:** `none`
