import Foundation

enum NotebookOutputKind: Equatable, Sendable {
    case stream(name: String, text: String)
    case plainText(String)
    case imagePNG(Data)
    case error(name: String, value: String, traceback: [String])
}

struct NotebookOutput: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: NotebookOutputKind
}

enum NotebookCellKind: String, Equatable, Sendable {
    case markdown
    case code
    case raw
}

struct NotebookCell: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: NotebookCellKind
    let executionCount: Int?
    let source: String
    let outputs: [NotebookOutput]
}

struct JupyterNotebookDocument: Equatable, Sendable {
    let kernelName: String
    let language: CodeLanguage
    let nbFormat: String
    let cells: [NotebookCell]
    let parseError: String?

    var codeCellCount: Int { cells.filter { $0.kind == .code }.count }
    var markdownCellCount: Int { cells.filter { $0.kind == .markdown }.count }

    static func parse(data: Data) -> Self {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self(
                kernelName: "Unknown", language: .python, nbFormat: "4.0", cells: [],
                parseError: String(localized: "Invalid Jupyter Notebook JSON."))
        }

        let major = root["nbformat"] as? Int ?? 4
        let minor = root["nbformat_minor"] as? Int ?? 0
        let metadata = root["metadata"] as? [String: Any] ?? [:]
        let kernelspec = metadata["kernelspec"] as? [String: Any] ?? [:]
        let languageInfo = metadata["language_info"] as? [String: Any] ?? [:]

        let kernelDisplay = (kernelspec["display_name"] as? String)
            ?? (kernelspec["name"] as? String)
            ?? "Python"
        let langTag = (languageInfo["name"] as? String)
            ?? (kernelspec["language"] as? String)
            ?? "python"
        let language = CodeLanguage.fromFenceTag(langTag)

        let rawCells = root["cells"] as? [[String: Any]] ?? []
        var cells: [NotebookCell] = []
        cells.reserveCapacity(rawCells.count)

        for (index, rawCell) in rawCells.enumerated() {
            let typeStr = rawCell["cell_type"] as? String ?? "raw"
            let kind = NotebookCellKind(rawValue: typeStr) ?? .raw
            let executionCount = rawCell["execution_count"] as? Int
            let source = joinNotebookStrings(rawCell["source"])
            let outputs = parseOutputs(rawCell["outputs"] as? [[String: Any]] ?? [])
            cells.append(
                NotebookCell(
                    id: index, kind: kind, executionCount: executionCount,
                    source: source, outputs: outputs))
        }

        return Self(
            kernelName: kernelDisplay,
            language: language,
            nbFormat: "\(major).\(minor)",
            cells: cells,
            parseError: nil)
    }

    private static func parseOutputs(_ rawOutputs: [[String: Any]]) -> [NotebookOutput] {
        var result: [NotebookOutput] = []
        for (index, output) in rawOutputs.enumerated() {
            let outputType = output["output_type"] as? String ?? ""
            switch outputType {
            case "stream":
                let name = output["name"] as? String ?? "stdout"
                let text = stripANSIEscapes(joinNotebookStrings(output["text"]))
                if !text.isEmpty {
                    result.append(NotebookOutput(id: index, kind: .stream(name: name, text: text)))
                }
            case "execute_result", "display_data":
                let bundle = output["data"] as? [String: Any] ?? [:]
                if let pngBase64 = extractBase64String(bundle["image/png"]),
                   let imageData = Data(base64Encoded: pngBase64, options: .ignoreUnknownCharacters)
                {
                    result.append(NotebookOutput(id: index, kind: .imagePNG(imageData)))
                } else if let plain = bundle["text/plain"] {
                    let text = stripANSIEscapes(joinNotebookStrings(plain))
                    if !text.isEmpty {
                        result.append(NotebookOutput(id: index, kind: .plainText(text)))
                    }
                }
            case "error":
                let ename = output["ename"] as? String ?? "Error"
                let evalue = output["evalue"] as? String ?? ""
                let rawTrace = output["traceback"] as? [String] ?? []
                let trace = rawTrace.map { stripANSIEscapes($0) }
                result.append(
                    NotebookOutput(
                        id: index, kind: .error(name: ename, value: evalue, traceback: trace)))
            default:
                break
            }
        }
        return result
    }

    private static func joinNotebookStrings(_ value: Any?) -> String {
        if let str = value as? String { return str }
        if let lines = value as? [String] { return lines.joined() }
        return ""
    }

    private static func extractBase64String(_ value: Any?) -> String? {
        let joined = joinNotebookStrings(value)
        return joined.isEmpty ? nil : joined
    }

    static func stripANSIEscapes(_ input: String) -> String {
        guard input.contains("\u{1B}") else { return input }
        var out = ""
        out.reserveCapacity(input.count)
        var index = input.startIndex
        while index < input.endIndex {
            if input[index] == "\u{1B}" {
                let next = input.index(after: index)
                if next < input.endIndex && input[next] == "[" {
                    index = input.index(after: next)
                    while index < input.endIndex {
                        let ch = input[index]
                        index = input.index(after: index)
                        if (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") { break }
                    }
                    continue
                }
            }
            out.append(input[index])
            index = input.index(after: index)
        }
        return out
    }
}
