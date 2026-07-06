import Foundation

/// A mindmap node tree. Generated as a Markdown outline (§9) then parsed into this tree.
/// Schema `v1`.
public struct MindmapNode: Codable, Equatable, Sendable {
    public var label: String
    public var children: [MindmapNode]
    public init(label: String, children: [MindmapNode] = []) {
        self.label = label
        self.children = children
    }
}

/// Parses the §9 Markdown mindmap format: first line "# Root", then "- " bullets with 2-space
/// indentation per level. Tolerant: ignores blank lines, strips code fences, clamps depth.
public enum MindmapParser {
    public static let maxDepth = 3

    public static func parse(_ markdown: String) -> MindmapNode? {
        let cleaned = stripFences(markdown)
        let lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let firstLine = lines.first else { return nil }

        // Root: "# Topic" (or first non-bullet line).
        let rootLabel = firstLine.hasPrefix("#")
            ? String(firstLine.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
            : firstLine.trimmingCharacters(in: .whitespaces)
        guard !rootLabel.isEmpty else { return nil }

        var root = MindmapNode(label: rootLabel)
        // Stack of (node ref via index path, depth). We build by tracking parents per depth.
        var parentsByDepth: [Int: MindmapNode] = [:]
        // Because MindmapNode is a value type, build with a recursive index approach: collect
        // (depth, label) then assemble.
        var items: [(depth: Int, label: String)] = []
        for line in lines.dropFirst() {
            guard let bulletRange = line.range(of: "- ") else { continue }
            let indent = line.distance(from: line.startIndex, to: bulletRange.lowerBound)
            let depth = min(indent / 2, maxDepth - 1)
            let label = String(line[bulletRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !label.isEmpty { items.append((depth, label)) }
        }
        _ = parentsByDepth
        root.children = assemble(items)
        return root
    }

    /// Assemble a flat (depth, label) list into a nested tree.
    private static func assemble(_ items: [(depth: Int, label: String)]) -> [MindmapNode] {
        var result: [MindmapNode] = []
        var i = 0
        func build(atDepth depth: Int) -> [MindmapNode] {
            var nodes: [MindmapNode] = []
            while i < items.count {
                let item = items[i]
                if item.depth < depth { break }
                if item.depth > depth {
                    // Shouldn't happen at top call; attach to previous node.
                    if !nodes.isEmpty {
                        nodes[nodes.count - 1].children = build(atDepth: item.depth)
                    } else { i += 1 }
                    continue
                }
                i += 1
                var node = MindmapNode(label: item.label)
                if i < items.count && items[i].depth > depth {
                    node.children = build(atDepth: items[i].depth)
                }
                nodes.append(node)
            }
            return nodes
        }
        result = build(atDepth: 0)
        return result
    }

    private static func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if let fence = t.range(of: "```", options: .backwards) { t = String(t[..<fence.lowerBound]) }
        }
        return t
    }
}

public enum MindmapValidator {
    public static func validate(_ node: MindmapNode) -> [String] {
        var errors: [String] = []
        if node.label.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("root has empty label") }
        if node.children.isEmpty { errors.append("mindmap has no branches") }
        if node.children.count > 7 { errors.append("more than 7 top-level branches (\(node.children.count))") }
        if depth(node) > MindmapParser.maxDepth { errors.append("depth exceeds \(MindmapParser.maxDepth)") }
        return errors
    }

    static func depth(_ node: MindmapNode) -> Int {
        1 + (node.children.map(depth).max() ?? 0)
    }
}
