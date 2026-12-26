import SwiftUI

struct CSVPreviewView: View {
    let csvText: String
    let fontSize: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            CSVGrid(table: CSVParser.parse(csvText), fontSize: fontSize)
        }
    }
}

private struct CSVGrid: View {
    let table: CSVTable
    let fontSize: CGFloat
    @State private var filter = ""
    @State private var column: Int?
    @State private var ascending = true

    var body: some View {
        let rows = table.data(filter: filter, column: column, ascending: ascending)
        if table.rows.isEmpty {
            VStack {
                Text(L10n.tr("No CSV data", "Нет данных CSV"))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        } else {
            HStack {
                TextField(L10n.tr("Filter rows", "Фильтр строк"), text: $filter)
                Text("\(rows.count) / \(table.rows.count - 1)").foregroundStyle(.secondary)
                Button(L10n.tr("Reset", "Сбросить")) {
                    column = nil
                    filter = ""
                }.disabled(filter.isEmpty && column == nil)
            }.padding(8)
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                            csvRowView(
                                cells: row,
                                columnCount: table.columnCount,
                                isHeader: false,
                                isStriped: rowIdx % 2 == 1
                            )
                        }
                    } header: {
                        if let header = table.rows.first {
                            csvRowView(
                                cells: header,
                                columnCount: table.columnCount,
                                isHeader: true,
                                isStriped: false
                            )
                        }
                    }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private func csvRowView(
        cells: [String],
        columnCount: Int,
        isHeader: Bool,
        isStriped: Bool
    ) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<columnCount, id: \.self) { col in
                let value = col < cells.count ? cells[col] : ""
                Group {
                    if isHeader {
                        Button {
                            ascending = column != col || !ascending
                            column = col
                        } label: {
                            HStack {
                                Text(value.isEmpty ? L10n.tr("Column \(col + 1)", "Столбец \(col + 1)") : value)
                                Spacer()
                                Image(systemName: column == col ? (ascending ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    } else {
                        Text(value).textSelection(.enabled)
                    }
                }
                    .font(.system(
                        size: max(11, fontSize - 1),
                        weight: isHeader ? .semibold : .regular,
                        design: .monospaced
                    ))
                    .lineLimit(1)
                    .frame(width: 160, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay(
                        Rectangle()
                            .frame(width: 1)
                            .foregroundColor(Color.primary.opacity(0.08)),
                        alignment: .trailing
                    )
            }
        }
        .background(
            isHeader
                ? Color(nsColor: .windowBackgroundColor)
                : (isStriped ? Color.primary.opacity(0.03) : Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.primary.opacity(isHeader ? 0.16 : 0.06)),
            alignment: .bottom
        )
    }
}

struct CSVTable {
    let rows: [[String]]
    let columnCount: Int

    func data(filter: String, column: Int?, ascending: Bool) -> [[String]] {
        let matches = rows.dropFirst().filter { row in
            filter.isEmpty || row.contains { $0.localizedCaseInsensitiveContains(filter) }
        }
        guard let column, (0..<columnCount).contains(column) else { return matches }
        func value(_ row: [String]) -> String { column < row.count ? row[column] : "" }
        return matches.sorted {
            value($0).localizedStandardCompare(value($1)) == (ascending ? .orderedAscending : .orderedDescending)
        }
    }
}

enum CSVParser {
    static func parse(_ input: String) -> CSVTable {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return CSVTable(rows: [], columnCount: 0) }

        let firstLine = trimmed.components(separatedBy: .newlines).first ?? ""
        let delimiter: Character = firstLine.contains("\t") ? "\t" : firstLine.filter { $0 == ";" }.count > firstLine.filter { $0 == "," }.count
            ? ";"
            : ","

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let chars = Array(input)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == delimiter {
                    currentRow.append(currentField)
                    currentField = ""
                } else if ch.isNewline {
                    if ch == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    rows.append(currentRow)
                    currentRow = []
                    currentField = ""
                } else {
                    currentField.append(ch)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        let maxCols = rows.map(\.count).max() ?? 0
        return CSVTable(rows: rows, columnCount: maxCols)
    }
}
