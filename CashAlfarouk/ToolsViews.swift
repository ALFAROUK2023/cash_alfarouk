import SwiftUI
import UserNotifications

struct BudgetView: View {
    @EnvironmentObject var store: CashStore
    @State private var monthly = "0"
    @State private var limits: [String:String] = [:]
    @State private var message: String?
    var body: some View { Form {
        Section { CurrencyPicker() }
        Section("ميزانية الشهر") { TextField("السقف",text:$monthly).keyboardType(.decimalPad) }
        Section("سقوف الفئات") { ForEach(Categories.all,id:\.self) { category in HStack { Text(category); TextField("0",text:Binding(get:{ limits[category] ?? "0" },set:{ limits[category] = $0 })).keyboardType(.decimalPad).multilineTextAlignment(.trailing) } } }
        Section { Toggle("تنبيهات 80٪ و100٪",isOn:$store.budgetAlerts); Button("السماح بالتنبيهات") { Task { do { _ = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]); await store.checkBudgets() } catch { message = error.localizedDescription } } }; Button("حفظ الميزانيات") { do { try store.setBudgets(monthly:monthly,limits:limits); message = "تم الحفظ" } catch { message = error.localizedDescription } }; if let message { Text(message) } }
    }.navigationTitle("الميزانيات").onAppear(perform:load).onChange(of:store.currency) { _,_ in load() } }
    func load() { monthly = Money.raw(store.budget); limits = store.document.object("categoryBudgets").object(store.currency).mapValues { String(describing:$0) } }
}
struct PlanningView: View {
    @EnvironmentObject var store: CashStore
    @State private var section = "debts"
    @State private var showingForm = false
    @State private var selected: Object?
    @State private var error: String?
    @State private var deleting: Object?
    var items: [Object] { store.planning.objects(section).filter { $0.string("currency","YER") == store.currency } }
    var body: some View { List {
        CurrencyPicker(); Picker("النوع",selection:$section) { Text("الديون").tag("debts"); Text("الأهداف").tag("goals") }.pickerStyle(.segmented)
        Text("سجل تخطيط مستقل؛ لا يضيف عمليات مالية إلى المحفظة ولا يغير أرصدتها.").font(.caption).foregroundStyle(.secondary)
        ForEach(items,id:\.stringID) { item in VStack(alignment:.leading,spacing:10) {
            Text(section == "debts" ? item.string("person"):item.string("name")).font(.headline)
            if section == "debts" { Text(item.string("direction") == "receivable" ? "لي عنده":"عليّ له").foregroundStyle(.secondary); MoneyText(value:Money.value(item.string("amount"))-Money.value(item.string("paid","0"))); Text("المسدد: " + Money.display(Money.value(item.string("paid","0")),store.currency)).font(.caption) }
            else { let saved = Money.value(item.string("saved","0")), target = Money.value(item.string("target")); MoneyText(value:saved); Text("الهدف: " + Money.display(target,store.currency)).font(.caption); ProgressView(value:target > 0 ? NSDecimalNumber(decimal:min(1,saved/target)).doubleValue:0) }
            HStack { Button(section == "debts" ? "تسجيل سداد":"تحديث الادخار") { selected = item; showingForm = true }; Spacer(); Button(role:.destructive) { deleting = item } label: { Image(systemName:"trash") } }.buttonStyle(.borderless)
        }.padding(.vertical,8) }
        Button(section == "debts" ? "إضافة دين":"إضافة هدف") { selected = nil; showingForm = true }
        if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle("الديون والأهداف")
        .sheet(isPresented:$showingForm) { NavigationStack { PlanningForm(field:section,item:selected) }.environmentObject(store) }
        .confirmationDialog("حذف سجل التخطيط؟",isPresented:Binding(get:{ deleting != nil },set:{ if !$0 { deleting = nil } })) { Button("حذف",role:.destructive) { do { var p = store.planning; p[section] = p.objects(section).filter { $0.string("id") != deleting?.string("id") }; try store.updatePlanning(p); deleting = nil } catch { self.error = error.localizedDescription } } }
    }
}
struct PlanningForm: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) private var dismiss
    let field: String, item: Object?
    @State private var name = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var direction = "receivable"
    @State private var withdraw = false
    @State private var error: String?
    var body: some View { Form {
        if item == nil { TextField(field == "debts" ? "الشخص":"اسم الهدف",text:$name); if field == "debts" { Picker("الاتجاه",selection:$direction) { Text("لي عنده").tag("receivable"); Text("عليّ له").tag("payable") }; TextField("ملاحظة",text:$note) } }
        TextField(item == nil ? "المبلغ":"المبلغ الإضافي",text:$amount).keyboardType(.decimalPad)
        if item != nil && field == "goals" { Toggle("سحب من تقدم الهدف",isOn:$withdraw) }
        if let error { Text(error).foregroundStyle(.red) }
        Button("حفظ") { do {
            let n = try Money.parse(amount); guard n > 0 else { throw CashError.invalid("أدخل مبلغًا موجبًا") }
            var p = store.planning, items = p.objects(field)
            if var item, let index = items.firstIndex(where:{ $0.string("id") == item.string("id") }) {
                if field == "debts" { let paid = Money.value(item.string("paid","0"))+n; guard paid <= Money.value(item.string("amount")) else { throw CashError.invalid("السداد أكبر من المتبقي") }; item["paid"] = Money.raw(paid) }
                else { let saved = Money.value(item.string("saved","0")) + (withdraw ? -n:n); guard saved >= 0 else { throw CashError.invalid("السحب أكبر من المدخر") }; item["saved"] = Money.raw(saved) }
                items[index] = item
            } else {
                guard !name.trimmingCharacters(in:.whitespaces).isEmpty, name.count <= 120 else { throw CashError.invalid("أدخل اسمًا حتى 120 حرفًا") }
                var row: Object = ["id":UUID().uuidString, "currency":store.currency, "createdAt":Int64(Date().timeIntervalSince1970*1000)]
                if field == "debts" { row.merge(["person":name,"direction":direction,"amount":Money.raw(n),"paid":"0","note":String(note.prefix(300))]) { _,new in new } }
                else { row.merge(["name":name,"target":Money.raw(n),"saved":"0"]) { _,new in new } }; items.append(row)
            }
            p[field] = items; try store.updatePlanning(p); dismiss()
        } catch { self.error = error.localizedDescription } }
    }.navigationTitle(field == "debts" ? "تنظيم الدين":"تنظيم الهدف").toolbar { Button("إغلاق") { dismiss() } } }
}
struct RulesView: View {
    @EnvironmentObject var store: CashStore
    @State private var error: String?
    @State private var editing: Object?
    @State private var showingEditor = false
    var body: some View { List {
        Text("الأولوية للتصنيف اليدوي، ثم ذاكرة المتاجر، ثم الكلمات العامة.").font(.caption)
        Button("تحديث التصنيف التلقائي للسجل") { do { try store.refreshClassification() } catch { self.error = error.localizedDescription } }
        ForEach(store.rules,id:\.stringID) { rule in VStack(alignment:.leading) {
            Button { editing = rule; showingEditor = true } label: { VStack(alignment:.leading) { Text(rule.string("keyword")).font(.headline); Text(rule.string("category")).foregroundStyle(.secondary) } }.buttonStyle(.plain)
            Toggle("مفعّلة",isOn:Binding(get:{ rule["enabled"] as? Bool != false },set:{ enabled in change(rule,enabled:enabled) }))
        } }.onDelete { indices in do { var rules = store.rules; for index in indices.sorted(by:>) { rules.remove(at:index) }; try store.updateRules(rules) } catch { self.error = error.localizedDescription } }
        if store.rules.isEmpty { Text("تُحفظ ذاكرة المتجر عند تعديل تصنيف عملية لها هوية متجر واضحة.").foregroundStyle(.secondary) }
        Button("إضافة قاعدة كلمات") { editing = nil; showingEditor = true }
        if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle("قواعد التصنيف").sheet(isPresented:$showingEditor) { NavigationStack { RuleEditor(original:editing) }.environmentObject(store) } }
    func change(_ rule: Object, enabled: Bool) { do { var rules = store.rules; if let index = rules.firstIndex(where:{ $0.string("id") == rule.string("id") }) { rules[index]["enabled"] = enabled }; try store.updateRules(rules) } catch { self.error = error.localizedDescription } }
}
struct RuleEditor: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) private var dismiss
    let original: Object?
    @State private var keyword = ""
    @State private var category = "أخرى"
    @State private var transferExpense = false
    @State private var error: String?
    var body: some View { Form {
        TextField("كلمة أو اسم متجر محدد",text:$keyword).disabled(original?.string("matchType") == "merchant")
        Picker("التصنيف",selection:$category) { ForEach(Categories.all,id:\.self) { Text($0) } }
        Toggle("تصنيف حوالات هذه الجهة كمصروف",isOn:$transferExpense)
        Text("لا تغيّر القاعدة العمليات التي نُظمت يدويًا. تُستخدم للمطابقة المستقبلية.").font(.caption)
        if let error { Text(error).foregroundStyle(.red) }
        Button("حفظ القاعدة") { do {
            let key = Categories.normalize(keyword)
            guard key.filter({ $0.isLetter }).count >= 3, key.count <= 100, !["خصم","اضيف","تحويل","مشتريات","جيب","رصيد","الى","سداد","حصالة"].contains(key) else { throw CashError.invalid("اكتب اسم متجر أو كلمات محددة من ثلاثة أحرف على الأقل") }
            var rules = store.rules
            if rules.contains(where:{ Categories.normalize($0.string("keyword")) == key && $0.string("id") != original?.string("id") }) { throw CashError.invalid("توجد قاعدة لهذه الكلمات") }
            var rule = original ?? ["id":UUID().uuidString,"enabled":true,"matchType":"keyword"]
            rule["keyword"] = keyword; rule["category"] = category; rule["transferExpense"] = transferExpense
            if let index = rules.firstIndex(where:{ $0.string("id") == rule.string("id") }) { rules[index] = rule } else { rules.append(rule) }
            try store.updateRules(rules); dismiss()
        } catch { self.error = error.localizedDescription } }
    }.navigationTitle("قاعدة التصنيف").toolbar { Button("إغلاق") { dismiss() } }.onAppear { if let original { keyword = original.string("keyword"); category = original.string("category"); transferExpense = original.flag("transferExpense") } } }
}
struct IntegrityView: View {
    @EnvironmentObject var store: CashStore
    var body: some View { List {
        Section("حالة السجل") { LabeledContent("العمليات",value:String(store.allRows.count)); LabeledContent("الكشوف المستوردة",value:String(store.document.objects("statementJournal").count)); Text("تساوي الرصيد المحسوب ورصيد المصدر لا يثبت اكتمال جميع العمليات. استخدم كشف جيب لتغطية الفترات الناقصة.").font(.caption) }
        Section("عمليات مؤجلة") { ForEach(Array(store.document.objects("pendingStatements").enumerated()),id:\.offset) { _,row in NavigationLink { PendingView(row:row) } label: { VStack(alignment:.leading) { Text(row.string("description")); Text(row.string("pendingReason","تحتاج مطابقة")).font(.caption).foregroundStyle(.secondary) } } }; if store.document.objects("pendingStatements").isEmpty { Text("لا توجد عمليات مؤجلة") } }
        Section("سجل الاستيراد") { ForEach(Array(store.document.objects("statementJournal").enumerated()),id:\.offset) { _,row in VStack(alignment:.leading) { Text(CashDate.label(CashDate.date(row))); Text("جديدة: \(row.string("added","0")) · مطابقة: \(row.string("matched","0")) · مؤجلة: \(row.string("deferred","0"))").font(.caption) } } }
    }.navigationTitle("اكتمال السجل") }
}
struct PendingView: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) private var dismiss
    let row: Object
    @State private var selected = ""
    @State private var error: String?
    @State private var confirm = false
    var candidates: [Movement] {
        let ids = row["iosCandidates"] as? [String] ?? []
        return store.allRows.filter { ids.contains($0.id) || $0.raw.string("statementRef").isEmpty && Reconcile.signature($0,Movement(raw:row)) }
    }
    var body: some View { Form {
        Section("عملية الكشف") { Text(row.string("description")); Text(Money.display(Money.value(row.string("amount")),row.string("currency","YER"))); Text(CashDate.label(CashDate.date(row))) }
        Section("قرار المطابقة") {
            Picker("القرار",selection:$selected) { Text("اتركها مؤجلة").tag(""); Text("عملية جديدة مستقلة").tag("new"); ForEach(candidates) { item in Text(item.merchant+" · "+CashDate.label(item.date)).tag(item.id) } }
            Text("الربط يحفظ التصنيف والتنظيم المحلي. لا يُقبل ربط مبلغ أو رصيد مختلف.").font(.caption)
            Button("تطبيق القرار") { confirm = true }.disabled(selected.isEmpty)
        }
        if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle("مطابقة مؤجلة").confirmationDialog("تأكيد قرار المطابقة؟",isPresented:$confirm) { Button("تأكيد") { do { try store.commit(Reconcile.resolve(store.document,pendingID:row.string("id"),targetID:selected == "new" ? nil:selected)); dismiss() } catch { self.error = error.localizedDescription } } } }
}
struct SettingsView: View {
    @EnvironmentObject var store: CashStore
    @State private var message: String?
    @State private var disableLock = false
    @State private var confirmUndo = false
    var body: some View { Form {
        Section("المظهر والخصوصية") {
            Picker("المظهر",selection:$store.appearance) { Text("داكن").tag("dark"); Text("فاتح").tag("light"); Text("النظام").tag("system") }
            Picker("حجم الخط",selection:$store.textSize) { Text("صغير").tag("small"); Text("عادي").tag("normal"); Text("كبير").tag("large") }
            Toggle("إخفاء المبالغ",isOn:$store.hideBalance)
            Toggle("Face ID / رمز الجهاز",isOn:Binding(get:{ store.biometricLock },set:{ enabled in
                Task { if enabled { if !(await store.enableLock()) { message = "لم يتم تفعيل القفل" } } else { disableLock = true; await store.unlock(); if store.unlocked { store.biometricLock = false }; disableLock = false } }
            })).disabled(disableLock)
            Text("تُحجب معاينة التطبيق عند الانتقال إلى الخلفية. iOS لا يوفر منعًا عامًا لكل لقطات الشاشة.").font(.caption).foregroundStyle(.secondary)
        }
        Section("اتصال جيب") { Label("الاستيراد من الملفات",systemImage:"doc.badge.arrow.up"); Text("لا يتيح iOS قراءة إشعارات جيب أو SMS لتطبيق آخر. لا يوجد اتصال مباشر بنظام جيب.").font(.caption) }
        Section("الخطط والتصنيف") { NavigationLink("الميزانيات والتنبيهات") { BudgetView() }; NavigationLink("قواعد التصنيف") { RulesView() }; NavigationLink("الديون والأهداف") { PlanningView() }; NavigationLink("الأنماط المتكررة") { ScrollView { RecurringView(rows:store.rows).padding() }.navigationTitle("المتكرر") } }
        Section("النسخ والتقارير") { NavigationLink("الاستيراد والنسخ الاحتياطي") { TransferView() }; NavigationLink("تقرير الشهر") { ReportView() }; if store.canUndo { Button("التراجع عن آخر حفظ") { confirmUndo = true } }; LabeledContent("آخر نسخة جُهزت للمشاركة",value:store.lastBackup.isEmpty ? "لم تُجهز نسخة":store.lastBackup) }
        Section("فحص الجاهزية") { NavigationLink("اكتمال السجل") { IntegrityView() }; if !store.document.flag("demo") { NavigationLink("مساحة تجريبية معزولة") { DemoScreen() } }; LabeledContent("النسخة",value:"iOS 0.1.0"); Text("ملفات محلية محمية بحماية ملفات iOS. لا تُرسل بياناتك إلى خادم.").font(.caption) }
        if let message { Section { Text(message) } }
    }.navigationTitle("الإعدادات").confirmationDialog("التراجع يعيد حالة السجل قبل آخر حفظ. متابعة؟",isPresented:$confirmUndo) { Button("تراجع",role:.destructive) { do { try store.revert(); message = "تم التراجع" } catch { message = error.localizedDescription } } } }
}
