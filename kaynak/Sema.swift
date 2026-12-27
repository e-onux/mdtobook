import AppKit

// Mermaid akış şemalarını (flowchart / graph) kitaba uygun SVG'ye çevirir.
// Tanınmayan bir yazım görülürse nil döner; çağıran kodu olduğu gibi basar.

struct Sema {
    enum Bicim { case kutu, yuvarlak, hap, daire, baklava, altigen }
    struct Dugum { var satirlar: [String]; var bicim: Bicim }
    struct Ok { var a: Int; var b: Int; var yazi: String; var kesik = false; var kalin = false; var uc = true; var bas = false; var gizli = false }

    private(set) var yon = "TD"
    private(set) var dugumler: [Dugum] = []
    private(set) var oklar: [Ok] = []
    private var sira: [String: Int] = [:]

    static func semaMi(_ dil: String?, _ kod: String) -> Bool {
        if dil?.lowercased().hasPrefix("mermaid") == true { return true }
        return kod.range(of: #"^\s*(flowchart|graph)\s+(TB|TD|BT|LR|RL)\b"#, options: .regularExpression) != nil
    }

    static func svg(_ kod: String) -> String? {
        var s = Sema()
        guard s.oku(kod), !s.dugumler.isEmpty else { return nil }
        let r = s.ciz(s.yon)
        // Yana akan uzun şema A5'e sığarken okunmaz hâle geliyorsa aşağı doğru dizilir.
        if ["LR", "RL"].contains(s.yon), r.en > 648 / 0.7 {
            let d = s.ciz("TD")
            if min(1, 648 / d.en, 760 / d.boy) > 648 / r.en { return d.svg }
        }
        return r.svg
    }

    // MARK: Okuma

    private static func ara(_ desen: String, _ s: Substring) -> [String]? {
        let m = String(s), n = m as NSString
        guard let e = try? NSRegularExpression(pattern: "^\\s*" + desen),
              let b = e.firstMatch(in: m, range: NSRange(location: 0, length: n.length)) else { return nil }
        return (0..<b.numberOfRanges).map { b.range(at: $0).location == NSNotFound ? "" : n.substring(with: b.range(at: $0)) }
    }

    private mutating func oku(_ kod: String) -> Bool {
        var basladi = false
        for ham in kod.components(separatedBy: "\n") {
            for parca in ham.contains("\"") ? [ham] : ham.components(separatedBy: ";") {
                var satir = parca.trimmingCharacters(in: .whitespaces)
                if satir.hasSuffix(";") { satir.removeLast() }
                if satir.isEmpty || satir.hasPrefix("%%") { continue }
                if !basladi {
                    guard let b = Self.ara(#"(?:flowchart|graph)(?:-elk)?\s*(TB|TD|BT|LR|RL)?\s*$"#, Substring(satir)) else { return false }
                    yon = b[1].isEmpty || b[1] == "TB" ? "TD" : b[1]
                    basladi = true
                    continue
                }
                if Self.ara(#"(style|classDef|class|click|linkStyle|accTitle|accDescr)\b"#, Substring(satir)) != nil { continue }
                if Self.ara(#"(subgraph\b|direction\b|end$)"#, Substring(satir)) != nil { return false }
                guard satirOku(Substring(satir)) else { return false }
            }
        }
        return basladi
    }

    private mutating func satirOku(_ satir: Substring) -> Bool {
        var s = satir
        guard var onceki = grupOku(&s) else { return false }
        while !s.allSatisfy(\.isWhitespace) {
            var ok = Ok(a: 0, b: 0, yazi: "")
            var isaret = ""
            if let b = Self.ara(#"(<?)(--+>|---+|--[xo](?=\s)|==+>|===+|-\.+->|-\.+-|~~~)(?:\s*\|([^|]*)\|)?"#, s) {
                s = s.dropFirst(b[0].count); isaret = b[2]; ok.bas = !b[1].isEmpty; ok.yazi = b[3]
            } else if let b = Self.ara(#"(<?)(--|==|-\.)\s*(.+?)\s*(--+>|---*|==+>|===*|\.+->|\.+-)"#, s) {
                s = s.dropFirst(b[0].count); isaret = b[2] + b[4]; ok.bas = !b[1].isEmpty; ok.yazi = b[3]
            } else { return false }
            ok.kesik = isaret.contains("."); ok.kalin = isaret.contains("="); ok.gizli = isaret == "~~~"
            ok.uc = isaret.last == ">" || isaret.last == "x" || isaret.last == "o"
            ok.yazi = Self.temizle(ok.yazi).joined(separator: " ")
            guard let sonraki = grupOku(&s) else { return false }
            for a in onceki { for b in sonraki {
                if a == b { return false }
                ok.a = a; ok.b = b; oklar.append(ok)
            } }
            onceki = sonraki
        }
        return true
    }

    private mutating func grupOku(_ s: inout Substring) -> [Int]? {
        var g: [Int] = []
        repeat {
            guard let d = dugumOku(&s) else { return nil }
            g.append(d)
            guard let b = Self.ara(#"&"#, s) else { return g }
            s = s.dropFirst(b[0].count)
        } while true
    }

    private mutating func dugumOku(_ s: inout Substring) -> Int? {
        guard let k = Self.ara(#"([\p{L}\p{N}_](?:[\p{L}\p{N}_]|[-.](?=[\p{L}\p{N}_]))*)"#, s) else { return nil }
        s = s.dropFirst(k[0].count)
        let bicimler: [(String, String, Bicim)] = [
            ("(((", ")))", .daire), ("((", "))", .daire), ("([", "])", .hap), ("(", ")", .yuvarlak), ("[[", "]]", .kutu), ("[(", ")]", .yuvarlak),
            ("[/", "/]", .kutu), ("[\\", "\\]", .kutu), ("[", "]", .kutu), ("{{", "}}", .altigen), ("{", "}", .baklava), (">", "]", .kutu)]
        var yeni: Dugum?
        if let (ac, kapa, bicim) = bicimler.first(where: { s.hasPrefix($0.0) }) {
            var ic = s.dropFirst(ac.count).drop { $0 == " " }
            let metin: Substring
            if ic.first == "\"" {
                ic = ic.dropFirst()
                guard let son = ic.firstIndex(of: "\"") else { return nil }
                metin = ic[..<son]
                ic = ic[ic.index(after: son)...].drop { $0 == " " }
                guard ic.hasPrefix(kapa) else { return nil }
                s = ic.dropFirst(kapa.count)
            } else {
                guard let r = ic.range(of: kapa) else { return nil }
                metin = ic[..<r.lowerBound]
                s = ic[r.upperBound...]
            }
            yeni = Dugum(satirlar: Self.temizle(String(metin)), bicim: bicim)
        }
        if let c = Self.ara(#":::[\w-]+"#, s) { s = s.dropFirst(c[0].count) }
        if let i = sira[k[1]] {
            if let yeni { dugumler[i] = yeni }
            return i
        }
        sira[k[1]] = dugumler.count
        dugumler.append(yeni ?? Dugum(satirlar: [k[1]], bicim: .kutu))
        return dugumler.count - 1
    }

    private static func temizle(_ s: String) -> [String] {
        s.replacingOccurrences(of: #"<br\s*/?>|\\n"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "#quot;", with: "\"").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"` "))
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Yerleşim

    private static let punto: CGFloat = 19, satirBoyu: CGFloat = 25
    private static let yaziTipi = NSFont(name: "IowanOldStyle-Roman", size: punto) ?? NSFont(name: "Charter-Roman", size: punto) ?? .systemFont(ofSize: punto)
    private static func genislik(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: yaziTipi]).width }

    private static func sar(_ satirlar: [String], _ en: CGFloat) -> [String] {
        satirlar.flatMap { satir -> [String] in
            guard genislik(satir) > en else { return [satir] }
            // Satırlar eşit dolsun diye hedef genişlik satır sayısına bölünür.
            let hedef = max(genislik(satir) / (genislik(satir) / en).rounded(.up) * 1.12, 60)
            var h: [String] = [], s = ""
            for k in satir.split(separator: " ") {
                let d = s.isEmpty ? String(k) : s + " " + k
                if !s.isEmpty, genislik(d) > hedef { h.append(s); s = String(k) } else { s = d }
            }
            return h + [s]
        }
    }

    /// Sırayı ve en az aralığı koruyarak istenen yerlere en yakın yerleşimi bulur.
    private static func yerlestir(_ istek: [CGFloat], _ boyut: [CGFloat], _ aralik: CGFloat) -> [CGFloat] {
        var kayma: [CGFloat] = [0]
        for i in istek.indices.dropFirst() { kayma.append(kayma[i - 1] + (boyut[i - 1] + boyut[i]) / 2 + aralik) }
        var kume: [(toplam: CGFloat, adet: Int)] = []
        for i in istek.indices {
            kume.append((istek[i] - kayma[i], 1))
            while kume.count > 1, kume[kume.count - 2].toplam / CGFloat(kume[kume.count - 2].adet) > kume.last!.toplam / CGFloat(kume.last!.adet) {
                let s = kume.removeLast()
                kume[kume.count - 1].toplam += s.toplam; kume[kume.count - 1].adet += s.adet
            }
        }
        var h: [CGFloat] = []
        for k in kume { for _ in 0..<k.adet { h.append(k.toplam / CGFloat(k.adet) + kayma[h.count]) } }
        return h
    }

    private func ciz(_ yon: String) -> (svg: String, en: CGFloat, boy: CGFloat) {
        let yatay = yon == "LR" || yon == "RL"
        let n = dugumler.count
        let yazilar = dugumler.map { Self.sar($0.satirlar, $0.bicim == .baklava ? 150 : 215) }
        var olcu = zip(dugumler, yazilar).map { d, y -> CGSize in
            let w = y.map(Self.genislik).max() ?? 0, h = CGFloat(y.count) * Self.satirBoyu
            switch d.bicim {
            case .kutu, .yuvarlak: return CGSize(width: max(w + 40, 84), height: h + 19)
            case .hap, .altigen: return CGSize(width: max(w + 56, 90), height: h + 19)
            case .daire: let c = max(hypot(w, h) + 18, 60); return CGSize(width: c, height: c)
            case .baklava: return CGSize(width: w * 1.5 + 50, height: h * 1.6 + 36)
            }
        }

        // Döngüler: geri dönen oklar yerleşim için ters çevrilir.
        var komsu = [[Int]](repeating: [], count: n)
        for (i, o) in oklar.enumerated() { komsu[o.a].append(i) }
        var durum = [Int](repeating: 0, count: n), ters = Set<Int>()
        func gez(_ d: Int) {
            durum[d] = 1
            for i in komsu[d] {
                let b = oklar[i].b
                if durum[b] == 1 { ters.insert(i) } else if durum[b] == 0 { gez(b) }
            }
            durum[d] = 2
        }
        let girisi = Set(oklar.map(\.b))
        for d in 0..<n where !girisi.contains(d) && durum[d] == 0 { gez(d) }
        for d in 0..<n where durum[d] == 0 { gez(d) }

        let kenar = oklar.enumerated().map { i, o in ters.contains(i) ? (o.b, o.a) : (o.a, o.b) }
        var kat = [Int](repeating: 0, count: n)
        for _ in 0..<n { for (a, b) in kenar where kat[b] <= kat[a] { kat[b] = kat[a] + 1 } }

        // Birden çok kat atlayan oklar ara duraklardan geçer.
        var yol: [[Int]] = []
        for (a, b) in kenar {
            var y = [a]
            if kat[b] - kat[a] > 1 {
                for k in (kat[a] + 1)..<kat[b] { y.append(kat.count); kat.append(k); olcu.append(CGSize(width: 16, height: 16)) }
            }
            yol.append(y + [b])
        }
        let toplam = kat.count, katSayisi = (kat.max() ?? 0) + 1
        var ust = [[Int]](repeating: [], count: toplam), alt = ust
        for y in yol { for (a, b) in zip(y, y.dropFirst()) { alt[a].append(b); ust[b].append(a) } }
        var katlar = [[Int]](repeating: [], count: katSayisi)
        for d in 0..<toplam { katlar[kat[d]].append(d) }

        var konum = [CGFloat](repeating: 0, count: toplam)
        func sirala(_ k: Int, _ kom: [[Int]]) {
            let anahtar = Dictionary(uniqueKeysWithValues: katlar[k].enumerated().map { i, d in
                (d, kom[d].isEmpty ? CGFloat(i) : kom[d].map { konum[$0] }.reduce(0, +) / CGFloat(kom[d].count)) })
            katlar[k] = katlar[k].enumerated().sorted { (anahtar[$0.element]!, $0.offset) < (anahtar[$1.element]!, $1.offset) }.map(\.element)
            for (i, d) in katlar[k].enumerated() { konum[d] = CGFloat(i) }
        }
        for k in 0..<katSayisi { for (i, d) in katlar[k].enumerated() { konum[d] = CGFloat(i) } }
        for _ in 0..<8 {
            for k in 0..<katSayisi { sirala(k, ust) }
            for k in (0..<katSayisi).reversed() { sirala(k, alt) }
        }

        let caprazlik = olcu.map { yatay ? $0.height : $0.width }, uzunluk = olcu.map { yatay ? $0.width : $0.height }
        let aralik: CGFloat = 22
        for k in 0..<katSayisi {
            let y = Self.yerlestir(katlar[k].map { _ in 0 }, katlar[k].map { caprazlik[$0] }, aralik)
            for (d, x) in zip(katlar[k], y) { konum[d] = x }
        }
        func kaydir(_ k: Int, _ kom: [[Int]]) {
            let istek = katlar[k].map { d in kom[d].isEmpty ? konum[d] : kom[d].map { konum[$0] }.reduce(0, +) / CGFloat(kom[d].count) }
            for (d, x) in zip(katlar[k], Self.yerlestir(istek, katlar[k].map { caprazlik[$0] }, aralik)) { konum[d] = x }
        }
        for _ in 0..<24 {
            for k in (0..<katSayisi).reversed() { kaydir(k, alt) }
            for k in 0..<katSayisi { kaydir(k, ust) }
        }

        let etiketli = oklar.contains { !$0.yazi.isEmpty }
        let bosluk: CGFloat = etiketli ? (yatay ? (oklar.map { Self.genislik($0.yazi) }.max() ?? 0) + 46 : 58) : 32
        var bas = [CGFloat](), boyu = [CGFloat](), imlec: CGFloat = 3
        for k in 0..<katSayisi { let u = katlar[k].map { uzunluk[$0] }.max() ?? 0; bas.append(imlec); boyu.append(u); imlec += u + bosluk }
        let anaBoy = imlec - bosluk + 3
        // Ok yazıları kenardaki bir okun dışına taşabilir.
        let pay: CGFloat = 3 + (etiketli && !yatay ? (oklar.map { Self.genislik($0.yazi) }.max() ?? 0) / 2 : 0)
        let enAz = (0..<toplam).map { konum[$0] - caprazlik[$0] / 2 }.min()! - pay
        let enCok = (0..<toplam).map { konum[$0] + caprazlik[$0] / 2 }.max()! + pay
        let enBoy = enCok - enAz

        func nokta(_ c: CGFloat, _ m: CGFloat) -> CGPoint {
            let x = c - enAz, y = yon == "BT" || yon == "RL" ? anaBoy - m : m
            return yatay ? CGPoint(x: y, y: x) : CGPoint(x: x, y: y)
        }
        func f(_ p: CGPoint) -> String { String(format: "%.1f %.1f", p.x, p.y) }
        func merkez(_ d: Int) -> CGFloat { bas[kat[d]] + boyu[kat[d]] / 2 }

        var h = "", etiketler = ""
        for (i, o) in oklar.enumerated() where !o.gizli {
            let y = yol[i], geri = ters.contains(i)
            // Karşılıklı iki ok üst üste binmesin.
            let cift = oklar.contains { $0.a == o.b && $0.b == o.a }
            let yan: CGFloat = cift ? (geri ? 12 : -12) : 0
            let ucOk = geri ? o.bas : o.uc, basOk = geri ? o.uc : o.bas
            var once = (c: konum[y[0]] + yan, m: merkez(y[0]) + uzunluk[y[0]] / 2 + (basOk ? 9 : 0))
            let ilk = once
            var d = "M\(f(nokta(once.c, once.m)))"
            for (j, v) in y.dropFirst().enumerated() {
                let son = j == y.count - 2
                let hedef = (c: konum[v] + yan, m: son ? merkez(v) - uzunluk[v] / 2 - (ucOk ? 9 : 0) : bas[kat[v]])
                let orta = (once.m + hedef.m) / 2
                d += abs(once.c - hedef.c) < 0.5 ? "L\(f(nokta(hedef.c, hedef.m)))"
                    : "C\(f(nokta(once.c, orta))) \(f(nokta(hedef.c, orta))) \(f(nokta(hedef.c, hedef.m)))"
                if j == (y.count - 2) / 2, !o.yazi.isEmpty {
                    let p = nokta((once.c + hedef.c) / 2, orta), w = Self.genislik(o.yazi) * 0.88 + 10
                    etiketler += "<rect x=\"\(p.x - w / 2)\" y=\"\(p.y - 12)\" width=\"\(w)\" height=\"24\" fill=\"#fff\"/>"
                        + "<text class=\"ok\" x=\"\(p.x)\" y=\"\(p.y + 5.5)\">\(kacis(o.yazi))</text>"
                }
                once = hedef
                if !son { once.m += boyu[kat[v]]; d += "L\(f(nokta(once.c, once.m)))" }
            }
            h += "<path class=\"yol\" d=\"\(d)\"\(o.kesik ? " stroke-dasharray=\"5 5\"" : "")\(o.kalin ? " style=\"stroke-width:3.5\"" : "")/>"
            func ucCiz(_ c: CGFloat, _ m: CGFloat, _ yn: CGFloat) {
                h += "<path class=\"uc\" d=\"M\(f(nokta(c, m + 9 * yn)))L\(f(nokta(c - 6, m - 2 * yn)))L\(f(nokta(c + 6, m - 2 * yn)))Z\"/>"
            }
            if ucOk { ucCiz(once.c, once.m, 1) }
            if basOk { ucCiz(ilk.c, ilk.m, -1) }
        }
        for i in 0..<n {
            let p = nokta(konum[i], merkez(i)), w = olcu[i].width, b = olcu[i].height
            let x = p.x - w / 2, y = p.y - b / 2
            func cokgen(_ k: [(CGFloat, CGFloat)]) -> String { "<polygon class=\"sekil\" points=\"\(k.map { "\($0.0),\($0.1)" }.joined(separator: " "))\"/>" }
            switch dugumler[i].bicim {
            case .daire: h += "<circle class=\"sekil\" cx=\"\(p.x)\" cy=\"\(p.y)\" r=\"\(w / 2)\"/>"
            case .baklava: h += cokgen([(p.x, y), (x + w, p.y), (p.x, y + b), (x, p.y)])
            case .altigen: h += cokgen([(x + 16, y), (x + w - 16, y), (x + w, p.y), (x + w - 16, y + b), (x + 16, y + b), (x, p.y)])
            case let k: h += "<rect class=\"sekil\" x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(b)\" rx=\"\(k == .hap ? b / 2 : k == .yuvarlak ? 14 : 4)\"/>"
            }
            for (j, s) in yazilar[i].enumerated() {
                let ty = p.y - CGFloat(yazilar[i].count) * Self.satirBoyu / 2 + CGFloat(j) * Self.satirBoyu + Self.satirBoyu * 0.72
                h += "<text x=\"\(p.x)\" y=\"\(ty)\">\(kacis(s))</text>"
            }
        }
        let en = yatay ? anaBoy : enBoy, boy = yatay ? enBoy : anaBoy
        // Sayfaya sığmıyorsa oran korunarak küçültülür.
        let olcek = min(1, 648 / en, 760 / boy)
        return ("<svg width=\"\(Int(en * olcek))\" height=\"\(Int(boy * olcek))\" viewBox=\"0 0 \(en) \(boy)\">\(h)\(etiketler)</svg>", en, boy)
    }

    static let stil = """
    .sema svg { display: block; margin: 0 auto; }
    .sema text { font: 19px "Iowan Old Style", Charter, serif; fill: #1c1917; text-anchor: middle; }
    .sema text.ok { font-size: 16.7px; font-style: italic; fill: #57534e; }
    .sema .sekil { fill: #fff; stroke: var(--k); stroke-width: 1.6; }
    .sema .yol { fill: none; stroke: #57534e; stroke-width: 1.8; } .sema .uc { fill: #57534e; }
    """
}
