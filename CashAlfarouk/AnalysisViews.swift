import SwiftUI
import Charts

struct AnalysisView: View {
    @EnvironmentObject var store: CashStore
    @State private var mode = "نظرة عامة"
    @State private var period = "الشهر الحالي"
    @State private var start = CashDate.calendar.date(byAdding:.month,value:-1,to:Date())!
    @State private var end = Date()
    private let modes = ["نظرة عامة","الفئات","الجهات","التغذية","المتكرر"]
    var interval: DateInterval {
        let calendar = CashDate.calendar, now = Date(), today = calendar.startOfDay(for:now), tomorrow = calendar.date(byAdding:.day,value:1,to:today)!
        switch period {
        case "7 أيام": return DateInterval(start:calendar.date(byAdding:.day,value:-6,to:today)!,end:tomorrow)
        case "90 يومًا": return DateInterval(start:calendar.date(byAdding:.day,value:-89,to:today)!,end:tomorrow)
        case "الشهر الماضي": let last = calendar.date(byAdding:.month,value:-1,to:now)!; return calendar.dateInterval(of:.month,for:last)!
        case "فترة مخصصة": return DateInterval(start:min(calendar.startOfDay(for:start),calendar.startOfDay(for:end)),end:calendar.date(byAdding:.day,value:1,to:max(calendar.startOfDay(for:start),calendar.startOfDay(for:end)))!)
        default: return DateInterval(start:calendar.dateInterval(of:.month,for:now)!.start,end:tomorrow)
        }
    }
    var rows: [Movement] { store.rows.filter { $0.date >= interval.start && $0.date < interval.end } }
    var previous: [Movement] {
        let current = interval, cal = CashDate.calendar
        let priorStart: Date, priorEnd: Date
        if period == "الشهر الحالي" {
            priorStart = cal.date(byAdding:.month,value:-1,to:current.start)!
            let days = cal.dateComponents([.day],from:current.start,to:current.end).day ?? 1
            priorEnd = min(current.start,cal.date(byAdding:.day,value:days,to:priorStart)!)
        } else if period == "الشهر الماضي" { priorEnd = current.start; priorStart = cal.date(byAdding:.month,value:-1,to:priorEnd)! }
        else { priorEnd = current.start; priorStart = current.start.addingTimeInterval(-current.duration) }
        return store.rows.filter { $0.date >= priorStart && $0.date < priorEnd }
    }
    var body: some View { ScrollView { VStack(spacing:18) {
        CurrencyPicker()
        Picker("الفترة",selection:$period) { ForEach(["الشهر الحالي","7 أيام","الشهر الماضي","90 يومًا","فترة مخصصة"],id:\.self) { Text($0) } }.pickerStyle(.menu)
        if period == "فترة مخصصة" { DatePicker("من",selection:$start,displayedComponents:.date); DatePicker("إلى",selection:$end,displayedComponents:.date) }
        ScrollView(.horizontal,showsIndicators:false) { HStack { ForEach(modes,id:\.self) { title in Button(title) { withAnimation { mode = title } }.buttonStyle(.bordered).tint(mode == title ? Palette.green:.secondary) } } }
        if rows.isEmpty { EmptyLedger() }
        if mode == "نظرة عامة" {
            CashCard { Text("مصروف الفترة").foregroundStyle(.secondary); MoneyText(value:store.total(rows)).font(.largeTitle.bold()); HStack { Text("الفترة السابقة"); Spacer(); MoneyText(value:store.total(previous)) }; HStack { Text("التغير"); Spacer(); MoneyText(value:store.total(rows)-store.total(previous)) }; Text("مقارنة حسابية من السجل المتاح؛ لا تثبت اكتمال العمليات.").font(.caption).foregroundStyle(.secondary) }
            CategoryChart(rows:rows)
            CashCard { Text("قراءة الأرقام").font(.headline); let increases = Categories.all.map { category in (category,store.total(rows.filter { $0.category == category })-store.total(previous.filter { $0.category == category })) }.sorted { $0.1 > $1.1 }; if let top = increases.first, top.1 > 0 { Text("أكبر زيادة في \(top.0)"); MoneyText(value:top.1) } else { Text("لا توجد زيادة موجبة في الفئات خلال المقارنة") } }
        } else if mode == "الفئات" { CategoryChart(rows:rows) }
        else if mode == "الجهات" { EntityList(rows:rows) }
        else if mode == "التغذية" { NutritionView(rows:rows) }
        else { RecurringView(rows:store.rows) }
    }.padding() }.background(Color(.systemGroupedBackground)).navigationTitle("التحليل") }
}
struct CategoryChart: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    var values: [(String,Decimal)] { Categories.all.map { category in (category,store.total(rows.filter { $0.category == category })) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 } }
    var body: some View { CashCard {
        Text("الإنفاق حسب الفئة").font(.headline)
        if !store.hideBalance { Chart(values,id:\.0) { item in BarMark(x:.value("المصروف",NSDecimalNumber(decimal:item.1).doubleValue),y:.value("الفئة",item.0)).foregroundStyle(Palette.green).cornerRadius(5) }.frame(height:CGFloat(max(1,values.count))*36) }
        ForEach(values,id:\.0) { item in HStack { Text(item.0); Spacer(); MoneyText(value:item.1) } }
    } }
}
struct EntityList: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    var groups: [(String,[Movement])] {
        let expenses = rows.filter { $0.expense > 0 }
        let grouped = Dictionary(grouping: expenses) { $0.merchant.isEmpty ? "جهة غير معروفة" : $0.merchant }
        return grouped.map { ($0.key, $0.value) }.sorted { store.total($0.1) > store.total($1.1) }
    }
    var body: some View { CashCard { Text("الجهات").font(.headline); ForEach(groups,id:\.0) { item in NavigationLink { List(item.1) { row in NavigationLink(destination:MovementEditor(row:row)) { MovementRow(row:row) } }.navigationTitle(item.0) } label: { HStack { Text(item.0).lineLimit(2); Spacer(); MoneyText(value:store.total(item.1)) } }.buttonStyle(.plain) } } }
}
struct EntitiesView: View {
    @EnvironmentObject var store: CashStore
    @State private var search = ""
    @State private var filter = "الكل"
    var profiles: [EntityProfile] {
        let all = EntityAnalytics.summarize(store.rows)
        let byTab = all.filter { p in
            switch filter {
            case "جهات الإنفاق": return p.spent > 0
            case "حوالات وأشخاص": return p.received > 0 || p.sent > 0
            default: return true
            }
        }
        guard !search.isEmpty else { return byTab }
        let q = Categories.normalize(search)
        return byTab.filter { Categories.normalize($0.name).contains(q) }
    }
    var body: some View {
        List {
            Section {
                Picker("التصفية", selection: $filter) {
                    ForEach(["الكل", "جهات الإنفاق", "حوالات وأشخاص"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented)
                Text("يُجمع السجل حسب اسم الجهة المقروء دون تحقق من الهوية.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(profiles) { profile in
                NavigationLink(destination: EntityProfileView(profile: profile)) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(profile.name).font(.headline).lineLimit(1); Spacer(); Text("\(profile.count) عملية").font(.caption).foregroundStyle(.secondary) }
                        HStack(spacing: 12) {
                            if profile.spent > 0 { Text("صرف: \(store.hideBalance ? "••••" : Money.display(profile.spent, store.currency))").font(.caption).foregroundStyle(.red) }
                            if profile.received > 0 { Text("وارد: \(store.hideBalance ? "••••" : Money.display(profile.received, store.currency))").font(.caption).foregroundStyle(Palette.green) }
                            if profile.sent > 0 { Text("حوالات: \(store.hideBalance ? "••••" : Money.display(profile.sent, store.currency))").font(.caption).foregroundStyle(.orange) }
                        }
                    }
                }
            }
            if profiles.isEmpty { Text("لا توجد جهات مطابقة").foregroundStyle(.secondary) }
        }
        .searchable(text: $search, prompt: "اسم الجهة أو الشخص")
        .navigationTitle("المتاجر والأشخاص")
    }
}
struct EntityProfileView: View {
    @EnvironmentObject var store: CashStore
    let profile: EntityProfile
    @State private var rememberedCategory = "أخرى"
    @State private var notice: String?
    @State private var error: String?
    var body: some View {
        List {
            Section("ملخص الجهة") {
                LabeledContent("العمليات", value: String(profile.count))
                LabeledContent("المصروفات") { MoneyText(value: profile.spent) }
                LabeledContent("الوارد") { MoneyText(value: profile.received) }
                LabeledContent("الحوالات الصادرة") { MoneyText(value: profile.sent) }
                LabeledContent("آخر تعامل", value: CashDate.label(profile.last))
            }
            if profile.id != "unknown" {
                Section("تذكّر تصنيف الجهة مستقبلًا") {
                    Picker("التصنيف التلقائي", selection: $rememberedCategory) {
                        ForEach(Categories.all, id: \.self) { Text($0) }
                    }
                    Button("حفظ قاعدة للجهة") {
                        do {
                            try store.rememberEntity(name: profile.name, key: profile.id, category: rememberedCategory)
                            notice = "تم حفظ قاعدة تصنيف \(profile.name) إلى \(rememberedCategory)"
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                    if let notice { Text(notice).font(.caption).foregroundStyle(Palette.green) }
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                }
            }
            Section("العمليات") {
                ForEach(profile.rows) { row in
                    NavigationLink(destination: MovementEditor(row: row)) { MovementRow(row: row) }
                }
            }
        }
        .navigationTitle(profile.name)
        .onAppear {
            if let existing = store.rules.first(where: { $0.string("merchantKey") == profile.id }) {
                rememberedCategory = existing.string("category", "أخرى")
            } else if let topCat = profile.rows.first?.category {
                rememberedCategory = topCat
            }
        }
    }
}
struct RecurringView: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    @State private var error: String?
    var groups: [(String,[Movement])] {
        let eligible = rows.filter { $0.expense > 0 && (!$0.raw.string("merchantKey").isEmpty || $0.category == "إنترنت") }
        let grouped = Dictionary(grouping: eligible) { row -> String in
            let mk = row.raw.string("merchantKey")
            let keyPart = mk.isEmpty ? "service:internet" : mk
            return "\(row.currency)|\(keyPart)|\(row.category)"
        }
        let filtered: [(String, [Movement])] = grouped.compactMap { key, items in
            let dayCount = Set(items.map { CashDate.calendar.startOfDay(for: $0.date) }).count
            return dayCount >= 3 ? (key, items) : nil
        }
        return filtered.sorted { ($0.1.first?.date ?? .distantPast) > ($1.1.first?.date ?? .distantPast) }
    }
    var body: some View { CashCard { Text("الأنماط المتكررة").font(.headline); Text("اقتراحات من الإنفاق في ثلاثة أيام مختلفة على الأقل؛ لا تنشئ استحقاقات مالية.").font(.caption).foregroundStyle(.secondary)
        ForEach(groups,id:\.0) { item in VStack(alignment:.leading,spacing:10) {
            Text(item.1.first?.merchant ?? "إنترنت").font(.headline)
            let days = Set(item.1.map { CashDate.calendar.startOfDay(for:$0.date) }).sorted()
            let gaps = zip(days.dropFirst(),days).map { pair in Int(pair.0.timeIntervalSince(pair.1)/86400) }.sorted()
            let gap = gaps[gaps.count/2], months = Set(days.map(CashDate.month)).count
            Text(months >= 3 && gap >= 24 && gap <= 38 ? "قريب من الشهري":gap >= 5 && gap <= 9 ? "قريب من الأسبوعي":"تكرار غير منتظم").font(.caption)
            let decision = store.document.object("royalFeatures").object("recurring").string(item.0)
            Text(decision == "confirmed" ? "مؤكد":decision == "ignored" ? "متجاهل":"اقتراح")
            NavigationLink("فتح العمليات") { RoyalDetailList(title:"مدفوعات متكررة",rows:item.1) }
            HStack { Button("تأكيد") { decide(item.0,"confirmed") }; Button("تجاهل") { decide(item.0,"ignored") }; if !decision.isEmpty { Button("إلغاء القرار") { decide(item.0,"") } } }.buttonStyle(.bordered)
        }.padding(.vertical,8) }
        if groups.isEmpty { Text("لا توجد أنماط كافية بعد") }
        if let error { Text(error).foregroundStyle(.red) }
    } }
    func decide(_ key: String, _ value: String) { do { var doc = store.document, features = doc.object("royalFeatures"), decisions = features.object("recurring"); if value.isEmpty { decisions.removeValue(forKey:key) } else { decisions[key] = value }; features["recurring"] = decisions; doc["royalFeatures"] = features; try store.commit(doc) } catch { self.error = error.localizedDescription } }
}
struct NutritionView: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    @State private var limit = "0"
    @State private var error: String?
    var body: some View { CashCard {
        Text("التغذية").font(.title2.bold())
        MoneyText(value:store.total(rows.filter(\.nutrition))).font(.largeTitle.bold())
        Text("مصروف الفترة المختارة · علامة ضمن الفئة، دون مضاعفة الإجمالي").font(.caption).foregroundStyle(.secondary)
        let monthTotal = store.total(store.monthRows.filter(\.nutrition))
        HStack { Text("هذا الشهر"); Spacer(); MoneyText(value:monthTotal) }
        HStack { Text("آخر 7 أيام"); Spacer(); MoneyText(value:store.total(store.rows.filter { $0.nutrition && $0.date >= CashDate.calendar.date(byAdding:.day,value:-6,to:CashDate.calendar.startOfDay(for:Date()))! && $0.date <= Date() })) }
        TextField("السقف الشهري للتغذية",text:$limit).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
        if Money.value(limit) > 0 { HStack { Text("المتبقي من السقف"); Spacer(); MoneyText(value:Money.value(limit)-monthTotal) } }
        Button("حفظ سقف التغذية") { do { let value = try Money.parse(limit); guard value >= 0 else { throw CashError.invalid("السقف لا يكون سالبًا") }; var doc = store.document, features = doc.object("royalFeatures"), budgets = features.object("nutritionBudgets"); budgets[store.currency] = Money.raw(value); features["nutritionBudgets"] = budgets; doc["royalFeatures"] = features; try store.commit(doc) } catch { self.error = error.localizedDescription } }
        if let error { Text(error).foregroundStyle(.red) }
        ForEach(rows.filter(\.nutrition)) { tx in NavigationLink(destination:MovementEditor(row:tx)) { MovementRow(row:tx) }.buttonStyle(.plain) }
    }.onAppear { limit = store.document.object("royalFeatures").object("nutritionBudgets").string(store.currency,"0") } }
}
struct SmartSearchView: View {
    @EnvironmentObject var store: CashStore
    @State private var question = ""
    private var outcome: Result<LedgerQueryResult, Error>? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Result { try LedgerQuery.run(trimmed, selectedCurrency: store.currency, rows: store.allRows) }
    }
    var body: some View {
        List {
            Section {
                TextField("مثال: كم صرفت في البقالة هذا الشهر", text: $question)
                Text("أمثلة: «حوالاتي لمحمد الشهر الماضي»، «كم وصلني آخر 7 أيام»، «مصروفاتي بالدولار». تحليل محلي دون ذكاء اصطناعي خارجي.").font(.caption).foregroundStyle(.secondary)
            }
            if let outcome {
                switch outcome {
                case .failure(let err):
                    Section { Text(err.localizedDescription).foregroundStyle(.red) }
                case .success(let res):
                    Section("تفسير السؤال") {
                        Text(res.interpretation).font(.subheadline).foregroundStyle(Palette.green)
                        LabeledContent("الإجمالي") { Text(store.hideBalance ? "••••••" : Money.display(res.total, res.currency)).monospacedDigit().bold() }
                        LabeledContent("عدد العمليات", value: String(res.rows.count))
                    }
                    Section("العمليات المطابقة") {
                        if res.rows.isEmpty { Text("لا توجد عمليات مطابقة في السجل المتاح").foregroundStyle(.secondary) }
                        ForEach(res.rows) { row in
                            NavigationLink(destination: MovementEditor(row: row)) { MovementRow(row: row) }
                        }
                    }
                }
            }
        }
        .navigationTitle("اسأل سجلك")
    }
}
struct WeeklyView: View {
    @EnvironmentObject var store: CashStore
    @State private var offset = 0
    var summary: WeeklyComparison { WeeklyComparison.build(allRows: store.rows, offset: offset) }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Button("الأسبوع السابق") { offset += 1 }
                    Spacer()
                    Button("الأحدث") { offset = max(0, offset - 1) }.disabled(offset == 0)
                }
                CashCard {
                    Text("مصروف 7 أيام").font(.headline)
                    MoneyText(value: summary.currentTotal).font(.largeTitle.bold())
                    HStack { Text("السبعة السابقة"); Spacer(); MoneyText(value: summary.previousTotal) }
                    HStack {
                        Text("التغير")
                        Spacer()
                        HStack(spacing: 6) {
                            MoneyText(value: summary.delta)
                            if let pct = summary.percentChange {
                                Text(String(format: "(%+.0f%%)", pct)).font(.caption).foregroundStyle(pct > 0 ? .red : Palette.green)
                            }
                        }
                    }
                    HStack { Text("المتوسط اليومي"); Spacer(); MoneyText(value: summary.dailyAverage) }
                    HStack { Text("الوارد الخارجي"); Spacer(); MoneyText(value: summary.incomingTotal) }
                    if let top = summary.topCategory {
                        HStack { Text("أكبر فئة: \(top.0)"); Spacer(); MoneyText(value: top.1) }
                    }
                    if let inc = summary.largestIncrease {
                        HStack { Text("أكبر زيادة: \(inc.0)"); Spacer(); MoneyText(value: inc.1).foregroundStyle(.red) }
                    }
                    if let merch = summary.topMerchant {
                        HStack { Text("أبرز جهة: \(merch.0)").lineLimit(1); Spacer(); MoneyText(value: merch.1) }
                    }
                    Text("\(summary.rows.count) عملية في السجل · غير المصنفة: \(summary.uncategorizedCount)").font(.caption).foregroundStyle(.secondary)
                }
                CategoryChart(rows: summary.rows)
                EntityList(rows: summary.rows)
            }.padding()
        }.navigationTitle("ملخص الأسبوع")
    }
}
