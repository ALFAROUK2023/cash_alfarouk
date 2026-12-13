import SwiftUI
import Charts

struct RoyalBucket: Identifiable {
    var id: Date { start }
    let start: Date, end: Date, current: Double, previous: Double
}
struct RoyalAnalysis: View {
    @EnvironmentObject var store: CashStore
    @State private var section = "نظرة عامة"
    @State private var period = "هذا الشهر"
    @State private var from = CashDate.calendar.date(byAdding:.month,value:-1,to:Date())!
    @State private var to = Date()
    private let sections = ["نظرة عامة","الفئات","الجهات","التغذية","المتكرر"]
    private var interval: DateInterval {
        let cal = CashDate.calendar, today = cal.startOfDay(for:Date()), tomorrow = cal.date(byAdding:.day,value:1,to:today)!
        switch period {
        case "7 أيام": return DateInterval(start:cal.date(byAdding:.day,value:-6,to:today)!,end:tomorrow)
        case "90 يومًا": return DateInterval(start:cal.date(byAdding:.day,value:-89,to:today)!,end:tomorrow)
        case "الشهر الماضي": return cal.dateInterval(of:.month,for:cal.date(byAdding:.month,value:-1,to:today)!)!
        case "مخصص": return DateInterval(start:cal.startOfDay(for:min(from,to)),end:cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:max(from,to)))!)
        default: return DateInterval(start:cal.dateInterval(of:.month,for:today)!.start,end:tomorrow)
        }
    }
    private var previousInterval: DateInterval {
        let cal = CashDate.calendar, current = interval
        if period == "هذا الشهر" { let start = cal.date(byAdding:.month,value:-1,to:current.start)!; let days = cal.dateComponents([.day],from:current.start,to:current.end).day ?? 1; return DateInterval(start:start,end:min(current.start,cal.date(byAdding:.day,value:days,to:start)!)) }
        if period == "الشهر الماضي" { return DateInterval(start:cal.date(byAdding:.month,value:-1,to:current.start)!,end:current.start) }
        return DateInterval(start:current.start.addingTimeInterval(-current.duration),end:current.start)
    }
    private var rows: [Movement] { store.rows.filter { $0.date >= interval.start && $0.date < interval.end } }
    private var previous: [Movement] { store.rows.filter { $0.date >= previousInterval.start && $0.date < previousInterval.end } }
    var body: some View {
        RoyalPage(title:"مختبر أموالك",subtitle:"أرقام تفسّر صرفك · نتائج تفتح مصادرها") {
            ScrollView(.horizontal,showsIndicators:false) { HStack { ForEach(sections,id:\.self) { item in Button(item) { section = item }.font(Royal.font(12,bold:true)).padding(.horizontal,15).padding(.vertical,11).foregroundStyle(item == section ? Color.white:Royal.muted).background(item == section ? Color(red:0.12,green:0.37,blue:0.29):Royal.surface,in:Capsule()) } } }
            if section != "التغذية" && section != "المتكرر" {
                NavigationLink { ReportView() } label: { Label("تقرير شهري قابل للحفظ · PDF",systemImage:"square.and.arrow.up").font(Royal.font(13,bold:true)).frame(maxWidth:.infinity).padding(18).background(Royal.soft,in:RoundedRectangle(cornerRadius:18)) }
                Picker("الفترة",selection:$period) { ForEach(["هذا الشهر","7 أيام","الشهر الماضي","90 يومًا","مخصص"],id:\.self) { Text($0) } }.tint(Royal.green)
                if period == "مخصص" { DatePicker("من",selection:$from,displayedComponents:.date); DatePicker("إلى",selection:$to,displayedComponents:.date) }
                Text(interval.start.formatted(date:.abbreviated,time:.omitted) + " — " + interval.end.addingTimeInterval(-1).formatted(date:.abbreviated,time:.omitted)).font(Royal.font(11)).foregroundStyle(Royal.muted)
            }
            switch section {
            case "الفئات": RoyalCategories(rows:rows)
            case "الجهات": RoyalEntitiesAnalysis(rows:rows)
            case "التغذية": RoyalNutrition()
            case "المتكرر": RecurringView(rows:store.rows)
            default: RoyalOverview(rows:rows,previous:previous,interval:interval,previousInterval:previousInterval,showBudget:period == "هذا الشهر")
            }
        }
    }
}
struct RoyalOverview: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement], previous: [Movement], interval: DateInterval, previousInterval: DateInterval
    let showBudget: Bool
    private var expenses: [Movement] { rows.filter { $0.expense > 0 } }
    private var total: Decimal { store.total(rows) }
    private var old: Decimal { store.total(previous) }
    private var days: Int { max(1,CashDate.calendar.dateComponents([.day],from:interval.start,to:interval.end).day ?? 1) }
    var body: some View {
        RoyalChanges(rows:rows,previous:previous)
        NavigationLink { RoyalDetailList(title:"كل الإنفاق في الفترة",rows:expenses) } label: {
            RoyalCard(hero:true) {
                Text("إجمالي الإنفاق").font(Royal.font(14)); RoyalAmount(value:total,size:39)
                Text("\(expenses.count) عملية إنفاق").font(Royal.font(11)).foregroundStyle(.white.opacity(0.7))
                if old > 0 { let change = (total-old)/old*100; Text(store.hideBalance ? "التغير مخفي":(change > 0 ? "ارتفاع ":"انخفاض ")+String(format:"%.1f",abs(NSDecimalNumber(decimal:change).doubleValue))+"٪ عن الفترة السابقة").font(Royal.font(13,bold:true)).foregroundStyle(Royal.gold) }
                else { Text("لا إنفاق مسجل في فترة المقارنة").font(Royal.font(12)) }
                Text("المقارنة: " + previousInterval.start.formatted(date:.abbreviated,time:.omitted) + " — " + previousInterval.end.addingTimeInterval(-1).formatted(date:.abbreviated,time:.omitted)).font(Royal.font(10)).foregroundStyle(.white.opacity(0.65))
                HStack { VStack(alignment:.leading) { Text("متوسط اليوم").font(Royal.font(10)); RoyalAmount(value:total/Decimal(days),size:20) }; Spacer(); VStack(alignment:.leading) { Text("أيام فيها إنفاق").font(Royal.font(10)); Text("\(Set(expenses.map { CashDate.calendar.startOfDay(for:$0.date) }).count) / \(days)").font(.system(size:20,weight:.semibold)) } }
            }
        }.buttonStyle(.plain)
        RoyalCard {
            RoyalDrillRow(title:"الوارد الخارجي",rows:rows.filter(\.incoming),mode:"amount")
            RoyalDrillRow(title:"حركة رصيد جيب",rows:rows.filter { $0.delta("wallet") != 0 },mode:"wallet",value:rows.reduce(0) { $0+$1.delta("wallet") })
        }
        RoyalMonthFocus()
        RoyalComparisonChart(rows:rows,previous:previous,interval:interval,previousInterval:previousInterval)
        RoyalHeading(title:"أين يذهب الإنفاق؟")
        RoyalCategories(rows:rows)
        RoyalHeading(title:"أكثر جهات الإنفاق")
        RoyalEntitiesAnalysis(rows:rows)
        if let largest = expenses.max(by: { $0.expense < $1.expense }) { RoyalCard { RoyalDrillRow(title:"أكبر عملية إنفاق",rows:[largest]) } }
        let unknown = expenses.filter { $0.category == "أخرى" }
        if !unknown.isEmpty { RoyalCard { RoyalDrillRow(title:"\(unknown.count) عمليات تحتاج تصنيفًا",rows:unknown) } }
        if showBudget { RoyalHeading(title:"مساحة ميزانيتك"); RoyalBudgetCard() }
        RoyalHeading(title:"الحوالات والحركات الداخلية")
        RoyalCard {
            RoyalDrillRow(title:"حوالات صادرة",rows:rows.filter { $0.kind == "transfer" },mode:"amount")
            RoyalDrillRow(title:"سحب إلى الكاش",rows:rows.filter { $0.kind == "cash" },mode:"amount")
            RoyalDrillRow(title:"تغذية الحصالات والاسترداد",rows:rows.filter { ["saving","saving_withdrawal"].contains($0.kind) },mode:"amount")
            RoyalDrillRow(title:"مصارفة واردة",rows:rows.filter { $0.kind == "exchange_in" },mode:"amount")
            RoyalDrillRow(title:"مصارفة صادرة",rows:rows.filter { $0.kind == "exchange_out" },mode:"amount")
            RoyalDrillRow(title:"العمولات ضمن المصروف",rows:rows.filter { $0.fee > 0 },value:rows.reduce(0) { $0+$1.fee })
            Text("التحويل والادخار لا يضاعفان المصروف. الحوالة التي تحددها للشراء تدخل الإنفاق مرة واحدة.").font(Royal.font(10)).foregroundStyle(Royal.muted)
        }
    }
}
struct RoyalComparisonChart: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement], previous: [Movement], interval: DateInterval, previousInterval: DateInterval
    @State private var selection: Date?
    private var buckets: [RoyalBucket] {
        let count = min(12,max(1,Int(interval.duration/86400)))
        return (0..<count).map { index in
            let start = interval.start.addingTimeInterval(interval.duration*Double(index)/Double(count))
            let end = interval.start.addingTimeInterval(interval.duration*Double(index+1)/Double(count))
            let priorStart = previousInterval.start.addingTimeInterval(previousInterval.duration*Double(index)/Double(count))
            let priorEnd = previousInterval.start.addingTimeInterval(previousInterval.duration*Double(index+1)/Double(count))
            return RoyalBucket(start:start,end:end,current:NSDecimalNumber(decimal:store.total(rows.filter { $0.date >= start && $0.date < end })).doubleValue,previous:NSDecimalNumber(decimal:store.total(previous.filter { $0.date >= priorStart && $0.date < priorEnd })).doubleValue)
        }
    }
    var body: some View { RoyalCard {
        Text("إيقاع الإنفاق").font(Royal.font(18,bold:true))
        HStack { Label("الفترة الحالية",systemImage:"circle.fill").foregroundStyle(Royal.green); Spacer(); Label("الفترة السابقة",systemImage:"minus").foregroundStyle(Royal.gold) }.font(Royal.font(10))
        if !store.hideBalance {
            Chart {
                ForEach(buckets) { bucket in
                    BarMark(x:.value("التاريخ",bucket.start),y:.value("الحالي",bucket.current)).foregroundStyle(Royal.green.opacity(0.7)).cornerRadius(4)
                    LineMark(x:.value("التاريخ",bucket.start),y:.value("السابق",bucket.previous)).foregroundStyle(Royal.gold).interpolationMethod(.linear)
                }
            }.frame(height:180).chartXSelection(value:$selection)
            if let selection, let bucket = buckets.last(where: { $0.start <= selection }) { RoyalDrillRow(title:"عمليات الفترة المحددة",rows:rows.filter { $0.date >= bucket.start && $0.date < bucket.end }) }
            Text("المس الرسم لاختيار الفترة ثم افتح عملياتها").font(Royal.font(10)).foregroundStyle(Royal.muted)
        } else { Text("الرسم مخفي مع المبالغ").font(Royal.font(12)) }
    } }
}
struct RoyalCategories: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    private var groups: [(String,Decimal)] { Categories.all.map { category in (category,store.total(rows.filter { $0.category == category })) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 } }
    var body: some View { RoyalCard {
        if groups.isEmpty { EmptyLedger() }
        if !store.hideBalance && !groups.isEmpty { Chart(groups,id:\.0) { item in SectorMark(angle:.value("المصروف",NSDecimalNumber(decimal:item.1).doubleValue),innerRadius:.ratio(0.68),angularInset:2).foregroundStyle(by:.value("الفئة",item.0)) }.chartLegend(.hidden).frame(height:155) }
        ForEach(groups,id:\.0) { item in
            VStack(alignment:.leading,spacing:7) {
                RoyalDrillRow(title:item.0,rows:rows.filter { $0.category == item.0 && $0.expense > 0 })
                let ratio = store.total(rows) > 0 ? NSDecimalNumber(decimal:item.1/store.total(rows)).doubleValue:0
                if !store.hideBalance { ProgressView(value:ratio).tint(Royal.green); Text("\(Int(ratio*100))٪ من الإنفاق · \(rows.filter { $0.category == item.0 && $0.expense > 0 }.count) عمليات").font(Royal.font(10)).foregroundStyle(Royal.muted) }
            }
        }
    } }
}
struct RoyalEntitiesAnalysis: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement]
    private var entities: [EntityProfile] { EntityAnalytics.summarize(rows).filter { $0.spent > 0 }.sorted { $0.spent > $1.spent } }
    var body: some View { RoyalCard { ForEach(Array(entities.prefix(10))) { entity in RoyalDrillRow(title:store.hideBalance ? "جهة مخفية":entity.name,rows:entity.rows.filter { $0.expense > 0 }) }; if entities.isEmpty { Text("لا جهات إنفاق مسجلة في الفترة") }; NavigationLink("ملفات المتاجر والأشخاص") { EntitiesView() } } }
}
struct RoyalMonthFocus: View {
    @EnvironmentObject var store: CashStore
    @State private var offset = 0
    private var month: Date { CashDate.calendar.date(byAdding:.month,value:-offset,to:Date())! }
    private var rows: [Movement] { store.rows.filter { CashDate.month($0.date) == CashDate.month(month) } }
    var body: some View { RoyalCard {
        Text("إنترنت · بترول · تغذية").font(Royal.font(17,bold:true))
        HStack { Button("الشهر السابق") { if offset < 120 { offset += 1 } }; Spacer(); Text(CashDate.month(month)); Spacer(); Button("التالي") { offset -= 1 }.disabled(offset == 0) }.font(Royal.font(11))
        RoyalDrillRow(title:"الإنترنت",rows:rows.filter { $0.category == "إنترنت" })
        RoyalDrillRow(title:"البترول",rows:rows.filter { $0.category == "بترول" })
        RoyalDrillRow(title:"تغذيتي",rows:rows.filter(\.nutrition))
        Text("شهر تقويمي مستقل عن فترة الرسم؛ كل مبلغ يفتح عملياته").font(Royal.font(10)).foregroundStyle(Royal.muted)
    } }
}
struct RoyalNutrition: View {
    @EnvironmentObject var store: CashStore
    @State private var offset = 0
    @State private var limit = "0"
    @State private var error: String?
    private var month: Date { CashDate.calendar.date(byAdding:.month,value:-offset,to:Date())! }
    private var rows: [Movement] { store.rows.filter { $0.nutrition && CashDate.month($0.date) == CashDate.month(month) } }
    var body: some View {
        RoyalCard(hero:true) {
            Text("استثمارك في تغذيتك").font(Royal.font(18,bold:true)).foregroundStyle(Royal.gold)
            RoyalAmount(value:store.total(rows),size:36)
            HStack { Button("الشهر السابق") { offset += 1 }; Spacer(); Text(CashDate.month(month)); Spacer(); Button("التالي") { offset -= 1 }.disabled(offset == 0) }.font(Royal.font(11))
            Text("\(rows.count) عمليات معلّمة · جزء من فئات الإنفاق").font(Royal.font(11))
        }
        RoyalCard {
            RoyalDrillRow(title:"التغذية في آخر 7 أيام",rows:store.rows.filter { $0.nutrition && $0.date >= CashDate.calendar.date(byAdding:.day,value:-6,to:CashDate.calendar.startOfDay(for:Date()))! && $0.date <= Date() })
            Text("سقف تغذيتك الشهري").font(Royal.font(17,bold:true)); TextField("السقف",text:$limit).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
            if Money.value(limit) > 0 { HStack { Text("المتبقي"); Spacer(); RoyalAmount(value:Money.value(limit)-store.total(rows)) }; ProgressView(value:min(1,NSDecimalNumber(decimal:store.total(rows)/Money.value(limit)).doubleValue)).tint(Royal.green) }
            Button("حفظ سقف التغذية") { do { let amount = try Money.parse(limit); guard amount >= 0 else { throw CashError.invalid("السقف لا يكون سالبًا") }; var next = store.document, features = next.object("royalFeatures"), budgets = features.object("nutritionBudgets"); budgets[store.currency] = Money.raw(amount); features["nutritionBudgets"] = budgets; next["royalFeatures"] = features; try store.commit(next) } catch { self.error = error.localizedDescription } }
            if let error { Text(error).foregroundStyle(Royal.red) }
        }
        RoyalMonthFocus()
        RoyalCard { Text("مشتريات تغذيتك").font(Royal.font(18,bold:true)); ForEach(rows) { row in NavigationLink { MovementEditor(row:row) } label: { MovementRow(row:row) }.buttonStyle(.plain) }; if rows.isEmpty { Text("افتح حركة وحدد علامة التغذية لتظهر هنا").font(Royal.font(12)).foregroundStyle(Royal.muted) } }
        .onAppear { load() }.onChange(of:store.currency) { _,_ in load() }
    }
    private func load() { limit = store.document.object("royalFeatures").object("nutritionBudgets").string(store.currency,"0") }
}
