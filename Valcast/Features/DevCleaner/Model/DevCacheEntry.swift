import Foundation

struct DevCacheTarget: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let category: String
    let relativePath: String
    let symbol: String

    func url(homeDirectory: URL) -> URL {
        homeDirectory.appendingPathComponent(relativePath, isDirectory: true)
    }
}

struct DevCacheEntry: Equatable, Identifiable, Sendable {
    let target: DevCacheTarget
    let path: String
    let sizeBytes: UInt64

    var id: String { target.id }

    func formattedSize(locale: Locale = .current) -> String {
        Int64(clamping: sizeBytes).formatted(.byteCount(style: .file).locale(locale))
    }
}

enum DevCacheCatalog {
    static func targets() -> [DevCacheTarget] {
        [
            DevCacheTarget(
                id: "xcode-derived-data", name: "Xcode DerivedData", category: "Xcode",
                relativePath: "Library/Developer/Xcode/DerivedData", symbol: "hammer.fill"),
            DevCacheTarget(
                id: "xcode-device-support", name: "Xcode iOS DeviceSupport", category: "Xcode",
                relativePath: "Library/Developer/Xcode/iOS DeviceSupport", symbol: "iphone"),
            DevCacheTarget(
                id: "xcode-previews", name: "Xcode SwiftUI Previews", category: "Xcode",
                relativePath: "Library/Developer/Xcode/UserData/Previews", symbol: "eye.fill"),
            DevCacheTarget(
                id: "core-simulator-caches", name: "CoreSimulator Caches", category: "Xcode",
                relativePath: "Library/Developer/CoreSimulator/Caches", symbol: "ipad.and.iphone"),
            DevCacheTarget(
                id: "homebrew-cache", name: "Homebrew Cache", category: "Packages",
                relativePath: "Library/Caches/Homebrew", symbol: "shippingbox.fill"),
            DevCacheTarget(
                id: "bun-cache", name: "Bun Package Cache", category: "JavaScript",
                relativePath: ".bun/install/cache", symbol: "bolt.fill"),
            DevCacheTarget(
                id: "npm-cache", name: "npm Cache", category: "JavaScript",
                relativePath: ".npm/_cacache", symbol: "shippingbox"),
            DevCacheTarget(
                id: "pnpm-cache", name: "pnpm Cache", category: "JavaScript",
                relativePath: "Library/Caches/pnpm", symbol: "shippingbox"),
            DevCacheTarget(
                id: "yarn-cache", name: "Yarn Cache", category: "JavaScript",
                relativePath: "Library/Caches/Yarn", symbol: "shippingbox"),
            DevCacheTarget(
                id: "swiftpm-cache", name: "SwiftPM Cache", category: "Swift",
                relativePath: "Library/Caches/org.swift.swiftpm", symbol: "swift"),
            DevCacheTarget(
                id: "cargo-cache", name: "Cargo Registry Cache", category: "Rust",
                relativePath: ".cargo/registry/cache", symbol: "gearshape.2.fill"),
            DevCacheTarget(
                id: "gradle-cache", name: "Gradle Cache", category: "JVM",
                relativePath: ".gradle/caches", symbol: "cube.fill"),
            DevCacheTarget(
                id: "cocoapods-cache", name: "CocoaPods Cache", category: "Apple",
                relativePath: "Library/Caches/CocoaPods", symbol: "shippingbox"),
            DevCacheTarget(
                id: "pip-cache", name: "pip Cache", category: "Python",
                relativePath: "Library/Caches/pip", symbol: "terminal.fill")
        ]
    }

    static func filtered(_ entries: [DevCacheEntry], query: String) -> [DevCacheEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching =
            trimmed.isEmpty
            ? entries
            : entries.filter { entry in
                entry.target.name.localizedStandardContains(trimmed)
                    || entry.target.category.localizedStandardContains(trimmed)
                    || entry.path.localizedStandardContains(trimmed)
            }
        return matching.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    static func totalBytes(of entries: [DevCacheEntry]) -> UInt64 {
        entries.reduce(0) { $0 &+ $1.sizeBytes }
    }
}
