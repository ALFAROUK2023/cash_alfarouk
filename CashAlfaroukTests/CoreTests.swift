import XCTest
@testable import CashAlfarouk

final class CoreTests: XCTestCase {
    func row(_ kind: String = "expense", amount: String = "100", currency: String = "YER", id: String = UUID().uuidString) -> Object {
        ["id":id,"kind":kind,"amount":amount,"currency":currency,"time":1_798_761_600_000 as Int64,"description":"ط¨ظ‚ط§ظ„ط© ط§ظ„ط®ظٹط±","fee":"0"]
    }
    func testMoneyAndTransferAccounting() throws {
        XCTAssertThrowsError(try Money.parse("1e5")); XCTAssertThrowsError(try Money.parse("0.0000001"))
        XCTAssertEqual(try Money.parse("0.1") + Money.parse("0.2"),Decimal(string:"0.3"))
        var raw = row("cash"); raw["fee"] = "5"
        let movement = Movement(raw:raw)
        XCTAssertEqual(movement.delta("wallet"),-100); XCTAssertEqual(movement.delta("cash"),95); XCTAssertEqual(movement.expense,5)
        raw = row("transfer"); XCTAssertEqual(Movement(raw:raw).expense,0)
        raw["transferExpense"] = true; XCTAssertEqual(Movement(raw:raw).expense,100)
        raw["nutrition"] = true; XCTAssertEqual(Movement(raw:raw).expense,100)
    }
    func testBackupValidationAndConflictIsAtomic() throws {
        var a = CashStore.empty, b = CashStore.empty
        a["transactions"] = [row(id:"same")]; b["transactions"] = [row(amount:"200",id:"same")]
        XCTAssertThrowsError(try Backup.merge(a,b))
        b["transactions"] = [row(id:"same"),row(currency:"USD",id:"other")]
        let merged = try Backup.merge(a,b); XCTAssertEqual(merged.objects("transactions").count,2)
        var invalid = row(); invalid["fromAccount"] = "missing"; a["transactions"] = [invalid]
        XCTAssertThrowsError(try Backup.validate(a))
    }
    func testMergeCarriesOpeningBalancesAndBudgets() throws {
        var backup = CashStore.empty, accounts = Ledger.accounts
        accounts[1]["opening"] = "1200"; accounts[1]["basis"] = "manual"; backup["accounts"] = accounts
        backup["budgets"] = ["YER":"5000","SAR":"100","USD":"10"]
        let merged = try Backup.merge(CashStore.empty,backup)
        XCTAssertEqual(merged.objects("accounts")[1].string("opening"),"1200")
        XCTAssertEqual(merged.object("budgets").string("YER"),"5000")
    }
    func testStatementXLSXParsingAndFormulaRejection() throws {
        let headers = ["مدين","دائن","العملة","التاريخ","العملية","الرصيد","الرقم المرجعي","البيان"]
        let matrix = [[""],["رقم الحساب: 771234567 | الفترة: 01/12/2026 - 10/12/2026"],headers,["100","0","ريال يمني","05/12/2026 (14:30)","دفع مشتريات","900","111","الى توفير ماركت"]]
        func workbook(formula: Bool) -> Data {
            let rows = matrix.enumerated().map { index,values in
                "<row r=\"\(index+1)\">" + values.enumerated().map { column,value in
                    "<c r=\"\(String(UnicodeScalar(65+column)!))\(index+1)\" t=\"inlineStr\">" + (formula && index == 3 && column == 0 ? "<f>1+1</f>":"") + "<is><t>\(Reports.escape(value))</t></is></c>"
                }.joined() + "</row>"
            }.joined()
            return ZIPArchive.store(["xl/worksheets/sheet1.xml":Data("<worksheet><sheetData>\(rows)</sheetData></worksheet>".utf8)])
        }
        let preview = try Statement.read(workbook(formula:false))
        XCTAssertEqual(preview.account,"771234567"); XCTAssertEqual(preview.rows.count,1)
        XCTAssertEqual(preview.rows[0].string("category"),"بقالة")
        XCTAssertEqual(preview.rows[0].string("merchant"),"توفير ماركت")
        XCTAssertEqual(preview.rows[0].string("statementRef"),"771234567:111")
        XCTAssertEqual(preview.rows[0].string("fingerprint"),"jaib-xls:771234567:111")
        XCTAssertThrowsError(try Statement.read(workbook(formula:true)))
    }
    func testClassifierMatchesAndroidConflictPolicy() {
        XCTAssertEqual(Categories.classify("خصم سداد خدمة جامعة العلوم والتكنولوجيا"),"الجامعة")
        XCTAssertEqual(Categories.classify("توفير ماركت"),"بقالة")
        XCTAssertEqual(Categories.classify("بترول ملابس"),"أخرى")
        XCTAssertEqual(Categories.classify("شحن رصيد"),"أخرى")
    }
    func testZIPAndExcelExport() throws {
        let files = ["a.txt":Data("ط§ظ„ط¹ط±ط¨ظٹط©".utf8),"xl/test.xml":Data("<test/>".utf8)]
        XCTAssertEqual(try ZIPArchive.read(ZIPArchive.store(files)),files)
        let workbook = try Reports.excel([Movement(raw:row())]), parts = try ZIPArchive.read(workbook)
        XCTAssertNotNil(parts["xl/workbook.xml"])
        XCTAssertTrue(String(decoding:parts["xl/worksheets/sheet1.xml"]!,as:UTF8.self).contains("ط¨ظ‚ط§ظ„ط© ط§ظ„ط®ظٹط±"))
        XCTAssertThrowsError(try SheetXML.parse(Data("<!DOCTYPE x [<!ENTITY x 'bad'>]><x/>".utf8)))
    }
    func testAndroidCompatibleKnownVector() throws {
        let envelope: Object = ["app": "alfarouk_cash", "format": "encrypted", "version": 1, "cipher": "AES-256-GCM", "salt": "AAECAwQFBgcICQoLDA0ODw==", "iv": "AAECAwQFBgcICQoL", "body": "yBbQZuhY9/lvlZUd34ASEvygkkG8LMGxfV2klMmbN8zEzeD1LIF3ZmGbvT7IpoIHhauK", "iterations": 210000]
        XCTAssertEqual(try BackupCrypto.open(envelope,password:"example-password"),Data("{\"app\":\"alfarouk_cash\",\"version\":6}".utf8))
    }
    func testEncryptionRoundTripAndAuthentication() throws {
        let plain = Data("ط¨ظٹط§ظ†ط§طھ ط®ط§طµط©".utf8), sealed = try BackupCrypto.seal(plain,password:"example-password")
        let envelope = try JSONSerialization.jsonObject(with:sealed) as! Object
        XCTAssertEqual(try BackupCrypto.open(envelope,password:"example-password"),plain)
        XCTAssertThrowsError(try BackupCrypto.open(envelope,password:"wrong-password"))
    }
    func testRepeatedStatementAndManualCategorySurvive() throws {
        var original = row(id:"statement-id"); original["statementRef"] = "111"; original["statementAccount"] = "771234567"; original["balance"] = "900"; original["fingerprint"] = "statement:771234567:YER:111"
        let preview = StatementPreview(account:"771234567",rows:[original],excluded:[:],first:nil,last:nil)
        let first = try Reconcile.preview(CashStore.empty,statement:preview)
        XCTAssertEqual(first.added,1)
        var doc = first.document, rows = doc.objects("transactions"); rows[0]["category"] = "ط¨طھط±ظˆظ„"; rows[0]["categorySource"] = "manual"; doc["transactions"] = rows
        let again = try Reconcile.preview(doc,statement:preview)
        XCTAssertEqual(again.added,0); XCTAssertEqual(again.matched,1); XCTAssertEqual(again.document.objects("transactions")[0].string("category"),"ط¨طھط±ظˆظ„")
    }
    @MainActor func testPersistentStoreAndUndo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:directory) }
        let store = CashStore(directory:directory)
        var doc = CashStore.empty; doc["transactions"] = [row()]; try store.commit(doc)
        XCTAssertEqual(CashStore(directory:directory).allRows.count,1)
        try store.revert(); XCTAssertTrue(store.allRows.isEmpty)
    }
    func testWalletTextParserAndLedgerQuery() throws {
        let parsed = try WalletTextParser.parse(body: "خصم ٢٥٠٠ ريال يمني لدى توفير ماركت رص: 15000 رقم العملية: 987654")
        XCTAssertEqual(parsed.string("kind"), "expense")
        XCTAssertEqual(parsed.string("currency"), "YER")
        XCTAssertEqual(parsed.string("amount"), "2500")
        XCTAssertEqual(parsed.string("balance"), "15000")
        XCTAssertEqual(parsed.string("statementRef"), "987654")
        XCTAssertEqual(parsed.string("category"), "بقالة")
        XCTAssertThrowsError(try WalletTextParser.parse(body: "كود التأكيد 123456"))

        let now = Date()
        let tx = Movement(raw: parsed)
        let res = try LedgerQuery.run("كم صرفت في البقالة هذا الشهر", selectedCurrency: "YER", rows: [tx], now: now)
        XCTAssertEqual(res.rows.count, 1)
        XCTAssertEqual(res.total, Decimal(2500))
        XCTAssertThrowsError(try LedgerQuery.run("كم سأصرف غدا", selectedCurrency: "YER", rows: [tx], now: now))

        let entities = EntityAnalytics.summarize([tx])
        XCTAssertEqual(entities.count, 1)
        XCTAssertEqual(entities[0].spent, Decimal(2500))

        let weekly = WeeklyComparison.build(allRows: [tx], offset: 0, now: now)
        XCTAssertEqual(weekly.currentTotal, Decimal(2500))
    }
}
