import Foundation

/// Vertical overlap matching for Scrolling Capture: aligns consecutive frames by pixel rows.
enum ScreenCaptureStitcher {
    /// Returns the number of newly revealed pixels at the bottom of `current` (`deltaY > 0`),
    /// or nil when the two frames have no reliable vertical shift (identical or unrelated).
    static func matchVerticalShift(
        previous: [UInt8], current: [UInt8], width: Int, height: Int,
        minShift: Int = 8, maxShiftFraction: Double = 0.85, maxMeanError: Double = 14.0
    ) -> Int? {
        guard width > 0, height > minShift + 16,
            previous.count == width * height, current.count == width * height
        else { return nil }

        // Ignore outer 10% margins so scrollbars and side shadows do not skew matching.
        let xStart = width / 10
        let xEnd = max(xStart + 1, width - width / 10)
        let xStep = max(1, (xEnd - xStart) / 64)

        // Compare a band of rows near the top of `current` against candidate offsets in `previous`.
        let bandTop = height / 8
        let bandHeight = min(48, height / 4)
        guard bandTop + bandHeight < height else { return nil }

        let maxShift = min(Int(Double(height) * maxShiftFraction), height - bandTop - bandHeight)
        guard maxShift >= minShift else { return nil }

        // Skip stationary frames quickly.
        if stripError(
            previous: previous, current: current, width: width,
            xStart: xStart, xEnd: xEnd, xStep: xStep,
            prevStartY: bandTop, currStartY: bandTop, bandHeight: bandHeight) < 1.5
        {
            return nil
        }

        // Coarse search at 2px step, then refine ±2px around the best candidate.
        var bestShift = -1
        var bestError = Double.greatestFiniteMagnitude
        var shift = minShift
        while shift <= maxShift {
            let err = stripError(
                previous: previous, current: current, width: width,
                xStart: xStart, xEnd: xEnd, xStep: xStep,
                prevStartY: bandTop + shift, currStartY: bandTop, bandHeight: bandHeight)
            if err < bestError {
                bestError = err
                bestShift = shift
            }
            shift += 2
        }
        guard bestShift > 0 else { return nil }

        let refineLo = max(minShift, bestShift - 2)
        let refineHi = min(maxShift, bestShift + 2)
        for candidate in refineLo...refineHi {
            let err = stripError(
                previous: previous, current: current, width: width,
                xStart: xStart, xEnd: xEnd, xStep: xStep,
                prevStartY: bandTop + candidate, currStartY: bandTop, bandHeight: bandHeight)
            if err < bestError {
                bestError = err
                bestShift = candidate
            }
        }

        guard bestError <= maxMeanError else { return nil }
        return bestShift
    }

    private static func stripError(
        previous: [UInt8], current: [UInt8], width: Int,
        xStart: Int, xEnd: Int, xStep: Int,
        prevStartY: Int, currStartY: Int, bandHeight: Int
    ) -> Double {
        var total = 0
        var samples = 0
        for row in stride(from: 0, to: bandHeight, by: 2) {
            let prevRow = (prevStartY + row) * width
            let currRow = (currStartY + row) * width
            var x = xStart
            while x < xEnd {
                total += abs(Int(previous[prevRow + x]) - Int(current[currRow + x]))
                samples += 1
                x += xStep
            }
        }
        return samples > 0 ? Double(total) / Double(samples) : Double.greatestFiniteMagnitude
    }
}
