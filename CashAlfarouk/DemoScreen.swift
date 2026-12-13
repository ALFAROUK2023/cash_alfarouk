import SwiftUI

@MainActor struct DemoScreen: View {
    @StateObject private var demo: CashStore
    init() {
        let directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("cash_alfarouk_demo")
        let store = CashStore(directory:directory)
        if store.allRows.isEmpty && store.failure == nil {
            var doc = CashStore.empty; doc["demo"] = true
            doc["accounts"] = [["id":"wallet","name":"محفظة جيب","type":"wallet","opening":"20000"],["id":"cash","name":"الكاش","type":"cash","opening":"0"],["id":"savings","name":"الحصالات مجتمعة","type":"saving","opening":"0"]]
            doc["budgets"] = ["YER":"10000","SAR":"0","USD":"0"]
            doc["transactions"] = Categories.all.enumerated().map { index,category -> Object in ["id":"demo-\(index)","kind":"expense","amount":String((index+1)*100),"fee":"0","currency":"YER","category":category,"nutrition":category == "بقالة","time":Int64(Date().addingTimeInterval(Double(-index)*3600).timeIntervalSince1970*1000),"merchant":"جهة تجريبية \(index+1)","description":"بيانات وهمية لفحص الواجهات"] }
            do { try store.commit(doc) } catch { store.failure = error.localizedDescription }
        }
        _demo = StateObject(wrappedValue:store)
    }
    var body: some View { RoyalRootView().environmentObject(demo).safeAreaInset(edge:.top) { Text("مساحة تجريبية · بيانات وهمية مستقلة عن سجلك").font(.caption.bold()).frame(maxWidth:.infinity).padding(10).background(.orange.opacity(0.2)) } }
}
