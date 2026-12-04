import SwiftUI

/// A script's inline fields in root search: `$n`-keyed like a custom command's, plus dropdowns.
@MainActor
enum ScriptCommandArgumentsAccessory {
    static func make(
        script: ScriptCommand?,
        vm: PaletteState,
        metrics: InterfaceMetrics,
        focus: FocusState<String?>.Binding,
        onOpenOptions: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) -> PaletteHeaderAccessory? {
        guard let script, !script.arguments.isEmpty else { return nil }
        let arguments = script.arguments.enumerated().map { index, argument in
            InlineArgument(
                id: CustomCommandArgument.fieldID(at: index), title: argument.placeholder,
                options: argument.choices.map(\.title), isOptional: argument.isOptional,
                isSecure: argument.kind == .password)
        }
        let value = { (id: String) in binding(script: script, id: id, vm: vm) }
        let firstOwed = {
            arguments.first { !$0.isOptional && value($0.id).wrappedValue.isEmpty }?.id
        }
        return PaletteHeaderAccessory(
            width: InlineArgumentFields.totalWidth(for: arguments, hasIcon: true, metrics: metrics),
            fieldNames: arguments.map(\.id),
            firstIncompleteField: firstOwed(),
            optionsMenu: { id in
                guard let argument = arguments.first(where: { $0.id == id }),
                    !argument.options.isEmpty
                else { return nil }
                return menu(for: argument, value: value(id))
            },
            placement: .afterQuery,
            view: AnyView(
                InlineArgumentFields(
                    arguments: arguments, symbol: ScriptCommand.sfSymbol,
                    tint: SettingsTab.scriptCommands.tint, value: value, focused: focus,
                    openOptions: onOpenOptions,
                    onSubmit: {
                        guard let owed = firstOwed() else { return onSubmit() }
                        focus.wrappedValue = owed
                    }
                )
                .id(script.entryID))
        )
    }

    /// The typed values keyed by field, stripped of blanks — what the run funnel is handed.
    static func values(for script: ScriptCommand, vm: PaletteState) -> [String: String] {
        var values: [String: String] = [:]
        for index in script.arguments.indices {
            let id = CustomCommandArgument.fieldID(at: index)
            let typed = vm.commandArguments[PaletteState.argumentKey(script.entryID, id)] ?? ""
            if !typed.isEmpty { values[id] = typed }
        }
        return values
    }

    private static func binding(
        script: ScriptCommand, id: String, vm: PaletteState
    ) -> Binding<String> {
        let key = PaletteState.argumentKey(script.entryID, id)
        return Binding(get: { vm.commandArguments[key] ?? "" }, set: { vm.commandArguments[key] = $0 })
    }

    private static func menu(
        for argument: InlineArgument, value: Binding<String>
    ) -> PopoverMenuContent {
        PopoverMenuContent(
            header: argument.title,
            items: argument.options.map { option in
                PopoverMenuItem(
                    title: option,
                    icon: value.wrappedValue == option ? .symbol("checkmark") : .blank
                ) {
                    value.wrappedValue = option
                }
            })
    }
}
