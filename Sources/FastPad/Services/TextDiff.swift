import Foundation

enum DiffRowKind: Equatable {
    case unchanged
    case removed
    case added
    case changed
}

struct DiffRow: Identifiable, Equatable {
    let id: Int
    let kind: DiffRowKind
    let leftLineNumber: Int?
    let leftText: String
    let rightLineNumber: Int?
    let rightText: String
}

struct DiffResult: Equatable {
    let rows: [DiffRow]
    let addedCount: Int
    let removedCount: Int
    let changedCount: Int
    let truncated: Bool

    var isIdentical: Bool {
        !truncated && addedCount == 0 && removedCount == 0 && changedCount == 0
    }
}

enum TextDiff {
    /// Защита от квадратичного времени на огромных файлах.
    static let maxDiffLines = 20_000

    static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        return normalized.components(separatedBy: "\n")
    }

    static func compare(left: String, right: String) -> DiffResult {
        if left == right {
            let lines = splitLines(left)
            let rows = lines.enumerated().map { idx, text in
                DiffRow(
                    id: idx,
                    kind: .unchanged,
                    leftLineNumber: idx + 1,
                    leftText: text,
                    rightLineNumber: idx + 1,
                    rightText: text
                )
            }
            return DiffResult(rows: rows, addedCount: 0, removedCount: 0, changedCount: 0, truncated: false)
        }

        let leftLines = splitLines(left)
        let rightLines = splitLines(right)

        // Общие начало и конец не передаём в алгоритм diff: даже большие файлы с небольшой правкой сравниваются мгновенно.
        var prefix = 0
        let minCount = min(leftLines.count, rightLines.count)
        while prefix < minCount && leftLines[prefix] == rightLines[prefix] {
            prefix += 1
        }

        var suffix = 0
        while suffix < minCount - prefix
                && leftLines[leftLines.count - 1 - suffix] == rightLines[rightLines.count - 1 - suffix] {
            suffix += 1
        }

        let leftMiddle = Array(leftLines[prefix..<(leftLines.count - suffix)])
        let rightMiddle = Array(rightLines[prefix..<(rightLines.count - suffix)])

        if leftMiddle.count + rightMiddle.count > maxDiffLines {
            return DiffResult(rows: [], addedCount: 0, removedCount: 0, changedCount: 0, truncated: true)
        }

        // Вычисляем удалённые и добавленные индексы относительно middle-срезов.
        let diff = rightMiddle.difference(from: leftMiddle)
        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _):
                removedOffsets.insert(offset)
            case .insert(let offset, _, _):
                insertedOffsets.insert(offset)
            }
        }

        var rows: [DiffRow] = []
        rows.reserveCapacity(leftLines.count + rightMiddle.count)
        var added = 0
        var removed = 0
        var changed = 0

        func appendRow(_ kind: DiffRowKind, _ lNum: Int?, _ lText: String, _ rNum: Int?, _ rText: String) {
            rows.append(DiffRow(
                id: rows.count,
                kind: kind,
                leftLineNumber: lNum,
                leftText: lText,
                rightLineNumber: rNum,
                rightText: rText
            ))
        }

        // Префикс
        for i in 0..<prefix {
            appendRow(.unchanged, i + 1, leftLines[i], i + 1, rightLines[i])
        }

        // Середина: группируем подряд идущие удаления и вставки, чтобы показывать пары рядом.
        var li = 0
        var ri = 0
        while li < leftMiddle.count || ri < rightMiddle.count {
            var remRun: [Int] = []
            while li < leftMiddle.count && removedOffsets.contains(li) {
                remRun.append(li)
                li += 1
            }
            var insRun: [Int] = []
            while ri < rightMiddle.count && insertedOffsets.contains(ri) {
                insRun.append(ri)
                ri += 1
            }

            let paired = min(remRun.count, insRun.count)
            for k in 0..<paired {
                let lIdx = remRun[k]
                let rIdx = insRun[k]
                appendRow(.changed, prefix + lIdx + 1, leftMiddle[lIdx], prefix + rIdx + 1, rightMiddle[rIdx])
                changed += 1
            }
            for k in paired..<remRun.count {
                let lIdx = remRun[k]
                appendRow(.removed, prefix + lIdx + 1, leftMiddle[lIdx], nil, "")
                removed += 1
            }
            for k in paired..<insRun.count {
                let rIdx = insRun[k]
                appendRow(.added, nil, "", prefix + rIdx + 1, rightMiddle[rIdx])
                added += 1
            }

            if li < leftMiddle.count && ri < rightMiddle.count {
                appendRow(.unchanged, prefix + li + 1, leftMiddle[li], prefix + ri + 1, rightMiddle[ri])
                li += 1
                ri += 1
            }
        }

        // Суффикс
        let leftSuffixStart = leftLines.count - suffix
        let rightSuffixStart = rightLines.count - suffix
        for i in 0..<suffix {
            appendRow(.unchanged, leftSuffixStart + i + 1, leftLines[leftSuffixStart + i], rightSuffixStart + i + 1, rightLines[rightSuffixStart + i])
        }

        return DiffResult(rows: rows, addedCount: added, removedCount: removed, changedCount: changed, truncated: false)
    }

    /// Оставляет только изменённые строки и указанное число строк контекста вокруг них.
    static func filterChangesOnly(_ rows: [DiffRow], context: Int = 3) -> [DiffRow] {
        guard !rows.isEmpty else { return [] }
        var keep = Array(repeating: false, count: rows.count)
        for (idx, row) in rows.enumerated() where row.kind != .unchanged {
            let start = max(0, idx - context)
            let end = min(rows.count - 1, idx + context)
            for j in start...end { keep[j] = true }
        }
        return rows.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }
}
