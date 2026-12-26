# First-Party Valcast Native Extension Examples (`apiVersion: 1`)

Reference implementations of the three first-party native extensions specified in
[docs/native-extensions-rfc.md](../../docs/native-extensions-rfc.md). Each extension declares an
explicit least-privilege `valcast-extension.json` manifest, keeps secrets exclusively in Valcast's
extension-scoped macOS Keychain (`type: "secret"`), communicates via the `ValcastExtensionWire` v1
envelope contract, and emits standard Valcast `RenderNode` trees.

## Extensions

| Folder | Reverse-DNS ID | Commands | Capability Footprint |
| --- | --- | --- | --- |
| [`fiscalisto-sat/`](fiscalisto-sat/) | `com.vallepinto.fiscalisto` | `sat-status`, `validate-rfc`, `search-cfdi` | `api.fiscalisto.mx` (`GET`, `POST`), Keychain (`api_token`), write-only clipboard, `picker` filesystem, Quick Look + Shelf |
| [`mailroom-pulse/`](mailroom-pulse/) | `com.vallepinto.mailroom` | `domain-pulse`, `queue-pulse`, `health-ticker` | `api.mailroom.app` (`GET`), Keychain (`api_token`), write-only clipboard, zero filesystem, zero shell |
| [`banxico-fx/`](banxico-fx/) | `com.vallepinto.banxico` | `rates`, `copy-fix`, `menu-ticker` | `www.banxico.org.mx` (`GET`), Keychain (`sie_api_token`), write-only clipboard, zero filesystem, zero shell |

## Running the Test Suite

Zero external dependencies — runs directly with Node's built-in test runner:

```bash
node --test examples/extensions/test-examples.mjs
```
