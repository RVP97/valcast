import Foundation
import os

/// Every running and paused timer, kept on disk so a relaunch resumes them.
@MainActor
@Observable
final class TimerStore {
    private(set) var timers: [TimerItem] = []
    @ObservationIgnored var onFinish: ((TimerItem) -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var wake: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "com.rovapin.valcast", category: "Timers")

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Timers that ended while the app was not running finish as soon as this returns.
    func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            timers = try JSONDecoder().decode([TimerItem].self, from: data)
        } catch {
            log.error("Couldn't read timers: \(error.localizedDescription)")
        }
        reschedule()
    }

    func start(_ request: TimerRequest) -> TimerItem {
        let timer = TimerItem(label: request.label, duration: request.seconds, startedAt: .now)
        timers.append(timer)
        changed()
        return timer
    }

    func pause(id: TimerItem.ID) {
        update(id) { $0.pause(at: .now) }
    }

    func resume(id: TimerItem.ID) {
        update(id) { $0.resume(at: .now) }
    }

    func cancel(id: TimerItem.ID) {
        timers.removeAll { $0.id == id }
        changed()
    }

    func stop() {
        wake?.cancel()
        wake = nil
    }

    private func update(_ id: TimerItem.ID, _ change: (inout TimerItem) -> Void) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        change(&timers[index])
        changed()
    }

    private func changed() {
        save()
        reschedule()
    }

    private func save() {
        do {
            if timers.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
            } else {
                try JSONEncoder().encode(timers).write(to: fileURL, options: .atomic)
            }
        } catch {
            log.error("Couldn't save timers: \(error.localizedDescription)")
        }
    }

    /// One sleep for the soonest end, re-armed after every change, so idle timers cost no ticks.
    private func reschedule() {
        wake?.cancel()
        finishDue()
        guard let deadline = TimerOrder.nextDeadline(timers) else {
            wake = nil
            return
        }
        wake = Task { [weak self] in
            // Re-read the wall clock in slices, so a Mac that slept past the end still fires.
            while !Task.isCancelled, Date.now < deadline {
                try? await Task.sleep(for: .seconds(max(0.05, min(deadline.timeIntervalSinceNow, 30))))
            }
            guard !Task.isCancelled else { return }
            self?.reschedule()
        }
    }

    private func finishDue() {
        let now = Date.now
        let finished = timers.filter { $0.isFinished(at: now) }
        guard !finished.isEmpty else { return }
        timers.removeAll { $0.isFinished(at: now) }
        save()
        finished.forEach { onFinish?($0) }
    }
}
