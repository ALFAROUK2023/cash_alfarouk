import SwiftUI

struct RoyalMovements: View {
    @EnvironmentObject var store: CashStore
    @State private var query = ""
    @State private var quick = "الكل"
    @State private var category = "الكل"
    @State private var kind = "الكل"
    @State private var person = ""
    @State private var minimum = ""
    @State private var maximum = ""
    @State private var nutrition = 0
    @State private var dateEnabled = false
    @State private var filters = false
    @State private var selecting = false
    @State private var bulk = false
    @State private var from = CashDate.calendar.date(byAdding: .month, value: -1, to: Date())!
    @State private var to = Date()
    @State private var selection = Set<String>()
    @State private var error: String?
    @State private var page = 0
    private var visible: [Movement] {
        store.rows.filter { row in
            if quick == "مصروفات" && row.expense <= 0 { return false }
            if quick == "وارد" && !row.incoming { return false }
            if quick == "أخرى" && !(row.expense > 0 && row.category == "أخرى") { return false }
            if quick == "تحويلات" && !["transfer","internal","cash","saving","saving_withdrawal","exchange_in","exchange_out"].contains(row.kind) { return false }
            if category != "الكل" && row.category != category { return false }
            if kind != "الكل" && row.kind != kind { return false }
            if nutrition == 1 && !row.nutrition || nutrition == 2 && row.nutrition { return false }
            if dateEnabled && (row.date < CashDate.calendar.startOfDay(for: from) || row.date >= CashDate.calendar.date(byAdding: .day, value: 1, to: CashDate.calendar.startOfDay(for: to))!) { return false }
            if !minimum.isEmpty && row.amount < Money.value(WalletTextParser.normalize(minimum).replacingOccurrences(of: ",", with: "")) { return false }
            if !maximum.isEmpty && row.amount > Money.value(WalletTextParser.normalize(maximum).replacingOccurrences(of: ",", with: "")) { return false }
            let hay = Categories.normalize(row.merchant + " " + row.raw.string("description") + " " + row.category + " " + Money.raw(row.amount) + " " + Money.raw(row.fee))
            return (query.isEmpty || hay.contains(Categories.normalize(WalletTextParser.normalize(query).replacingOccurrences(of: ",", with: "")))) && (person.isEmpty || Categories.normalize(row.merchant).contains(Categories.normalize(person)))
        }
    }
    private var displayed: [Movement] { Array(visible.dropFirst(page * 40).prefix(40)) }
    private var days: [Date] { Array(Set(displayed.map { CashDate.calendar.startOfDay(for: $0.date) })).sorted(by: >) }
    var body: some View {
        RoyalPage(title: "سجلّك المالي", subtitle: "مصدر موثوق · غرض واضح · تنظيم يتذكّر اختيارك") {
            HStack { Button("فلترة متقدمة", systemImage: "line.3.horizontal.decrease") { filters = true }; Spacer(); Button(selecting ? "إنهاء التحديد" : "تحديد جماعي", systemImage: "checkmark.circle") { selecting.toggle(); if !selecting { selection.removeAll() } } }.font(Royal.font(12)).padding().background(Royal.surface, in: RoundedRectangle(cornerRadius: 16))
            if selecting { RoyalCard { Text("\(selection.count) عملية محددة"); Button("تنظيم العمليات المحددة") { bulk = true }.disabled(selection.isEmpty) } }
            if store.organizationUndo != nil { Button("التراجع عن آخر تعديل تنظيمي", systemImage: "arrow.uturn.backward") { do { try store.undoOrganization(); selection.removeAll() } catch { self.error = error.localizedDescription } }.font(Royal.font(12)) }
            HStack { Image(systemName: "magnifyingglass"); TextField("ابحث بالمبلغ أو الوصف أو الفئة", text: $query) }.padding(15).background(Royal.surface, in: RoundedRectangle(cornerRadius: 16))
            ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(["الكل","مصروفات","وارد","أخرى","تحويلات"], id: \.self) { item in Button(item) { quick = item; page = 0 }.font(Royal.font(12,bold:true)).padding(.horizontal,16).padding(.vertical,10).foregroundStyle(item == quick ? Color.white : Royal.muted).background(item == quick ? Color(red:0.12,green:0.37,blue:0.29) : Royal.surface,in:Capsule()) } } }
            Text("\(visible.count) عملية · عرض \(displayed.count)").font(Royal.font(11)).foregroundStyle(Royal.muted)
            ForEach(days, id: \.self) { day in
                HStack { Text(day.formatted(.dateTime.day().month(.wide).year())).font(Royal.font(12,bold:true)); Spacer(); RoyalAmount(value: store.total(store.rows.filter { CashDate.calendar.isDate($0.date,inSameDayAs:day) }),size:15) }
                RoyalCard { ForEach(displayed.filter { CashDate.calendar.isDate($0.date,inSameDayAs:day) }) { row in
                    HStack {
                        if selecting { Button { if !selection.insert(row.id).inserted { selection.remove(row.id) } } label: { Image(systemName:selection.contains(row.id) ? "checkmark.circle.fill":"circle") }.accessibilityLabel("تحديد العملية") }
                        NavigationLink { MovementEditor(row:row) } label: { MovementRow(row:row) }.buttonStyle(.plain)
                    }
                } }
            }
            if visible.isEmpty { RoyalCard { EmptyLedger() } }
            HStack { if page > 0 { Button("السابق") { page -= 1 } }; Spacer(); if (page + 1) * 40 < visible.count { Button("التالي") { page += 1 } } }
            if let error { Text(error).foregroundStyle(Royal.red).font(Royal.font(12)) }
        }
        .onChange(of:query) { _,_ in page = 0 }.onChange(of:store.currency) { _,_ in page = 0; selection.removeAll() }
        .sheet(isPresented:$filters) { filterSheet }
        .sheet(isPresented:$bulk) { NavigationStack { RoyalBulkEditor(ids:selection) }.environmentObject(store) }
    }
    private var filterSheet: some View {
        NavigationStack { Form {
            Picker("الفئة",selection:$category) { ForEach(["الكل"] + Categories.all,id:\.self) { Text($0) } }
            Picker("نوع جيب الأصلي",selection:$kind) { Text("الكل").tag("الكل"); ForEach(Movement.kinds.indices,id:\.self) { Text(Movement.labels[$0]).tag(Movement.kinds[$0]) } }
            TextField("الشخص أو المتجر",text:$person)
            Toggle("فترة محددة",isOn:$dateEnabled)
            if dateEnabled { DatePicker("من",selection:$from,displayedComponents:.date); DatePicker("إلى",selection:$to,in:from...,displayedComponents:.date) }
            TextField("أقل مبلغ",text:$minimum).keyboardType(.decimalPad); TextField("أكبر مبلغ",text:$maximum).keyboardType(.decimalPad)
            Picker("التغذية",selection:$nutrition) { Text("الكل").tag(0); Text("للتغذية فقط").tag(1); Text("بقية العمليات").tag(2) }
            Button("تطبيق الفلاتر") { page = 0; filters = false }
            Button("مسح الفلاتر") { query = ""; category = "الكل"; kind = "الكل"; person = ""; minimum = ""; maximum = ""; nutrition = 0; dateEnabled = false; page = 0; filters = false }
        }.navigationTitle("اعثر على الحركة").toolbar { Button("إغلاق") { filters = false } } }
    }
}
struct RoyalBulkEditor: View {
    @EnvironmentObject var store: CashStore
    @Environment(\.dismiss) private var dismiss
    let ids: Set<String>
    @State private var category = "إبقاء التصنيف"
    @State private var nutrition = 0
    @State private var error: String?
    var body: some View { Form {
        Text("\(ids.count) عملية محددة؛ المبالغ والتواريخ والأنواع الأصلية تبقى ثابتة")
        Picker("التصنيف",selection:$category) { ForEach(["إبقاء التصنيف"] + Categories.all,id:\.self) { Text($0) } }
        Picker("علامة التغذية",selection:$nutrition) { Text("إبقاء العلامة").tag(0); Text("للتغذية").tag(1); Text("ليست للتغذية").tag(2) }
        Button("تطبيق التنظيم") { do {
            guard category != "إبقاء التصنيف" || nutrition != 0 else { throw CashError.invalid("اختر تغييرًا واحدًا على الأقل") }
            try store.organize(ids,category:category == "إبقاء التصنيف" ? nil:category,account:nil,nutrition:nutrition == 0 ? nil:nutrition == 1)
            dismiss()
        } catch { self.error = error.localizedDescription } }
        if let error { Text(error).foregroundStyle(.red) }
    }.navigationTitle("تنظيم جماعي").toolbar { Button("إغلاق") { dismiss() } } }
}

struct RoyalAccounts: View {
    @EnvironmentObject var store: CashStore
    private var checks: [(Movement, Decimal, Decimal)] {
        guard let wallet = store.accounts.first(where: { $0.string("id") == "wallet" }),let start = Ledger.opening(wallet,store.currency,store.rows) else { return [] }
        var running = start, result = [(Movement,Decimal,Decimal)]()
        for row in store.rows.sorted(by: { $0.date < $1.date }) {
            running += row.delta("wallet")
            if !row.raw.string("balance").isEmpty { result.append((row,running,Money.value(row.raw.string("balance"))-running)) }
        }
        return result.reversed()
    }
    var body: some View {
        RoyalPage(title:"خزانتك المالية",subtitle:"جيب والكاش والادخار · كل عملة في مسارها") {
            ForEach(store.accounts,id:\.stringID) { account in
                NavigationLink { RoyalDetailList(title:account.string("name"),rows:store.rows.filter { $0.delta(account.string("id")) != 0 },mode:"amount") } label: {
                    RoyalCard(hero:account.string("id") == "wallet") {
                        HStack { Image(systemName:account.string("id") == "wallet" ? "wallet.pass":"banknote"); Text(account.string("name")).font(Royal.font(17,bold:true)); Spacer(); Image(systemName:"chevron.left") }
                        if let start = Ledger.opening(account,store.currency,store.rows) { RoyalAmount(value:start + store.rows.reduce(0) { $0 + $1.delta(account.string("id")) },size:30); Text(account.string("basis") == "inferred" ? "رصيد محسوب ببداية مستنتجة":"رصيد محسوب من بداية السجل").font(Royal.font(10)) }
                        else { Text("رصيد البداية غير معروف").font(Royal.font(18,bold:true)) }
                        HStack { Text("صافي حركة الشهر").font(Royal.font(11)); Spacer(); RoyalAmount(value:store.monthRows.reduce(0) { $0 + $1.delta(account.string("id")) },size:17) }
                    }
                }.buttonStyle(.plain)
            }
            RoyalHeading(title:"مسارات أموالك هذا الشهر")
            RoyalCard {
                RoyalDrillRow(title:"المحفظة ← الكاش",rows:store.monthRows.filter { $0.kind == "cash" },mode:"amount")
                RoyalDrillRow(title:"المحفظة ← الحصالات",rows:store.monthRows.filter { $0.kind == "saving" },mode:"amount")
                RoyalDrillRow(title:"الحصالات ← المحفظة",rows:store.monthRows.filter { $0.kind == "saving_withdrawal" },mode:"amount")
                Text("العمولات ضمن المصروف؛ النقل بين الحسابات لا يضاعف إنفاقك").font(Royal.font(10)).foregroundStyle(Royal.muted)
            }
            RoyalHeading(title:"مطابقة جيب")
            RoyalCard {
                if let check = checks.first {
                    Label(check.2 == 0 ? "متطابق حتى آخر رصيد مسجل":"يوجد فرق يحتاج مراجعتك",systemImage:check.2 == 0 ? "checkmark.shield":"exclamationmark.circle").font(Royal.font(16,bold:true))
                    HStack { Text("المحسوب وقت العملية"); Spacer(); RoyalAmount(value:check.1,size:19) }
                    HStack { Text("المذكور في جيب"); Spacer(); RoyalAmount(value:Money.value(check.0.raw.string("balance")),size:19) }
                    if check.2 != 0 { HStack { Text("الفرق"); Spacer(); RoyalAmount(value:check.2,size:22).foregroundStyle(Royal.red) } }
                    Text(CashDate.label(check.0.date)).font(Royal.font(10)).foregroundStyle(Royal.muted)
                    let gaps = checks.filter { $0.2 != 0 }
                    if !gaps.isEmpty { NavigationLink("مراجعة \(gaps.count) نقاط فرق سابقة") { List { ForEach(gaps,id:\.0.id) { point in NavigationLink { MovementEditor(row:point.0) } label: { VStack(alignment:.leading) { Text(CashDate.label(point.0.date)); RoyalAmount(value:point.2,size:18) } } } }.navigationTitle("نقاط تحتاج مراجعة").toolbar(.visible,for:.navigationBar) } }
                } else { Text("نحتاج نقطة رصيد موثوقة؛ استورد كشف جيب بهذه العملة") }
                Text("تطابق الرصيد لا يثبت اكتمال جميع العمليات").font(Royal.font(10)).foregroundStyle(Royal.muted)
                NavigationLink("اكتمال السجل والكشوف المؤجلة") { IntegrityView() }
                NavigationLink("الديون وأهداف الادخار") { PlanningView() }
            }
        }
    }
}
