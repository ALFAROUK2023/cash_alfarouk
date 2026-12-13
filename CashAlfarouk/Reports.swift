import Foundation
import UIKit

enum Reports {
    static func escape(_ text: String) -> String { text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;") }
    static func csv(_ rows: [Movement]) -> Data {
        func cell(_ text: String) -> String {
            let safe = ["=","+","-","@","\t","\r"].contains(where:text.hasPrefix) ? "'" + text : text
            return "\"" + safe.replacingOccurrences(of:"\"",with:"\"\"").replacingOccurrences(of:"\n",with:" ") + "\""
        }
        let header = ["التاريخ","النوع","التصنيف","الجهة","المبلغ","العمولة","العملة","التغذية","المسار"]
        let lines = [header] + rows.map { [CashDate.label($0.date), $0.label, $0.category, $0.merchant, Money.raw($0.amount), Money.raw($0.fee), $0.currency, $0.nutrition ? "نعم":"لا", $0.from + " → " + $0.to] }
        return Data(("\u{feff}" + lines.map { $0.map(cell).joined(separator:",") }.joined(separator:"\r\n")).utf8)
    }
    static func html(_ rows: [Movement], month: String, currency: String) -> Data {
        let body = rows.map { tx in "<tr><td>\(escape(CashDate.label(tx.date)))</td><td>\(escape(tx.label))</td><td>\(escape(tx.category))</td><td>\(escape(tx.merchant))</td><td>\(escape(Money.display(tx.amount,currency)))</td><td>\(tx.nutrition ? "نعم":"لا")</td></tr>" }.joined()
        let total = rows.reduce(Decimal.zero) { $0 + $1.expense }
        return Data("""
        <!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>تقرير alfarouk_cash</title>
        <style>body{font:16px -apple-system,sans-serif;color:#102019;margin:32px}table{border-collapse:collapse;width:100%}td,th{border:1px solid #ccd4ce;padding:10px;text-align:right}h1{color:#205d49}@media print{tr{break-inside:avoid}}</style>
        <h1>alfarouk_cash · \(escape(month))</h1><p>المصروف: \(escape(Money.display(total,currency)))</p><table><thead><tr><th>التاريخ</th><th>النوع</th><th>الفئة</th><th>الجهة</th><th>المبلغ</th><th>التغذية</th></tr></thead><tbody>\(body)</tbody></table></html>
        """.utf8)
    }
    // Genuine OOXML workbook, stored ZIP entries; no formulas, macros or remote resources.
    static func excel(_ rows: [Movement]) throws -> Data {
        var values = [["التاريخ","النوع","التصنيف","الجهة","المبلغ","العمولة","العملة","التغذية","المسار"]]
        values += rows.map { [CashDate.label($0.date), $0.label, $0.category, $0.merchant, Money.raw($0.amount), Money.raw($0.fee), $0.currency, $0.nutrition ? "نعم":"لا", $0.from + " → " + $0.to] }
        let records = values.enumerated().map { r, row in
            "<row r=\"\(r+1)\">" + row.enumerated().map { c,value in "<c r=\"\(String(UnicodeScalar(65+c)!))\(r+1)\" t=\"inlineStr\"><is><t>\(escape(value))</t></is></c>" }.joined() + "</row>"
        }.joined()
        let files = [
            "[Content_Types].xml":"<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/></Types>",
            "_rels/.rels":"<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>",
            "xl/workbook.xml":"<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"التقرير\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels":"<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>",
            "xl/worksheets/sheet1.xml":"<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetViews><sheetView workbookViewId=\"0\" rightToLeft=\"1\"/></sheetViews><sheetData>\(records)</sheetData></worksheet>"
        ]
        return ZIPArchive.store(files.mapValues { Data($0.utf8) })
    }
}
