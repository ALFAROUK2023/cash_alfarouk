import SwiftUI

@main struct CashAlfaroukApp: App {
    @StateObject private var store = CashStore()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
                .environment(\.layoutDirection,.rightToLeft)
                .environment(\.locale,Locale(identifier:"ar"))
                .tint(Palette.green)
                .dynamicTypeSize(store.textSize == "large" ? .xxLarge:store.textSize == "small" ? .medium:.large)
                .preferredColorScheme(store.appearance == "system" ? nil : store.appearance == "light" ? .light:.dark)
        }
    }
}
enum Palette {
    static let green = Color(red:0.22,green:0.62,blue:0.44)
    static let hero = Color(red:0.063,green:0.122,blue:0.106)
    static let lime = Color(red:0.77,green:0.88,blue:0.52)
}
struct CashCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { VStack(alignment:.leading,spacing:14) { content }.frame(maxWidth:.infinity,alignment:.leading).padding(20).background(.background,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(.primary.opacity(0.07))) }
}
struct MoneyText: View {
    @EnvironmentObject var store: CashStore
    let value: Decimal
    var body: some View { Text(store.hideBalance ? "••••••" : Money.display(value,store.currency)).monospacedDigit() }
}
struct RootView: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    @State private var incoming: ShareItem?
    var body: some View {
        ZStack {
            if let failure = store.failure {
                VStack(spacing:20) { Image(systemName:"exclamationmark.shield").font(.largeTitle); Text("تعذر فتح السجل").font(.title2.bold()); Text(failure).multilineTextAlignment(.center) }.padding(30)
            } else if store.unlocked {
                RoyalRootView()
            } else {
                VStack(spacing:24) { Image(systemName:"lock.shield").font(.system(size:64)).foregroundStyle(Palette.green); Text("alfarouk_cash").font(.largeTitle.bold()); Text("سجلك المالي، تحت حمايتك").foregroundStyle(.secondary); Button("فتح السجل") { Task { await store.unlock() } }.buttonStyle(.borderedProminent) }
            }
            if phase != .active { Palette.hero.ignoresSafeArea(); Image(systemName:"lock.shield.fill").font(.system(size:64)).foregroundStyle(Palette.lime) }
        }
        .task { await store.unlock() }
        .onChange(of:phase) { _, value in PrivacyShield.set(value != .active); if value == .background && store.biometricLock { store.unlocked = false }; if value == .active && !store.unlocked { Task { await store.unlock() } } }
        .onOpenURL { url in incoming = ShareItem(url:url) }
        .sheet(item:Binding(get:{ store.unlocked ? incoming:nil },set:{ incoming = $0 })) { item in NavigationStack { TransferView(initialURL:item.url) }.environmentObject(store).environment(\.layoutDirection,.rightToLeft) }
    }
}
@MainActor enum PrivacyShield {
    static func set(_ visible: Bool) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                if visible && window.viewWithTag(803_971) == nil {
                    let view = UIView(frame:window.bounds); view.tag = 803_971; view.backgroundColor = UIColor(red:0.063,green:0.122,blue:0.106,alpha:1); view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
                    let label = UILabel(frame:view.bounds); label.text = "alfarouk_cash"; label.textColor = .white; label.textAlignment = .center; label.font = .boldSystemFont(ofSize:30); label.autoresizingMask = [.flexibleWidth,.flexibleHeight]; view.addSubview(label); window.addSubview(view)
                } else if !visible { window.viewWithTag(803_971)?.removeFromSuperview() }
            }
        }
    }
}
extension Notification.Name { static let cashIncomingFile = Notification.Name("cashIncomingFile") }
struct CurrencyPicker: View {
    @EnvironmentObject var store: CashStore
    var body: some View { Picker("العملة",selection:$store.currency) { ForEach(Money.codes,id:\.self) { Text($0).tag($0) } }.pickerStyle(.segmented).padding(.horizontal) }
}
struct HomeView: View {
    @EnvironmentObject var store: CashStore
    var body: some View {
        ScrollView { VStack(spacing:18) {
            CurrencyPicker()
            VStack(alignment:.leading,spacing:20) {
                HStack { Text("محفظة جيب").font(.headline); Spacer(); Button { store.hideBalance.toggle() } label: { Image(systemName:store.hideBalance ? "eye.slash":"eye") } }
                Text("الرصيد المحسوب").foregroundStyle(.white.opacity(0.65))
                if let account = store.accounts.first(where:{ $0.string("id") == "wallet" }), let opening = Ledger.opening(account,store.currency,store.rows) {
                    MoneyText(value:opening + store.rows.reduce(0) { $0 + $1.delta("wallet") }).font(.system(size:34,weight:.bold))
                } else { Text("نحتاج رصيد بداية موثوقًا").font(.title3) }
                HStack { VStack(alignment:.leading) { Text("وارد الشهر").font(.caption); MoneyText(value:store.monthRows.filter(\.incoming).reduce(0) { $0+$1.amount }).font(.headline) }; Spacer(); VStack(alignment:.leading) { Text("مصروف الشهر").font(.caption); MoneyText(value:store.total(store.monthRows)).font(.headline) } }.foregroundStyle(Palette.lime)
            }.padding(24).foregroundStyle(.white).background(Palette.hero,in:RoundedRectangle(cornerRadius:28))
            CashCard {
                Label("مصادر السجل",systemImage:"tray.and.arrow.down").font(.headline)
                Text("على iPhone يُستكمل السجل باستيراد كشف جيب أو نسخة أندرويد؛ قراءة إشعارات التطبيقات وSMS غير متاحة في iOS.").font(.subheadline).foregroundStyle(.secondary)
                NavigationLink("استيراد ونسخ احتياطي") { TransferView() }
            }
            CashCard {
                HStack { Text("نبض الشهر").font(.headline); Spacer(); Text(CashDate.month(Date())).foregroundStyle(.secondary) }
                ForEach(["إنترنت","بترول","التغذية"],id:\.self) { category in
                    HStack { Text(category); Spacer(); MoneyText(value:store.total(store.monthRows.filter { category == "التغذية" ? $0.nutrition:$0.category == category })) }
                }
                if store.budget > 0 { ProgressView(value:NSDecimalNumber(decimal:min(1,store.total(store.monthRows)/store.budget)).doubleValue); HStack { Text("الميزانية"); Spacer(); MoneyText(value:store.budget) } }
            }
            CashCard {
                Text("أدوات تفهم سجلك").font(.headline)
                NavigationLink(destination:SmartSearchView()) { Label("اسأل سجلك",systemImage:"magnifyingglass") }
                NavigationLink(destination:EntitiesView()) { Label("الجهات",systemImage:"person.2") }
                NavigationLink(destination:BudgetView()) { Label("ميزانيات الفئات",systemImage:"chart.pie") }
                NavigationLink(destination:PlanningView()) { Label("الديون والأهداف",systemImage:"target") }
                NavigationLink(destination:IntegrityView()) { Label("اكتمال السجل",systemImage:"checkmark.shield") }
                NavigationLink(destination:WeeklyView()) { Label("ملخص الأسبوع",systemImage:"calendar") }
            }
            CashCard { Text("آخر الحركات").font(.headline); if store.rows.isEmpty { EmptyLedger() }; ForEach(Array(store.rows.prefix(5))) { row in NavigationLink(destination:MovementEditor(row:row)) { MovementRow(row:row) }.buttonStyle(.plain) } }
        }.padding() }.background(Color(.systemGroupedBackground)).navigationTitle("alfarouk_cash").navigationBarTitleDisplayMode(.inline)
    }
}
struct EmptyLedger: View { var body: some View { VStack(spacing:12) { Image(systemName:"tray").font(.largeTitle); Text("لا توجد عمليات في هذه الفترة"); Text("استورد كشف جيب أو نسخة سجلك للبدء").font(.caption) }.foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(24) } }
struct MovementRow: View {
    @EnvironmentObject var store: CashStore
    let row: Movement
    var body: some View { HStack(spacing:12) {
        Image(systemName:Royal.icon(row)).font(.headline).foregroundStyle(row.incoming ? Royal.green:Royal.gold).frame(width:42,height:42).background(Royal.soft,in:RoundedRectangle(cornerRadius:14))
        VStack(alignment:.leading,spacing:5) { Text(row.label + " · " + row.category).font(Royal.font(13,bold:true)).lineLimit(1); Text(store.hideBalance ? "تفاصيل العملية مخفية":row.merchant).font(Royal.font(10)).foregroundStyle(Royal.muted).lineLimit(1); Text(CashDate.label(row.date)).font(Royal.font(9)).foregroundStyle(Royal.muted) }
        Spacer(minLength:4); Text(store.hideBalance ? "••••":(row.incoming ? "+ ":row.kind == "internal" ? "↔ ":"− ")+Money.display(row.amount,row.currency)).font(.system(size:15,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(row.incoming ? Royal.green:Royal.ink).minimumScaleFactor(0.6).lineLimit(1)
    }.padding(.vertical,6) }
}
struct MovementsView: View {
    @EnvironmentObject var store: CashStore
    @State private var query = ""
    @State private var category = "الكل"
    @State private var kind = "الكل"
    @State private var nutrition = false
    @State private var dates = false
    @State private var showBulk = false
    @State private var from = CashDate.calendar.date(byAdding:.month,value:-1,to:Date())!
    @State private var to = Date()
    @State private var minimum = ""
    @State private var maximum = ""
    @State private var selection = Set<String>()
    var visible: [Movement] { store.rows.filter { row in
        (query.isEmpty || Categories.normalize(row.merchant+" "+row.raw.string("description")).contains(Categories.normalize(query))) && (category == "الكل" || row.category == category) && (kind == "الكل" || row.kind == kind) && (!nutrition || row.nutrition) && (!dates || row.date >= CashDate.calendar.startOfDay(for:from) && row.date < CashDate.calendar.date(byAdding:.day,value:1,to:CashDate.calendar.startOfDay(for:to))!) && (minimum.isEmpty || row.amount >= Money.value(minimum)) && (maximum.isEmpty || row.amount <= Money.value(maximum))
    } }
    var body: some View {
        List {
            Section { CurrencyPicker(); DisclosureGroup("تصفية الحركات") {
                Picker("التصنيف",selection:$category) { ForEach(["الكل"]+Categories.all,id:\.self) { Text($0) } }
                Picker("نوع الحركة",selection:$kind) { Text("الكل").tag("الكل"); ForEach(Movement.kinds.indices,id:\.self) { Text(Movement.labels[$0]).tag(Movement.kinds[$0]) } }
                Toggle("التغذية فقط",isOn:$nutrition); Toggle("فترة محددة",isOn:$dates)
                if dates { DatePicker("من",selection:$from,displayedComponents:.date); DatePicker("إلى",selection:$to,displayedComponents:.date) }
                TextField("أقل مبلغ",text:$minimum).keyboardType(.decimalPad); TextField("أعلى مبلغ",text:$maximum).keyboardType(.decimalPad)
                Button("إزالة الفلاتر") { query = ""; category = "الكل"; kind = "الكل"; nutrition = false; dates = false; minimum = ""; maximum = "" }
            } }
            Section("\(visible.count) عملية · المصروف \(store.hideBalance ? "••••":Money.display(store.total(visible),store.currency))") {
                if visible.isEmpty { EmptyLedger() }
                ForEach(visible) { row in HStack {
                    Button { if selection.contains(row.id) { selection.remove(row.id) } else { selection.insert(row.id) } } label: { Image(systemName:selection.contains(row.id) ? "checkmark.circle.fill":"circle").foregroundStyle(Palette.green) }.buttonStyle(.borderless)
                    NavigationLink(destination:MovementEditor(row:row)) { MovementRow(row:row) }
                } }
            }
        }.navigationTitle("الحركة").searchable(text:$query,prompt:"الجهة أو نص العملية")
            .toolbar { if !selection.isEmpty { Button("تنظيم \(selection.count)") { showBulk = true } } }
            .sheet(isPresented:$showBulk) { NavigationStack { BulkEditor(ids:selection) }.environmentObject(store) }
    }
}
struct MovementEditor: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) private var dismiss
    let row: Movement
    @State private var category = "أخرى"
    @State private var account = "wallet"
    @State private var nutrition = false
    @State private var error: String?
    @State private var purchase = false
    init(row: Movement) {
        self.row = row
        _category = State(initialValue:row.category)
        _account = State(initialValue:row.from.isEmpty ? row.to:row.from)
        _nutrition = State(initialValue:row.nutrition)
        _purchase = State(initialValue:row.raw.flag("transferExpense"))
    }
    var body: some View { Form {
        Section("حقائق العملية · للقراءة") { LabeledContent("المبلغ",value:Money.display(row.amount,row.currency)); LabeledContent("نوع جيب",value:row.label); LabeledContent("التاريخ",value:CashDate.label(row.date)); Text(row.raw.string("description")); if !row.raw.string("statementRef").isEmpty { LabeledContent("مرجع الكشف",value:row.raw.string("statementRef")) } }
        Section("تنظيم العملية") {
            Picker("التصنيف",selection:$category) { ForEach(Categories.all,id:\.self) { Text($0) } }
            Picker(row.from.isEmpty ? "حساب الاستلام":"من حساب",selection:$account) { ForEach(store.accounts,id:\.stringID) { Text($0.string("name")).tag($0.string("id")) } }
            if row.kind == "transfer" { Toggle("هذه الحوالة مقابل شراء أو مصروف",isOn:$purchase).onChange(of:purchase) { _,value in if !value { nutrition = false } } }
            if row.kind == "expense" || row.kind == "transfer" && purchase { Toggle("هل تغذية؟",isOn:$nutrition); Text("تبقى ضمن تصنيفها وتدخل تحليل التغذية دون مضاعفة المصروف.").font(.caption) }
            Text(row.raw.string("merchantKey").isEmpty ? "سيُحفظ التصنيف لهذه العملية. تحتاج ذاكرة المتجر هوية واضحة من المصدر.":"سيتذكر التطبيق تصنيف المتجر لعملياته القادمة.").font(.caption).foregroundStyle(.secondary)
        }
        if let error { Text(error).foregroundStyle(.red) }
        Button("حفظ التنظيم") { do { try store.organize([row.id],category:category,account:account,nutrition:nutrition,transferExpense:row.kind == "transfer" ? purchase:nil); dismiss() } catch { self.error = error.localizedDescription } }
    }.navigationTitle("تفاصيل الحركة").toolbar(.visible,for:.navigationBar).onChange(of:category) { _,value in if row.kind == "transfer" && !["أخرى","المحفظة إلى الكاش"].contains(value) { purchase = true } } }
}
extension Dictionary where Key == String, Value == Any { var stringID: String { string("id") } }
struct BulkEditor: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) var dismiss
    let ids: Set<String>
    @State private var category = "أخرى"
    @State private var nutrition = false
    @State private var error: String?
    var body: some View { Form { Text("تنظيم \(ids.count) عملية"); Picker("التصنيف",selection:$category) { ForEach(Categories.all,id:\.self) { Text($0) } }; Toggle("التغذية",isOn:$nutrition); if let error { Text(error).foregroundStyle(.red) }; Button("حفظ") { do { try store.organize(ids,category:category,account:nil,nutrition:nutrition); dismiss() } catch { self.error = error.localizedDescription } } }.navigationTitle("تنظيم جماعي").toolbar { Button("إغلاق") { dismiss() } } }
}
struct AccountsView: View {
    @EnvironmentObject var store: CashStore
    var body: some View { ScrollView { VStack(spacing:18) { CurrencyPicker(); ForEach(store.accounts,id:\.stringID) { account in CashCard {
        Label(account.string("name"),systemImage:account.string("id") == "wallet" ? "wallet.pass":"banknote").font(.headline)
        let start = Ledger.opening(account,store.currency,store.rows)
        if let start { MoneyText(value:start + store.rows.reduce(0) { $0 + $1.delta(account.string("id")) }).font(.title.bold()); HStack { Text("رصيد البداية"); Spacer(); MoneyText(value:start) } }
        else { Text("رصيد البداية غير معروف").foregroundStyle(.secondary) }
        HStack { Text("حركة الشهر"); Spacer(); MoneyText(value:store.monthRows.reduce(0) { $0 + $1.delta(account.string("id")) }) }
        if account.string("id") == "wallet", let latest = store.rows.first(where:{ !$0.raw.string("balance").isEmpty }), let start {
            let calculated = start + store.rows.filter { $0.date <= latest.date }.reduce(0) { $0+$1.delta("wallet") }
            HStack { Text("آخر رصيد في المصدر"); Spacer(); MoneyText(value:Money.value(latest.raw.string("balance"))) }
            HStack { Text("فرق المطابقة"); Spacer(); MoneyText(value:Money.value(latest.raw.string("balance"))-calculated) }
        }
    } }; NavigationLink("الكشوف والمطابقة") { IntegrityView() }; NavigationLink("الديون والأهداف") { PlanningView() } }.padding() }.background(Color(.systemGroupedBackground)).navigationTitle("حساباتي") }
}
