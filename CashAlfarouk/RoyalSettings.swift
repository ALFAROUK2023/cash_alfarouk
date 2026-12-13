import SwiftUI

struct RoyalSettings: View {
    @EnvironmentObject var store: CashStore
    @State private var message: String?
    var body: some View {
        RoyalPage(title:"مركز التحكم",subtitle:"تجربة على ذوقك · بيانات تبقى تحت سيطرتك") {
            RoyalCard(hero:true) { Text("ALFAROUK CASH").font(.system(size:25,weight:.semibold)).tracking(1); Text("خصوصيتك أولًا · قراءة محلية · iOS 0.2.0").font(Royal.font(11)).foregroundStyle(Royal.gold) }
            RoyalHeading(title:"المظهر والخصوصية")
            RoyalCard {
                NavigationLink { RoyalAppearance() } label: { RoyalSettingsRow(title:"المظهر وحجم الخط",detail:"ملكي داكن · عاجي فاتح · حسب النظام",symbol:"paintpalette") }
                Divider()
                NavigationLink { RoyalSecurity() } label: { RoyalSettingsRow(title:"قفل البصمة وحماية المعاينة",detail:store.biometricLock ? "قفل الجهاز مفعّل":"اختر حماية الدخول",symbol:"lock.shield") }
                Divider()
                Button { store.hideBalance.toggle() } label: { RoyalSettingsRow(title:"إخفاء المبالغ",detail:store.hideBalance ? "المبالغ مخفية":"المبالغ ظاهرة",symbol:store.hideBalance ? "eye.slash":"eye") }.buttonStyle(.plain)
            }
            RoyalHeading(title:"جيب وجاهزية السجل")
            RoyalCard {
                NavigationLink { TransferView() } label: { RoyalSettingsRow(title:"استيراد كشف أو رسالة جيب",detail:"PDF · Excel · لصق نص الإشعار",symbol:"doc.text") }
                Divider()
                NavigationLink { IntegrityView() } label: { RoyalSettingsRow(title:"اكتمال السجل والكشوف",detail:"\(store.document.objects("pendingStatements").count) مؤجلة للمطابقة",symbol:"checkmark.shield") }
                Divider()
                NavigationLink { RoyalHealth() } label: { RoyalSettingsRow(title:"فحص جاهزية التطبيق",detail:"السجل والمصادر وآخر نسخة جُهزت للمشاركة",symbol:"waveform.path.ecg") }
            }
            RoyalHeading(title:"التصنيف والخطط")
            RoyalCard {
                NavigationLink { RulesView() } label: { RoyalSettingsRow(title:"ذاكرة المتاجر والتصنيفات",detail:"10 تصنيفات · \(store.rules.count) قواعد",symbol:"bag") }
                Divider()
                NavigationLink { BudgetView() } label: { RoyalSettingsRow(title:"ميزانية الشهر والفئات",detail:"السقوف والتنبيهات المحلية",symbol:"chart.pie") }
                Divider()
                NavigationLink { PlanningView() } label: { RoyalSettingsRow(title:"الديون وأهداف الادخار",detail:"ما لك وما عليك وأهدافك المالية",symbol:"target") }
                Divider()
                NavigationLink { RoyalPage(title:"خطة التغذية",subtitle:"تتبع شهري مستقل") { RoyalNutrition() }.toolbar(.visible,for:.navigationBar) } label: { RoyalSettingsRow(title:"خطة التغذية",detail:"المستخدم والسقف الشهري والمتبقي",symbol:"fork.knife") }
                Divider()
                NavigationLink { RoyalPage(title:"المدفوعات المتكررة",subtitle:"اقتراحات من السجل وليست استحقاقات") { RecurringView(rows:store.rows) }.toolbar(.visible,for:.navigationBar) } label: { RoyalSettingsRow(title:"المدفوعات المتكررة",detail:"تأكيد الأنماط أو تجاهلها",symbol:"clock.arrow.circlepath") }
            }
            RoyalHeading(title:"النسخ والتقارير")
            RoyalCard {
                NavigationLink { TransferView() } label: { RoyalSettingsRow(title:"النسخ الاحتياطية والاسترجاع",detail:"نسخة محمية ومعاينة قبل الدمج أو الاستبدال",symbol:"externaldrive.badge.checkmark") }
                Divider()
                NavigationLink { ReportView() } label: { RoyalSettingsRow(title:"التقرير الشهري",detail:"PDF عربي · Excel · CSV · HTML",symbol:"doc.richtext") }
                Divider()
                Button { do { try store.undoOrganization(); message = "تم التراجع عن التنظيم مع إبقاء الحركات الجديدة" } catch { message = error.localizedDescription } } label: { RoyalSettingsRow(title:"آخر تعديل تنظيمي",detail:store.organizationUndo == nil ? "لا توجد نقطة تراجع":"نقطة تراجع متاحة",symbol:"arrow.uturn.backward") }.buttonStyle(.plain).disabled(store.organizationUndo == nil)
                if store.canUndo { NavigationLink("إدارة نقطة الاسترجاع العامة") { SettingsView() } }
            }
            RoyalHeading(title:"المساعدة")
            RoyalCard {
                NavigationLink { RoyalPrivacy() } label: { RoyalSettingsRow(title:"كيف تُقرأ بياناتي؟",detail:"المعالجة والنسخ والمشاركة",symbol:"hand.raised") }
                if !store.document.flag("demo") { NavigationLink { DemoScreen() } label: { RoyalSettingsRow(title:"استكشاف ببيانات تجريبية",detail:"نسخة معزولة لا تغيّر سجلك الحقيقي",symbol:"sparkles") } }
                Text("المبالغ والعملات والتواريخ والأنواع الأصلية للقراءة فقط. التطبيق لا يرسل حوالات ولا يتصل بحساب جيب.").font(Royal.font(11)).foregroundStyle(Royal.muted)
            }
            if let message { Text(message).font(Royal.font(12)).foregroundStyle(Royal.green) }
        }
    }
}
struct RoyalSettingsRow: View {
    let title: String, detail: String, symbol: String
    var body: some View { HStack(spacing:12) { Image(systemName:symbol).frame(width:34,height:34).foregroundStyle(Royal.green).background(Royal.soft,in:RoundedRectangle(cornerRadius:11)); VStack(alignment:.leading,spacing:6) { Text(title).font(Royal.font(13,bold:true)).foregroundStyle(Royal.ink); Text(detail).font(Royal.font(10)).foregroundStyle(Royal.muted) }; Spacer(minLength:3); Image(systemName:"chevron.left").font(.caption2).foregroundStyle(Royal.muted) }.padding(.vertical,5) }
}
struct RoyalAppearance: View {
    @EnvironmentObject var store: CashStore
    @AppStorage("royal_scale") private var scale = 1.0
    var body: some View { Form {
        Picker("المظهر",selection:$store.appearance) { Text("ملكي داكن").tag("dark"); Text("عاجي فاتح").tag("light"); Text("حسب النظام").tag("system") }
        Picker("حجم الخط",selection:$scale) { Text("قياسي").tag(1.0); Text("أكبر 10٪").tag(1.1); Text("أكبر 20٪").tag(1.2); Text("أكبر 30٪").tag(1.3) }
        Text("تُطبق إعداداتك محليًا دون تغيير بيانات السجل")
    }.navigationTitle("على ذوقك").toolbar(.visible,for:.navigationBar) }
}
struct RoyalSecurity: View {
    @EnvironmentObject var store: CashStore
    @State private var message: String?
    var body: some View { Form {
        Toggle("Face ID / رمز الجهاز",isOn:Binding(get:{ store.biometricLock },set:{ enabled in Task { if enabled { if !(await store.enableLock()) { message = "لم يُفعّل القفل" } } else { await store.unlock(); if store.unlocked { store.biometricLock = false } } } }))
        Text("تحقق Apple يحمي الدخول. تُحجب معاينة التطبيق عند مغادرته، ولا تُخزن بصمتك أو رمز الجهاز داخل التطبيق.")
        Text("لا يوفّر iOS منعًا عامًا لكل لقطات الشاشة. النسخ المصدرة تحتاج اختيار التشفير لحماية محتواها.").font(.caption).foregroundStyle(.secondary)
        if let message { Text(message) }
    }.navigationTitle("حماية سجلك").toolbar(.visible,for:.navigationBar) }
}
struct RoyalHealth: View {
    @EnvironmentObject var store: CashStore
    var body: some View { Form {
        LabeledContent("السجل",value:store.failure == nil ? "جاهز":"يحتاج مراجعة")
        LabeledContent("العمليات",value:String(store.allRows.count)); LabeledContent("قواعد التصنيف",value:String(store.rules.count))
        LabeledContent("الكشوف",value:String(store.document.objects("statementJournal").count)); LabeledContent("المؤجلات",value:String(store.document.objects("pendingStatements").count))
        LabeledContent("آخر نسخة جُهزت للمشاركة",value:store.lastBackup.isEmpty ? "لم تُجهز نسخة":store.lastBackup)
        Text("وقت التجهيز لا يثبت حفظ الملف في الوجهة. أكمل «حفظ في الملفات» من نافذة المشاركة.").font(.caption)
        Text("على iPhone تُستورد كشوف PDF وExcel أو يُلصق نص العملية؛ لا توجد قراءة لإشعارات تطبيق آخر ولا مزامنة مباشرة مع جيب.")
    }.navigationTitle("جاهزية التطبيق").toolbar(.visible,for:.navigationBar) }
}
struct RoyalPrivacy: View {
    var body: some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        Text("بياناتك تبقى على جهازك").font(Royal.font(25,bold:true))
        Text("تُقرأ الكشوف والرسائل محليًا. لا تُرسل إلى خادم، ولا نطلب كلمة مرور جيب أو ننفّذ معاملات مالية.")
        Text("PDF: نقرأ النص داخل خلايا الجدول الظاهرة، ونراجع اتجاه المبالغ وتسلسل الرصيد والمراجع. الحالات غير الواضحة تُرفض أو تُعرض للمراجعة قبل أي حفظ.")
        Text("الأرصدة والتحليلات تخص السجل المتاح والعملة المختارة؛ تطابق الرصيد لا يثبت اكتمال كل العمليات، والوارد ليس بالضرورة دخلًا مكتسبًا.")
        Text("يمكنك إنشاء نسخة JSON مشفرة. تقرير PDF وExcel وCSV وHTML ملفات تحتوي معلومات مالية فعلية؛ اختر وجهة الحفظ والمشاركة المناسبة.")
    }.padding(24) }.background(Royal.background).navigationTitle("كيف تُقرأ بياناتي؟").toolbar(.visible,for:.navigationBar) }
}
