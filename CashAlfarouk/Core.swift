import Foundation

typealias Object = [String: Any]
enum CashError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}
extension Dictionary where Key == String, Value == Any {
    func string(_ key: String, _ fallback: String = "") -> String { self[key].map { String(describing: $0) } ?? fallback }
    func flag(_ key: String) -> Bool { (self[key] as? Bool) ?? false }
    func objects(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
}
enum Money {
    static let codes = ["YER", "SAR", "USD"]
    static let symbols = ["YER": "ر.ي", "SAR": "ر.س", "USD": "USD"]
    static func parse(_ text: String) throws -> Decimal {
        guard text.count <= 40, text.range(of: #"^-?[0-9]+(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { throw CashError.invalid("مبلغ غير صالح") }
        return value
    }
    static func value(_ text: String) -> Decimal { (try? parse(text)) ?? 0 }
    static func raw(_ number: Decimal) -> String { NSDecimalNumber(decimal: number).stringValue }
    static func display(_ number: Decimal, _ currency: String) -> String {
        let fmt = NumberFormatter(); fmt.locale = Locale(identifier: "en_US"); fmt.numberStyle = .decimal; fmt.maximumFractionDigits = 6
        return (fmt.string(from: NSDecimalNumber(decimal: number)) ?? raw(number)) + " " + (symbols[currency] ?? currency)
    }
}
enum CashDate {
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Aden")!; return c }
    static func date(_ row: Object) -> Date { Date(timeIntervalSince1970: (Double(row.string("time")) ?? 0) / 1000) }
    static func month(_ date: Date) -> String { let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"; return f.string(from: date) }
    static func label(_ date: Date) -> String { let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "ar"); f.dateFormat = "d MMM yyyy · HH:mm"; return f.string(from: date) }
}
struct Movement: Identifiable {
    var raw: Object
    var id: String { raw.string("id") }
    var kind: String { raw.string("kind") }
    var currency: String { raw.string("currency", "YER") }
    var amount: Decimal { Money.value(raw.string("amount")) }
    var fee: Decimal { Money.value(raw.string("fee", "0")) }
    var date: Date { CashDate.date(raw) }
    var category: String { Categories.all.contains(raw.string("category")) ? raw.string("category") : "أخرى" }
    var merchant: String { let name = raw.string("merchant"); return name.isEmpty ? raw.string("description") : name }
    var nutrition: Bool { raw.flag("nutrition") }
    var from: String { raw.string("fromAccount", kind == "incoming" || kind == "exchange_in" ? "" : kind == "saving_withdrawal" ? "savings" : "wallet") }
    var to: String { raw.string("toAccount", ["incoming", "saving_withdrawal", "exchange_in"].contains(kind) ? "wallet" : kind == "cash" ? "cash" : kind == "saving" ? "savings" : "") }
    var expense: Decimal { kind == "expense" || kind == "transfer" && raw.flag("transferExpense") ? amount : fee }
    var incoming: Bool { kind == "incoming" }
    func delta(_ account: String) -> Decimal { (to == account ? amount - fee : 0) - (from == account ? amount : 0) }
    static let kinds = ["expense", "incoming", "transfer", "saving", "cash", "saving_withdrawal", "internal", "exchange_in", "exchange_out"]
    static let labels = ["مصروف", "وارد", "تحويل", "ادخار", "سحب إلى الكاش", "استرداد من الحصالة", "تحويل بين حساباتي", "مصارفة واردة", "مصارفة صادرة"]
    var label: String { Self.kinds.firstIndex(of: kind).map { Self.labels[$0] } ?? kind }
}
enum Categories {
    static let all = ["إنترنت", "أكل وشرب", "بقالة", "بترول", "نادي", "مكملات", "تسوق", "الجامعة", "المحفظة إلى الكاش", "أخرى"]
    static func normalize(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
            
            .replacingOccurrences(of: "[\u{064B}-\u{065F}ـ]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    static func classify(_ text: String) -> String { Classification.category(text) }
}
enum Ledger {
    static let accounts: [Object] = [["id":"wallet", "name":"محفظة جيب", "type":"wallet"], ["id":"cash", "name":"الكاش", "type":"cash"], ["id":"savings", "name":"الحصالات مجتمعة", "type":"saving"]]
    static func opening(_ account: Object, _ code: String, _ rows: [Movement]) -> Decimal? {
        let field = code == "YER" ? "opening" : "opening_" + code
        let basis = code == "YER" ? "basis":"basis_"+code
        if let n = try? Money.parse(account.string(field)), account.string(basis) != "inferred" || account.string("id") != "wallet" { return n }
        guard account.string("id") == "wallet" else { return nil }
        var movement: Decimal = 0
        for row in rows.sorted(by: { $0.date < $1.date }) {
            movement += row.delta("wallet")
            if let balance = try? Money.parse(row.raw.string("balance")) { return balance - movement }
        }
        return nil
    }
    static func validate(_ row: Object, accounts: Set<String>) throws {
        let tx = Movement(raw: row)
        let amount = try Money.parse(row.string("amount")), fee = try Money.parse(row.string("fee", "0"))
        guard !tx.id.isEmpty, tx.id.count <= 128, Movement.kinds.contains(tx.kind), Money.codes.contains(tx.currency), amount > 0, fee >= 0, fee <= amount,
              tx.date.timeIntervalSince1970 > 0, tx.date.timeIntervalSince1970 <= 4_102_444_800,
              row.string("description").count <= 20_000 else { throw CashError.invalid("عملية غير صالحة في الملف") }
        guard tx.from.isEmpty || accounts.contains(tx.from), tx.to.isEmpty || accounts.contains(tx.to), tx.from.isEmpty || tx.from != tx.to else { throw CashError.invalid("حساب عملية غير صالح") }
        if ["incoming", "exchange_in"].contains(tx.kind) { guard tx.from.isEmpty, !tx.to.isEmpty else { throw CashError.invalid("حساب الاستلام غير صالح") } }
        else if ["expense", "transfer", "exchange_out"].contains(tx.kind) { guard !tx.from.isEmpty, tx.to.isEmpty, fee == 0 else { throw CashError.invalid("حساب الصرف غير صالح") } }
        else { guard !tx.from.isEmpty, !tx.to.isEmpty else { throw CashError.invalid("حسابا التحويل غير صالحين") } }
        if ["incoming", "exchange_in", "saving_withdrawal"].contains(tx.kind), fee != 0 { throw CashError.invalid("عمولة غير صالحة") }
        if row.flag("transferExpense"), tx.kind != "transfer" { throw CashError.invalid("علامة الحوالة لا توافق نوعها") }
        if row.flag("nutrition"), !["expense", "transfer"].contains(tx.kind) { throw CashError.invalid("علامة التغذية لا توافق نوعها") }
        if !row.string("balance").isEmpty { _ = try Money.parse(row.string("balance")) }
    }
}
