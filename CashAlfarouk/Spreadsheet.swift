import Foundation
import zlib

extension Data {
    func u16(_ n: Int) throws -> Int { guard n >= 0, n + 2 <= count else { throw CashError.invalid("ملف Excel مبتور") }; return Int(self[startIndex+n]) | Int(self[startIndex+n+1]) << 8 }
    func u32(_ n: Int) throws -> Int { try u16(n) | (u16(n+2) << 16) }
    func part(_ n: Int, _ length: Int) throws -> Data { guard n >= 0, length >= 0, n <= count, length <= count-n else { throw CashError.invalid("حدود بيانات Excel غير صالحة") }; return subdata(in:n..<(n+length)) }
    mutating func le(_ value: Int, _ count: Int) { for i in 0..<count { append(UInt8(truncatingIfNeeded:value >> (8*i))) } }
}
enum ZIPArchive {
    static func read(_ data: Data) throws -> [String:Data] {
        guard data.count >= 22 else { throw CashError.invalid("ملف ZIP غير صالح") }
        var end: Int?
        for n in stride(from:data.count-22,through:max(0,data.count-65557),by:-1) { if try data.u32(n) == 0x06054b50 { end = n; break } }
        guard let end, try data.u16(end+4) == 0, try data.u16(end+6) == 0 else { throw CashError.invalid("أرشيف Excel غير مدعوم") }
        let count = try data.u16(end+10); var position = try data.u32(end+16), total = 0; var files: [String:Data] = [:]
        guard count <= 2000 else { throw CashError.invalid("أجزاء Excel أكثر من الحد") }
        for _ in 0..<count {
            guard try data.u32(position) == 0x02014b50 else { throw CashError.invalid("فهرس ZIP تالف") }
            let flags = try data.u16(position+8), method = try data.u16(position+10), compressed = try data.u32(position+20), size = try data.u32(position+24)
            let nameLength = try data.u16(position+28), extra = try data.u16(position+30), comment = try data.u16(position+32), offset = try data.u32(position+42)
            let name = String(data:try data.part(position+46,nameLength),encoding:.utf8) ?? ""
            position += 46 + nameLength + extra + comment
            guard flags & 1 == 0, [0,8].contains(method), size <= 25_000_000, size >= 0, !name.contains(".."), files[name] == nil else { throw CashError.invalid("أرشيف Excel غير آمن أو غير مدعوم") }
            total += size; guard total <= 25_000_000 else { throw CashError.invalid("بيانات Excel أكبر من الحد") }
            guard try data.u32(offset) == 0x04034b50 else { throw CashError.invalid("جزء Excel تالف") }
            let start = try offset + 30 + data.u16(offset+26) + data.u16(offset+28)
            let bytes = try data.part(start,compressed)
            if method == 0 { guard bytes.count == size else { throw CashError.invalid("حجم جزء Excel غير مطابق") }; files[name] = bytes }
            else {
                var stream = z_stream()
                guard inflateInit2_(&stream,-MAX_WBITS,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw CashError.invalid("تعذر فتح ضغط Excel") }
                defer { inflateEnd(&stream) }
                var output = Data(count:max(1,size))
                let status = bytes.withUnsafeBytes { source in output.withUnsafeMutableBytes { target -> Int32 in
                    stream.next_in = UnsafeMutablePointer(mutating:source.bindMemory(to:Bytef.self).baseAddress); stream.avail_in = uInt(bytes.count)
                    stream.next_out = target.bindMemory(to:Bytef.self).baseAddress; stream.avail_out = uInt(max(1,size))
                    return inflate(&stream,Z_FINISH)
                } }
                guard status == Z_STREAM_END, Int(stream.total_out) == size else { throw CashError.invalid("ضغط Excel غير صالح") }
                output.count = size; files[name] = output
            }
            let checksum = files[name]!.withUnsafeBytes { Int(crc32(0,$0.bindMemory(to:Bytef.self).baseAddress,uInt(size))) }
            guard checksum == (try data.u32(position - 46 - nameLength - extra - comment + 16)) else { throw CashError.invalid("جزء Excel تالف؛ فشل فحص CRC") }
        }
        return files
    }
    static func store(_ files: [String:Data]) -> Data {
        var out = Data(), directory = Data()
        for name in files.keys.sorted() {
            let bytes = files[name]!, label = Data(name.utf8), offset = out.count
            let crc = bytes.withUnsafeBytes { Int(crc32(0,$0.bindMemory(to:Bytef.self).baseAddress,uInt(bytes.count))) }
            out.le(0x04034b50,4); out.le(20,2); out.le(0x800,2); out.le(0,2); out.le(0,2); out.le(0,2); out.le(crc,4); out.le(bytes.count,4); out.le(bytes.count,4); out.le(label.count,2); out.le(0,2); out.append(label); out.append(bytes)
            directory.le(0x02014b50,4); directory.le(20,2); directory.le(20,2); directory.le(0x800,2); directory.le(0,2); directory.le(0,2); directory.le(0,2); directory.le(crc,4); directory.le(bytes.count,4); directory.le(bytes.count,4); directory.le(label.count,2); directory.le(0,2); directory.le(0,2); directory.le(0,2); directory.le(0,2); directory.le(0,4); directory.le(offset,4); directory.append(label)
        }
        let offset = out.count; out.append(directory); out.le(0x06054b50,4); out.le(0,2); out.le(0,2); out.le(files.count,2); out.le(files.count,2); out.le(directory.count,4); out.le(offset,4); out.le(0,2); return out
    }
}

final class SheetXML: NSObject, XMLParserDelegate {
    var strings: [String] = [], rows: [[String]] = []
    private var text = "", item = "", cell = "", type = "", column = 0, row = 0, inText = false, inValue = false
    private var error: Error?
    static func parse(_ data: Data, strings: [String] = []) throws -> SheetXML {
        let delegate = SheetXML(); delegate.strings = strings
        // Reject entities/DOCTYPE even on XML parsers that do not resolve external entities by default.
        let prefix = String(decoding:data,as:UTF8.self).uppercased()
        guard !prefix.contains("<!DOCTYPE"), !prefix.contains("<!ENTITY") else { throw CashError.invalid("تعريفات XML غير مسموحة") }
        let parser = XMLParser(data:data); parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), delegate.error == nil else { throw delegate.error ?? CashError.invalid("XML غير صالح") }; return delegate
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        switch name {
        case "si": item = ""
        case "row":
            row = (Int(attributes["r"] ?? "") ?? rows.count+1)-1
            guard row >= 0, row <= 10002 else { error = CashError.invalid("الكشف أكبر من 10000 عملية"); parser.abortParsing(); return }
            while rows.count <= row { rows.append(Array(repeating:"",count:8)) }
        case "c":
            cell = ""; type = attributes["t"] ?? ""; column = 0
            for scalar in (attributes["r"] ?? "").unicodeScalars { if (65...90).contains(scalar.value) { column = column*26 + Int(scalar.value)-64 } else { break } }; column -= 1
        case "f": error = CashError.invalid("لا نقبل الصيغ في كشف الحساب"); parser.abortParsing()
        case "t": inText = true; text = ""
        case "v": inValue = true; text = ""
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText || inValue { text += string; if text.count > 4000 { error = CashError.invalid("خلية أطول من الحد"); parser.abortParsing() } } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "t": item += text; cell += text; inText = false
        case "v": cell = text; inValue = false
        case "si": strings.append(item)
        case "c":
            guard row < rows.count, (0..<8).contains(column) else { return }
            if type == "s" { guard let index = Int(cell), strings.indices.contains(index) else { error = CashError.invalid("نص مرجعي غير صالح"); parser.abortParsing(); return }; cell = strings[index] }
            else if type != "inlineStr" && type != "str" && [3,6].contains(column) && !cell.isEmpty { error = CashError.invalid("التاريخ والمرجع يجب أن يكونا نصًا"); parser.abortParsing(); return }
            rows[row][column] = cell.trimmingCharacters(in:.whitespacesAndNewlines)
        default: break
        }
    }
}

enum XLSReader {
    // Read compound-file BIFF8 streams, shared/continued strings and packed numeric cells.
    static func matrix(_ data: Data) throws -> [[String]] {
        guard try data.part(0,8) == Data([0xd0,0xcf,0x11,0xe0,0xa1,0xb1,0x1a,0xe1]), try data.u16(28) == 0xfffe else { throw CashError.invalid("ملف XLS غير صالح") }
        let shift = try data.u16(30), miniShift = try data.u16(32)
        guard [9,12].contains(shift), miniShift == 6 else { throw CashError.invalid("نسخة XLS غير مدعومة") }
        let sectorSize = 1 << shift
        func sector(_ id: Int) throws -> Data { guard id < 0xfffffffa else { throw CashError.invalid("سلسلة Excel غير صالحة") }; return try data.part((id+1)*sectorSize,sectorSize) }
        var fatIDs = [Int]()
        for n in 0..<109 { let id = try data.u32(76+n*4); if id < 0xfffffffa { fatIDs.append(id) } }
        var difat = try data.u32(68); let difatCount = try data.u32(72)
        guard difatCount <= 2000 else { throw CashError.invalid("فهرس XLS أكبر من الحد") }
        for _ in 0..<difatCount { let block = try sector(difat); for n in 0..<(sectorSize/4-1) { let id = try block.u32(n*4); if id < 0xfffffffa { fatIDs.append(id) } }; difat = try block.u32(sectorSize-4) }
        var fat = [Int]()
        for id in fatIDs { let block = try sector(id); for n in stride(from:0,to:block.count,by:4) { fat.append(try block.u32(n)) } }
        func chain(_ start: Int, _ table: [Int], _ block: (Int) throws -> Data) throws -> Data {
            var id = start, seen = Set<Int>(), out = Data()
            while id < 0xfffffffa { guard table.indices.contains(id), seen.insert(id).inserted, out.count <= 25_000_000 else { throw CashError.invalid("سلسلة XLS تالفة") }; out.append(try block(id)); id = table[id] }; return out
        }
        let directory = try chain(data.u32(48),fat,sector)
        var workbook: (Int,Int)?, root: (Int,Int)?
        for n in stride(from:0,to:directory.count-127,by:128) {
            let length = try directory.u16(n+64); guard length >= 2, length <= 64 else { continue }
            let name = String(data:try directory.part(n,length-2),encoding:.utf16LittleEndian) ?? ""
            let record = (try directory.u32(n+116), try directory.u32(n+120))
            if name == "Workbook" || name == "Book" { workbook = record }; if directory[n+66] == 5 { root = record }
        }
        guard let (start,size) = workbook, size <= 25_000_000 else { throw CashError.invalid("لا يوجد مصنف XLS") }
        let stream: Data
        if size < 4096 {
            guard let root else { throw CashError.invalid("مخزن XLS مفقود") }
            let miniStream = try chain(root.0,fat,sector), miniTable = try chain(data.u32(60),fat,sector)
            var miniFat = [Int](); for n in stride(from:0,to:miniTable.count,by:4) { miniFat.append(try miniTable.u32(n)) }
            stream = try chain(start,miniFat) { try miniStream.part($0*64,64) }.prefix(size)
        } else { stream = try chain(start,fat,sector).prefix(size) }
        return try biff(stream)
    }
    private static func biff(_ data: Data) throws -> [[String]] {
        var p = 0, strings = [String](), matrix = [[String]](), sheetOffset: Int?, sheets = 0
        func unicode(_ bytes: Data, _ start: inout Int) throws -> String {
            let count = try bytes.u16(start); start += 2
            guard start < bytes.count else { throw CashError.invalid("نص XLS مبتور") }
            let flags = Int(bytes[start]); start += 1
            let runs = flags & 8 != 0 ? try bytes.u16(start) : 0; if flags & 8 != 0 { start += 2 }
            let ext = flags & 4 != 0 ? try bytes.u32(start) : 0; if flags & 4 != 0 { start += 4 }
            let width = flags & 1 != 0 ? 2 : 1
            let bytesText = try bytes.part(start,count*width); start += count*width
            let value = String(data:bytesText,encoding:width == 2 ? .utf16LittleEndian : .isoLatin1) ?? ""
            start += runs*4 + ext; guard start <= bytes.count else { throw CashError.invalid("نص XLS ممتد غير مدعوم؛ صدّر XLSX") }; return value
        }
        while p+4 <= data.count {
            let type = try data.u16(p), length = try data.u16(p+2), record = try data.part(p+4,length); p += 4+length
            if type == 0x85 { sheets += 1; if sheetOffset == nil { sheetOffset = try record.u32(0) } }
            if type == 0xfc {
                var chunks = [record]
                while p+4 <= data.count { guard try data.u16(p) == 0x3c else { break }; let count = try data.u16(p+2); chunks.append(try data.part(p+4,count)); p += 4+count }
                strings = try BIFFStrings.read(chunks)
            }
            if let offset = sheetOffset, p >= offset { break }
        }
        guard sheets == 1, let offset = sheetOffset else { throw CashError.invalid("يدعم الاستيراد ورقة واحدة فقط") }; p = offset
        while p+4 <= data.count {
            let type = try data.u16(p), length = try data.u16(p+2), record = try data.part(p+4,length); p += 4+length
            if type == 0x0a { break }
            guard [0xfd,0x203,0x27e,0x204,0x06,0x0bd].contains(type) else { continue }
            let row = try record.u16(0), column = try record.u16(2)
            guard row <= 10002 else { throw CashError.invalid("الكشف أكبر من 10000 عملية") }; if column >= 8 { continue }
            if type == 0x06 { throw CashError.invalid("لا نقبل صيغ Excel") }
            while matrix.count <= row { matrix.append(Array(repeating:"",count:8)) }
            func rk(_ bits: UInt32) throws -> String {
                var number = bits & 2 != 0 ? Double(Int32(bitPattern:bits) >> 2) : Double(bitPattern:UInt64(bits & 0xfffffffc) << 32)
                if bits & 1 != 0 { number /= 100 }; guard number.isFinite else { throw CashError.invalid("قيمة Excel غير صالحة") }; return NSDecimalNumber(value:number).stringValue
            }
            if type == 0x0bd {
                let last = try record.u16(record.count-2)
                guard last >= column, record.count == 6 + (last-column+1)*6 else { throw CashError.invalid("خلايا XLS المضغوطة تالفة") }
                for col in column...last where col < 8 { guard ![3,6].contains(col) else { throw CashError.invalid("التاريخ والمرجع يجب أن يكونا نصًا") }; matrix[row][col] = try rk(UInt32(record.u32(6+(col-column)*6))) }
                continue
            }
            var value = ""
            if type == 0xfd { let index = try record.u32(6); guard strings.indices.contains(index) else { throw CashError.invalid("نص XLS مفقود") }; value = strings[index] }
            else if type == 0x204 { var cursor = 6; value = try unicode(record,&cursor) }
            else {
                guard ![3,6].contains(column) else { throw CashError.invalid("التاريخ والمرجع يجب أن يكونا نصًا") }
                var n: Double
                if type == 0x203 { let low = try record.u32(6), high = try record.u32(10); n = Double(bitPattern:UInt64(low) | UInt64(high) << 32) }
                else { let bits = UInt32(try record.u32(6)); n = bits & 2 != 0 ? Double(Int32(bitPattern:bits) >> 2) : Double(bitPattern:UInt64(bits & 0xfffffffc) << 32); if bits & 1 != 0 { n /= 100 } }
                guard n.isFinite else { throw CashError.invalid("قيمة Excel غير صالحة") }; value = NSDecimalNumber(value:n).stringValue
            }
            matrix[row][column] = value
        }
        return matrix
    }
}

private final class BIFFStrings {
    let chunks: [Data]
    var chunk = 0, position = 0
    init(_ chunks: [Data]) { self.chunks = chunks }
    func byte() throws -> UInt8 {
        while chunk < chunks.count && position >= chunks[chunk].count { chunk += 1; position = 0 }
        guard chunk < chunks.count else { throw CashError.invalid("نصوص XLS مبتورة") }
        defer { position += 1 }; return chunks[chunk][position]
    }
    func number(_ count: Int) throws -> Int { var n = 0; for i in 0..<count { n |= Int(try byte()) << (i*8) }; return n }
    static func read(_ chunks: [Data]) throws -> [String] {
        let reader = BIFFStrings(chunks); _ = try reader.number(4); let count = try reader.number(4)
        guard count <= 100_000 else { throw CashError.invalid("نصوص XLS أكثر من الحد") }
        var strings = [String]()
        for _ in 0..<count {
            let length = try reader.number(2), flags = try reader.number(1)
            guard length <= 4000 else { throw CashError.invalid("خلية XLS أطول من الحد") }
            let runs = flags & 8 != 0 ? try reader.number(2):0, ext = flags & 4 != 0 ? try reader.number(4):0
            guard ext <= 1_000_000 else { throw CashError.invalid("تنسيق نص XLS أكبر من الحد") }
            var wide = flags & 1 != 0, units = [UInt16]()
            for _ in 0..<length {
                if reader.chunk < chunks.count && reader.position == chunks[reader.chunk].count {
                    reader.chunk += 1; reader.position = 0; wide = try reader.number(1) & 1 != 0
                }
                let low = UInt16(try reader.byte()); let high = wide ? UInt16(try reader.byte()):0
                units.append(low | high << 8)
            }
            for _ in 0..<(runs*4+ext) { _ = try reader.byte() }
            strings.append(String(decoding:units,as:UTF16.self))
        }
        return strings
    }
}
