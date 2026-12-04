import SwiftUI

struct ScratchpadCalcSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.scratchpadCalcEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .scratchpadCalcEnable,
                        title: "Enable Calculator Scratchpad",
                        subtitle:
                            "Natural-language multi-line notepad calculator with variables, units, live currencies, dates, and colors."
                    )
                }

                if settings.scratchpadCalcEnabled {
                    LabeledContent {
                        HStack(spacing: Theme.Spacing.sm) {
                            Button("Open Scratchpad") {
                                mainApp.send(.openScratchpadCalc)
                            }
                            Button("New Sheet") {
                                mainApp.send(.newScratchpadCalcSheet)
                            }
                        }
                    } label: {
                        SettingsRowTitle(.scratchpadCalcEnable, "Quick actions")
                        Text("Sheets save automatically and hold no memory while disabled.")
                    }
                }
            }
            .settingsAnchor(.scratchpadCalcEnable)

            FeatureCommandsSection(owner: .scratchpadCalc, anchor: .scratchpadCalcCommands)
                .settingsEnabled(settings.scratchpadCalcEnabled)

            windowSection(settings: $settings)
                .settingsEnabled(settings.scratchpadCalcEnabled)

            calculationSection(settings: $settings)
                .settingsEnabled(settings.scratchpadCalcEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.scratchpadCalc)
    }

    @ViewBuilder
    private func windowSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.scratchpadCalcShowInMenuBar) {
                SettingsRowTitle(.scratchpadCalcWindow, "Show in Menu Bar")
                Text("Click the icon for an instant scratchpad popover; right-click for quick actions.")
            }

            Toggle(isOn: settings.scratchpadCalcFloatOnTop) {
                SettingsRowTitle(.scratchpadCalcWindow, "Float above other windows")
                Text("Keeps the calculator scratchpad pinned above your active apps.")
            }

            Stepper(
                value: settings.scratchpadCalcFontSize,
                in: 12...24,
                step: 1
            ) {
                SettingsRowTitle(.scratchpadCalcWindow, "Editor font size")
                Text(verbatim: "\(Int(self.settings.scratchpadCalcFontSize)) pt")
            }
        } header: {
            SettingsSectionHeader(.scratchpadCalcWindow)
        }
        .settingsAnchor(.scratchpadCalcWindow)
    }

    @ViewBuilder
    private func calculationSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.scratchpadCalcDefaultCurrency) {
                Text("System Locale").tag("AUTO")
                Divider()
                ForEach(ScratchpadCalcConfig.commonCurrencies, id: \.code) { currency in
                    Text(verbatim: currency.label).tag(currency.code)
                }
            } label: {
                SettingsRowTitle(.scratchpadCalcFormatting, "Default currency for $")
                Text("Used when writing a bare dollar sign such as $250.")
            }

            Picker(selection: settings.scratchpadCalcPrecision) {
                ForEach(0...8, id: \.self) { digits in
                    Text("\(digits) decimal places").tag(digits)
                }
            } label: {
                SettingsRowTitle(.scratchpadCalcFormatting, "Decimal precision")
                Text("Maximum fractional digits displayed in results.")
            }

            Toggle(isOn: settings.scratchpadCalcGroupThousands) {
                SettingsRowTitle(.scratchpadCalcFormatting, "Group thousands")
                Text("Formats large numbers with comma separators (e.g. 1,250,000).")
            }

            Stepper(
                value: settings.scratchpadCalcCSSBaseFontSize,
                in: 8...32,
                step: 1
            ) {
                SettingsRowTitle(.scratchpadCalcFormatting, "CSS base font size")
                Text(verbatim: "1 em = \(Int(self.settings.scratchpadCalcCSSBaseFontSize)) px")
            }

            Picker(selection: settings.scratchpadCalcScreenPPI) {
                ForEach(ScratchpadCalcConfig.commonPPIPresets, id: \.self) { ppi in
                    Text(verbatim: "\(Int(ppi)) PPI").tag(ppi)
                }
            } label: {
                SettingsRowTitle(.scratchpadCalcFormatting, "Screen PPI")
                Text("Used for converting CSS pixels to inches, centimeters, and points.")
            }
        } header: {
            SettingsSectionHeader(.scratchpadCalcFormatting)
        }
        .settingsAnchor(.scratchpadCalcFormatting)
    }
}
