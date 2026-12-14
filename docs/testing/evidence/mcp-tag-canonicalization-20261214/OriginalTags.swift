import Foundation

enum OriginalTagMutation {
    nonisolated static func canonicalTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { tag in
            let lower = tag.lowercased()
            return seen.insert(lower).inserted ? lower : nil
        }
    }
}

let raw = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let inputs = try JSONDecoder().decode([[String]].self, from: raw)
let outputs = inputs.map { OriginalTagMutation.canonicalTags($0) }
let result: [String: Any] = ["outputs": outputs, "utf8": outputs.map { $0.map { Array($0.utf8) } }]
let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
FileHandle.standardOutput.write(data)
