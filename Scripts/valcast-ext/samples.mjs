// Reference Native Valcast Extension manifests grounded in docs/native-extensions-rfc.md §8
// (Banxico, Fiscalisto, and Mailroom) plus canonical ValcastExtensionWire v1 fixtures.

export const REFERENCE_MANIFESTS = {
  banxico: {
    $schema: "https://valcast.vallepinto.com/schemas/extension-v1.json",
    apiVersion: 1,
    id: "com.vallepinto.banxico",
    name: "Banxico Rates",
    version: "1.0.0",
    minValcastVersion: "0.19.0",
    description: "Official Banco de México (SIE API) FIX, DOF, UDI, TIIE, and CETES reference.",
    author: {
      name: "Rodrigo Valle",
      url: "https://vallepinto.com",
    },
    license: "MIT",
    icon: {
      symbol: "banknote",
      tint: "emerald",
      asset: "assets/icon.svg",
    },
    runtime: {
      kind: "swift-process",
      entrypoint: "bin/banxico-ext",
      architectures: ["arm64", "x86_64"],
      idleTimeoutSeconds: 15,
    },
    capabilities: {
      network: {
        hosts: ["www.banxico.org.mx"],
        methods: ["GET"],
        allowLocalNetwork: false,
      },
      keychain: {
        keys: ["sie_api_token"],
      },
      clipboard: "write-only",
      filesystem: "none",
      shell: "none",
      notifications: false,
      valcast: {
        readCurrencyRates: false,
      },
    },
    preferences: [
      {
        name: "sie_api_token",
        title: "Banxico SIE Token",
        description: "Free API token from www.banxico.org.mx/SieAPIRest",
        type: "secret",
        required: true,
      },
      {
        name: "default_series",
        title: "Tracked Series",
        type: "dropdown",
        default: "SF43718",
        options: [
          { title: "USD / MXN FIX (SF43718)", value: "SF43718" },
          { title: "USD / MXN DOF (SF60653)", value: "SF60653" },
          { title: "UDI Value (SP68257)", value: "SP68257" },
          { title: "TIIE 28 Days (SF43783)", value: "SF43783" },
          { title: "CETES 28 Days (SF43936)", value: "SF43936" },
        ],
      },
    ],
    commands: [
      {
        name: "rates",
        title: "Banxico Exchange Rates",
        subtitle: "FIX · DOF · UDI · TIIE · CETES",
        mode: "view",
        keywords: ["mxn", "usd", "fix", "dof", "udi", "tiie", "cetes", "sat"],
        arguments: [
          { name: "amount", type: "text", placeholder: "Amount (optional)", required: false },
        ],
      },
      {
        name: "menu-ticker",
        title: "USD/MXN FIX Ticker",
        mode: "menu-bar",
        interval: "30m",
        disabledByDefault: true,
      },
      {
        name: "copy-fix",
        title: "Copy Official USD/MXN FIX",
        mode: "no-view",
        keywords: ["fix", "mxn", "usd", "banxico"],
      },
    ],
  },

  fiscalisto: {
    $schema: "https://valcast.vallepinto.com/schemas/extension-v1.json",
    apiVersion: 1,
    id: "com.vallepinto.fiscalisto",
    name: "Fiscalisto",
    version: "1.0.0",
    minValcastVersion: "0.19.0",
    description: "Mexican tax & CFDI 4.0 invoice companion for Valcast and Floating File Shelf.",
    author: {
      name: "Rodrigo Valle",
      url: "https://vallepinto.com",
    },
    license: "MIT",
    icon: {
      symbol: "doc.text.magnifyingglass",
      tint: "indigo",
      asset: "assets/icon.svg",
    },
    runtime: {
      kind: "swift-process",
      entrypoint: "bin/fiscalisto-ext",
      architectures: ["arm64", "x86_64"],
      idleTimeoutSeconds: 20,
    },
    capabilities: {
      network: {
        hosts: ["api.fiscalisto.mx"],
        methods: ["GET", "POST"],
        allowLocalNetwork: false,
      },
      keychain: {
        keys: ["api_token"],
      },
      clipboard: "write-only",
      filesystem: "picker",
      shell: "none",
      notifications: false,
      valcast: {
        quickLook: true,
        sendToShelf: true,
      },
    },
    preferences: [
      {
        name: "api_token",
        title: "Fiscalisto API Token",
        description: "Personal API token stored securely in macOS Keychain.",
        type: "secret",
        required: true,
      },
      {
        name: "workspace_rfc",
        title: "Default RFC Filter",
        description: "Optional default RFC used to scope CFDI searches.",
        type: "textfield",
        required: false,
      },
    ],
    commands: [
      {
        name: "search-cfdi",
        title: "Search CFDI Invoices",
        subtitle: "Recibidos · Emitidos · Sin conciliar",
        mode: "view",
        keywords: ["cfdi", "sat", "factura", "rfc", "iva", "isr", "xml"],
      },
      {
        name: "inspect-xml",
        title: "Inspect CFDI XML",
        subtitle: "Parse local CFDI 4.0 XML tax breakdown",
        mode: "view",
        keywords: ["xml", "cfdi", "sat", "timbrado"],
      },
      {
        name: "validate-rfc",
        title: "Validate SAT RFC",
        mode: "no-view",
        keywords: ["rfc", "sat", "homoclave"],
        arguments: [
          { name: "rfc", type: "text", placeholder: "RFC (12 or 13 chars)", required: true },
        ],
      },
    ],
  },

  mailroom: {
    $schema: "https://valcast.vallepinto.com/schemas/extension-v1.json",
    apiVersion: 1,
    id: "com.vallepinto.mailroom",
    name: "Mailroom",
    version: "1.0.0",
    minValcastVersion: "0.19.0",
    description: "Keyboard-first email triage, thread search, and attachment handoff from the palette.",
    author: {
      name: "Rodrigo Valle",
      url: "https://vallepinto.com",
    },
    license: "MIT",
    icon: {
      symbol: "tray.full",
      tint: "blue",
      asset: "assets/icon.svg",
    },
    runtime: {
      kind: "swift-process",
      entrypoint: "bin/mailroom-ext",
      architectures: ["arm64", "x86_64"],
      idleTimeoutSeconds: 20,
    },
    capabilities: {
      network: {
        hosts: ["api.mailroom.app"],
        methods: ["GET", "POST", "PATCH"],
        allowLocalNetwork: false,
      },
      keychain: {
        keys: ["oauth_access_token", "oauth_refresh_token"],
      },
      clipboard: "write-only",
      filesystem: "picker",
      shell: "none",
      notifications: false,
      valcast: {
        quickLook: true,
        sendToShelf: true,
      },
    },
    preferences: [
      {
        name: "oauth_session",
        title: "Mailroom Account Session",
        description: "OAuth session backed by extension-scoped Keychain tokens.",
        type: "secret",
        required: true,
      },
      {
        name: "default_account",
        title: "Default Account",
        type: "textfield",
        required: false,
      },
    ],
    commands: [
      {
        name: "inbox",
        title: "Triage Inbox",
        subtitle: "Unread & starred threads",
        mode: "view",
        keywords: ["mail", "email", "inbox", "threads"],
      },
      {
        name: "compose",
        title: "Compose Email",
        mode: "view",
        keywords: ["mail", "compose", "send", "reply"],
      },
      {
        name: "unread-badge",
        title: "Unread Menu Bar Badge",
        mode: "menu-bar",
        interval: "5m",
        disabledByDefault: true,
      },
    ],
  },
};

export const WIRE_PROTOCOL_FIXTURES = {
  hostToExtension: [
    {
      type: "launch",
      sessionId: "sess-1",
      command: "rates",
      launchType: "userInitiated",
      arguments: { amount: "1500" },
      preferences: { default_series: "SF43718" },
      appearance: "dark",
      locale: "es_MX",
    },
    {
      type: "searchTextChanged",
      sessionId: "sess-1",
      text: "UDI",
    },
    {
      type: "dispatch",
      sessionId: "sess-1",
      handlerId: "3:onAction",
      args: [],
    },
    {
      type: "popNavigation",
      sessionId: "sess-1",
    },
    {
      type: "hostReply",
      requestId: "req-1",
      ok: true,
      result: { status: 200, body: "{}" },
    },
    {
      type: "shutdown",
      reason: "idle-timeout",
    },
  ],
  extensionToHost: [
    {
      type: "ready",
      apiVersion: 1,
      extensionVersion: "1.0.0",
    },
    {
      type: "render",
      sessionId: "sess-1",
      revision: 1,
      root: {
        id: 1,
        type: "List",
        props: { searchBarPlaceholder: "Filter series…" },
        children: [
          {
            id: 2,
            type: "List.Item",
            props: {
              id: "SF43718",
              title: "USD / MXN FIX",
              subtitle: "17.4215 MXN",
              actions: {
                id: 3,
                type: "ActionPanel",
                props: {},
                children: [
                  {
                    id: 4,
                    type: "Action.CopyToClipboard",
                    props: { title: "Copy FIX Rate", content: "17.4215" },
                    children: [],
                  },
                  {
                    id: 5,
                    type: "Action.SendToShelf",
                    props: { title: "Send Statement to Shelf" },
                    children: [],
                  },
                ],
              },
            },
            children: [],
          },
        ],
      },
    },
    {
      type: "hostRequest",
      requestId: "req-1",
      sessionId: "sess-1",
      method: "http.fetch",
      params: { url: "https://www.banxico.org.mx/SieAPIRest/service/v1/series/SF43718/datos/oportuno", method: "GET" },
    },
    {
      type: "complete",
      sessionId: "sess-1",
      hud: "Copied FIX: 17.4215 MXN",
      closePalette: true,
    },
    {
      type: "error",
      sessionId: "sess-1",
      message: "Banxico SIE token missing",
      recoverable: true,
    },
  ],
};
