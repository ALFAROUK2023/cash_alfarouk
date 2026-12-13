import Foundation

// Keyword groups copied from the current Android CategoryClassifier, with its priority/conflict policy.
enum Classification {
    static let groups: [(String, Int, [String])] = [
        ("الجامعة", 130, ["سداد خدمة جامعة العلوم والتكنولوجيا", "رسوم الجامعة", "رسوم جامعة", "رسوم جامعية", "سداد جامعة"]),
        ("إنترنت", 110, ["انترنت", "الانترنت", "النت المنزلي", "واي فاي", "وايفاي", "يمن نت", "عدن نت", "كروت الشبكات", "internet", "wifi", "adsl"]),
        ("مكملات", 100, ["مكملات", "المكملات", "مكمل غذائي", "مكملات غذائية", "للمكملات", "واي بروتين", "نجم البروتين", "بروتين باور هوم", "كرياتين", "كريتين", "whey", "creatine", "supplements", "mass gainer"]),
        ("أخرى", 90, ["تحويل رصيد", "شحن رصيد", "تعبئة رصيد", "تعبئه رصيد", "شحن باقة", "شحن باقه", "تجديد باقة", "تجديد باقه", "باقات الهاتف", "رصيد الهاتف", "رصيد الجوال", "سداد الهاتف المحمول", "رسوم خدمة", "رسوم تحويل", "عمولة تحويل", "سداد الرسوم الدراسية"]),
        ("أكل وشرب", 80, ["كافتيريا", "كافيه", "مقهى", "مطعم", "مطاعم", "المطاعم", "للمطاعم", "بوفيه", "بوفية", "قهوة", "للقهوة", "شاي", "الشاي", "للشاي", "وجبات", "الوجبات", "عصائر", "حلويات", "ايسكريم", "آيس كريم", "فلافل", "بروست", "restaurant", "cafe", "coffee"]),
        ("بقالة", 70, ["توفير ماركت", "سوبر ماركت", "سوبرماركت", "هايبر ماركت", "هايبرماركت", "ماركت", "بقالة", "بقاله", "البقالة", "البقاله", "تموينات", "مواد غذائية", "للمواد الغذائية", "خضار", "فواكه", "مخبز", "مخبوزات", "supermarket", "grocery", "market"]),
        ("بترول", 70, ["بترول", "بنزين", "ديزل", "وقود", "محطة بترول", "محطه بترول", "petrol", "fuel", "gasoline", "diesel"]),
        ("نادي", 70, ["نادي", "النادي", "جيم", "صالة رياضية", "صاله رياضيه", "كمال الاجسام", "gym", "fitness"]),
        ("تسوق", 70, ["ملابس", "للملابس", "احذية", "للاحذية", "عطور", "للعطور", "اكسسوارات", "الاكسسورات", "للهواتف", "الكترونيات", "للالكترونيات", "اجهزة كهربائية", "اثاث", "clothing", "electronics"]),
        ("أخرى", 60, ["يمن موبايل", "يمن موبيل", "سبافون", "سبأفون", "يو تيليكوم", "you telecom"]),
    ]
    static func category(_ description: String) -> String {
        let hay = " " + Categories.normalize(description) + " "
        var best = -1, result = "أخرى", conflict = false
        for (category, priority, words) in groups {
            for word in words {
                let token = Categories.normalize(word)
                if hay.contains(" " + token + " ") || hay.contains(" و" + token + " ") {
                    if priority > best { best = priority; result = category; conflict = false }
                    else if priority == best && result != category { conflict = true }
                }
            }
        }
        return conflict ? "أخرى":result
    }
    static func merchant(_ input: String) -> (name: String, key: String)? {
        let regex = try! NSRegularExpression(pattern:"(?:^|\\s)(?:الى|إلى|لدى|من)\\s+(.+?)(?=\\s+(?:الى|إلى|لدى|من)\\s+|$)")
        for match in regex.matches(in:input,range:NSRange(input.startIndex...,in:input)) {
            guard let range = Range(match.range(at:1),in:input) else { continue }
            var name = String(input[range]).replacingOccurrences(of:"^(?:نقطة|نقطه|حساب|متجر)\\s+",with:"",options:.regularExpression)
            name = name.components(separatedBy:try! NSRegularExpression(pattern:"(?:رقم\\s*(?:العملية|العمليه|المرجع|الحساب)|رص\\s*[:：]|الرصيد\\s*[:：]|للرقم|بمبلغ|\\s[/|]\\s)")).first ?? name
            name = name.components(separatedBy:CharacterSet(charactersIn:"-–—")).first ?? name
            name = name.replacingOccurrences(of:"[()\\[\\]/:：]+$",with:"",options:.regularExpression)
                .replacingOccurrences(of:"\\s*[0-9][0-9\\s.,]*$",with:"",options:.regularExpression).trimmingCharacters(in:.whitespaces)
            let key = Categories.normalize(name)
            let generic = ["متجر","متجر غير معروف","نقطة","نقطه","حساب","ماركت","بقالة","بقاله","مطعم","صيدلية","صيدليه","انترنت","الانترنت","خدمة الانترنت","الشحن والسداد","المحفظة","الحصالة","الحصاله","جيب","رصيد المحفظة","رصيد المحفظه","اليمني","السعودي","الدولار","دولار","ريال يمني","ريال سعودي","دولار امريكي","الريال اليمني","الريال السعودي","محفظتي","حساباتي"]
            if key.filter({ $0.isLetter }).count >= 4 && name.count <= 100 && !key.contains(where: { $0.isNumber }) && !generic.contains(key) { return (name,key) }
        }
        return nil
    }
    static func rule(_ row: Object, rules: [Object]) -> Object? {
        let hay = " " + Categories.normalize(row.string("description")) + " "
        return rules.filter { rule in
            guard rule["enabled"] as? Bool != false else { return false }
            if rule.string("matchType") == "merchant" { return !row.string("merchantKey").isEmpty && row.string("merchantKey") == rule.string("merchantKey") }
            return hay.contains(" " + Categories.normalize(rule.string("keyword")) + " ")
        }.max { a,b in
            let left = (a.string("matchType") == "merchant" ? 1000:0) + Categories.normalize(a.string("keyword")).count
            let right = (b.string("matchType") == "merchant" ? 1000:0) + Categories.normalize(b.string("keyword")).count
            return left < right
        }
    }
}
private extension String {
    func components(separatedBy regex: NSRegularExpression) -> [String] {
        guard let match = regex.firstMatch(in:self,range:NSRange(startIndex...,in:self)), let range = Range(match.range,in:self) else { return [self] }
        return [String(self[..<range.lowerBound]),String(self[range.upperBound...])]
    }
}
