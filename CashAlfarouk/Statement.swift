import Foundation
import CryptoKit

struct StatementPreview {
    let account: String
    let rows: [Object]
    let excluded: [String:Int]
    let first: Date?
    let last: Date?
}
enum Statement {
    static func read(_ data: Data) throws -> StatementPreview {
        guard data.count <= 10_000_000 else { throw CashError.invalid("الحد الأقصى للكشف 10 ميغابايت") }
        let matrix: [[String]]
        if data.starts(with: Array("%PDF".utf8)) {
            matrix = try PDFStatement.matrix(data)
        } else if data.starts(with:[0x50,0x4b]) {
            let files = try ZIPArchive.read(data)
            let sheets = files.keys.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }
            guard sheets.count == 1, let sheet = sheets.first, let bytes = files[sheet] else { throw CashError.invalid("الكشف يجب أن يحتوي ورقة واحدة") }
            let strings = try files["xl/sharedStrings.xml"].map { try SheetXML.parse($0).strings } ?? []
            matrix = try SheetXML.parse(bytes,strings:strings).rows
        } else { matrix = try XLSReader.matrix(data) }
        let headers = ["مدين","دائن","العملة","التاريخ","العملية","الرصيد","الرقم المرجعي","البيان"]
        guard matrix.count >= 3, matrix[2] == headers else { throw CashError.invalid("أعمدة كشف جيب غير مطابقة") }
        let meta = matrix[1][0]
        let regex = try NSRegularExpression(pattern:"رقم الحساب\\s*[:：]\\s*([0-9]+)")
        guard let match = regex.firstMatch(in:meta,range:NSRange(meta.startIndex...,in:meta)), let range = Range(match.range(at:1),in:meta) else { throw CashError.invalid("رقم حساب الكشف مفقود") }
        let account = String(meta[range]); var rows = [Object](), excluded = [String:Int](), refs = Set<String>()
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.timeZone = CashDate.calendar.timeZone; formatter.dateFormat = "dd/MM/yyyy '('HH:mm')'"; formatter.isLenient = false
        for values in matrix.dropFirst(3) where values.contains(where:{ !$0.isEmpty }) {
            let v = values.map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
            guard v.allSatisfy({ $0.count <= 4000 }) else { throw CashError.invalid("وصف أطول من الحد") }
            func amount(_ text: String) throws -> Decimal {
                guard text.range(of:#"^-?(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,6})?$"#,options:.regularExpression) != nil else { throw CashError.invalid("مبلغ غير صالح في الكشف") }
                return try Money.parse(text.replacingOccurrences(of:",",with:""))
            }
            let debit = try amount(v[0]), credit = try amount(v[1]), balance = try amount(v[5])
            guard debit >= 0, credit >= 0, (debit > 0) != (credit > 0), let date = formatter.date(from:v[3]), formatter.string(from:date) == v[3], v[6].range(of:#"^[0-9]{1,40}$"#,options:.regularExpression) != nil,
                  refs.insert(v[2]+":"+v[6]).inserted else { throw CashError.invalid("تاريخ أو اتجاه أو مرجع غير صالح في الكشف") }
            let currency: String
            switch Categories.normalize(v[2]) { case "ريال يمني","yer","ر ي","ري","ريال": currency = "YER"; case "ريال سعودي","sar","ر س","رس": currency = "SAR"; case "دولار امريكي","دولار اميركي","دولار","usd": currency = "USD"; case "" where v[2] == "$": currency = "USD"; default: excluded["عملة غير مدعومة",default:0] += 1; continue }
            let incoming = credit > 0, operation = Categories.normalize(v[4]), kind: String
            switch operation {
            case "مصارفة عملة","مصارفه عمله","تحويل بين حساباتي": kind = incoming ? "exchange_in":"exchange_out"
            case "تغذية حصالة","تغذيه حصاله": kind = incoming ? "saving_withdrawal":"saving"
            case "سحب من حصالة","سحب من الحصالة","استرداد من الحصالة","سحب من حصاله","سحب من الحصاله","استرداد من الحصاله": kind = incoming ? "saving_withdrawal":"saving"
            case "سحب نقدي": kind = incoming ? "incoming":"cash"
            case "تحويل مشترك","تحويل": kind = incoming ? "incoming":"transfer"
            case "صرف حوالة الى المحفظة","صرف حوالة الي المحفظة","صرف حواله الي المحفظه": kind = incoming ? "incoming":"transfer"
            case "دفع مشتريات","الشحن والسداد","تحويل رصيد","شحن رصيد": kind = incoming ? "incoming":"expense"
            default: excluded["عملية غير مدعومة: " + v[4],default:0] += 1; continue
            }
            let ref = account+":"+v[6]+(currency == "YER" ? "":":"+currency), amountText = Money.raw(incoming ? credit:debit), symbol = Money.symbols[currency]!
            let description = (incoming ? "اضيف ":"خصم ")+amountText+symbol+" "+v[4]+" رص:"+Money.raw(balance)+symbol+" "+v[7]
            var row: Object = ["id":"jaib_"+ref, "kind":kind, "amount":amountText, "currency":currency, "fee":"0", "balance":Money.raw(balance), "time":Int64(date.timeIntervalSince1970*1000), "description":description, "statementMemo":v[7], "statementDebit":Money.raw(debit), "statementCredit":Money.raw(credit), "observedDirection":incoming ? 1:-1, "statementOperation":v[4], "statementRef":ref, "statementAccount":account, "fingerprint":"jaib-xls:"+ref, "source":"كشف جيب", "category":kind == "cash" ? "المحفظة إلى الكاش":kind == "expense" ? Categories.classify(v[4]+" "+v[7]):"أخرى", "categorySource":"builtin", "reviewed":true]
            if let merchant = Classification.merchant(v[7]) { row["merchant"] = merchant.name; row["merchantKey"] = merchant.key }
            rows.append(row)
        }
        return StatementPreview(account:account,rows:rows,excluded:excluded,first:rows.map(CashDate.date).min(),last:rows.map(CashDate.date).max())
    }
}

struct Reconciliation {
    let document: Object
    let added: Int
    let matched: Int
    let deferred: Int
}
enum Reconcile {
    static func sameDirection(_ a: Movement, _ b: Movement) -> Bool { a.currency == b.currency && a.delta("wallet") == b.delta("wallet") }
    static func signature(_ a: Movement, _ b: Movement) -> Bool {
        sameDirection(a,b) && !a.raw.string("balance").isEmpty && !b.raw.string("balance").isEmpty && Money.value(a.raw.string("balance")) == Money.value(b.raw.string("balance"))
    }
    static func preview(_ source: Object, statement: StatementPreview) throws -> Reconciliation {
        var next = source, rows = source.objects("transactions"), pending = source.objects("pendingStatements"), added = 0, matched = 0, deferred = 0
        let initial = rows.map(Movement.init(raw:))
        var candidateMap = [String:[String]](), usage = [String:Int]()
        for row in statement.rows {
            let tx = Movement(raw:row)
            if initial.contains(where:{ $0.raw.string("statementRef") == row.string("statementRef") && $0.currency == tx.currency }) { continue }
            let candidates = initial.filter { old in
                let difference = abs(old.date.timeIntervalSince(tx.date))
                return old.raw.string("statementRef").isEmpty && (signature(old,tx) && (difference <= 3*86400 || old.raw.string("source") == "text_import") || sameDirection(old,tx) && difference < 120)
            }.map(\.id)
            candidateMap[tx.id] = candidates
            for id in candidates { usage[id,default:0] += 1 }
        }
        let account = source.string("iosStatementAccount")
        guard account.isEmpty || account == statement.account else { throw CashError.invalid("الكشف يخص حساب جيب مختلفًا") }
        let knownAccounts = Set(rows.compactMap { $0.string("statementAccount").isEmpty ? nil:$0.string("statementAccount") })
        guard knownAccounts.isEmpty || knownAccounts == Set([statement.account]) else { throw CashError.invalid("حساب الكشف لا يطابق السجل") }
        for original in statement.rows {
            var row = original
            if let index = rows.firstIndex(where:{ $0.string("statementRef") == row.string("statementRef") && $0.string("currency","YER") == row.string("currency") }) {
                let old = Movement(raw:rows[index]), tx = Movement(raw:row)
                guard old.amount == tx.amount, old.kind == tx.kind, old.raw.string("balance") == row.string("balance"), old.date == tx.date else { throw CashError.invalid("تعارض في مرجع مستورد سابقًا") }; matched += 1; continue
            }
            let tx = Movement(raw:row)
            let candidateIDs = candidateMap[tx.id] ?? []
            let candidates = rows.indices.filter { candidateIDs.contains(rows[$0].string("id")) }
            let close = candidates.count == 1 && signature(Movement(raw:rows[candidates[0]]),tx) && (abs(Movement(raw:rows[candidates[0]]).date.timeIntervalSince(tx.date)) < 120 || rows[candidates[0]].string("source") == "text_import") && usage[rows[candidates[0]].string("id")] == 1
            if !candidates.isEmpty && !close {
                if !pending.contains(where:{ $0.string("statementRef") == row.string("statementRef") && $0.string("currency","YER") == row.string("currency") }) { row["pendingReason"] = "تحتاج تأكيد مطابقة المبلغ والرصيد والوقت"; row["iosCandidates"] = candidateIDs; pending.append(row) }
                deferred += 1; continue
            }
            if let index = candidates.first {
                var old = rows[index]
                for key in ["statementRef","statementAccount","statementOperation","balance"] { old[key] = row[key] }
                old["notificationTime"] = old["time"]; old["time"] = row["time"]; rows[index] = old; matched += 1
            } else {
                let eligible = source.objects("rules").filter { tx.kind != "transfer" || $0.flag("transferExpense") }
                if ["expense","transfer"].contains(tx.kind), let rule = Classification.rule(row,rules:eligible) { row["category"] = rule["category"]; row["categorySource"] = "rule"; if tx.kind == "transfer" { row["transferExpense"] = rule.flag("transferExpense") } }
                rows.append(row); added += 1
            }
        }
        var journal = source.objects("statementJournal")
        journal.append(["id":UUID().uuidString, "time":Int64(Date().timeIntervalSince1970*1000), "account":statement.account, "added":added, "matched":matched, "deferred":deferred])
        next["transactions"] = rows; next["pendingStatements"] = pending; next["statementJournal"] = journal; next["iosStatementAccount"] = statement.account
        return Reconciliation(document:try Backup.validate(next),added:added,matched:matched,deferred:deferred)
    }
    static func resolve(_ source: Object, pendingID: String, targetID: String?) throws -> Object {
        var doc = source, pending = doc.objects("pendingStatements"), rows = doc.objects("transactions")
        guard let index = pending.firstIndex(where:{ $0.string("id") == pendingID }) else { throw CashError.invalid("تغيرت قائمة المؤجلات") }
        var row = pending[index]
        if let targetID {
            guard let index = rows.firstIndex(where:{ $0.string("id") == targetID }), rows[index].string("statementRef").isEmpty, signature(Movement(raw:rows[index]),Movement(raw:row)) else { throw CashError.invalid("المبلغ أو الرصيد مختلف؛ لا يمكن دمج العمليتين") }
            var old = rows[index]
            for key in ["statementRef","statementAccount","statementOperation","balance"] { old[key] = row[key] }
            old["notificationTime"] = old["time"]; old["time"] = row["time"]; rows[index] = old
        } else {
            guard !rows.contains(where:{ $0.string("id") == row.string("id") || !$0.string("statementRef").isEmpty && $0.string("statementRef") == row.string("statementRef") && $0.string("currency","YER") == row.string("currency","YER") }) else { throw CashError.invalid("العملية مسجلة بالفعل") }
            row.removeValue(forKey:"iosCandidates"); row.removeValue(forKey:"pendingReason"); rows.append(row)
        }
        pending.remove(at:index); doc["transactions"] = rows; doc["pendingStatements"] = pending; return try Backup.validate(doc)
    }
}
