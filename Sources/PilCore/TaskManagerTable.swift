import Foundation

/// Chromium Görev Yöneticisi tablosundaki hücre metinlerinin yorumu.
/// Sütun başlıkları tarayıcının diline göre değiştiğinden PID sütunu içerikten bulunur.
public enum TaskManagerTable {
    /// Her satırın PID'si. Aynı süreci paylaşan satırlarda hücre yalnızca ilkinde doludur.
    public static func pids(rows: [[String]], known: Set<Int32>) -> [Int32?] {
        var matches: [Int: Int] = [:]
        for row in rows {
            for (column, text) in row.enumerated() {
                if let number = Int32(text), known.contains(number) { matches[column, default: 0] += 1 }
            }
        }
        guard let column = matches.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else {
            return rows.map { _ in nil }
        }
        var current: Int32?
        return rows.map { row in
            let text = column < row.count ? row[column] : ""
            if !text.isEmpty { current = Int32(text) }
            return current
        }
    }

    /// PID → o süreçte çalışan görevlerin adları ("Sekme: YouTube" gibi, tarayıcının yazdığı hâliyle).
    public static func titles(rows: [[String]], known: Set<Int32>) -> [Int32: [String]] {
        var result: [Int32: [String]] = [:]
        for (row, pid) in zip(rows, pids(rows: rows, known: known)) {
            if let pid, let title = row.first, !title.isEmpty { result[pid, default: []].append(title) }
        }
        return result
    }

    /// "Sekme: Ana: Sayfa" → "Ana: Sayfa"
    public static func withoutPrefix(_ title: String) -> String {
        guard let separator = title.range(of: ": "), separator.upperBound < title.endIndex else { return title }
        return String(title[separator.upperBound...])
    }
}
