import Foundation
import SwiftUI
import LocalAuthentication
import UserNotifications
import CryptoKit

@MainActor final class CashStore: ObservableObject {
    @Published private(set) var document: Object = CashStore.empty
    @Published var failure: String?
    @Published var currency = "YER"
    @Published var unlocked = false
    @Published var loading = true
    @AppStorage("appearance") var appearance = "dark"
    @AppStorage("hide_balance") var hideBalance = false
    @AppStorage("biometric_lock") var biometricLock = false
    @AppStorage("budget_alerts_enabled") var budgetAlerts = true
    @AppStorage("text_size") var textSize = "normal"
    @AppStorage("last_backup") var lastBackup = ""
    private(set) var revision = UUID()
    private var undo: (before: Object, revision: UUID)?
    private let file: URL
    private var authenticating = false
    private var undoURL: URL { file.deletingLastPathComponent().appendingPathComponent("undo.json") }
    private func digest(_ data: Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    nonisolated static var empty: Object { ["app":"alfarouk_cash", "version":6, "transactions":[Object](), "accounts":Ledger.accounts, "rules":[Object](), "budget":"0", "budgets":["YER":"0","SAR":"0","USD":"0"], "categoryBudgets":Object(), "statementJournal":[Object](), "pendingStatements":[Object](), "royalFeatures":Object(), "planning":["debts":[Object](), "goals":[Object]()]] }
    init(directory: URL? = nil) {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("cash_alfarouk", isDirectory: true)
        file = folder.appendingPathComponent("ledger.json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var url = folder; var values = URLResourceValues(); values.isExcludedFromBackup = true; try url.setResourceValues(values)
            if FileManager.default.fileExists(atPath: file.path) { document = try Backup.validate(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Object ?? [:]) }
            if let bytes = try? Data(contentsOf:undoURL), let point = try? JSONSerialization.jsonObject(with:bytes) as? Object,
               let current = try? Data(contentsOf:file), point.string("afterDigest") == digest(current), let before = try? Backup.validate(point.object("before")) { undo = (before,revision) }
        } catch { failure = "لم يُفتح السجل. لن تُستبدل بياناته: \(error.localizedDescription)" }
        loading = false
        unlocked = !biometricLock
    }
    var allRows: [Movement] { document.objects("transactions").map(Movement.init(raw:)).sorted { $0.date > $1.date } }
    var rows: [Movement] { allRows.filter { $0.currency == currency } }
    var accounts: [Object] { document.objects("accounts") }
    var rules: [Object] { document.objects("rules") }
    var planning: Object { document.object("planning") }
    var monthRows: [Movement] { rows.filter { CashDate.month($0.date) == CashDate.month(Date()) } }
    var budget: Decimal { Money.value(document.object("budgets").string(currency, currency == "YER" ? document.string("budget", "0") : "0")) }
    func accountName(_ id: String) -> String { accounts.first { $0.string("id") == id }?.string("name") ?? id }
    func total(_ list: [Movement]) -> Decimal { list.reduce(0) { $0 + $1.expense } }
    func commit(_ next: Object, checkpoint: Bool = true) throws {
        guard failure == nil else { throw CashError.invalid("السجل غير متاح؛ أصلح خطأ فتحه أولًا") }
        let clean = try Backup.validate(next)
        let data = try JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys])
        let old = document
        if checkpoint {
            let point: Object = ["before":old,"afterDigest":digest(data)]
            try JSONSerialization.data(withJSONObject:point,options:[.sortedKeys]).write(to:undoURL,options:[.atomic,.completeFileProtection])
        }
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        document = clean; revision = UUID()
        if checkpoint { undo = (old, revision) }
    }
    var canUndo: Bool { undo != nil }
    func revert() throws {
        guard let point = undo, point.revision == revision else { throw CashError.invalid("تغير السجل؛ لا يمكن التراجع") }
        try commit(point.before, checkpoint: false); undo = nil; try? FileManager.default.removeItem(at:undoURL)
    }
    func organize(_ ids: Set<String>, category: String, account: String?, nutrition: Bool) throws {
        guard Categories.all.contains(category) else { throw CashError.invalid("اختر تصنيفًا صالحًا") }
        var next = document, rows = document.objects("transactions"), rules = self.rules
        for index in rows.indices where ids.contains(rows[index].string("id")) {
            var row = rows[index]; let tx = Movement(raw: row)
            row["category"] = category; row["categorySource"] = "manual"; row["reviewed"] = true
            row["nutrition"] = nutrition && ["expense","transfer"].contains(tx.kind)
            if tx.kind == "transfer" { row["transferExpense"] = nutrition || !["أخرى","المحفظة إلى الكاش"].contains(category) }
            if let account { if tx.from.isEmpty { row["toAccount"] = account } else { row["fromAccount"] = account } }
            // Only a verified merchant identity can create a merchant rule. Never learn the whole notification.
            let merchant = row.string("merchant"), key = row.string("merchantKey")
            if !merchant.isEmpty && !key.isEmpty && (tx.kind == "expense" || tx.kind == "transfer" && row.flag("transferExpense")) {
                let previous = rules.first { $0.string("merchantKey") == key || Categories.normalize($0.string("keyword")) == key }
                rules.removeAll { $0.string("merchantKey") == key || Categories.normalize($0.string("keyword")) == key }
                rules.append(["id":previous?.string("id") ?? UUID().uuidString, "keyword":merchant, "category":category, "enabled":true, "matchType":"merchant", "merchantKey":key, "transferExpense":tx.kind == "transfer" && row.flag("transferExpense")])
            }
            rows[index] = row
        }
        next["transactions"] = rows; next["rules"] = rules
        try commit(next); Task { await checkBudgets() }
    }
    func setBudgets(monthly: String, limits: [String:String]) throws {
        let cap = try Money.parse(monthly); guard cap >= 0 else { throw CashError.invalid("الميزانية لا تكون سالبة") }
        var next = document, budgets = next.object("budgets"), allLimits = next.object("categoryBudgets")
        budgets[currency] = Money.raw(cap); next["budgets"] = budgets
        if currency == "YER" { next["budget"] = Money.raw(cap) }
        var clean: Object = [:]
        for (key, value) in limits { let n = try Money.parse(value); guard n >= 0, Categories.all.contains(key) else { throw CashError.invalid("سقف غير صالح") }; clean[key] = Money.raw(n) }
        allLimits[currency] = clean; next["categoryBudgets"] = allLimits; try commit(next); Task { await checkBudgets() }
    }
    func updatePlanning(_ planning: Object) throws { var next = document; next["planning"] = planning; try commit(next) }
    func updateRules(_ rules: [Object]) throws { var next = document; next["rules"] = rules; try commit(next) }
    func importParsedText(_ parsed: Object) throws {
        guard !document.flag("demo") else { throw CashError.invalid("ارجع لسجلك الحقيقي لإضافة عملية من نص جيب") }
        var row = parsed
        let fp = row.string("fingerprint")
        var rows = document.objects("transactions")
        if !fp.isEmpty && rows.contains(where: { $0.string("fingerprint") == fp }) {
            throw CashError.invalid("هذه العملية مسجلة مسبقًا بنفس المرجع أو البصمة")
        }
        if let rule = Classification.rule(row, rules: rules), row.string("kind") == "expense" || row.string("kind") == "transfer" {
            let cat = rule.string("category")
            if Categories.all.contains(cat) {
                row["category"] = cat
                row["categorySource"] = "rule"
                if row.string("kind") == "transfer" && rule.flag("transferExpense") { row["transferExpense"] = true }
            }
        }
        try Ledger.validate(row, accounts: Set(accounts.map { $0.string("id") }))
        rows.append(row)
        var next = document; next["transactions"] = rows
        try commit(next); Task { await checkBudgets() }
    }
    func rememberEntity(name: String, key: String, category: String) throws {
        guard Categories.all.contains(category) else { throw CashError.invalid("اختر تصنيفًا صالحًا") }
        guard !key.isEmpty, key != "unknown" else { throw CashError.invalid("لا يمكن حفظ قاعدة لجهة غير معروفة") }
        var nextRules = rules
        let prev = nextRules.first { $0.string("merchantKey") == key || Categories.normalize($0.string("keyword")) == key }
        nextRules.removeAll { $0.string("merchantKey") == key || Categories.normalize($0.string("keyword")) == key }
        nextRules.append([
            "id": prev?.string("id") ?? UUID().uuidString,
            "keyword": name,
            "category": category,
            "enabled": true,
            "matchType": "merchant",
            "merchantKey": key,
            "transferExpense": false
        ])
        try updateRules(nextRules)
    }
    func restore(_ imported: Object, replace: Bool) throws {
        let clean = try Backup.validate(imported)
        guard clean.flag("demo") == document.flag("demo") else { throw CashError.invalid("استعد النسخة داخل نفس المساحة الحقيقية أو التجريبية") }
        try commit(replace ? clean : Backup.merge(document, clean)); Task { await checkBudgets() }
    }
    func unlock() async {
        guard biometricLock else { unlocked = true; return }
        guard !authenticating else { return }; authenticating = true; defer { authenticating = false }
        let context = LAContext(); context.localizedCancelTitle = "رجوع"
        do { unlocked = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "فتح سجل alfarouk_cash") }
        catch { unlocked = false }
    }
    func enableLock() async -> Bool {
        guard !authenticating else { return false }; authenticating = true; defer { authenticating = false }
        let context = LAContext()
        do { let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "تفعيل حماية السجل"); if ok { biometricLock = true; unlocked = true }; return ok }
        catch { return false }
    }
    func checkBudgets() async {
        guard budgetAlerts, !document.flag("demo") else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional].contains(settings.authorizationStatus) else { return }
        for code in Money.codes {
            let list = allRows.filter { $0.currency == code && CashDate.month($0.date) == CashDate.month(Date()) }
            var scopes: [(String, Decimal, Decimal)] = [("الميزانية الشهرية", total(list), Money.value(document.object("budgets").string(code, "0")))]
            for category in Categories.all { scopes.append((category, total(list.filter { $0.category == category }), Money.value(document.object("categoryBudgets").object(code).string(category, "0")))) }
            for (scope, used, limit) in scopes where limit > 0 {
                let level = used >= limit ? 100 : used >= limit * Decimal(string:"0.8")! ? 80 : 0
                let key = "alert_\(CashDate.month(Date()))_\(code)_\(scope)"
                guard level > UserDefaults.standard.integer(forKey: key) else { continue }
                let content = UNMutableNotificationContent()
                content.title = level == 100 ? "وصلت إلى سقف \(scope)" : "اقتربت من سقف \(scope)"
                content.body = biometricLock || hideBalance ? "افتح التطبيق للاطلاع على التفاصيل" : Money.display(used,code) + " من " + Money.display(limit,code)
                do { try await center.add(UNNotificationRequest(identifier:key, content:content, trigger:nil)); UserDefaults.standard.set(level, forKey:key) } catch { /* Retry on next reconciliation. */ }
            }
        }
    }
}

enum Backup {
    static func validate(_ source: Object) throws -> Object {
        guard source.string("app") == "alfarouk_cash", (1...6).contains(Int(source.string("version")) ?? 0), source["transactions"] is [Object] else { throw CashError.invalid("ليست نسخة alfarouk_cash مدعومة") }
        var doc = source
        if source.objects("accounts").isEmpty { doc["accounts"] = Ledger.accounts }
        let accounts = doc.objects("accounts"), ids = accounts.map { $0.string("id") }
        guard accounts.count <= 32, Set(ids).count == ids.count, Set(["wallet","cash","savings"]).isSubset(of:Set(ids)) else { throw CashError.invalid("حسابات النسخة غير صالحة") }
        for account in accounts {
            guard !account.string("name").isEmpty, account.string("name").count <= 60 else { throw CashError.invalid("اسم حساب غير صالح") }
            for code in Money.codes { let field = code == "YER" ? "opening" : "opening_" + code; if !account.string(field).isEmpty { _ = try Money.parse(account.string(field)) } }
        }
        let rows = doc.objects("transactions")
        guard rows.count <= 10_000, Set(rows.map { $0.string("id") }).count == rows.count else { throw CashError.invalid("عمليات مكررة أو أكثر من الحد") }
        var fingerprints = Set<String>()
        for row in rows {
            try Ledger.validate(row, accounts:Set(ids))
            let fp = row.string("fingerprint"); if !fp.isEmpty && !fingerprints.insert(fp).inserted { throw CashError.invalid("عمليات مكررة في النسخة") }
        }
        for code in Money.codes {
            let budget = try Money.parse(doc.object("budgets").string(code, code == "YER" ? doc.string("budget","0") : "0")); guard budget >= 0 else { throw CashError.invalid("ميزانية سالبة") }
            for (_, raw) in doc.object("categoryBudgets").object(code) { guard try Money.parse(String(describing:raw)) >= 0 else { throw CashError.invalid("سقف فئة سالب") } }
        }
        guard doc.objects("rules").count <= 500 else { throw CashError.invalid("قواعد أكثر من الحد") }
        for rule in doc.objects("rules") { guard !rule.string("id").isEmpty, !rule.string("keyword").isEmpty, Categories.all.contains(rule.string("category")) else { throw CashError.invalid("قاعدة تصنيف غير صالحة") } }
        for field in ["debts","goals"] {
            let items = doc.object("planning").objects(field)
            guard items.count <= 500, Set(items.map { $0.string("id") }).count == items.count else { throw CashError.invalid("بيانات التخطيط مكررة") }
            for item in items {
                guard !item.string("id").isEmpty, Money.codes.contains(item.string("currency","YER")) else { throw CashError.invalid("خطة غير صالحة") }
                if field == "debts" {
                    let amount = try Money.parse(item.string("amount")), paid = try Money.parse(item.string("paid","0"))
                    guard amount > 0, paid >= 0, paid <= amount, !item.string("person").isEmpty, ["receivable","payable"].contains(item.string("direction")) else { throw CashError.invalid("دين غير صالح") }
                } else { guard try Money.parse(item.string("target")) > 0, try Money.parse(item.string("saved","0")) >= 0, !item.string("name").isEmpty else { throw CashError.invalid("هدف غير صالح") } }
            }
        }
        if doc["budgets"] == nil { doc["budgets"] = ["YER":doc.string("budget","0"), "SAR":"0", "USD":"0"] }
        doc["version"] = 6; return doc
    }
    static func merge(_ current: Object, _ incoming: Object) throws -> Object {
        var result = current
        for field in ["transactions","accounts","rules","pendingStatements","statementJournal"] {
            var list = result.objects(field)
            for row in incoming.objects(field) {
                let id = row.string("id",row.string("statementRef")), fp = row.string("fingerprint")
                if let index = list.firstIndex(where:{ !id.isEmpty && $0.string("id",$0.string("statementRef")) == id || !fp.isEmpty && $0.string("fingerprint") == fp || field == "rules" && Categories.normalize($0.string("keyword")) == Categories.normalize(row.string("keyword")) }) {
                    let old = list[index]
                    if field == "transactions" && (old.string("amount") != row.string("amount") || old.string("currency","YER") != row.string("currency","YER") || old.string("kind") != row.string("kind") || old.string("time") != row.string("time")) { throw CashError.invalid("تعارض في عملية؛ لم تتغير البيانات") }
                    if field == "accounts" {
                        var account = old
                        for code in Money.codes where !current.objects("transactions").contains(where:{ $0.string("currency","YER") == code }) {
                            let opening = code == "YER" ? "opening":"opening_"+code, basis = code == "YER" ? "basis":"basis_"+code
                            if account.string(opening).isEmpty && !row.string(opening).isEmpty { account[opening] = row[opening]; account[basis] = row.string(basis,"manual") }
                        }
                        list[index] = account
                    }
                } else { list.append(row) }
            }
            result[field] = list
        }
        var plans = result.object("planning")
        for field in ["debts","goals"] { var items = plans.objects(field); let ids = Set(items.map { $0.string("id") }); items += incoming.object("planning").objects(field).filter { !ids.contains($0.string("id")) }; plans[field] = items }
        result["planning"] = plans
        for field in ["budgets","categoryBudgets","royalFeatures"] { result[field] = mergeObjects(result.object(field), incoming.object(field)) }
        var budgets = result.object("budgets")
        for code in Money.codes where Money.value(current.object("budgets").string(code,"0")) == 0 { if let value = incoming.object("budgets")[code] { budgets[code] = value } }
        result["budgets"] = budgets; result["budget"] = budgets.string("YER","0")
        return try validate(result)
    }
    private static func mergeObjects(_ local: Object, _ incoming: Object) -> Object {
        var out = local
        for (key, value) in incoming { if let nested = value as? Object, let old = out[key] as? Object { out[key] = mergeObjects(old,nested) } else if out[key] == nil { out[key] = value } }
        return out
    }
}
