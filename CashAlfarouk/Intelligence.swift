import Foundation
import CryptoKit

enum WalletTextParser {
    static func normalize(_ value: String) -> String {
        let arabic = ["٠":"0","١":"1","٢":"2","٣":"3","٤":"4","٥":"5","٦":"6","٧":"7","٨":"8","٩":"9",
                      "۰":"0","۱":"1","۲":"2","۳":"3","۴":"4","۵":"5","۶":"6","۷":"7","۸":"8","۹":"9",
                      "٫":".","٬":","]
        var out = ""
        out.reserveCapacity(value.count)
        for scalar in value.unicodeScalars {
            if [0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069].contains(scalar.value) { continue }
            let ch = String(scalar)
            out.append(arabic[ch] ?? ch)
        }
        return out
    }

    static func parse(title: String = "", body: String, now: Date = Date()) throws -> Object {
        let rawTitle = normalize(title).trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBody = normalize(body).trimmingCharacters(in: .whitespacesAndNewlines)
        let full = [rawTitle, rawBody].filter { !$0.isEmpty }.joined(separator: " ")
        let norm = Categories.normalize(full)
        guard !norm.isEmpty else { throw CashError.invalid("النص فارغ") }

        let ignored = ["كود التاكيد", "رمز التحقق", "فشل", "لم يتم", "ملغاة", "ملغية", "قيد التنفيذ"]
        if ignored.contains(where: { norm.contains($0) }) {
            throw CashError.invalid("رسالة تحقق أو عملية غير مكتملة؛ لا تُسجل ماليًا")
        }

        let unsupported = ["عماني", "قطري", "بحريني", "كندي", "استرالي", "نيوزيلندي", "سنغافوري"]
        if unsupported.contains(where: { norm.contains($0) }) {
            throw CashError.invalid("عملة غير مدعومة في السجل")
        }

        let moneyPattern = #"(خصم|اضيف|أضيف|إضافة|اضافة)\s+([0-9]+(?:[.,][0-9]+)*)\s*(ريال\s*يمني|ريال\s*سعودي|ريال\s*سعودى|ريال|دولار|ر\.ي|ر\.س|YER|SAR|USD|\$)"#
        let regex = try NSRegularExpression(pattern: moneyPattern, options: [.caseInsensitive])
        guard let match = regex.firstMatch(in: full, range: NSRange(full.startIndex..., in: full)),
              let dirRange = Range(match.range(at: 1), in: full),
              let numRange = Range(match.range(at: 2), in: full),
              let curRange = Range(match.range(at: 3), in: full) else {
            throw CashError.invalid("لم يُعثر على مبلغ وعملة بصيغة إشعار جيب")
        }

        let direction = String(full[dirRange])
        let isCredit = direction.contains("اض") || direction.contains("إض")
        let cleanNum = String(full[numRange]).replacingOccurrences(of: ",", with: "")
        let amount = try Money.parse(cleanNum)
        guard amount > 0 else { throw CashError.invalid("المبلغ يجب أن يكون أكبر من صفر") }

        let curText = Categories.normalize(String(full[curRange]))
        let currency: String
        if curText.contains("سعود") || curText.contains("sar") || curText.contains("ر س") { currency = "SAR" }
        else if curText.contains("دولار") || curText.contains("usd") || full[curRange] == "$" { currency = "USD" }
        else { currency = "YER" }

        var balance = ""
        let balRegex = try NSRegularExpression(pattern: #"(?:رص|الرصيد)\s*[:：]\s*([0-9]+(?:[.,][0-9]+)*)"#)
        if let bm = balRegex.firstMatch(in: full, range: NSRange(full.startIndex..., in: full)),
           let br = Range(bm.range(at: 1), in: full) {
            let candidate = String(full[br]).replacingOccurrences(of: ",", with: "")
            if let parsedBal = try? Money.parse(candidate) { balance = Money.raw(parsedBal) }
        }

        var ref = ""
        let refRegex = try NSRegularExpression(pattern: #"(?:رقم\s*العملية|رقم\s*العمليه)\s*[:：/]?\s*(\d+)"#)
        if let rm = refRegex.firstMatch(in: full, range: NSRange(full.startIndex..., in: full)),
           let rr = Range(rm.range(at: 1), in: full) {
            ref = String(full[rr])
        }

        let kind: String
        if norm.contains("تحويل بين حساباتي") { kind = "internal" }
        else if norm.contains("مصارفة") || norm.contains("صرف عملة") { kind = isCredit ? "exchange_in" : "exchange_out" }
        else if norm.contains("سحب من حصالة") || norm.contains("سحب من الحصالة") { kind = "saving_withdrawal" }
        else if norm.contains("تغذية حصالة") || norm.contains("تغذية الحصالة") { kind = "saving" }
        else if norm.contains("سحب نقدي") { kind = "cash" }
        else if isCredit { kind = "incoming" }
        else if norm.contains("تحويل مشترك") || norm.contains("حوالة") || norm.contains("تحويل الى") || norm.contains("تحويل إلى") { kind = "transfer" }
        else { kind = "expense" }

        let category = kind == "expense" ? Classification.category(full) : (kind == "cash" ? "المحفظة إلى الكاش" : "أخرى")
        let merchant = Classification.merchant(full)
        let digest = SHA256.hash(data: Data(norm.utf8)).map { String(format: "%02x", $0) }.joined()
        let fingerprint = ref.isEmpty ? "jaib-txt:\(currency):\(digest)" : "jaib-txt:\(currency):\(ref)"

        var row: Object = [
            "id": UUID().uuidString,
            "kind": kind,
            "amount": Money.raw(amount),
            "fee": "0",
            "currency": currency,
            "time": Int64(now.timeIntervalSince1970 * 1000),
            "description": full,
            "category": category,
            "categorySource": "auto",
            "fromAccount": ["incoming", "exchange_in"].contains(kind) ? "" : (kind == "saving_withdrawal" ? "savings" : "wallet"),
            "toAccount": ["incoming", "saving_withdrawal", "exchange_in"].contains(kind) ? "wallet" : (kind == "cash" ? "cash" : (kind == "saving" ? "savings" : "")),
            "source": "text_import",
            "fingerprint": fingerprint
        ]
        if !balance.isEmpty { row["balance"] = balance }
        if !ref.isEmpty { row["sourceOperationRef"] = ref }
        if let merchant {
            row["merchant"] = merchant.name
            row["merchantKey"] = merchant.key
        }
        return row
    }
}

struct LedgerQueryResult {
    let interpretation: String
    let periodLabel: String
    let currency: String
    let intentLabel: String
    let category: String?
    let rows: [Movement]
    let total: Decimal
}

enum LedgerQuery {
    private static let futureWords = ["غدا", "القادم", "المقبل", "الجاي", "سوف"]
    private static let categoryAliases: [(String, [String])] = [
        ("بقالة", ["بقالة", "بقاله", "البقالة", "البقاله", "سوبرماركت"]),
        ("أكل وشرب", ["اكل وشرب", "مطاعم", "المطاعم", "اكل", "الاكل"]),
        ("بترول", ["بترول", "البترول", "بنزين", "البنزين", "وقود", "الوقود"]),
        ("إنترنت", ["انترنت", "الانترنت"]),
        ("نادي", ["نادي", "النادي", "جيم"]),
        ("مكملات", ["مكملات", "المكملات", "كرياتين"]),
        ("الجامعة", ["الجامعة", "الجامعه", "جامعة", "جامعه", "الرسوم الجامعية"]),
        ("تسوق", ["تسوق", "التسوق", "ملابس"]),
        ("أخرى", ["اخرى"])
    ]
    private static let stopWords: Set<String> = [
        "كم", "ما", "هي", "هو", "في", "من", "على", "عن", "هل", "اعرض", "ورني", "احسب",
        "كل", "السجل", "المتاح", "خلال", "اخر", "ايام", "يوم", "الشهر", "هذا", "الحالي",
        "الماضي", "السابق", "اليوم", "امس", "الاسبوع", "سبعة", "شهري",
        "ريال", "يمني", "سعودي", "دولار", "باليمني", "بالسعودي", "بالدولار", "yer", "sar", "usd",
        "بالريال", "اليمني", "السعودي", "الدولار"
    ]

    static func run(_ question: String, selectedCurrency: String, rows allRows: [Movement], now: Date = Date()) throws -> LedgerQueryResult {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CashError.invalid("اكتب سؤالك أولًا") }
        guard trimmed.count <= 300 else { throw CashError.invalid("السؤال طويل جدًا (الحد 300 حرف)") }

        var norm = Categories.normalize(WalletTextParser.normalize(trimmed))
        let padded = " \(norm) "
        if futureWords.contains(where: { padded.contains(" \($0) ") }) {
            throw CashError.invalid("البحث يقرأ السجل المتاح فقط ولا يتوقع المستقبل")
        }

        // Currency detection
        var detectedCurrencies: [String] = []
        if ["يمني", "اليمني", "باليمني", "yer"].contains(where: { padded.contains(" \($0) ") || padded.contains(" و\($0) ") }) { detectedCurrencies.append("YER") }
        if ["سعودي", "السعودي", "بالسعودي", "sar"].contains(where: { padded.contains(" \($0) ") || padded.contains(" و\($0) ") }) { detectedCurrencies.append("SAR") }
        if ["دولار", "الدولار", "بالدولار", "usd"].contains(where: { padded.contains(" \($0) ") || padded.contains(" و\($0) ") }) { detectedCurrencies.append("USD") }
        guard detectedCurrencies.count <= 1 else { throw CashError.invalid("لا يمكن جمع أكثر من عملة في سؤال واحد") }
        let currency = detectedCurrencies.first ?? selectedCurrency

        // Time period detection
        let cal = CashDate.calendar
        let today = cal.startOfDay(for: now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        var periods: [(String, DateInterval)] = []

        if padded.contains(" هذا الشهر ") || padded.contains(" الشهر الحالي ") || padded.contains(" شهري ") {
            let start = cal.dateInterval(of: .month, for: now)!.start
            periods.append(("هذا الشهر", DateInterval(start: start, end: tomorrow)))
        }
        if padded.contains(" الشهر الماضي ") || padded.contains(" الشهر السابق ") {
            let last = cal.date(byAdding: .month, value: -1, to: now)!
            periods.append(("الشهر الماضي", cal.dateInterval(of: .month, for: last)!))
        }
        if padded.contains(" اليوم ") {
            periods.append(("اليوم", DateInterval(start: today, end: tomorrow)))
        }
        if padded.contains(" امس ") {
            let yest = cal.date(byAdding: .day, value: -1, to: today)!
            periods.append(("أمس", DateInterval(start: yest, end: today)))
        }
        if padded.contains(" هذا الاسبوع ") || padded.contains(" اخر اسبوع ") || padded.contains(" اخر سبعة ايام ") {
            let start = cal.date(byAdding: .day, value: -6, to: today)!
            periods.append(("آخر 7 أيام", DateInterval(start: start, end: tomorrow)))
        }
        if padded.contains(" الاسبوع الماضي ") || padded.contains(" الاسبوع السابق ") {
            let end = cal.date(byAdding: .day, value: -6, to: today)!
            let start = cal.date(byAdding: .day, value: -7, to: end)!
            periods.append(("الأسبوع الماضي", DateInterval(start: start, end: end)))
        }
        let daysRegex = try NSRegularExpression(pattern: #"(?:اخر|خلال)\s+(\d{1,4})\s+(?:ايام|يوم)"#)
        if let dm = daysRegex.firstMatch(in: norm, range: NSRange(norm.startIndex..., in: norm)),
           let dr = Range(dm.range(at: 1), in: norm), let days = Int(norm[dr]), days >= 1, days <= 3660 {
            let start = cal.date(byAdding: .day, value: -(days - 1), to: today)!
            periods.append(("آخر \(days) يوم", DateInterval(start: start, end: tomorrow)))
            norm = norm.replacingOccurrences(of: String(norm[Range(dm.range, in: norm)!]), with: " ")
        }
        guard periods.count <= 1 else { throw CashError.invalid("اختر فترة زمنية واحدة فقط في السؤال") }
        let period = periods.first ?? ("كل السجل المتاح", DateInterval(start: Date(timeIntervalSince1970: 0), end: tomorrow))

        // Category detection
        var matchedCategories: [String] = []
        var consumedWords: Set<String> = []
        for (cat, aliases) in categoryAliases {
            if let hit = aliases.first(where: { padded.contains(" \($0) ") || padded.contains(" و\($0) ") }) {
                matchedCategories.append(cat)
                for w in hit.split(separator: " ") { consumedWords.insert(String(w)) }
            }
        }
        guard matchedCategories.count <= 1 else { throw CashError.invalid("اختر فئة واحدة فقط في السؤال") }
        let category = matchedCategories.first

        // Intent detection
        let intentPhrases: [(String, String, [String])] = [
            ("exchange", "مصارفة", ["مصارفة", "صرف عملة"]),
            ("saving_withdrawal", "استرداد من الحصالة", ["سحب من الحصالة", "سحبت من الحصالة", "استرداد الحصالة"]),
            ("incoming", "الوارد", ["حوالات واردة", "الحوالات الواردة", "وصلني", "استلمت", "وارد", "الوارد"]),
            ("transfer", "الحوالات الصادرة", ["حوالاتي", "حوالات", "الحوالات", "تحويلاتي", "تحويلات", "حولت"]),
            ("cash", "سحب نقدي", ["سحب", "سحبت", "سحبي"]),
            ("saving", "ادخار", ["ادخرت", "ادخار", "حصالة", "الحصالة", "حصالات", "الحصالات"]),
            ("expense", "المصروفات", ["صرف", "صرفت", "صرفي", "مصروف", "مصروفات", "مصروفاتي", "انفاق", "انفقت", "انفاقي"])
        ]
        var intent = "all", intentLabel = "جميع العمليات"
        for (code, label, phrases) in intentPhrases {
            if let hit = phrases.first(where: { padded.contains(" \($0) ") || padded.contains(" و\($0) ") }) {
                intent = code; intentLabel = label
                for w in hit.split(separator: " ") { consumedWords.insert(String(w)) }
                break
            }
        }
        if category != nil && intent == "all" { intent = "expense"; intentLabel = "المصروفات" }
        let nutritionOnly = padded.contains(" تغذية ") || padded.contains(" تغذيه ")
        if nutritionOnly { consumedWords.insert("تغذية"); consumedWords.insert("تغذيه") }

        let freeTerms = norm.split(separator: " ").map(String.init).filter { token in
            !stopWords.contains(token) && !consumedWords.contains(token) && token.count >= 2
        }

        let filtered = allRows.filter { row in
            guard row.currency == currency, row.date >= period.1.start, row.date < period.1.end else { return false }
            if nutritionOnly && !row.nutrition { return false }
            if let category, row.category != category { return false }
            switch intent {
            case "exchange": guard ["exchange_in", "exchange_out"].contains(row.kind) else { return false }
            case "saving_withdrawal": guard row.kind == "saving_withdrawal" else { return false }
            case "incoming": guard row.kind == "incoming" else { return false }
            case "transfer": guard row.kind == "transfer" else { return false }
            case "cash": guard row.kind == "cash" else { return false }
            case "saving": guard row.kind == "saving" else { return false }
            case "expense": guard row.expense > 0 else { return false }
            default: break
            }
            if !freeTerms.isEmpty {
                let hay = Categories.normalize("\(row.merchant) \(row.raw.string("description")) \(row.category) \(Money.raw(row.amount))")
                for term in freeTerms {
                    let alt = (term.hasPrefix("ل") && term.count > 3) ? String(term.dropFirst()) : term
                    if !hay.contains(term) && !hay.contains(alt) { return false }
                }
            }
            return true
        }

        let total: Decimal = filtered.reduce(0) { acc, row in
            if intent == "expense" { return acc + row.expense }
            return acc + row.amount
        }
        let catLabel = category.map { " · فئة \($0)" } ?? ""
        let interp = "\(intentLabel)\(catLabel) · \(period.0) · \(currency)"
        return LedgerQueryResult(interpretation: interp, periodLabel: period.0, currency: currency, intentLabel: intentLabel, category: category, rows: filtered, total: total)
    }
}

struct EntityProfile: Identifiable {
    let id: String
    let name: String
    let count: Int
    let spent: Decimal
    let received: Decimal
    let sent: Decimal
    let first: Date
    let last: Date
    let rows: [Movement]
}

enum EntityAnalytics {
    static func summarize(_ rows: [Movement]) -> [EntityProfile] {
        let grouped = Dictionary(grouping: rows) { row -> String in
            let key = row.raw.string("merchantKey")
            if !key.isEmpty { return key }
            let m = Categories.normalize(row.merchant)
            return m.isEmpty ? "unknown" : m
        }
        return grouped.map { key, items in
            let name = items.first(where: { !$0.raw.string("merchant").isEmpty })?.raw.string("merchant")
                ?? items.first?.merchant
                ?? "جهة غير معروفة"
            let spent = items.reduce(Decimal(0)) { $0 + $1.expense }
            let received = items.filter { $0.incoming }.reduce(Decimal(0)) { $0 + $1.amount }
            let sent = items.filter { $0.kind == "transfer" }.reduce(Decimal(0)) { $0 + $1.amount }
            let dates = items.map(\.date)
            return EntityProfile(
                id: key,
                name: name.isEmpty ? "جهة غير معروفة" : name,
                count: items.count,
                spent: spent,
                received: received,
                sent: sent,
                first: dates.min() ?? .distantPast,
                last: dates.max() ?? .distantPast,
                rows: items.sorted { $0.date > $1.date }
            )
        }.sorted { $0.last > $1.last }
    }
}

struct WeeklyComparison {
    let rows: [Movement]
    let currentTotal: Decimal
    let previousTotal: Decimal
    let delta: Decimal
    let percentChange: Double?
    let dailyAverage: Decimal
    let incomingTotal: Decimal
    let uncategorizedCount: Int
    let topCategory: (String, Decimal)?
    let largestIncrease: (String, Decimal)?
    let topMerchant: (String, Decimal)?

    static func build(allRows: [Movement], offset: Int, now: Date = Date()) -> WeeklyComparison {
        let cal = CashDate.calendar
        let today = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: -7 * offset + 1, to: today)!
        let start = cal.date(byAdding: .day, value: -7, to: end)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: start)!

        let cur = allRows.filter { $0.date >= start && $0.date < end }
        let prev = allRows.filter { $0.date >= prevStart && $0.date < start }
        let curTotal = sumExpense(cur)
        let prevTotal = sumExpense(prev)
        let delta = curTotal - prevTotal
        let pct: Double? = prevTotal > 0 ? NSDecimalNumber(decimal: (delta / prevTotal) * 100).doubleValue : nil

        let catTotals: [(String, Decimal)] = Categories.all.compactMap { cat in
            let total = sumExpense(cur.filter { $0.category == cat })
            return total > 0 ? (cat, total) : nil
        }.sorted { $0.1 > $1.1 }

        let catIncreases: [(String, Decimal)] = Categories.all.compactMap { cat in
            let c = sumExpense(cur.filter { $0.category == cat })
            let p = sumExpense(prev.filter { $0.category == cat })
            let diff = c - p
            return diff > 0 ? (cat, diff) : nil
        }.sorted { $0.1 > $1.1 }

        let groupedMerchants = Dictionary(grouping: cur.filter { $0.expense > 0 }) { $0.merchant.isEmpty ? "جهة غير معروفة" : $0.merchant }
        let merchants: [(String, Decimal)] = groupedMerchants.map { ($0.key, sumExpense($0.value)) }.sorted { $0.1 > $1.1 }
        let incomingTotal: Decimal = cur.filter { $0.incoming }.reduce(Decimal(0)) { $0 + $1.amount }
        let uncategorizedCount = cur.filter { $0.expense > 0 && $0.category == "أخرى" }.count

        return WeeklyComparison(
            rows: cur,
            currentTotal: curTotal,
            previousTotal: prevTotal,
            delta: delta,
            percentChange: pct,
            dailyAverage: curTotal / 7,
            incomingTotal: incomingTotal,
            uncategorizedCount: uncategorizedCount,
            topCategory: catTotals.first,
            largestIncrease: catIncreases.first,
            topMerchant: merchants.first
        )
    }

    private static func sumExpense(_ list: [Movement]) -> Decimal {
        list.reduce(Decimal(0)) { $0 + $1.expense }
    }
}
