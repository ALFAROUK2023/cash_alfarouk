import XCTest
import PDFKit
import SwiftUI
@testable import CashAlfarouk

final class CoreTests: XCTestCase {
    func testPDFGridAlignmentRejectsUnreadableTextAndHandlesInvertedRaster() throws {
        let direct: [CGFloat] = [0.10,0.20,0.30]
        let expected: [CGFloat] = [0.70,0.80,0.90]
        let rows = try PDFStatement.alignedRows(direct) { boundaries in boundaries[0] > 0.5 ? 6:0 }
        for (actual,wanted) in zip(rows,expected) { XCTAssertEqual(actual,wanted,accuracy:0.00001) }
        XCTAssertThrowsError(try PDFStatement.alignedRows(direct) { _ in 0 })
        let rect = PDFStatement.cellRect(box:CGRect(x:0,y:0,width:600,height:800),left:0.2,right:0.4,top:0.1,bottom:0.2)
        XCTAssertEqual(rect.minY,641,accuracy:0.001)
        XCTAssertEqual(rect.height,78,accuracy:0.001)
    }
    func testPDFDateWhitespaceAndHyphenNormalization() {
        let text = PDFStatement.normalized("01 – 12 – 2026 (10 : 00)")
        XCTAssertEqual(PDFStatement.matches(#"[0-9]{2}-[0-9]{2}-[0-9]{4}"#,text),["01-12-2026"])
        XCTAssertEqual(PDFStatement.matches(#"[0-9]{2}:[0-9]{2}"#,text),["10:00"])
    }
    @MainActor func testClippedMultipageJaibPDFAndRepeatedImport() throws {
        let bytes = fixturePDF()
        let pdf = try XCTUnwrap(PDFDocument(data:bytes))
        XCTAssertEqual(pdf.pageCount,3)
        let statement = try diagnosedStatement(bytes)
        XCTAssertEqual(statement.rows.count,18)
        XCTAssertEqual(Set(statement.rows.map { $0.string("statementRef") }).count,18)
        XCTAssertEqual(statement.rows.first?.string("amount"),"10")
        XCTAssertEqual(statement.rows.last?.string("balance"),"820")
        let first = try Reconcile.preview(CashStore.empty,statement:statement)
        XCTAssertEqual(first.added,18)
        let second = try Reconcile.preview(first.document,statement:statement)
        XCTAssertEqual(second.added,0); XCTAssertEqual(second.matched,18)
        XCTAssertEqual(second.document.objects("transactions").count,18)
    }
    @MainActor private func diagnosedStatement(_ data: Data) throws -> StatementPreview {
        do { return try Statement.read(data) }
        catch {
            let attachment = XCTAttachment(data:data,uniformTypeIdentifier:"com.adobe.pdf")
            attachment.name = "synthetic-clipped-jaib-fixture"; attachment.lifetime = .keepAlways; add(attachment)
            if let page = PDFDocument(data:data)?.page(at:0) {
                print("Synthetic PDF text:",PDFStatement.normalized(page.string ?? ""))
                if let grid = try? PDFStatement.lines(page) {
                    print("Synthetic PDF grid:",grid.x,grid.y)
                    for (top,bottom) in zip(grid.y,grid.y.dropFirst()) {
                        let rect = PDFStatement.cellRect(box:page.bounds(for:.mediaBox),left:grid.x[3],right:grid.x[4],top:top,bottom:bottom)
                        print("Synthetic date cell:",PDFStatement.normalized(page.selection(for:rect)?.string ?? ""))
                    }
                }
            }
            throw error
        }
    }
    @MainActor func testTextDuplicatesAndCrossSourceReconciliation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store = CashStore(directory:folder)
        let text = "خصم 10 ريال يمني لدى متجر تجريبي رص: 990 رقم العملية: 123456789"
        let parsed = try WalletTextParser.parse(body:text)
        XCTAssertTrue(try store.importParsedText(parsed))
        XCTAssertFalse(try store.importParsedText(WalletTextParser.parse(body:text,now:Date().addingTimeInterval(86400))))
        XCTAssertEqual(store.allRows.count,1)
        let statement = try Statement.read(fixturePDF())
        let reconciled = try Reconcile.preview(store.document,statement:statement)
        XCTAssertEqual(reconciled.added,17); XCTAssertEqual(reconciled.matched,1)
        XCTAssertEqual(reconciled.document.objects("transactions").count,18)
        try store.commit(reconciled.document)
        XCTAssertFalse(try store.importParsedText(parsed))
    }
    @MainActor func testOrganizationUndoPreservesNewRowsAndKeepFields() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store = CashStore(directory:folder)
        var initial = row(id:"first"); initial["category"] = "بقالة"; initial["nutrition"] = true
        var doc = CashStore.empty; doc["transactions"] = [initial]; try store.commit(doc)
        try store.organize(["first"],category:"بترول",account:nil,nutrition:nil)
        XCTAssertTrue(store.allRows[0].nutrition)
        var next = store.document; next["transactions"] = next.objects("transactions") + [row(id:"arrived-later")]; try store.commit(next)
        try store.undoOrganization()
        XCTAssertEqual(store.allRows.count,2)
        XCTAssertEqual(store.allRows.first { $0.id == "first" }?.category,"بقالة")
        XCTAssertTrue(store.allRows.first { $0.id == "first" }!.nutrition)
    }
    @MainActor func testPDFReportHasReadableTextAndPagination() throws {
        let rows = (0..<25).map { Movement(raw:row(id:"r-\($0)")) }
        let report = PDFReport.create(rows,month:"2026-12",currency:"YER")
        let pdf = try XCTUnwrap(PDFDocument(data:report))
        XCTAssertEqual(pdf.pageCount,3)
        XCTAssertTrue(pdf.page(at:0)?.string?.contains("2026-12") == true)
        XCTAssertGreaterThan(pdf.page(at:2)?.numberOfCharacters ?? 0,20)
        let attachment = XCTAttachment(data:report,uniformTypeIdentifier:"com.adobe.pdf")
        attachment.name = "Arabic-monthly-report"; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor func testRoyalScreenPreviews() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store = CashStore(directory:folder)
        var doc = CashStore.empty; doc["demo"] = true
        doc["transactions"] = (0..<12).map { index -> Object in
            var raw = row(amount:String(100+index*10),id:"preview-\(index)"); raw["category"] = Categories.all[index % Categories.all.count]; raw["time"] = Int64(Date().addingTimeInterval(Double(-index)*3600).timeIntervalSince1970*1000); raw["merchant"] = "جهة تجريبية"; raw["nutrition"] = index % 3 == 0; raw["balance"] = String(10000-index*100); return raw
        }; doc["budgets"] = ["YER":"5000","SAR":"0","USD":"0"]; try store.commit(doc)
        for style in [UIUserInterfaceStyle.dark,.light] {
            for tab in 0..<5 {
                let host = UIHostingController(rootView:RoyalRootView(initialTab:tab).environmentObject(store).environment(\.layoutDirection,.rightToLeft).environment(\.locale,Locale(identifier:"ar")))
                let window = UIWindow(frame:CGRect(x:0,y:0,width:390,height:844))
                if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene { window.windowScene = scene }
                window.overrideUserInterfaceStyle = style; window.rootViewController = host; window.makeKeyAndVisible()
                host.view.frame = window.bounds; host.view.setNeedsLayout(); host.view.layoutIfNeeded()
                RunLoop.main.run(until:Date().addingTimeInterval(0.3))
                let renderer = UIGraphicsImageRenderer(size:window.bounds.size)
                let image = renderer.image { _ in window.drawHierarchy(in:window.bounds,afterScreenUpdates:true) }
                let attachment = XCTAttachment(image:image); attachment.name = "royal-\(style == .dark ? "dark":"light")-\(tab)"; attachment.lifetime = .keepAlways; add(attachment)
                window.isHidden = true
            }
        }
    }
    /// Deliberately draws all 18 rows on every page, clipped to six visible rows.
    /// This reproduces Quartz's repeated hidden text without using private bank data.
    @MainActor private func fixturePDF() -> Data {
        UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:595,height:842)).pdfData { context in
            let xs: [CGFloat] = [30,140,230,300,450,500,550,590]
            for page in 0..<3 {
                context.beginPage()
                PDFReport.draw("رقم الحساب: 771234567",CGRect(x:30,y:25,width:550,height:30),size:13)
                let cg = context.cgContext
                cg.saveGState(); cg.clip(to:CGRect(x:29,y:119,width:562,height:422)); cg.translateBy(x:0,y:-CGFloat(page*420))
                for row in 0..<18 {
                    let y = CGFloat(120+row*70)
                    let cells = ["الى متجر تجريبي",String(100000000000+row),"دفع مشتريات",String(format:"%02d-12-2026 (10:00)",row+1)+"\n"+String(990-row*10),"ريال يمني","0","10"]
                    UIColor.black.setStroke(); cg.setLineWidth(1)
                    for col in 0..<7 {
                        let rect = CGRect(x:xs[col],y:y,width:xs[col+1]-xs[col],height:70)
                        cg.stroke(rect)
                        PDFReport.draw(cells[col],rect.insetBy(dx:4,dy:16),size:10)
                    }
                }
                cg.restoreGState()
                PDFReport.draw("صفحة \(page+1) من 3",CGRect(x:30,y:800,width:550,height:20),size:10)
            }
        }
    }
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
        XCTAssertEqual(parsed.string("sourceOperationRef"), "987654")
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
