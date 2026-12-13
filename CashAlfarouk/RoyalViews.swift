import SwiftUI
import Charts

enum Royal {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let background = adaptive(0xF5F2EA, 0x0E1C18)
    static let surface = adaptive(0xFFFFFF, 0x182A25)
    static let soft = adaptive(0xE9EEE2, 0x233B30)
    static let ink = adaptive(0x18372C, 0xF2EFDF)
    static let muted = adaptive(0x63766A, 0xACBBB1)
    static let line = adaptive(0xDFDFCF, 0x30483C)
    static let green = adaptive(0x24634C, 0x9ADBB9)
    static let gold = Color(red: 0.85, green: 0.74, blue: 0.49)
    static let red = adaptive(0xA84E39, 0xF2AB92)
    static func font(_ size: CGFloat, bold: Bool = false) -> Font { let scale = UserDefaults.standard.double(forKey:"royal_scale"); return .custom(bold ? "IBMPlexSansArabic-SemiBold" : "IBMPlexSansArabic-Regular", size: size * (scale >= 1 && scale <= 1.3 ? scale:1), relativeTo: .body) }
    static func icon(_ row: Movement) -> String {
        switch row.category {
        case "بترول": return "fuelpump"
        case "إنترنت": return "wifi"
        case "الجامعة": return "graduationcap"
        case "نادي": return "dumbbell"
        case "مكملات": return "pills"
        case "أكل وشرب": return "fork.knife"
        case "بقالة", "تسوق": return "bag"
        default: return row.kind == "saving" || row.kind == "saving_withdrawal" ? "banknote" : row.incoming ? "arrow.down.left" : "arrow.up.right"
        }
    }
}
struct RoyalCard<Content: View>: View {
    var hero = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 15) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .background {
                if hero { LinearGradient(colors: [Color(red: 0.09, green: 0.24, blue: 0.19), Palette.hero], startPoint: .topTrailing, endPoint: .bottomLeading) }
                else { Royal.surface }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(hero ? Royal.gold.opacity(0.25) : Royal.line, lineWidth: 1))
            .foregroundStyle(hero ? Color.white : Royal.ink)
    }
}
struct RoyalPage<Content: View>: View {
    let title: String, subtitle: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) { Text(title).font(Royal.font(29, bold: true)); Text(subtitle).font(Royal.font(12)).foregroundStyle(Royal.muted) }.padding(.vertical, 10)
                content
            }.padding(20)
        }.background(Royal.background)
    }
}
struct RoyalHeading: View {
    let title: String
    var body: some View { Text(title).font(Royal.font(20, bold: true)).padding(.top, 8) }
}
struct RoyalAmount: View {
    @EnvironmentObject var store: CashStore
    let value: Decimal
    var size: CGFloat = 25
    var body: some View { Text(store.hideBalance ? "••••••" : Money.display(value, store.currency)).font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1) }
}
struct RoyalMetric: View {
    let title: String, symbol: String
    let value: Decimal
    var body: some View { RoyalCard { HStack { Text(title).font(Royal.font(12)).foregroundStyle(Royal.muted); Spacer(); Image(systemName: symbol).foregroundStyle(Royal.green) }; RoyalAmount(value: value, size: 23) } }
}
struct RoyalRootView: View {
    @EnvironmentObject var store: CashStore
    @State private var tab = 0
    @AppStorage("royal_scale") private var scale = 1.0
    init(initialTab: Int = 0) { _tab = State(initialValue: initialTab) }
    private let labels = ["الرئيسية", "الحركة", "التحليل", "حساباتي", "الإعدادات"]
    private let symbols = ["house", "list.bullet.rectangle", "chart.bar", "wallet.pass", "slider.horizontal.3"]
    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 1: RoyalMovements()
                case 2: RoyalAnalysis()
                case 3: RoyalAccounts()
                case 4: RoyalSettings()
                default: RoyalHome()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { dock }
            .background(Royal.background)
        }
        .tint(Royal.green).font(Royal.font(15 * CGFloat(scale))).foregroundStyle(Royal.ink)
        .task { await store.checkBudgets() }
    }
    private var header: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image("AppEmblem").resizable().scaledToFit().frame(width: 45, height: 45).clipShape(RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) { Text("الفاروق كاش").font(Royal.font(20, bold: true)); Text("PRIVATE FINANCE / ALFAROUK").font(.system(size: 8, weight: .medium)).tracking(1.5).foregroundStyle(Royal.muted) }
                Spacer()
                Button { store.hideBalance.toggle() } label: { Image(systemName: store.hideBalance ? "eye.slash" : "eye").frame(width: 42, height: 42).background(Royal.surface, in: RoundedRectangle(cornerRadius: 15)) }.accessibilityLabel("إظهار أو إخفاء المبالغ")
            }
            HStack(spacing: 8) {
                ForEach(Money.codes, id: \.self) { code in
                    Button { store.currency = code } label: { Text((code == "YER" ? "يمني" : code == "SAR" ? "سعودي" : "دولار") + " · " + code).font(Royal.font(12, bold: true)).frame(maxWidth: .infinity).padding(.vertical, 11).foregroundStyle(store.currency == code ? Color.white : Royal.muted).background(store.currency == code ? Color(red: 0.12, green: 0.37, blue: 0.29) : Royal.surface, in: Capsule()) }
                }
            }
        }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12).background(Royal.background)
    }
    private var dock: some View {
        HStack(spacing: 2) {
            ForEach(0..<5) { index in
                Button { withAnimation(.easeOut(duration: 0.15)) { tab = index } } label: {
                    VStack(spacing: 6) {
                        Image(systemName: symbols[index]).font(.system(size: 21)).frame(width: 45, height: 32).foregroundStyle(tab == index ? Palette.hero : Royal.muted).background(tab == index ? Royal.gold : .clear, in: RoundedRectangle(cornerRadius: 13))
                        Text(labels[index]).font(Royal.font(10, bold: tab == index)).foregroundStyle(tab == index ? Royal.ink : Royal.muted)
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                }.accessibilityAddTraits(tab == index ? .isSelected : [])
            }
        }.padding(6).background(Royal.surface, in: RoundedRectangle(cornerRadius: 28)).overlay(RoundedRectangle(cornerRadius: 28).stroke(Royal.line)).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 5).background(Royal.background)
    }
}

struct RoyalHome: View {
    @EnvironmentObject var store: CashStore
    private var month: [Movement] { store.monthRows }
    private var latest: Movement? { store.rows.first { !$0.raw.string("balance").isEmpty } }
    private var unknown: [Movement] { store.rows.filter { $0.expense > 0 && $0.category == "أخرى" } }
    var body: some View {
        RoyalPage(title: "ثروتك، تحت نظرك", subtitle: Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · كل حركة في مكانها") {
            RoyalCard(hero: true) {
                HStack { Text("رصيد محفظة جيب"); Spacer(); Image(systemName: "eye") }.font(Royal.font(13))
                if let latest { RoyalAmount(value: Money.value(latest.raw.string("balance")), size: 38); Text("آخر رصيد مسجل · " + CashDate.label(latest.date)).font(Royal.font(10)).foregroundStyle(.white.opacity(0.65)) }
                else { Text("—").font(.system(size: 40)); Text("استورد كشف جيب لتظهر نقطة رصيد موثوقة").font(Royal.font(11)) }
                HStack { Text("الاستيراد من جيب").font(Royal.font(11)).padding(8).background(.white.opacity(0.1), in: Capsule()); Spacer(); Image(systemName: "doc.text") }.foregroundStyle(Royal.gold)
            }
            HStack(spacing: 12) { RoyalMetric(title: "الوارد · هذا الشهر", symbol: "arrow.down.left", value: month.filter(\.incoming).reduce(0) { $0 + $1.amount }); RoyalMetric(title: "المصروف · هذا الشهر", symbol: "arrow.up.right", value: store.total(month)) }
            RoyalHeading(title: "نبض الشهر")
            RoyalCard { ForEach(["إنترنت", "بترول", "التغذية"], id: \.self) { category in
                RoyalDrillRow(title: category, rows: month.filter { category == "التغذية" ? $0.nutrition : $0.category == category })
            }; Text("التغذية جزء من فئات إنفاقك وتُحسب مرة واحدة").font(Royal.font(10)).foregroundStyle(Royal.muted) }
            RoyalChanges(rows: month, previous: RoyalPeriods.previousMonthRows(store.rows))
            RoyalCard {
                Text("أدوات تفهم سجلك").font(Royal.font(17, bold: true))
                NavigationLink { SmartSearchView() } label: { Label("اسأل سجلك", systemImage: "magnifyingglass") }
                NavigationLink { EntitiesView() } label: { Label("المتاجر والأشخاص", systemImage: "person.2") }
                NavigationLink { BudgetView() } label: { Label("ميزانيات الفئات", systemImage: "chart.pie") }
                NavigationLink { PlanningView() } label: { Label("الديون وأهداف الادخار", systemImage: "target") }
                NavigationLink { IntegrityView() } label: { Label("اكتمال السجل والكشوف", systemImage: "checkmark.shield") }
            }
            if !unknown.isEmpty { NavigationLink { RoyalDetailList(title: "تحتاج تصنيفك", rows: unknown) } label: { RoyalCard { Label("\(unknown.count) عمليات تحتاج تصنيفك", systemImage: "clock").foregroundStyle(Royal.gold) } }.buttonStyle(.plain) }
            RoyalCard { Text("سجلك يبدأ من هنا").font(Royal.font(17, bold: true)); Text("استورد كشف جيب PDF أو الصق رسالة عملية. بياناتك تُقرأ محليًا وتظهر المعاينة قبل الحفظ.").font(Royal.font(12)).foregroundStyle(Royal.muted); NavigationLink { TransferView() } label: { Label("استيراد كشف أو رسالة", systemImage: "square.and.arrow.down") } }
            RoyalHeading(title: "حساباتك ومطابقة الرصيد")
            NavigationLink { RoyalAccounts() } label: { RoyalCard { HStack { Text("جيب · الكاش · الحصالات"); Spacer(); Image(systemName: "chevron.left") } } }.buttonStyle(.plain)
            RoyalHeading(title: "خطة هذا الشهر")
            RoyalBudgetCard()
            let week = WeeklyComparison.build(allRows: store.rows, offset: 0)
            NavigationLink { WeeklyView() } label: { RoyalCard { Text("ملخص أسبوعك").font(Royal.font(17, bold: true)); RoyalAmount(value: week.currentTotal); Text("مقابل " + (store.hideBalance ? "••••" : Money.display(week.previousTotal, store.currency)) + " في الأيام السبعة السابقة").font(Royal.font(11)).foregroundStyle(Royal.muted) } }.buttonStyle(.plain)
            HStack { RoyalHeading(title: "آخر الحركات"); Spacer(); NavigationLink("عرض الكل") { RoyalMovements() }.font(Royal.font(11)) }
            RoyalCard { if store.rows.isEmpty { EmptyLedger() }; ForEach(Array(store.rows.prefix(3))) { row in NavigationLink { MovementEditor(row: row) } label: { MovementRow(row: row) }.buttonStyle(.plain) } }
        }
    }
}
struct RoyalBudgetCard: View {
    @EnvironmentObject var store: CashStore
    private var used: Decimal { store.total(store.monthRows) }
    var body: some View { RoyalCard {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 9) {
                Text(store.budget > 0 ? "المتبقي من ميزانيتك" : "ميزانية على مقاسك").font(Royal.font(12)).foregroundStyle(Royal.muted)
                if store.budget > 0 { RoyalAmount(value: max(0, store.budget - used)); if used > store.budget { Text("تجاوز: " + (store.hideBalance ? "••••" : Money.display(used - store.budget, store.currency))).font(Royal.font(11)).foregroundStyle(Royal.red) } }
                else { Text("حدد خطتك للشهر").font(Royal.font(20, bold: true)) }
            }; Spacer()
            ZStack {
                Circle().stroke(Royal.line, lineWidth: 7)
                Circle().trim(from: 0, to: store.budget > 0 ? min(1, NSDecimalNumber(decimal: used / store.budget).doubleValue) : 0).stroke(used > store.budget ? Royal.red : Royal.green, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(store.hideBalance ? "••" : store.budget > 0 ? "\(Int(NSDecimalNumber(decimal: used / store.budget * 100).doubleValue))٪" : "—").font(Royal.font(16, bold: true))
            }.frame(width: 76, height: 76)
        }
        if store.budget > used { let days = max(1, (CashDate.calendar.range(of: .day, in: .month, for: Date())?.count ?? 30) - CashDate.calendar.component(.day, from: Date()) + 1); HStack { Text("المتاح يوميًا لبقية الشهر").font(Royal.font(11)); Spacer(); RoyalAmount(value: (store.budget - used) / Decimal(days), size: 16) } }
        NavigationLink("تعديل ميزانية الشهر والفئات") { BudgetView() }.font(Royal.font(12))
    } }
}
struct RoyalDrillRow: View {
    @EnvironmentObject var store: CashStore
    let title: String, rows: [Movement]
    var mode = "expense"
    var value: Decimal? = nil
    var body: some View { NavigationLink { RoyalDetailList(title: title, rows: rows, mode: mode) } label: { HStack { Text(title).font(Royal.font(13)); Spacer(); RoyalAmount(value: value ?? (mode == "expense" ? store.total(rows) : rows.reduce(0) { $0 + $1.amount }), size: 18); Image(systemName: "chevron.left").font(.caption2).foregroundStyle(Royal.muted) }.padding(.vertical, 5) }.buttonStyle(.plain) }
}
struct RoyalDetailList: View {
    @EnvironmentObject var store: CashStore
    let title: String, rows: [Movement]
    var mode = "expense"
    var body: some View { List { Section("\(rows.count) عملية") { RoyalAmount(value: mode == "expense" ? store.total(rows) : mode == "wallet" ? rows.reduce(0) { $0 + $1.delta("wallet") } : rows.reduce(0) { $0 + $1.amount }); ForEach(rows) { row in NavigationLink { MovementEditor(row: row) } label: { MovementRow(row: row) } }; if rows.isEmpty { EmptyLedger() } } }.navigationTitle(title).toolbar(.visible, for: .navigationBar) }
}
enum RoyalPeriods {
    static func previousMonthRows(_ rows: [Movement], now: Date = Date()) -> [Movement] {
        let cal = CashDate.calendar, start = cal.dateInterval(of: .month, for: now)!.start
        let previous = cal.date(byAdding: .month, value: -1, to: start)!
        let days = cal.component(.day, from: now)
        let end = min(start, cal.date(byAdding: .day, value: days, to: previous)!)
        return rows.filter { $0.date >= previous && $0.date < end }
    }
}
struct RoyalChanges: View {
    @EnvironmentObject var store: CashStore
    let rows: [Movement], previous: [Movement]
    private var increases: [(String, Decimal)] { Categories.all.map { cat in (cat, store.total(rows.filter { $0.category == cat }) - store.total(previous.filter { $0.category == cat })) }.sorted { $0.1 > $1.1 } }
    var body: some View { RoyalCard {
        Text("قراءة في أرقامك").font(Royal.font(17, bold: true))
        if let top = increases.first, top.1 > 0 {
            RoyalDrillRow(title: "أكبر زيادة مسجلة: " + top.0, rows: rows.filter { $0.category == top.0 }, value: top.1)
            Text("المقارنة من السجل المتاح؛ اضغط لمراجعة العمليات وراء الفرق").font(Royal.font(11)).foregroundStyle(Royal.muted)
        } else { Text("لا زيادة موجبة في الفئات خلال المقارنة").font(Royal.font(12)).foregroundStyle(Royal.muted) }
        if let entity = EntityAnalytics.summarize(rows).filter({ $0.spent > 0 }).max(by: { $0.spent < $1.spent }) { RoyalDrillRow(title: store.hideBalance ? "جهة الإنفاق مخفية" : "الجهة الأبرز: " + entity.name, rows: entity.rows.filter { $0.expense > 0 }) }
    } }
}
