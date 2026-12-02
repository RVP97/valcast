import Foundation

// The Raycast script-command header, as `ScriptCommandMetadata` reads it, plus what a run reports.
@main
struct ScriptCommandTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        let home = "/Users/test"
        let path = "/Users/test/scripts/hello.sh"

        func parse(_ header: String, path: String = path) -> ScriptCommandMetadata.Outcome {
            ScriptCommandMetadata.parse(header, path: path, homeDirectory: home)
        }

        func command(_ header: String) -> ScriptCommand? {
            if case .command(let command) = parse(header) { return command }
            return nil
        }

        func reason(_ header: String) -> ScriptCommandIssue.Reason? {
            if case .invalid(let reason) = parse(header) { return reason }
            return nil
        }

        // MARK: Required fields

        let minimal = """
            #!/bin/bash
            # @raycast.schemaVersion 1
            # @raycast.title Hello
            # @raycast.mode compact
            echo hi
            """
        let hello = command(minimal)
        check("a minimal header is a command", hello != nil)
        check("the title is read", hello?.title == "Hello")
        check("the mode is read", hello?.mode == .compact)
        check("the path is its identity", hello?.id == path)
        check("the entry ID carries the path", hello?.entryID == "script-command:" + path)
        check("packageName defaults to the folder", hello?.packageName == "scripts")
        check("no icon by default", hello?.icon == nil)
        check("it runs in its own folder", hello?.workingDirectory == "/Users/test/scripts")
        check("no confirmation by default", hello?.needsConfirmation == false)
        check("no arguments by default", hello?.arguments.isEmpty == true)

        check("a file without directives is not a command", parse("#!/bin/bash\necho hi") == .notACommand)
        check("an empty file is not a command", parse("") == .notACommand)
        check(
            "a missing schemaVersion is reported",
            reason("# @raycast.title A\n# @raycast.mode compact") == .missingSchemaVersion)
        check(
            "schemaVersion 2 is unsupported",
            reason("# @raycast.schemaVersion 2\n# @raycast.title A\n# @raycast.mode compact")
                == .unsupportedSchemaVersion("2"))
        check(
            "a missing title is reported",
            reason("# @raycast.schemaVersion 1\n# @raycast.mode compact") == .missingTitle)
        check(
            "a missing mode is reported",
            reason("# @raycast.schemaVersion 1\n# @raycast.title A") == .missingMode)
        check(
            "an unknown mode is reported",
            reason("# @raycast.schemaVersion 1\n# @raycast.title A\n# @raycast.mode loud")
                == .unknownMode("loud"))
        for mode in ScriptCommand.Mode.allCases {
            check(
                "mode \(mode.rawValue) is accepted",
                command("# @raycast.schemaVersion 1\n# @raycast.title A\n# @raycast.mode \(mode.rawValue)")?
                    .mode == mode)
        }

        // MARK: Header shape

        let slashes = command(
            "#!/usr/bin/swift\n// @raycast.schemaVersion 1\n// @raycast.title Swift\n// @raycast.mode silent")
        check("// comments carry directives", slashes?.title == "Swift")
        let dashes = command(
            "-- @raycast.schemaVersion 1\n-- @raycast.title Apple\n-- @raycast.mode silent")
        check("-- comments carry directives", dashes?.title == "Apple")
        let bodyDirective = command(minimal + "\n# @raycast.title Overridden")
        check("a directive after the code is the script's own text", bodyDirective?.title == "Hello")
        check(
            "the last duplicate wins in the header",
            command("# @raycast.schemaVersion 1\n# @raycast.title A\n# @raycast.title B\n# @raycast.mode compact")?
                .title == "B")
        check(
            "blank lines inside the header are skipped",
            command("#!/bin/sh\n\n# @raycast.schemaVersion 1\n\n# @raycast.title Gap\n# @raycast.mode compact")?
                .title == "Gap")
        check(
            "a valueless directive is ignored",
            reason("# @raycast.schemaVersion 1\n# @raycast.title\n# @raycast.mode compact") == .missingTitle)
        check(
            "titles keep inner spaces",
            command("# @raycast.schemaVersion 1\n# @raycast.title   Say  Hi  \n# @raycast.mode compact")?
                .title == "Say  Hi")
        check(
            "CRLF line endings still parse",
            command("# @raycast.schemaVersion 1\r\n# @raycast.title Win\r\n# @raycast.mode compact\r\n")?
                .title == "Win")
        check("a .template. file is skipped", ScriptCommandMetadata.isTemplate(fileName: "a.template.sh"))
        check("a plain file is not a template", !ScriptCommandMetadata.isTemplate(fileName: "a.sh"))

        // MARK: Optional fields

        let full = command(
            """
            # @raycast.schemaVersion 1
            # @raycast.title Full
            # @raycast.mode inline
            # @raycast.packageName Tools
            # @raycast.icon 🤖
            # @raycast.iconDark images/dark.png
            # @raycast.currentDirectoryPath ~/work
            # @raycast.needsConfirmation true
            # @raycast.refreshTime 5m
            # @raycast.author Someone
            # @raycast.authorURL https://example.com
            # @raycast.description Does things.
            """)
        check("packageName is read", full?.packageName == "Tools")
        check("an emoji icon is an emoji", full?.icon == .emoji("🤖"))
        check(
            "a relative icon resolves against the script folder",
            full?.iconDark == .file(path: "/Users/test/scripts/images/dark.png"))
        check("iconDark wins in dark", full?.icon(isDark: true) == .file(path: "/Users/test/scripts/images/dark.png"))
        check("icon is used in light", full?.icon(isDark: false) == .emoji("🤖"))
        check("~ in currentDirectoryPath expands", full?.workingDirectory == "/Users/test/work")
        check("needsConfirmation true is read", full?.needsConfirmation == true)
        check("refreshTime is read", full?.refreshSeconds == 300)
        check("author is read", full?.author == "Someone")
        check("authorURL is read", full?.authorURL == "https://example.com")
        check("description is read", full?.description == "Does things.")
        check("inline with refreshTime stays inline", full?.effectiveMode == .inline)

        let remote = command(
            "# @raycast.schemaVersion 1\n# @raycast.title R\n# @raycast.mode compact\n# @raycast.icon https://x.test/i.png")
        check("an http icon is remote", remote?.icon == .remote(URL(string: "https://x.test/i.png")!))
        let darkOnlyFallback = command(
            "# @raycast.schemaVersion 1\n# @raycast.title D\n# @raycast.mode compact\n# @raycast.icon 🔥")
        check("iconDark falls back to icon", darkOnlyFallback?.icon(isDark: true) == .emoji("🔥"))
        let homeIcon = command(
            "# @raycast.schemaVersion 1\n# @raycast.title H\n# @raycast.mode compact\n# @raycast.icon ~/i.png")
        check("a ~ icon expands", homeIcon?.icon == .file(path: "/Users/test/i.png"))
        let absoluteIcon = command(
            "# @raycast.schemaVersion 1\n# @raycast.title H\n# @raycast.mode compact\n# @raycast.icon /tmp/i.png")
        check("an absolute icon stays absolute", absoluteIcon?.icon == .file(path: "/tmp/i.png"))
        let inlineNoRefresh = command("# @raycast.schemaVersion 1\n# @raycast.title I\n# @raycast.mode inline")
        check("inline without refreshTime runs as compact", inlineNoRefresh?.effectiveMode == .compact)
        let confirmFalse = command(
            "# @raycast.schemaVersion 1\n# @raycast.title C\n# @raycast.mode compact\n# @raycast.needsConfirmation false")
        check("needsConfirmation false is false", confirmFalse?.needsConfirmation == false)

        // MARK: refreshTime

        check("10s is ten seconds", ScriptCommandMetadata.refreshSeconds("10s") == 10)
        check("1m is a minute", ScriptCommandMetadata.refreshSeconds("1m") == 60)
        check("12h is twelve hours", ScriptCommandMetadata.refreshSeconds("12h") == 43_200)
        check("1d is a day", ScriptCommandMetadata.refreshSeconds("1d") == 86_400)
        check("5s clamps up to ten", ScriptCommandMetadata.refreshSeconds("5s") == 10)
        check("no unit is unreadable", ScriptCommandMetadata.refreshSeconds("10") == nil)
        check("an unknown unit is unreadable", ScriptCommandMetadata.refreshSeconds("10w") == nil)
        check("zero is unreadable", ScriptCommandMetadata.refreshSeconds("0s") == nil)
        check("a negative is unreadable", ScriptCommandMetadata.refreshSeconds("-1m") == nil)
        check("text is unreadable", ScriptCommandMetadata.refreshSeconds("soon") == nil)

        // MARK: Arguments

        let header = "# @raycast.schemaVersion 1\n# @raycast.title A\n# @raycast.mode compact\n"
        let sizes = #"[{"title": "Small", "value": "s"}, {"title": "Large", "value": "l"}]"#
        let threeArgs = command(
            header + """
                # @raycast.argument1 { "type": "text", "placeholder": "Query" }
                # @raycast.argument2 { "type": "password", "placeholder": "Token", "optional": true }
                # @raycast.argument3 { "type": "dropdown", "placeholder": "Size", "data": \(sizes) }
                """)
        check("three arguments are read", threeArgs?.arguments.count == 3)
        check("a text argument", threeArgs?.arguments.first?.kind == .text)
        check("its placeholder", threeArgs?.arguments.first?.placeholder == "Query")
        check("required by default", threeArgs?.arguments.first?.isOptional == false)
        check("a password argument", threeArgs?.arguments[1].kind == .password)
        check("optional is read", threeArgs?.arguments[1].isOptional == true)
        check("a dropdown argument", threeArgs?.arguments[2].kind == .dropdown)
        check(
            "dropdown data is read",
            threeArgs?.arguments[2].choices
                == [.init(title: "Small", value: "s"), .init(title: "Large", value: "l")])

        let secure = command(header + "# @raycast.argument1 { \"type\": \"text\", \"placeholder\": \"P\", \"secure\": true }")
        check("the deprecated secure flag means password", secure?.arguments.first?.kind == .password)
        check(
            "a gap rejects the script",
            reason(header + "# @raycast.argument2 { \"type\": \"text\", \"placeholder\": \"B\" }")
                == .argumentGap(2))
        check(
            "invalid JSON rejects the script",
            reason(header + "# @raycast.argument1 { type: text }") == .invalidArgument(1))
        check(
            "a missing placeholder rejects the script",
            reason(header + "# @raycast.argument1 { \"type\": \"text\" }") == .invalidArgument(1))
        check(
            "an unknown type rejects the script",
            reason(header + "# @raycast.argument1 { \"type\": \"color\", \"placeholder\": \"C\" }")
                == .invalidArgument(1))
        check(
            "a dropdown without data rejects the script",
            reason(header + "# @raycast.argument1 { \"type\": \"dropdown\", \"placeholder\": \"D\" }")
                == .invalidArgument(1))
        check(
            "a fourth argument is ignored",
            command(
                header + """
                    # @raycast.argument1 { "type": "text", "placeholder": "A" }
                    # @raycast.argument2 { "type": "text", "placeholder": "B" }
                    # @raycast.argument3 { "type": "text", "placeholder": "C" }
                    # @raycast.argument4 { "type": "text", "placeholder": "D" }
                    """)?.arguments.count == 3)
        let titleOnlyChoice = command(
            header + "# @raycast.argument1 "
                + "{ \"type\": \"dropdown\", \"placeholder\": \"D\", \"data\": [{\"title\": \"Only\"}] }")
        check(
            "a choice without a value sends its title",
            titleOnlyChoice?.arguments.first?.choices == [.init(title: "Only", value: "Only")])

        // MARK: Positional values

        if let threeArgs {
            check(
                "a required value owed is nil",
                threeArgs.positionalValues(from: ["$2": "t"]) == nil)
            check(
                "values land in $n order, dropdown title mapped to value",
                threeArgs.positionalValues(from: ["$1": "q", "$3": "Large"]) == ["q", "", "l"])
        }
        let encoded = command(
            header + "# @raycast.argument1 { \"type\": \"text\", \"placeholder\": \"Q\", \"percentEncoded\": true }")
        check(
            "percentEncoded encodes the value",
            encoded?.positionalValues(from: ["$1": "a b&c/é"]) == ["a%20b%26c%2F%C3%A9"])
        check(
            "unreserved characters stay",
            encoded?.positionalValues(from: ["$1": "A-z_0.~"]) == ["A-z_0.~"])

        // MARK: Entry IDs and quoting

        check(
            "an entry ID gives back its path",
            ScriptCommand.path(fromEntryID: "script-command:/a/b.sh") == "/a/b.sh")
        check("another prefix is not a script", ScriptCommand.path(fromEntryID: "quicklink:/a") == nil)
        check("a relative path is not a script", ScriptCommand.path(fromEntryID: "script-command:a.sh") == nil)
        check("a plain path is single-quoted", ScriptCommand.shellQuoted("/a b") == "'/a b'")
        check("a quote is escaped", ScriptCommand.shellQuoted("/it's") == "'/it'\\''s'")
        check("the command forwards its arguments", hello?.shellCommand == "'\(path)' \"$@\"")

        // MARK: Stale references

        let stale = ScriptCommand.staleEntryIDs(
            referencedBy: [
                "script-command:/s/gone.sh", "script-command:/s/live.sh",
                "script-command:/unmounted/x.sh", "script-command:/removed/y.sh", "quicklink:abc",
            ],
            live: ["script-command:/s/live.sh"], readableDirectories: ["/s"],
            configuredDirectories: ["/s", "/unmounted"])
        check("a script gone from a readable folder is stale", stale.contains("script-command:/s/gone.sh"))
        check("a live script is not stale", !stale.contains("script-command:/s/live.sh"))
        check("an unreadable folder's script is kept", !stale.contains("script-command:/unmounted/x.sh"))
        check("a removed folder's script is stale", stale.contains("script-command:/removed/y.sh"))
        check("other kinds are never touched", !stale.contains("quicklink:abc"))

        // MARK: Template

        check(
            "the template is a valid compact command",
            command(ScriptCommandTemplate.source).map { ($0.title, $0.mode) } ?? ("", .silent)
                == ("New Script Command", .compact))
        check(
            "the template's argument is optional",
            command(ScriptCommandTemplate.source)?.arguments.first?.isOptional == true)
        check("the first name is plain", ScriptCommandTemplate.fileName(avoiding: []) == "new-script-command.sh")
        check(
            "a taken name gets -2",
            ScriptCommandTemplate.fileName(avoiding: ["new-script-command.sh"]) == "new-script-command-2.sh")
        check(
            "-2 taken gets -3",
            ScriptCommandTemplate.fileName(
                avoiding: ["new-script-command.sh", "new-script-command-2.sh"]) == "new-script-command-3.sh")

        // MARK: Output policy

        typealias Policy = ScriptCommandOutputPolicy
        check(
            "compact reports its last line",
            Policy.report(mode: .compact, succeeded: true, standardOutput: "a\nb\n\n", standardError: nil)
                == .message("b"))
        check(
            "compact with no output still reports",
            Policy.report(mode: .compact, succeeded: true, standardOutput: "", standardError: nil)
                == .message(nil))
        check(
            "silent reports nothing on success",
            Policy.report(mode: .silent, succeeded: true, standardOutput: "x", standardError: nil)
                == .nothing)
        check(
            "fullOutput reports nothing on success",
            Policy.report(mode: .fullOutput, succeeded: true, standardOutput: "x", standardError: nil)
                == .nothing)
        check(
            "a failure reports stderr's last line",
            Policy.report(mode: .silent, succeeded: false, standardOutput: "out", standardError: "e1\ne2\n")
                == .failure("e2"))
        check(
            "a failure without stderr reports stdout's last line",
            Policy.report(mode: .compact, succeeded: false, standardOutput: "o1\no2", standardError: "  \n")
                == .failure("o2"))
        check(
            "a silent failure says nothing more when nothing was printed",
            Policy.report(mode: .silent, succeeded: false, standardOutput: nil, standardError: nil)
                == .failure(nil))
        check(
            "an inline row shows the first line",
            Policy.inlineLine(succeeded: true, standardOutput: "\n first \nsecond", standardError: nil)
                == "first")
        check(
            "a failed inline row shows why",
            Policy.inlineLine(succeeded: false, standardOutput: "x", standardError: "broke") == "broke")
        check(
            "colour codes are stripped",
            Policy.strippingEscapes("\u{1B}[1;31mred\u{1B}[0m plain") == "red plain")
        check(
            "OSC sequences are stripped",
            Policy.strippingEscapes("\u{1B}]8;;https://x\u{07}link\u{1B}]8;;\u{07}") == "link")
        check(
            "a coloured last line is reported plain",
            Policy.report(mode: .compact, succeeded: true, standardOutput: "\u{1B}[32mDone\u{1B}[0m", standardError: nil)
                == .message("Done"))

        if failures == 0 {
            print("\nAll script command tests passed.")
        } else {
            print("\n\(failures) script command test(s) failed.")
            exit(1)
        }
    }
}
