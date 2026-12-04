import SwiftUI

struct KeepAwakeTriggerEditorSheet: View {
    private enum KindChoice: String, CaseIterable, Identifiable {
        case app
        case powerAdapter
        case externalDisplay
        case schedule

        var id: Self { self }

        var title: String {
            switch self {
            case .app: String(localized: "Application")
            case .powerAdapter: String(localized: "Power Adapter")
            case .externalDisplay: String(localized: "External Display")
            case .schedule: String(localized: "Weekly Schedule")
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppIndex.self) private var appIndex

    private let existingID: UUID?
    private let initialEnabled: Bool
    private let onSave: (KeepAwakeTrigger) -> Void

    @State private var choice: KindChoice
    @State private var bundleID: String
    @State private var onlyWhenFrontmost: Bool
    @State private var weekdays: Set<Int>
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var allowClosedLid: Bool
    @State private var pickingApp = false

    init(trigger: KeepAwakeTrigger?, onSave: @escaping (KeepAwakeTrigger) -> Void) {
        self.existingID = trigger?.id
        self.initialEnabled = trigger?.isEnabled ?? true
        self.onSave = onSave
        let initialAllowClosedLid = trigger?.allowClosedLid ?? false
        switch trigger?.kind {
        case .app(let id, let frontmost):
            _choice = State(initialValue: .app)
            _bundleID = State(initialValue: id)
            _onlyWhenFrontmost = State(initialValue: frontmost)
            _weekdays = State(initialValue: KeepAwakeSchedule.workdays)
            _startDate = State(initialValue: Self.date(forMinutes: 9 * 60))
            _endDate = State(initialValue: Self.date(forMinutes: 17 * 60))
        case .powerAdapter:
            _choice = State(initialValue: .powerAdapter)
            _bundleID = State(initialValue: "")
            _onlyWhenFrontmost = State(initialValue: false)
            _weekdays = State(initialValue: KeepAwakeSchedule.workdays)
            _startDate = State(initialValue: Self.date(forMinutes: 9 * 60))
            _endDate = State(initialValue: Self.date(forMinutes: 17 * 60))
        case .externalDisplay:
            _choice = State(initialValue: .externalDisplay)
            _bundleID = State(initialValue: "")
            _onlyWhenFrontmost = State(initialValue: false)
            _weekdays = State(initialValue: KeepAwakeSchedule.workdays)
            _startDate = State(initialValue: Self.date(forMinutes: 9 * 60))
            _endDate = State(initialValue: Self.date(forMinutes: 17 * 60))
        case .schedule(let schedule):
            _choice = State(initialValue: .schedule)
            _bundleID = State(initialValue: "")
            _onlyWhenFrontmost = State(initialValue: false)
            _weekdays = State(initialValue: schedule.weekdays)
            _startDate = State(initialValue: Self.date(forMinutes: schedule.startMinutes))
            _endDate = State(initialValue: Self.date(forMinutes: schedule.endMinutes))
        case nil:
            _choice = State(initialValue: .app)
            _bundleID = State(initialValue: "")
            _onlyWhenFrontmost = State(initialValue: false)
            _weekdays = State(initialValue: KeepAwakeSchedule.workdays)
            _startDate = State(initialValue: Self.date(forMinutes: 9 * 60))
            _endDate = State(initialValue: Self.date(forMinutes: 17 * 60))
        }
        _allowClosedLid = State(initialValue: initialAllowClosedLid)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker("Trigger type", selection: $choice) {
                    ForEach(KindChoice.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }

                switch choice {
                case .app:
                    appFields
                case .powerAdapter:
                    Text("Keeps your Mac awake automatically whenever connected to AC power.")
                        .foregroundStyle(.secondary)
                case .externalDisplay:
                    Text("Keeps your Mac awake automatically whenever an external display is connected.")
                        .foregroundStyle(.secondary)
                case .schedule:
                    scheduleFields
                }

                Toggle("Keep awake with lid closed", isOn: $allowClosedLid)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button(existingID == nil ? "Add Trigger" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 420)
    }

    @ViewBuilder
    private var appFields: some View {
        LabeledContent("Application") {
            Button {
                pickingApp = true
            } label: {
                if bundleID.isEmpty {
                    Text("Choose Application…")
                } else {
                    let (name, icon) = AppPresentation.resolve(bundleID: bundleID, in: appIndex)
                    Label {
                        Text(name)
                    } icon: {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                }
            }
            .popover(isPresented: $pickingApp, arrowEdge: .bottom) {
                AppPickerPopover(excluded: []) { chosen in
                    bundleID = chosen
                    pickingApp = false
                }
            }
        }
        Toggle("Only while frontmost", isOn: $onlyWhenFrontmost)
    }

    @ViewBuilder
    private var scheduleFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Days")
            HStack(spacing: 6) {
                let symbols = Calendar.current.veryShortWeekdaySymbols
                ForEach(1...7, id: \.self) { day in
                    let selected = weekdays.contains(day)
                    let label = symbols.indices.contains(day - 1) ? symbols[day - 1] : "\(day)"
                    Button {
                        if selected {
                            weekdays.remove(day)
                        } else {
                            weekdays.insert(day)
                        }
                    } label: {
                        Text(label)
                            .frame(width: 28, height: 24)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(selected ? .accentColor : .secondary.opacity(0.25))
                }
            }
        }
        DatePicker("Start time", selection: $startDate, displayedComponents: .hourAndMinute)
        DatePicker("End time", selection: $endDate, displayedComponents: .hourAndMinute)
    }

    private var canSave: Bool {
        switch choice {
        case .app: !bundleID.isEmpty
        case .powerAdapter, .externalDisplay: true
        case .schedule: !weekdays.isEmpty
        }
    }

    private func save() {
        let kind: KeepAwakeTriggerKind
        switch choice {
        case .app:
            kind = .app(bundleID: bundleID, onlyWhenFrontmost: onlyWhenFrontmost)
        case .powerAdapter:
            kind = .powerAdapter
        case .externalDisplay:
            kind = .externalDisplay
        case .schedule:
            kind = .schedule(
                KeepAwakeSchedule(
                    weekdays: weekdays,
                    startMinutes: Self.minutes(for: startDate),
                    endMinutes: Self.minutes(for: endDate)))
        }
        let trigger = KeepAwakeTrigger(
            id: existingID ?? UUID(),
            isEnabled: initialEnabled,
            kind: kind,
            allowClosedLid: allowClosedLid)
        onSave(trigger)
        dismiss()
    }

    private static func date(forMinutes minutes: Int) -> Date {
        var components = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        components.hour = minutes / 60
        components.minute = minutes % 60
        return Calendar.current.date(from: components) ?? .now
    }

    private static func minutes(for date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}
