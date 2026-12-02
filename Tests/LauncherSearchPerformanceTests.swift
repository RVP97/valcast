// Times root search over a 2,000-entry index, strict queries against typo ones, and holds a budget.
import Foundation

@main
enum LauncherSearchPerformanceTests {
    struct Item {
        let profile: SearchProfile
        let signals: LauncherOrder.Signals
    }

    /// One keystroke's whole ranking pass, typo pass included, must stay under this at p95.
    static let budgetMilliseconds = 4.0

    static let apps = [
        "Safari", "Google Chrome", "Firefox", "Arc", "Xcode", "Visual Studio Code", "Terminal", "iTerm",
        "Slack", "Discord", "Zoom", "Microsoft Teams", "Microsoft Word", "Microsoft Excel", "Notes",
        "Reminders", "Calendar", "Contacts", "Mail", "Messages", "FaceTime", "Photos", "Music", "Podcasts",
        "TV", "Books", "App Store", "System Settings", "Activity Monitor", "Console", "Disk Utility",
        "Calculator", "Preview", "TextEdit", "Finder", "Spotify", "Figma", "Sketch", "Notion", "Obsidian",
        "1Password 7", "Bitwarden", "OrbStack", "Docker", "TablePlus", "Postman", "Insomnia", "Tower",
        "Fork", "GitHub Desktop", "Sublime Text", "BBEdit", "Nova", "Zed", "Cursor", "Raycast", "Alfred",
        "Bartender", "CleanShot X", "Pixelmator Pro", "Affinity Photo", "Adobe Photoshop 2025",
        "Adobe Illustrator 2025", "Adobe Lightroom", "Final Cut Pro", "Logic Pro", "GarageBand", "iMovie",
        "Keynote", "Pages", "Numbers", "Screen Sharing", "AirPort Utility", "Keychain Access", "Shortcuts",
        "Automator", "Script Editor", "Font Book", "Image Capture", "Migration Assistant", "Time Machine",
        "Weather", "Stocks", "Maps", "Find My", "Home", "Voice Memos", "Clock", "Freeform", "Passwords",
        "微信", "网易云音乐", "Телеграм", "Café Noir", "Things 3", "OmniFocus 4", "Fantastical", "Craft"
    ]
    static let verbs = [
        "Search", "Toggle", "Open", "Create", "Show", "Copy", "Paste", "Move", "Resize", "Convert",
        "Translate", "Format", "Generate", "Clear", "Start", "Stop", "Upload", "Download", "List", "Run"
    ]
    static let nouns = [
        "Notes", "Windows", "Clipboard History", "Emoji", "Bookmarks", "Issues", "Pull Requests", "Tabs",
        "Downloads", "Timer", "Color", "Dark Mode", "Wi-Fi", "Bluetooth", "Volume", "Screenshot",
        "Snippets", "Projects", "Files", "Passwords", "Tasks", "Events", "Contacts", "Messages", "JSON",
        "Markdown", "Base64", "UUID", "Lorem Ipsum", "Quicklinks"
    ]
    static let extensions = [
        "GitHub", "Linear", "Jira", "Brew", "Spotify Player", "Todoist", "Google Translate", "Kill Process",
        "Port Manager", "Tailscale", "Vercel", "Cloudflare", "Docker", "Apple Reminders", "Wikipedia"
    ]

    static func index() -> [Item] {
        var items: [Item] = []
        func add(
            _ name: String, alternates: [String] = [], subtitle: String? = nil, alias: String? = nil,
            frecency: Double = 1, priority: Int = 3
        ) {
            var sources = EntryNaming.Sources(name: name)
            sources.alternateTitles = alternates
            sources.subtitle = subtitle
            let signals = LauncherOrder.Signals(
                alias: alias.map { SearchText($0, transliterated: false) },
                usage: LauncherUsage(frecency: frecency, searchTerms: []), priority: priority, title: name)
            items.append(Item(profile: EntryNaming.profile(for: sources), signals: signals))
        }
        for (offset, app) in apps.enumerated() {
            add(
                app, alternates: offset % 5 == 0 ? ["\(app) Helper"] : [],
                frecency: Double(1 + offset % 7 * 30),
                priority: 4)
        }
        for verb in verbs { for noun in nouns { add("\(verb) \(noun)") } }
        for (offset, name) in extensions.enumerated() {
            for noun in nouns.prefix(40) {
                add("\(verbs[(offset + noun.count) % verbs.count]) \(noun)", subtitle: name)
            }
        }
        var counter = 0
        while items.count < 2_000 {
            counter += 1
            add(
                "Quicklink \(nouns[counter % nouns.count]) \(counter)",
                alias: counter % 9 == 0 ? "ql\(counter)" : nil,
                priority: 2)
        }
        return items
    }

    static func milliseconds(_ start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
    }

    static func time(
        _ queries: [String], _ index: [Item], _ sensitivity: SearchSensitivity
    ) -> (Double, Double, Int) {
        var samples: [Double] = []
        var hits = 0
        for _ in 0..<60 {
            for raw in queries {
                let start = ContinuousClock.now
                let ranked = LauncherOrder.ranked(
                    index, query: LauncherOrder.Query(raw), sensitivity: sensitivity, limit: 200,
                    profile: \.profile, signals: \.signals)
                samples.append(milliseconds(start))
                hits += ranked.count
            }
        }
        samples.sort()
        return (samples.reduce(0, +) / Double(samples.count), samples[samples.count * 95 / 100], hits)
    }

    static func main() throws {
        let index = index()
        let strict = ["saf", "chrome", "settings", "vsc", "note", "search clip"]
        let expected = [
            "chorme": "Google Chrome", "safrai": "Safari", "xcdoe": "Xcode", "calcualtor": "Calculator",
            "visaul studio": "Visual Studio Code", "termnial": "Terminal", "spotfiy": "Spotify"
        ]
        let typos = expected.keys.sorted()
        let (strictMean, strictP95, _) = time(strict, index, .medium)
        let (baseMean, baseP95, baseHits) = time(typos, index, .high)
        let (typoMean, typoP95, typoHits) = time(typos, index, .medium)
        var top: [String: String] = [:]
        for raw in typos {
            top[raw] =
                LauncherOrder.ranked(
                    index, query: LauncherOrder.Query(raw), sensitivity: .medium, limit: 1,
                    profile: \.profile, signals: \.signals
                ).first?.signals.title
        }
        let output: [String: Any] = [
            "typo_first_hits": top,
            "entries": index.count,
            "strict_medium": ["mean_ms": strictMean, "p95_ms": strictP95],
            "typo_queries_high": ["mean_ms": baseMean, "p95_ms": baseP95, "hits": baseHits],
            "typo_queries_medium": ["mean_ms": typoMean, "p95_ms": typoP95, "hits": typoHits],
            "budget_ms": budgetMilliseconds
        ]
        let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
        FileHandle.standardOutput.write(data + Data([10]))
        guard top == expected, typoP95 <= budgetMilliseconds, strictP95 <= budgetMilliseconds else {
            print(
                "FAIL  a ranking pass ran over its \(budgetMilliseconds) ms budget, or a typo missed its app")
            exit(1)
        }
        print("PASS  every pass within \(budgetMilliseconds) ms")
    }
}
