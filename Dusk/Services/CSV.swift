import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum CSV {
    static let header = ["date", "type", "title", "amount", "account", "currency", "category", "tags", "to account", "received"]

    static func export(_ txns: [Txn]) -> String {
        let dates = ISO8601DateFormatter()
        var rows = [header]
        for txn in txns.sorted(by: { $0.date < $1.date }) {
            let account: String = txn.account?.name ?? ""
            let currency: String = txn.account?.currencyCode ?? ""
            let category: String = txn.category.map { $0.parent == nil ? $0.name : "\($0.root.name) > \($0.name)" } ?? ""
            let destination: String = txn.toAccount?.name ?? ""
            let received: String = txn.receivedAmount.map { "\($0)" } ?? ""
            rows.append([dates.string(from: txn.date), txn.kindRaw, txn.title, "\(txn.amount)", account,
                         currency, category, txn.tags.joined(separator: " "), destination, received])
        }
        let lines = rows.map { row in row.map(quote).joined(separator: ",") }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func quote(_ field: String) -> String {
        // A leading =, +, - or @ would run as a formula in a spreadsheet.
        var value = field
        if let first = value.first, "=+-@".contains(first) { value = "'" + value }
        let special: Set<Character> = [",", "\"", "\r", "\n", "\r\n"]
        guard value.contains(where: special.contains) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func parseRows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var iterator = text.replacingOccurrences(of: "\r\n", with: "\n").makeIterator()
        var held: Character?
        while let c = held ?? iterator.next() {
            held = nil
            if quoted {
                if c == "\"" {
                    let next = iterator.next()
                    if next == "\"" { field.append("\"") } else { quoted = false; held = next }
                } else { field.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == "," { row.append(field); field = "" }
            else if c == "\n" { row.append(field); rows.append(row); row = []; field = "" }
            else { field.append(c) }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    /// Adds rows in the export format. Accounts and categories are matched by name, or created.
    /// Rows already present (same date, title, amount and account) are skipped.
    static func importRows(_ text: String, context: ModelContext, base: String) throws -> Int {
        let rows = parseRows(text)
        guard let first = rows.first, first.map({ $0.lowercased() }).starts(with: header.prefix(5)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var accounts = try context.fetch(FetchDescriptor<Account>())
        var categories = try context.fetch(FetchDescriptor<SpendCategory>())
        let dates = ISO8601DateFormatter()
        var seen = Set(try context.fetch(FetchDescriptor<Txn>())
            .map { "\(dates.string(from: $0.date))|\($0.title)|\($0.amount)|\($0.account?.name ?? "")" })

        func account(_ name: String, _ code: String) -> Account? {
            if name.isEmpty { return nil }
            if let found = accounts.first(where: { $0.name == name }) { return found }
            let new = Account(name: name, kind: .bank, currencyCode: code.isEmpty ? base : code)
            context.insert(new)
            accounts.append(new)
            return new
        }

        var added = 0
        for var cells in rows.dropFirst() {
            cells = cells.map { $0.hasPrefix("'") ? String($0.dropFirst()) : $0 }
            while cells.count < header.count { cells.append("") }
            guard let date = dates.date(from: cells[0]), let kind = TxnKind(rawValue: cells[1]),
                  let amount = Decimal(string: cells[3], locale: Locale(identifier: "en_US_POSIX")), amount >= 0,
                  seen.insert("\(cells[0])|\(cells[2])|\(amount)|\(cells[4])").inserted else { continue }
            // "Parent > Child" names a subcategory.
            var category: SpendCategory?
            for name in cells[6].components(separatedBy: " > ") where !name.isEmpty {
                let parent = category
                if let found = categories.named(name, under: parent) {
                    category = found
                } else {
                    let new = SpendCategory(name: name, symbol: parent?.symbol ?? "tag", tile: parent?.tile ?? 2,
                                            isIncome: kind == .income, sortOrder: categories.count)
                    context.insert(new)
                    new.parent = parent
                    categories.append(new)
                    category = new
                }
                if parent != nil { break }
            }
            let txn = Txn(kind: kind, amount: amount, date: date, title: cells[2],
                          account: account(cells[4], cells[5]), category: category,
                          tags: cells[7].split(separator: " ").map(String.init))
            context.insert(txn)
            txn.toAccount = account(cells[8], "")
            txn.receivedAmount = Decimal(string: cells[9], locale: Locale(identifier: "en_US_POSIX"))
            added += 1
        }
        try context.save()
        return added
    }
}

struct CSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    var text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
