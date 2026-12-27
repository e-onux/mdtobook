import Foundation
import AppKit
import NaturalLanguage

// Markdown dosyasını okuyup kitap için HTML parçalarına çevirir.

struct Baslik {
    let id: Int
    let html: String
    let duz: String
    let bolum: Bool      // true: bölüm başlığı, false: alt başlık
}

struct Metin {
    var baslik = ""
    var altBaslik = ""
    var yazar = ""
    var tarih = ""
    var dil = "tr"
    var govde = ""
    var basliklar: [Baslik] = []
    var cizilemeyenSema = 0
}

enum KitapHatasi: LocalizedError {
    case okunamadi(String), bos, dizgi(String), yazilamadi(String)
    var errorDescription: String? {
        switch self {
        case .okunamadi(let ad): return "\(ad) okunamadı. Dosyanın düz metin (.md) olduğundan emin ol."
        case .bos: return "Bu dosyada kitaba çevrilecek metin yok."
        case .dizgi(let n): return "Sayfalar hazırlanamadı: \(n)"
        case .yazilamadi(let n): return "PDF kaydedilemedi: \(n)"
        }
    }
}

func kacis(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

struct HazirResim {
    let adres: String          // data: adresi
    let oran: Double           // en / boy
    let simge: Bool
}

func resimHazirla(_ dosya: URL) -> HazirResim? {
    guard let img = NSImage(contentsOf: dosya), img.size.width > 0, img.size.height > 0 else { return nil }
    let simge = max(img.size.width, img.size.height) <= 64
    if dosya.pathExtension.lowercased() == "svg", let v = try? Data(contentsOf: dosya) {
        return HazirResim(adres: "data:image/svg+xml;base64,\(v.base64EncodedString())", oran: img.size.width / img.size.height, simge: simge)
    }
    // A5 genişliğinde 300 dpi'ın üstü baskıda görünmez, dosyayı şişirir.
    var kutu = CGRect(origin: .zero, size: img.size)
    let kucuk = CGImageSourceCreateWithURL(dosya as CFURL, nil).flatMap {
        CGImageSourceCreateThumbnailAtIndex($0, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary)
    } ?? img.cgImage(forProposedRect: &kutu, context: nil, hints: nil)
    guard let kucuk else { return nil }
    let saydam = ![.none, .noneSkipFirst, .noneSkipLast].contains(kucuk.alphaInfo)
    guard let v = NSBitmapImageRep(cgImage: kucuk).representation(using: saydam ? .png : .jpeg, properties: [.compressionFactor: 0.88]) else { return nil }
    return HazirResim(adres: "data:image/\(saydam ? "png" : "jpeg");base64,\(v.base64EncodedString())",
                      oran: Double(kucuk.width) / Double(kucuk.height), simge: simge)
}

private final class Dugum {
    let tur: PresentationIntent.Kind?
    let kimlik: Int
    var cocuklar: [Dugum] = []
    var html = ""
    var duz = ""
    var hamHTML = false
    init(_ tur: PresentationIntent.Kind?, _ kimlik: Int) { self.tur = tur; self.kimlik = kimlik }

    var baslikSeviyesi: Int? {
        if case .header(let n)? = tur { return n }
        return nil
    }
    var paragrafMi: Bool {
        if case .paragraph? = tur { return true }
        return false
    }
}

final class MetinOkuyucu {
    private let klasor: URL
    private var dil = "tr"
    private var notlar: [String: String] = [:]
    private var notSirasi: [String] = []
    private var cizilemeyen = 0

    private init(klasor: URL) { self.klasor = klasor }

    static func oku(_ url: URL) throws -> Metin {
        guard let veri = try? Data(contentsOf: url) else { throw KitapHatasi.okunamadi(url.lastPathComponent) }
        guard var ham = String(data: veri, encoding: .utf8)
                ?? (veri.starts(with: [0xFF, 0xFE]) || veri.starts(with: [0xFE, 0xFF]) ? String(data: veri, encoding: .utf16) : nil)
                ?? String(data: veri, encoding: .windowsCP1254),
              !ham.contains("\0") else { throw KitapHatasi.okunamadi(url.lastPathComponent) }
        ham = ham.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if ham.hasPrefix("\u{FEFF}") { ham.removeFirst() }
        return try MetinOkuyucu(klasor: url.deletingLastPathComponent())
            .cevir(ham, dosyaAdi: url.deletingPathExtension().lastPathComponent)
    }

    private func cevir(_ ham: String, dosyaAdi: String) throws -> Metin {
        var m = Metin()
        let (bilgi, govde) = Self.onBilgi(ham)
        m.altBaslik = bilgi["subtitle"] ?? bilgi["altbaslik"] ?? bilgi["altbaşlık"] ?? bilgi["description"] ?? ""
        m.yazar = bilgi["author"] ?? bilgi["yazar"] ?? ""
        m.tarih = bilgi["date"] ?? bilgi["tarih"] ?? ""
        if let d = bilgi["lang"] ?? bilgi["dil"] {
            dil = String(d.prefix(2)).lowercased()
        } else {
            let t = NLLanguageRecognizer()
            t.processString(String(govde.prefix(6000)))
            dil = t.dominantLanguage?.rawValue ?? "tr"
        }
        m.dil = dil

        var dugumler = agac(notlariAyikla(govde)).cocuklar
        guard !dugumler.isEmpty else { throw KitapHatasi.bos }

        // Baştaki tek H1 kitabın adıdır; kapağa taşınır.
        let belirtilen = bilgi["title"] ?? bilgi["baslik"] ?? bilgi["başlık"]
        m.baslik = belirtilen ?? dosyaAdi
        if dugumler[0].baslikSeviyesi == 1,
           belirtilen == nil || belirtilen == dugumler[0].duz {
            m.baslik = dugumler[0].duz
            dugumler.removeFirst()
        }
        let bolumSeviyesi = dugumler.compactMap(\.baslikSeviyesi).min() ?? 1

        var ilkParagraf = false
        for d in dugumler {
            if let s = d.baslikSeviyesi {
                let bolum = s == bolumSeviyesi
                if s <= bolumSeviyesi + 1 {
                    let id = m.basliklar.count
                    m.basliklar.append(Baslik(id: id, html: d.html, duz: d.duz, bolum: bolum))
                    m.govde += bolum
                        ? "<h1 class=\"bolum\" id=\"b\(id)\"><span>\(d.html)</span><span class=\"sus\"><i></i></span></h1>\n"
                        : "<h2 id=\"b\(id)\">\(d.html)</h2>\n"
                } else {
                    m.govde += "<h\(min(s - bolumSeviyesi + 1, 4))>\(d.html)</h\(min(s - bolumSeviyesi + 1, 4))>\n"
                }
                ilkParagraf = bolum
                continue
            }
            if ilkParagraf, d.paragrafMi, d.duz.count > 170, d.duz.first?.isLetter == true {
                m.govde += "<p class=\"ilk\">\(d.html)</p>\n"
            } else {
                m.govde += yaz(d)
            }
            ilkParagraf = false
        }
        m.govde += notlariYaz()
        m.cizilemeyenSema = cizilemeyen
        return m
    }

    // MARK: Ön bilgi ve dipnotlar

    private static func onBilgi(_ s: String) -> ([String: String], String) {
        let satirlar = s.components(separatedBy: "\n")
        guard satirlar.first?.trimmingCharacters(in: .whitespaces) == "---",
              let son = satirlar.dropFirst().firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }),
              satirlar[1..<son].contains(where: { $0.contains(":") }) else { return ([:], s) }
        var b: [String: String] = [:]
        for satir in satirlar[1..<son] {
            guard let i = satir.firstIndex(of: ":"), satir.first?.isWhitespace == false else { continue }
            let deger = satir[satir.index(after: i)...].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !deger.isEmpty { b[satir[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = deger }
        }
        return (b, satirlar[(son + 1)...].joined(separator: "\n"))
    }

    private func notlariAyikla(_ s: String) -> String {
        var cikti: [String] = [], citIcinde = false, acikNot: String?
        for satir in s.components(separatedBy: "\n") {
            let kirpik = satir.trimmingCharacters(in: .whitespaces)
            if kirpik.hasPrefix("```") || kirpik.hasPrefix("~~~") { citIcinde.toggle(); acikNot = nil }
            if !citIcinde {
                if let r = satir.range(of: #"^\[\^[^\]\s]+\]:[ \t]*"#, options: .regularExpression) {
                    let ad = String(satir[r].dropFirst(2).prefix { $0 != "]" })
                    notlar[ad] = String(satir[r.upperBound...])
                    acikNot = ad
                    continue
                }
                if let ad = acikNot, satir.hasPrefix("  ") || satir.hasPrefix("\t"), !kirpik.isEmpty {
                    notlar[ad]! += " " + kirpik
                    continue
                }
                acikNot = nil
            }
            cikti.append(satir)
        }
        return cikti.joined(separator: "\n")
    }

    private func notlariYaz() -> String {
        guard !notSirasi.isEmpty else { return "" }
        let ad = ["tr": "Notlar", "de": "Anmerkungen"][dil] ?? "Notes"
        var h = "<div class=\"notlar\"><h3>\(ad)</h3>"
        var i = 0
        while i < notSirasi.count {   // bir not başka bir nota gönderme yapabilir
            let ic = agac(notlar[notSirasi[i]] ?? "").cocuklar.map(\.html).joined(separator: " ")
            h += "<p><b>\(i + 1)</b>\(ic)</p>"
            i += 1
        }
        return h + "</div>\n"
    }

    // MARK: Ağaç

    private func agac(_ s: String) -> Dugum {
        let kok = Dugum(nil, -1)
        guard let a = try? AttributedString(
            markdown: s,
            options: .init(allowsExtendedAttributes: false, interpretedSyntax: .full,
                           failurePolicy: .returnPartiallyParsedIfPossible)) else { return kok }
        for parca in a.runs {
            let metin = String(a[parca.range].characters)
            let satirIci = parca.inlinePresentationIntent ?? []
            var d = kok
            for b in (parca.presentationIntent?.components ?? []).reversed() {
                if let son = d.cocuklar.last, son.kimlik == b.identity { d = son } else {
                    let yeni = Dugum(b.kind, b.identity)
                    d.cocuklar.append(yeni)
                    d = yeni
                }
            }
            if d === kok || satirIci.contains(.blockHTML) {
                let blok = Dugum(nil, -2)
                blok.hamHTML = true
                blok.html = blokHTML(metin)
                if !blok.html.isEmpty { d.cocuklar.append(blok) }
                continue
            }
            if case .codeBlock? = d.tur { d.html += kacis(metin); d.duz += metin; continue }
            if let r = parca.imageURL {
                d.html += resim(r.absoluteString, metin == "\u{FFFC}" ? "" : metin)
                continue
            }
            if satirIci.contains(.inlineHTML) { d.html += satirIciHTML(metin); continue }
            if satirIci.contains(.lineBreak) { d.html += "<br>"; d.duz += " "; continue }
            if satirIci.contains(.softBreak) { d.html += " "; d.duz += " "; continue }

            var h: String
            if satirIci.contains(.code) { h = "<code>\(kacis(metin))</code>" }
            else { h = bicimle(metin, onceki: d.duz.last, heceleme: d.baslikSeviyesi == nil) }
            d.duz += metin
            if satirIci.contains(.emphasized) { h = "<em>\(h)</em>" }
            if satirIci.contains(.stronglyEmphasized) { h = "<strong>\(h)</strong>" }
            if satirIci.contains(.strikethrough) { h = "<s>\(h)</s>" }
            if parca.link != nil { h = "<span class=\"bag\">\(h)</span>" }
            d.html += h
        }
        return kok
    }

    private func yaz(_ d: Dugum) -> String {
        if d.hamHTML { return d.html }
        let ic = { d.cocuklar.map { self.yaz($0) }.joined() }
        switch d.tur {
        case .paragraph?:
            let h = d.html.trimmingCharacters(in: .whitespaces)
            if h.hasPrefix("<figure"), h.hasSuffix("</figure>") {
                // Aralarında yazı olmayan resimler eşit yükseklikte yan yana dizilir.
                let arasiz = h.replacingOccurrences(of: #"</figure>\s*(<br>)?\s*<figure"#, with: "</figure><figure", options: .regularExpression)
                let parcalar = arasiz.components(separatedBy: "</figure>").dropLast()
                guard (2...4).contains(parcalar.count), parcalar.allSatisfy({ $0.hasPrefix("<figure") }) else { return h + "\n" }
                let oran = parcalar.map { p -> Double in
                    p.range(of: #"(?<=--o:)[0-9.]+"#, options: .regularExpression).flatMap { Double(p[$0]) } ?? 1
                }.reduce(0, +)
                return "<div class=\"yan\" style=\"max-width:\(Int(oran * 640))px\">\(arasiz)</div>\n"
            }
            // Arapça ibareyle başlayan paragraf (altındaki okunuşuyla) ortalanır.
            if d.duz.first(where: \.isLetter)?.unicodeScalars.first.map({ (0x0600...0x06FF).contains($0.value) }) == true {
                return "<p class=\"arapca\">\(h)</p>\n"
            }
            return "<p>\(h)</p>\n"
        case .header(let n)?: return "<h\(min(n + 1, 4))>\(d.html)</h\(min(n + 1, 4))>\n"
        case .orderedList?:
            var ilk = 1
            if case .listItem(let n)? = d.cocuklar.first?.tur { ilk = n }
            // "28. Lem'a" gibi sıra sayısıyla başlayan paragraf, tek maddelik liste sanılmasın.
            if ilk > 1, d.cocuklar.count == 1, let p = d.cocuklar[0].cocuklar.first, p.paragrafMi {
                p.html = "\(ilk). " + p.html
                return d.cocuklar[0].cocuklar.map { yaz($0) }.joined()
            }
            return "<ol start=\"\(ilk)\">\(ic())</ol>\n"
        case .unorderedList?: return "<ul>\(ic())</ul>\n"
        case .listItem?:
            if let p = d.cocuklar.first, p.paragrafMi,
               let r = p.html.range(of: #"^\[[ xX]\]\s"#, options: .regularExpression) {
                let dolu = p.html[r].lowercased().contains("x")
                p.html.removeSubrange(r)
                return "<li class=\"is\"><span class=\"kutu\">\(dolu ? "&#10003;" : "")</span>\(ic())</li>"
            }
            return "<li>\(ic())</li>"
        case .blockQuote?: return "<blockquote>\(ic())</blockquote>\n"
        case .codeBlock(let dil)? where Sema.semaMi(dil, d.duz):
            if let s = Sema.svg(d.duz) { return "<figure class=\"sema\">\(s)</figure>\n" }
            cizilemeyen += 1
            return "<pre>\(d.html.trimmingCharacters(in: .newlines))</pre>\n"
        case .codeBlock?: return "<pre>\(d.html.trimmingCharacters(in: .newlines))</pre>\n"
        case .thematicBreak?: return "<div class=\"sus ayrac\"><i></i><i></i><i></i></div>\n"
        case .table(let sutunlar)?:
            // Kısa tablolar bölünmez, resim yanındaki yazıdan ayrılmaz.
            var h = d.cocuklar.count <= 10 ? "<table class=\"butun\">" : "<table>"
            for satir in d.cocuklar {
                var baslik = false
                if case .tableHeaderRow? = satir.tur { baslik = true }
                h += baslik ? "<thead><tr>" : "<tr>"
                for (i, s) in sutunlar.enumerated() {
                    let hucre = satir.cocuklar.first { if case .tableCell(let n)? = $0.tur { return n == i }; return false }
                    let yon = s.alignment == .right ? "right" : s.alignment == .center ? "center" : "left"
                    let e = baslik ? "th" : "td"
                    // Yalnızca satıra sığmayacak kadar uzun kelimeler (adresler gibi) ortadan bölünür.
                    let uzun = hucre?.duz.split(separator: " ").contains { $0.count > 18 } ?? false
                    h += "<\(e)\(uzun ? " class=\"uzun\"" : "") style=\"text-align:\(yon)\">\(hucre?.html ?? "")</\(e)>"
                }
                h += baslik ? "</tr></thead>" : "</tr>"
            }
            return h + "</table>\n"
        default: return d.html + ic()
        }
    }

    // MARK: Tipografi

    private func bicimle(_ s: String, onceki: Character?, heceleme: Bool) -> String {
        var cikti = "", kalan = Substring(s), once = onceki
        while let r = kalan.range(of: #"\[\^[^\]\s]+\]"#, options: .regularExpression) {
            let ad = String(kalan[r].dropFirst(2).dropLast())
            cikti += duzenle(kalan[..<r.lowerBound], once, heceleme)
            if notlar[ad] != nil {
                if !notSirasi.contains(ad) { notSirasi.append(ad) }
                cikti += "<sup>\(notSirasi.firstIndex(of: ad)! + 1)</sup>"
            } else { cikti += kacis(String(kalan[r])) }
            once = "]"
            kalan = kalan[r.upperBound...]
        }
        return cikti + duzenle(kalan, once, heceleme)
    }

    private func duzenle(_ s: Substring, _ onceki: Character?, _ heceleme: Bool) -> String {
        var h = "", once = onceki, kelime = ""
        let cift = dil == "de" ? ("\u{201E}", "\u{201C}") : ("\u{201C}", "\u{201D}")
        func bitir() {
            h += heceleme && dil == "tr" ? Self.hecele(kelime) : kelime
            kelime = ""
        }
        for c in s.replacingOccurrences(of: "...", with: "\u{2026}") {
            if c.isLetter { kelime.append(c); once = c; continue }
            bitir()
            let acilis = once == nil || once!.isWhitespace || "([{/\u{2013}\u{2014}\u{201C}\u{2018}\"'".contains(once!)
            switch c {
            case "\"": h += acilis ? cift.0 : cift.1
            case "'": h += acilis ? "\u{2018}" : "\u{2019}"
            default: h += kacis(String(c))
            }
            once = c
        }
        bitir()
        let ar = #"[\x{0600}-\x{06FF}\x{0750}-\x{077F}\x{FB50}-\x{FDFF}\x{FE70}-\x{FEFC}]+"#
        return h.replacingOccurrences(of: "\(ar)(?:\\s+\(ar))*", with: "<span class=\"ar\" lang=\"ar\" dir=\"rtl\">$0</span>", options: .regularExpression)
    }

    /// macOS Türkçe heceleme sunmadığı için satır sonu bölme noktaları burada eklenir.
    static func hecele(_ k: String) -> String {
        let harf = Array(k)
        guard harf.count >= 6 else { return k }
        let unlu = Set("aeıioöuüâîûAEIİOÖUÜÂÎÛ")
        var h = ""
        for (i, c) in harf.enumerated() {
            if i >= 2, harf.count - i >= 3, !unlu.contains(c), unlu.contains(harf[i + 1]),
               harf[..<i].contains(where: unlu.contains) { h += "\u{00AD}" }
            h.append(c)
        }
        return h
    }

    // MARK: HTML ve resimler

    private func satirIciHTML(_ s: String) -> String {
        if let ad = s.range(of: #"^</?(sub|sup|u|b|i|em|strong|mark|small|s|del|kbd)>$"#, options: [.regularExpression, .caseInsensitive]) {
            return String(s[ad])
        }
        if s.range(of: #"^<br\s*/?>$"#, options: [.regularExpression, .caseInsensitive]) != nil { return "<br>" }
        return resimEtiketleri(s)
    }

    private func blokHTML(_ s: String) -> String {
        if s.range(of: #"<!--\s*(pagebreak|sayfa)\s*-->"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return "<div class=\"yenisayfa\"></div>\n"
        }
        let resimler = resimEtiketleri(s)
        let duz = s.replacingOccurrences(of: #"(?s)<!--.*?-->|<(script|style)\b.*?</\1>|<[^>]*>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        // Varlıklar (&amp; gibi) zaten HTML olduğundan yalnızca açılı ayraçlar kaçırılır.
        let guvenli = duz.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        return resimler + (guvenli.isEmpty ? "" : "<p>\(guvenli)</p>\n")
    }

    private func resimEtiketleri(_ s: String) -> String {
        guard let e = try? NSRegularExpression(pattern: #"<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive) else { return "" }
        let n = s as NSString
        return e.matches(in: s, range: NSRange(location: 0, length: n.length))
            .map { resim(n.substring(with: $0.range(at: 1)), "") }.joined()
    }

    private func resim(_ adres: String, _ aciklama: String) -> String {
        let alt = aciklama.isEmpty ? "" : "<figcaption>\(kacis(aciklama))</figcaption>"
        if adres.hasPrefix("http://") || adres.hasPrefix("https://") {
            return "<figure><img src=\"\(kacis(adres))\">\(alt)</figure>"
        }
        let yol = adres.removingPercentEncoding ?? adres
        let dosya = yol.hasPrefix("file://") ? URL(string: adres) : URL(fileURLWithPath: yol, relativeTo: klasor)
        guard let dosya, let g = resimHazirla(dosya) else {
            return "<figure><div class=\"eksik\">Resim bulunamadı: \(kacis(yol))</div></figure>"
        }
        // Küçük resim yazıyla aynı satırda kalır.
        if g.simge { return "<img class=\"simge\" src=\"\(g.adres)\">" }
        return "<figure style=\"--o:\(String(format: "%.4f", g.oran))\"><img src=\"\(g.adres)\">\(alt)</figure>"
    }
}
