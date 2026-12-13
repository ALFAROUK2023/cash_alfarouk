import Foundation
import PDFKit
import UIKit

/// Reads the visible cells of Jaib's seven-column iOS statement, never the
/// unbounded page string (Quartz may repeat an entire clipped table per page).
enum PDFStatement {
    static func normalized(_ text: String) -> String {
        WalletTextParser.normalize(text.precomposedStringWithCompatibilityMapping)
            .replacingOccurrences(of: "\u{0640}", with: "")
            .replacingOccurrences(of: #"[\u064B-\u065F]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[‐‑‒–−]"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[0-9])\s*([-/:])\s*(?=[0-9])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func matches(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }
    static func number(_ text: String) throws -> String {
        let value = normalized(text).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        _ = try Money.parse(value)
        return value
    }
    static func operation(_ text: String) throws -> String {
        let n = Categories.normalize(normalized(text))
        if n.contains("حصالة") || n.contains("حصاله") {
            if n.contains("تغذية") || n.contains("تغذيه") { return "تغذية حصالة" }
            if n.contains("سحب") || n.contains("استرداد") { return "سحب من حصالة" }
        }
        if n.contains("نقدي") && n.contains("سحب") { return "سحب نقدي" }
        if n.contains("مشتريات") { return "دفع مشتريات" }
        if n.contains("الشحن") && n.contains("السداد") { return "الشحن والسداد" }
        if n.contains("مشترك") && n.contains("تحويل") { return "تحويل مشترك" }
        if n.contains("حوالة") && n.contains("المحفظة") { return "صرف حوالة الى المحفظة" }
        if n.contains("مصارفة") || n.contains("مصارفه") { return "مصارفة عملة" }
        return normalized(text) // Statement classifies unsupported operations as excluded.
    }
    static func matrix(_ data: Data) throws -> [[String]] {
        guard data.count <= 10_000_000, let pdf = PDFDocument(data: data), !pdf.isLocked,
              pdf.pageCount > 0, pdf.pageCount <= 50 else {
            throw CashError.invalid("كشف PDF غير صالح أو محمي أو يتجاوز 50 صفحة / 10 ميغابايت")
        }
        var account = "", records = [[String]](), known = [String: [String]]()
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index), page.rotation == 0 else { throw CashError.invalid("اتجاه صفحة PDF غير مدعوم؛ صدّر الكشف مباشرة من جيب") }
            let pageText = normalized(page.string ?? "")
            guard !pageText.isEmpty else { throw CashError.invalid("هذه نسخة PDF مصوّرة؛ لا يمكن قراءة مبالغها بأمان. استخدم كشف جيب النصي أو لصق الرسالة") }
            if account.isEmpty {
                for pattern in [#"(?:رقم\s*الحساب|الحساب\s*رقم)\s*[/：:]?\s*([0-9]{6,20})"#, #"([0-9]{6,20})\s*(?:رقم\s*الحساب|الحساب\s*رقم)"#] {
                    let re = try NSRegularExpression(pattern: pattern)
                    if let hit = re.firstMatch(in: pageText, range: NSRange(pageText.startIndex..., in: pageText)), let range = Range(hit.range(at: 1), in: pageText) { account = String(pageText[range]); break }
                }
            }
            let grid = try lines(page)
            let box = page.bounds(for: .mediaBox)
            for row in 0..<(grid.y.count - 1) {
                let top = grid.y[row], bottom = grid.y[row + 1]
                guard bottom - top > 0.004 else { continue }
                var cells = [String]()
                for column in 0..<(grid.x.count - 1) {
                    let left = grid.x[column], right = grid.x[column + 1]
                    let rect = cellRect(box:box,left:left,right:right,top:top,bottom:bottom)
                    cells.append(normalized(page.selection(for: rect)?.string ?? ""))
                }
                // Jaib variants have a separate date/balance divider or a merged cell.
                if cells.count == 8 { let balance = cells.remove(at:4); cells[3] += " " + balance }
                let dateMatches = matches(#"[0-9]{2}-[0-9]{2}-[0-9]{4}"#, cells[3])
                if dateMatches.isEmpty {
                    let rowText = cells.joined(separator: " ")
                    if rowText.isEmpty || rowText.contains("التاريخ") || rowText.contains("المدين") || rowText.contains("الدائن") { continue }
                    throw CashError.invalid("صف غير مقروء في صفحة \(index + 1). أوقف الاستيراد لحماية دقة السجل")
                }
                guard dateMatches.count == 1, let date = dateMatches.first,
                      let clock = matches(#"[0-9]{2}:[0-9]{2}"#, cells[3]).first else { throw CashError.invalid("تاريخ أو وقت ملتبس في PDF") }
                let balanceText = cells[3].replacingOccurrences(of: date, with: "").replacingOccurrences(of: clock, with: "")
                    .replacingOccurrences(of: #"[()\[\]]"#, with: "", options: .regularExpression)
                let reference = cells[1].replacingOccurrences(of: " ", with: "")
                guard reference.range(of: #"^[0-9]{10,40}$"#, options: .regularExpression) != nil else { throw CashError.invalid("مرجع عملية غير واضح في PDF") }
                let currency = Categories.normalize(cells[4]).replacingOccurrences(of: "ى", with: "ي")
                let record = [try number(cells[6]), try number(cells[5]), currency,
                              date.replacingOccurrences(of: "-", with: "/") + " (" + clock + ")",
                              try operation(cells[2]), try number(balanceText), reference, cells[0]]
                let key = currency + ":" + reference
                if let old = known[key] {
                    guard old == record else { throw CashError.invalid("نفس مرجع PDF يحمل بيانات مختلفة؛ لم يُحفظ أي شيء") }
                    continue
                }
                known[key] = record; records.append(record)
            }
        }
        guard !account.isEmpty, !records.isEmpty, records.count <= 10_000 else { throw CashError.invalid("لم تُقرأ هوية الحساب أو عمليات كشف جيب. لا تستخدم ملفًا مُعاد طباعته") }
        // Verify each available running-balance transition independently per currency.
        var balances = [String: Decimal]()
        for row in records {
            let balance = try Money.parse(row[5]), debit = try Money.parse(row[0]), credit = try Money.parse(row[1])
            guard debit >= 0, credit >= 0, (debit > 0) != (credit > 0) else { throw CashError.invalid("اتجاه مبلغ PDF غير صالح") }
            if let previous = balances[row[2]], previous + credit - debit != balance {
                throw CashError.invalid("تسلسل رصيد PDF غير متطابق. راجع الكشف؛ لم تُحفظ عمليات ناقصة أو مخمّنة")
            }
            balances[row[2]] = balance
        }
        return [["كشف جيب PDF"], ["رقم الحساب: " + account],
                ["مدين", "دائن", "العملة", "التاريخ", "العملية", "الرصيد", "الرقم المرجعي", "البيان"]] + records
    }

    /// All grid coordinates are top-down fractions; PDF selections use bottom-up
    /// page points. Keep this conversion identical for alignment and extraction.
    static func cellRect(box: CGRect, left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x:box.minX + left * box.width + 1,
               y:box.minY + (1 - bottom) * box.height + 1,
               width:(right-left) * box.width - 2,
               height:(bottom-top) * box.height - 2)
    }

    /// Bitmap row order is not a PDF coordinate contract. Determine which vertical
    /// orientation agrees with the actual date cells before attempting row parsing.
    /// A failed alignment remains an error; rows are never discarded to make it pass.
    static func alignedRows(_ ys: [CGFloat], score: ([CGFloat]) -> Int) throws -> [CGFloat] {
        let reflected = ys.reversed().map { 1 - $0 }
        let directScore = score(ys), reflectedScore = score(reflected)
        guard max(directScore,reflectedScore) > 0 else { throw CashError.invalid("لم تتطابق حدود جدول PDF مع خلايا التاريخ؛ لم يُحفظ أي شيء") }
        return reflectedScore > directScore ? reflected:ys
    }

    /// Grid geometry comes from a raster preview; money comes ONLY from PDF text.
    /// Seven physical cells: memo, reference, operation, date+balance, currency, credit, debit.
    static func lines(_ page: PDFPage) throws -> (x: [CGFloat], y: [CGFloat]) {
        let bounds = page.bounds(for: .mediaBox)
        let width = 1400, height = Int(CGFloat(width) * bounds.height / bounds.width)
        guard height > 0, height <= 4000 else { throw CashError.invalid("حجم صفحة PDF غير مدعوم") }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let made = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.setFillColor(UIColor.white.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.scaleBy(x: CGFloat(width) / bounds.width, y: CGFloat(height) / bounds.height)
            ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
            page.draw(with: .mediaBox, to: ctx)
            return true
        }
        guard made else { throw CashError.invalid("تعذّر فحص جدول PDF") }
        // Read raster rows consistently, then calibrate their orientation against
        // PDF text geometry rather than assuming the renderer's scanline direction.
        func dark(_ x: Int, _ y: Int) -> Bool {
            let offset = ((height - 1 - y) * width + x) * 4
            return pixels[offset] < 85 && pixels[offset + 1] < 85 && pixels[offset + 2] < 85
        }
        func groups(_ input: [Int]) -> [Int] {
            var result = [Int](), group = [Int]()
            for value in input {
                if let last = group.last, value - last > 3 { result.append(group[group.count / 2]); group = [] }
                group.append(value)
            }
            if !group.isEmpty { result.append(group[group.count / 2]) }
            return result
        }
        var horizontal = [Int]()
        let x0 = width / 25, x1 = width * 24 / 25
        for y in 0..<height {
            var count = 0
            for x in stride(from: x0, to: x1, by: 2) { if dark(x, y) { count += 1 } }
            if count > (x1 - x0) * 38 / 100 { horizontal.append(y) }
        }
        let ys = groups(horizontal)
        guard ys.count >= 2, let first = ys.first, let last = ys.last, last - first > 20 else { throw CashError.invalid("لم يُعثر على جدول جيب النصي في PDF") }
        let spans = zip(ys,ys.dropFirst()).map { ($0.0,$0.1) }
        guard let span = spans.max(by:{ $0.1-$0.0 < $1.1-$1.0 }) else { throw CashError.invalid("جدول PDF فارغ") }
        let vStart = span.0 + 3, vEnd = span.1 - 3
        var vertical = [Int]()
        for x in 0..<width {
            var count = 0
            for y in stride(from: vStart, to: vEnd, by: 2) { if dark(x, y) { count += 1 } }
            if count > (vEnd - vStart) * 38 / 100 { vertical.append(x) }
        }
        let xs = groups(vertical)
        guard xs.count == 8 || xs.count == 9 else { throw CashError.invalid("تنسيق أعمدة PDF مختلف عن كشف جيب المدعوم (\(xs.count) حدود). لم يُحفظ أي شيء") }
        let columns = xs.map { CGFloat($0) / CGFloat(width) }
        let candidates = ys.map { CGFloat($0) / CGFloat(height) }
        let aligned = try alignedRows(candidates) { boundaries in
            var score = 0
            for (top,bottom) in zip(boundaries,boundaries.dropFirst()) {
                let rect = cellRect(box:bounds,left:columns[3],right:columns[4],top:top,bottom:bottom)
                let text = normalized(page.selection(for:rect)?.string ?? "")
                if matches(#"[0-9]{2}-[0-9]{2}-[0-9]{4}"#,text).count == 1 {
                    score += 2
                    if matches(#"[0-9]{2}:[0-9]{2}"#,text).count == 1 { score += 1 }
                }
            }
            return score
        }
        return (columns,aligned)
    }
}

enum PDFReport {
    static func create(_ rows: [Movement], month: String, currency: String) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "الفاروق كاش · تقرير \(month)"]
        return UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { context in
            let chunks = stride(from: 0, to: max(1, rows.count), by: 12).map { Array(rows.dropFirst($0).prefix(12)) }
            for (page, chunk) in chunks.enumerated() {
                context.beginPage()
                UIColor(red: 0.06, green: 0.12, blue: 0.10, alpha: 1).setFill()
                context.cgContext.fill(CGRect(x: 0, y: 0, width: 595, height: 110))
                draw("الفاروق كاش", CGRect(x: 30, y: 24, width: 535, height: 34), size: 25, color: .white)
                draw("تقرير \(month) · \(currency) · \(rows.count) حركة", CGRect(x: 30, y: 68, width: 535, height: 24), size: 12, color: .white)
                let total = rows.reduce(Decimal.zero) { $0 + $1.expense }
                draw("إجمالي المصروف: " + Money.display(total, currency), CGRect(x: 30, y: 125, width: 535, height: 28), size: 17)
                let xs: [CGFloat] = [30, 120, 235, 420, 565]
                let headers = ["المصروف", "المبلغ / النوع", "الجهة / التصنيف", "التاريخ"]
                for i in 0..<4 { draw(headers[i], CGRect(x: xs[i] + 5, y: 170, width: xs[i + 1] - xs[i] - 10, height: 25), size: 11) }
                for (i, row) in chunk.enumerated() {
                    let y = CGFloat(202 + i * 45)
                    UIColor(white: i % 2 == 0 ? 0.95 : 1, alpha: 1).setFill(); context.cgContext.fill(CGRect(x: 30, y: y, width: 535, height: 45))
                    let texts = [Money.raw(row.expense), Money.raw(row.amount) + "\n" + row.label,
                                 row.merchant + "\n" + row.category + (row.nutrition ? " · تغذية" : ""), CashDate.label(row.date)]
                    for c in 0..<4 { draw(texts[c], CGRect(x: xs[c] + 5, y: y + 5, width: xs[c + 1] - xs[c] - 10, height: 38), size: 9) }
                }
                draw("صفحة \(page + 1) من \(chunks.count) · من السجل المتاح، لا يثبت اكتمال العمليات", CGRect(x: 30, y: 790, width: 535, height: 25), size: 10)
            }
        }
    }
    static func draw(_ text: String, _ rect: CGRect, size: CGFloat, color: UIColor = .black) {
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .right; paragraph.baseWritingDirection = .rightToLeft; paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont(name: "IBMPlexSansArabic-Regular", size: size) ?? UIFont.systemFont(ofSize: size)
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }
}
