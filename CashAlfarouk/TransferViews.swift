import SwiftUI
import UniformTypeIdentifiers

struct ShareItem: Identifiable { let id = UUID(); let url: URL }
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context:Context) -> UIActivityViewController { UIActivityViewController(activityItems:[url],applicationActivities:nil) }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}
struct TransferView: View {
    @EnvironmentObject var store: CashStore
    var initialURL: URL? = nil
    @State private var picking = false
    @State private var backupMode = false
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var encrypted = true
    @State private var lockedEnvelope: Object?
    @State private var preview: Object?
    @State private var statement: StatementPreview?
    @State private var reconciliation: Reconciliation?
    @State private var baseRevision = UUID()
    @State private var replace = false
    @State private var error: String?
    @State private var notice: String?
    @State private var share: ShareItem?
    @State private var working = false
    var body: some View { Form {
        Section("استيراد السجل") {
            Button("استيراد كشف جيب · PDF / Excel") { backupMode = false; picking = true }
            Button("استرجاع نسخة alfarouk_cash · JSON") { backupMode = true; picking = true }
            NavigationLink("لصق وتحليل رسالة أو إشعار جيب") { PasteJaibMessageView() }
            Text("يدعم كشف جيب PDF النصي الأصلي وملفات XLS وXLSX. تُقرأ الخلايا والرصيد قبل المعاينة، ولا تُحفظ أي عملية حتى تؤكد. ملفات الصور تحتاج كشفًا نصيًا بدل تخمين المبالغ.").font(.caption).foregroundStyle(.secondary)
        }
        if lockedEnvelope != nil { Section("نسخة محمية") { SecureField("كلمة مرور النسخة",text:$password); Button("فتح المعاينة") { openEncrypted() } } }
        if let preview { Section("معاينة النسخة") {
            LabeledContent("عمليات الملف",value:String(preview.objects("transactions").count))
            LabeledContent("العملات",value:Set(preview.objects("transactions").map { $0.string("currency","YER") }).sorted().joined(separator:"، "))
            LabeledContent("الديون",value:String(preview.object("planning").objects("debts").count)); LabeledContent("الأهداف",value:String(preview.object("planning").objects("goals").count))
            Toggle("استبدال السجل الحالي بالكامل",isOn:$replace)
            Text(replace ? "سيحل الملف محل السجل الحالي. تُحفظ نقطة تراجع محلية.":"الدمج يحفظ التنظيم المحلي ويتوقف عند تعارض الحقائق المالية.").font(.caption)
            Button("تأكيد الاسترجاع",role:replace ? .destructive:nil) { do { guard baseRevision == store.revision else { throw CashError.invalid("تغير السجل؛ أعد فتح الملف") }; try store.restore(preview,replace:replace); clearPreview(); notice = "تم استرجاع السجل" } catch { self.error = error.localizedDescription } }
        } }
        if let statement, let reconciliation { Section("معاينة كشف جيب") {
            LabeledContent("حساب جيب",value:statement.account)
            LabeledContent("جديدة",value:String(reconciliation.added)); LabeledContent("موجودة مسبقًا / مطابقة",value:String(reconciliation.matched)); LabeledContent("تحتاج مراجعة",value:String(reconciliation.deferred))
            LabeledContent("مستبعدة",value:String(statement.excluded.values.reduce(0,+)))
            if let first = statement.first, let last = statement.last { Text(CashDate.label(first)+" — "+CashDate.label(last)).font(.caption) }
            ForEach(statement.excluded.keys.sorted(),id:\.self) { reason in Text("مستبعدة: \(statement.excluded[reason]!) · \(reason)").font(.caption).foregroundStyle(.orange) }
            Button("تأكيد استيراد الكشف") { do { guard baseRevision == store.revision else { throw CashError.invalid("تغير السجل؛ أعد معاينة الكشف") }; try store.commit(reconciliation.document); clearPreview(); notice = "تم استيراد الكشف"; Task { await store.checkBudgets() } } catch { self.error = error.localizedDescription } }
        } }
        Section("إنشاء نسخة احتياطية") {
            Toggle("تشفير النسخة بكلمة مرور",isOn:$encrypted)
            if encrypted { SecureField("ثمانية أحرف على الأقل",text:$password); SecureField("تأكيد كلمة المرور",text:$confirmPassword) }
            Button("تجهيز النسخة وحفظها أو مشاركتها") { export() }
            Text("تشمل السجل والعملات والحسابات والقواعد والميزانيات والتغذية والديون والأهداف. كلمة المرور لا تُحفظ. اختر «حفظ في الملفات» من نافذة المشاركة.").font(.caption)
        }
        if working { ProgressView("جارٍ فحص الملف…") }
        if let notice { Section { Text(notice).foregroundStyle(Palette.green) } }
        if let error { Section { Text(error).foregroundStyle(.red) } }
    }.navigationTitle("النسخ والاستيراد").disabled(working)
        .fileImporter(isPresented:$picking,allowedContentTypes:[.data],allowsMultipleSelection:false) { result in do { if let url = try result.get().first { read(url) } } catch { self.error = error.localizedDescription } }
        .sheet(item:$share) { ShareSheet(url:$0.url) }
        .task { if let initialURL { read(initialURL) } }
    }
    func clearPreview() { preview = nil; statement = nil; reconciliation = nil; lockedEnvelope = nil; password = ""; confirmPassword = "" }
    func read(_ url: URL) {
        error = nil; notice = nil; clearPreview(); working = true
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() }; working = false }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
            guard ((attributes[.size] as? NSNumber)?.intValue ?? 0) <= 10_000_000 else { throw CashError.invalid("الملف أكبر من 10 ميغابايت") }
            let data = try Data(contentsOf:url,options:.mappedIfSafe); guard data.count <= 10_000_000 else { throw CashError.invalid("الملف أكبر من الحد") }
            baseRevision = store.revision
            if let object = try? JSONSerialization.jsonObject(with:data) as? Object {
                if object.string("format") == "encrypted" { lockedEnvelope = object }
                else { preview = try Backup.validate(object) }
            } else { guard !store.document.flag("demo") else { throw CashError.invalid("ارجع لسجلك الحقيقي لاستيراد كشف جيب") }; let document = try Statement.read(data); reconciliation = try Reconcile.preview(store.document,statement:document); statement = document }
        } catch { self.error = error.localizedDescription }
    }
    func openEncrypted() {
        guard let lockedEnvelope else { return }
        do { let data = try BackupCrypto.open(lockedEnvelope,password:password); preview = try Backup.validate(JSONSerialization.jsonObject(with:data) as? Object ?? [:]); self.lockedEnvelope = nil; password = ""; baseRevision = store.revision }
        catch { self.error = "كلمة المرور غير صحيحة أو النسخة تالفة" }
    }
    func export() {
        do {
            guard !encrypted || password == confirmPassword else { throw CashError.invalid("كلمتا المرور غير متطابقتين") }
            var doc = store.document; doc["createdAt"] = Int64(Date().timeIntervalSince1970*1000)
            let plain = try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys])
            let data = encrypted ? try BackupCrypto.seal(plain,password:password):plain
            let url = try ExportFile.write(data,name:"alfarouk_cash_\(Int(Date().timeIntervalSince1970)).json")
            store.lastBackup = CashDate.label(Date()); password = ""; confirmPassword = ""; share = ShareItem(url:url)
        } catch { self.error = error.localizedDescription }
    }
}
enum ExportFile {
    static func write(_ bytes: Data, name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(name); try bytes.write(to:file,options:[.atomic,.completeFileProtection]); return file
    }
}
struct ReportView: View {
    @EnvironmentObject var store: CashStore
    @State private var month = CashDate.month(Date())
    @State private var format = "PDF"
    @State private var error: String?
    @State private var share: ShareItem?
    var body: some View { Form {
        CurrencyPicker(); TextField("yyyy-MM",text:$month).environment(\.layoutDirection,.leftToRight)
        Picker("الصيغة",selection:$format) { Text("PDF · عربي وجاهز للطباعة").tag("PDF"); Text("HTML · للعرض والطباعة").tag("HTML"); Text("Excel · XLSX").tag("Excel"); Text("CSV").tag("CSV") }
        Text("يحتوي التقرير أسماء الجهات والمبالغ والفئات والتغذية بالعملة المختارة فقط.").font(.caption)
        Button("تجهيز التقرير") { do {
            guard month.range(of:#"^[0-9]{4}-(0[1-9]|1[0-2])$"#,options:.regularExpression) != nil, month <= CashDate.month(Date()) else { throw CashError.invalid("اختر شهرًا صالحًا حاليًا أو سابقًا") }
            let rows = store.rows.filter { CashDate.month($0.date) == month }, bytes: Data, ext: String
            if format == "PDF" { bytes = PDFReport.create(rows,month:month,currency:store.currency); ext = "pdf" }
            else if format == "HTML" { bytes = Reports.html(rows,month:month,currency:store.currency); ext = "html" }
            else if format == "Excel" { bytes = try Reports.excel(rows); ext = "xlsx" }
            else { bytes = Reports.csv(rows); ext = "csv" }
            share = ShareItem(url:try ExportFile.write(bytes,name:"alfarouk-report-\(month)-\(store.currency).\(ext)"))
        } catch { self.error = error.localizedDescription } }
        if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle("تقرير الشهر").sheet(item:$share) { ShareSheet(url:$0.url) } }
}
struct PasteJaibMessageView: View {
    @EnvironmentObject var store: CashStore
    @State private var rawText = ""
    @State private var parsed: Object?
    @State private var error: String?
    @State private var notice: String?
    var body: some View {
        Form {
            Section("نص إشعار أو رسالة جيب") {
                TextEditor(text: $rawText).frame(minHeight: 110)
                HStack {
                    Button("لصق من الحافظة") {
                        if let clip = UIPasteboard.general.string { rawText = clip }
                    }
                    Spacer()
                    Button("تحليل النص") { analyze() }.buttonStyle(.borderedProminent)
                }
                Text("يُحلل النص محليًا فقط (مثل: خصم 2500 ريال يمني لدى توفير ماركت رص: 15000 رقم العملية: 12345).").font(.caption).foregroundStyle(.secondary)
            }
            if let parsed {
                let tx = Movement(raw: parsed)
                Section("معاينة العملية المستخرجة") {
                    LabeledContent("النوع", value: tx.label)
                    LabeledContent("المبلغ", value: Money.display(tx.amount, tx.currency))
                    LabeledContent("التصنيف", value: tx.category)
                    if !parsed.string("merchant").isEmpty { LabeledContent("الجهة", value: parsed.string("merchant")) }
                    if !parsed.string("balance").isEmpty { LabeledContent("الرصيد", value: parsed.string("balance")) }
                    if !parsed.string("sourceOperationRef").isEmpty { LabeledContent("مرجع الإشعار", value: parsed.string("sourceOperationRef")) }
                    let status = (try? store.textImportStatus(parsed)) ?? "review"
                    Text(status == "existing" ? "0 جديدة · 1 موجودة مسبقًا · 0 مستبعدة" : status == "new" ? "1 جديدة · 0 موجودة مسبقًا · 0 مستبعدة" : "0 جديدة · 1 تحتاج مراجعة").font(.headline)
                    Button("تأكيد إضافة العملية للسجل") {
                        do {
                            let added = try store.importParsedText(parsed)
                            self.parsed = nil; rawText = ""; error = nil
                            notice = added ? "1 جديدة · 0 موجودة مسبقًا · 0 مستبعدة" : "0 جديدة · 1 موجودة مسبقًا · 0 مستبعدة — لم تتكرر العملية"
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
            if let notice { Section { Text(notice).foregroundStyle(Palette.green) } }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("تحليل رسالة جيب")
    }
    private func analyze() {
        notice = nil; error = nil
        do { parsed = try WalletTextParser.parse(body: rawText) }
        catch { parsed = nil; self.error = error.localizedDescription }
    }
}
