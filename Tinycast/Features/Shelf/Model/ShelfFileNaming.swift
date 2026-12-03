import Foundation

enum ShelfFileNaming {
    private static let maximumStemLength = 120

    static func sanitizedFilename(_ raw: String, fallback: String) -> String {
        let illegal = CharacterSet(charactersIn: "/:\\\n\r\t\0")
        let cleaned = raw
            .components(separatedBy: illegal)
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        guard !cleaned.isEmpty else { return fallback }
        return String(cleaned.prefix(maximumStemLength))
    }

    static func uniqueURL(
        in directory: URL,
        baseName: String,
        extension ext: String,
        exists: (URL) -> Bool
    ) -> URL {
        let stem = sanitizedFilename(baseName, fallback: "Item")
        let normalizedExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        func candidate(index: Int) -> URL {
            let name = index == 0 ? stem : "\(stem) \(index + 1)"
            let filename = normalizedExt.isEmpty ? name : "\(name).\(normalizedExt)"
            return directory.appendingPathComponent(filename, isDirectory: false)
        }
        var attempt = 0
        while exists(candidate(index: attempt)) {
            attempt += 1
        }
        return candidate(index: attempt)
    }

    static func derivedStem(for url: URL, suffix: String) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        let cleanBase = sanitizedFilename(base, fallback: "Item")
        return "\(cleanBase)-\(suffix)"
    }

    static func archiveStem(for items: [ShelfItem]) -> String {
        if items.count == 1, let first = items.first {
            let base = first.url?.deletingPathExtension().lastPathComponent ?? first.title
            return sanitizedFilename(base, fallback: "Archive")
        }
        return "Archive"
    }

    static func pdfCombineStem(for items: [ShelfItem]) -> String {
        if items.count == 1, let first = items.first {
            let base = first.url?.deletingPathExtension().lastPathComponent ?? first.title
            return sanitizedFilename(base, fallback: "Combined")
        }
        return "Combined"
    }

    static func droppedImageStem(suggestedName: String?, now: Date) -> String {
        if let suggestedName, !suggestedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let withoutExt = (suggestedName as NSString).deletingPathExtension
            let clean = sanitizedFilename(withoutExt, fallback: "")
            if !clean.isEmpty { return clean }
        }
        let stamp = timestampString(from: now)
        return "Image-\(stamp)"
    }

    static func droppedTextStem(from text: String, now: Date) -> String {
        let firstLine = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let firstLine, !firstLine.isEmpty {
            let snippet = String(firstLine.prefix(40))
            return sanitizedFilename(snippet, fallback: "Text-\(timestampString(from: now))")
        }
        return "Text-\(timestampString(from: now))"
    }

    static func extractedFolderStem(for archiveURL: URL) -> String {
        let name = archiveURL.lastPathComponent
        for compound in [".tar.gz", ".tar.bz2", ".tar.xz"] {
            if name.lowercased().hasSuffix(compound) {
                let stem = String(name.dropLast(compound.count))
                return sanitizedFilename(stem, fallback: "Extracted")
            }
        }
        return sanitizedFilename(archiveURL.deletingPathExtension().lastPathComponent, fallback: "Extracted")
    }

    private static func timestampString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}

enum ShelfEdgeSnap {
    static let defaultThreshold: Double = 18
    static let edgeInset: Double = 10

    /// Snaps a shelf's proposed origin to screen edges and clamps it inside the visible frame.
    static func snappedOrigin(
        for proposed: ShelfPoint,
        size: (width: Double, height: Double),
        visibleFrame: ShelfRect,
        threshold: Double = defaultThreshold,
        inset: Double = edgeInset
    ) -> ShelfPoint {
        let minX = visibleFrame.minX + inset
        let maxX = max(minX, visibleFrame.maxX - size.width - inset)
        let minY = visibleFrame.minY + inset
        let maxY = max(minY, visibleFrame.maxY - size.height - inset)

        var x = min(max(proposed.x, minX), maxX)
        var y = min(max(proposed.y, minY), maxY)

        if abs(x - minX) <= threshold {
            x = minX
        } else if abs(x - maxX) <= threshold {
            x = maxX
        }

        if abs(y - minY) <= threshold {
            y = minY
        } else if abs(y - maxY) <= threshold {
            y = maxY
        }

        return ShelfPoint(x: x.rounded(), y: y.rounded())
    }

    /// Places a newly summoned shelf near the cursor while avoiding exact overlap with existing ones.
    static func placementNearCursor(
        cursor: ShelfPoint,
        size: (width: Double, height: Double),
        visibleFrame: ShelfRect,
        existingOrigins: [ShelfPoint]
    ) -> ShelfPoint {
        var candidate = ShelfPoint(
            x: cursor.x - size.width * 0.5,
            y: cursor.y - size.height * 0.5
        )
        let step = 28.0
        for _ in 0..<8 {
            let clamped = snappedOrigin(
                for: candidate, size: size, visibleFrame: visibleFrame, threshold: 0)
            let overlaps = existingOrigins.contains { origin in
                abs(origin.x - clamped.x) < 20 && abs(origin.y - clamped.y) < 20
            }
            if !overlaps { return clamped }
            candidate = ShelfPoint(x: clamped.x + step, y: clamped.y - step)
        }
        return snappedOrigin(for: candidate, size: size, visibleFrame: visibleFrame, threshold: 0)
    }
}
