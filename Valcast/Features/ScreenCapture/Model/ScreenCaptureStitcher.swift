import Foundation

/// Vertical overlap matching for Scrolling Capture: aligns consecutive frames by whole pixel rows.
enum ScreenCaptureStitcher {
    enum Match: Equatable, Sendable {
        /// The content has not moved since `previous`; the frame adds nothing.
        case unchanged
        /// `current` shows `previous` moved up by this many pixel rows, revealed at its bottom.
        case shifted(Int)
        /// Several offsets fit equally well (repeating rows) and no scroll hint settles it.
        case ambiguous
        /// No offset lines the frames up.
        case unmatched
    }

    private static let columnBins = 96
    private static let rowTolerance = 3
    private static let informativeContrast = 8
    private static let acceptFraction = 0.9
    private static let unchangedFraction = 0.97
    private static let tieMargin = 0.01
    private static let coarseRowStride = 3
    private static let refinedCandidates = 8

    /// `expectedShift` is the scroll distance in pixels since `previous`, from scroll events;
    /// it only decides between offsets that fit equally well.
    static func matchVerticalShift(
        previous: [UInt8], current: [UInt8], width: Int, height: Int, expectedShift: Int? = nil
    ) -> Match {
        guard width > 0, height >= 32,
            previous.count == width * height, current.count == width * height
        else { return .unmatched }
        let old = RowSignatures(luma: previous, width: width, height: height)
        let new = RowSignatures(luma: current, width: width, height: height)
        let minOverlap = max(16, height / 5)
        let maxShift = height - minOverlap
        let minInformative = max(8, minOverlap / 4)

        let still = agreement(old, new, shift: 0, rowStride: 1)
        guard still.informative >= minInformative else { return .unmatched }
        if still.fraction >= unchangedFraction { return .unchanged }

        var coarse: [(shift: Int, fraction: Double)] = []
        for shift in 1...maxShift {
            let score = agreement(old, new, shift: shift, rowStride: coarseRowStride)
            if score.informative * coarseRowStride >= minInformative {
                coarse.append((shift, score.fraction))
            }
        }
        let peaks = coarse.indices.filter { index in
            let fraction = coarse[index].fraction
            return (index == 0 || coarse[index - 1].fraction <= fraction)
                && (index == coarse.count - 1 || coarse[index + 1].fraction < fraction)
        }
        let shortlist = peaks.sorted { coarse[$0].fraction > coarse[$1].fraction }.prefix(refinedCandidates)

        var refined: [(shift: Int, fraction: Double)] = []
        for index in shortlist {
            let center = coarse[index].shift
            var best = (shift: center, fraction: -1.0)
            for shift in max(1, center - 1)...min(maxShift, center + 1) {
                let score = agreement(old, new, shift: shift, rowStride: 1)
                if score.informative >= minInformative, score.fraction > best.fraction {
                    best = (shift, score.fraction)
                }
            }
            if !refined.contains(where: { abs($0.shift - best.shift) <= 2 }) {
                refined.append(best)
            }
        }
        guard let top = refined.max(by: { $0.fraction < $1.fraction }), top.fraction >= acceptFraction
        else { return .unmatched }

        let contenders = refined.filter { $0.fraction >= top.fraction - tieMargin }.map(\.shift)
        guard contenders.count > 1 else { return .shifted(top.shift) }
        guard let expectedShift else { return .ambiguous }
        let byDistance = contenders.sorted { abs($0 - expectedShift) < abs($1 - expectedShift) }
        let nearest = abs(byDistance[0] - expectedShift)
        let runnerUp = abs(byDistance[1] - expectedShift)
        return nearest * 2 <= runnerUp ? .shifted(byDistance[0]) : .ambiguous
    }

    /// Each pixel row reduced to the mean luma of `columnBins` column bins, side margins dropped.
    private struct RowSignatures {
        let bins: Int
        let height: Int
        let values: [UInt8]
        let informative: [Bool]

        init(luma: [UInt8], width: Int, height: Int) {
            let margin = width / 20
            let usable = max(1, width - 2 * margin)
            let bins = min(ScreenCaptureStitcher.columnBins, usable)
            var values = [UInt8](repeating: 0, count: bins * height)
            var informative = [Bool](repeating: false, count: height)
            for y in 0..<height {
                let row = y * width + margin
                var low = 255
                var high = 0
                for bin in 0..<bins {
                    let start = bin * usable / bins
                    let end = max(start + 1, (bin + 1) * usable / bins)
                    var sum = 0
                    for x in start..<end { sum += Int(luma[row + x]) }
                    let mean = sum / (end - start)
                    values[y * bins + bin] = UInt8(mean)
                    low = min(low, mean)
                    high = max(high, mean)
                }
                informative[y] = high - low >= ScreenCaptureStitcher.informativeContrast
            }
            self.bins = bins
            self.height = height
            self.values = values
            self.informative = informative
        }
    }

    /// Fraction of informative rows in the overlap that agree when `new` sits `shift` rows up.
    private static func agreement(
        _ old: RowSignatures, _ new: RowSignatures, shift: Int, rowStride: Int
    ) -> (fraction: Double, informative: Int) {
        let bins = old.bins
        var matched = 0
        var informative = 0
        old.values.withUnsafeBufferPointer { oldValues in
            new.values.withUnsafeBufferPointer { newValues in
                for row in stride(from: 0, to: old.height - shift, by: rowStride) {
                    let oldRow = row + shift
                    guard old.informative[oldRow] || new.informative[row] else { continue }
                    informative += 1
                    let oldBase = oldRow * bins
                    let newBase = row * bins
                    var same = true
                    for bin in 0..<bins
                    where abs(Int(oldValues[oldBase + bin]) - Int(newValues[newBase + bin])) > rowTolerance {
                        same = false
                        break
                    }
                    if same { matched += 1 }
                }
            }
        }
        return (informative > 0 ? Double(matched) / Double(informative) : 0, informative)
    }
}
