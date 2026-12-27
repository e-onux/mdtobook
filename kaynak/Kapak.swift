import Foundation

// Ön ve arka kapağın ayarları ile HTML'i.

struct KapakAyari: Codable, Equatable {
    enum Tarz: String, Codable, CaseIterable {
        case cerceve, sade, renkli, resimli
        var ad: String {
            switch self {
            case .cerceve: return "Çerçeveli"
            case .sade: return "Sade"
            case .renkli: return "Renkli"
            case .resimli: return "Resimli"
            }
        }
    }
    static let renkler: [(ad: String, kod: String)] = [
        ("Mercan", "ff6b57"), ("Turuncu", "ff9a2e"), ("Güneş", "ffd23f"), ("Fıstık", "a8d94a"), ("Nane", "5fd6ad"),
        ("Turkuaz", "22c3d6"), ("Gök", "5bb8ff"), ("Lavanta", "b39bff"), ("Pembe", "ff8fb8"), ("Kiraz", "d91e47"),
        ("Bordo", "7c2323"), ("Lacivert", "1f3a5f"), ("Yeşil", "2a5240"), ("Mürdüm", "55305c"), ("Antrasit", "2f3136"),
    ]

    var tarz = Tarz.cerceve
    var renk = "7c2323"
    var baslik = ""            // boş alanlar Markdown dosyasındaki bilgiyi kullanır
    var altBaslik = ""
    var yazar = ""
    var tarih = ""
    var arkaYazi = ""
    var resim: String?
    var doldur = false         // resim alanı doldursun (kenarları kesilebilir)

    // MARK: Renk

    static func bilesen(_ kod: String) -> [Double] {
        let v = UInt32(kod, radix: 16) ?? 0x7c2323
        return [16, 8, 0].map { Double((v >> $0) & 255) / 255 }
    }
    private static func isik(_ r: [Double]) -> Double {
        let d = r.map { (b: Double) -> Double in b <= 0.04045 ? b / 12.92 : pow((b + 0.055) / 1.055, 2.4) }
        return 0.2126 * d[0] + 0.7152 * d[1] + 0.0722 * d[2]
    }
    private static func karsitlik(_ a: [Double], _ b: [Double]) -> Double {
        let (x, y) = (isik(a), isik(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    /// Doygunluğu koruyarak (HSL) istenen karşıtlığa kadar koyultur.
    private static func koyult(_ r: [Double], zemin: [Double], hedef: Double) -> [Double] {
        let ust = r.max()!, alt = r.min()!, l = (ust + alt) / 2
        let yari = min(l, 1 - l)
        var l2 = l, y = r
        while l2 > 0.06, karsitlik(y, zemin) < hedef {
            l2 -= 0.01
            y = r.map { ust == alt ? l2 : l2 + ($0 - l) / yari * min(l2, 1 - l2) }
        }
        return y
    }
    private static func css(_ r: [Double]) -> String { "rgb(" + r.map { String(Int(($0 * 255).rounded())) }.joined(separator: ",") + ")" }

    /// Açık bir renk seçilse de yazılar okunsun: başlıklar aynı tonun koyusuyla,
    /// renkli zeminin üstündeki yazı kreme ya da koyu tona göre basılır.
    var renkDegiskenleri: String {
        let r = Self.bilesen(renk), krem = Self.bilesen("fbf6ec")
        let yazi = Self.koyult(r, zemin: [1, 1, 1], hedef: 4.6)
        let ust = Self.karsitlik(r, krem) >= 4 ? krem : Self.koyult(r, zemin: r, hedef: 7)
        return "--r: \(Self.css(r)); --k: \(Self.css(yazi)); --u: \(Self.css(ust));"
    }

    func uygula(_ m: Metin) -> Metin {
        func sec(_ a: String, _ b: String) -> String {
            let t = a.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? b : t
        }
        var y = m
        y.baslik = sec(baslik, m.baslik).replacingOccurrences(of: "'", with: "\u{2019}")
        y.altBaslik = sec(altBaslik, m.altBaslik)
        y.yazar = sec(yazar, m.yazar)
        y.tarih = sec(tarih, m.tarih)
        return y
    }

    /// Kapaklar sütun akışının dışında, sayfanın üstüne yerleştirilir.
    func html(_ m: Metin) -> (on: String, arka: String) {
        let gorsel = tarz == .resimli ? resim.flatMap { resimHazirla(URL(fileURLWithPath: $0)) } : nil
        let t: Tarz = tarz == .resimli && gorsel == nil ? .cerceve : tarz
        let u = m.baslik.count
        let boyut = t == .resimli ? (u <= 24 ? 58 : 44) : (u <= 18 ? 80 : u <= 45 ? 62 : 46)
        let ad = "<div class=\"ad\" style=\"font-size:\(boyut)px\">\(kacis(m.baslik))</div>"
        let alt = m.altBaslik.isEmpty ? "" : "<div class=\"alt\">\(kacis(m.altBaslik))</div>"
        let yazar = "<div class=\"uc\">\(kacis(m.yazar))</div>", tarih = "<div class=\"uc\">\(kacis(m.tarih))</div>"
        let sus = "<div class=\"sus\"><i></i></div>"
        let ic: String
        switch t {
        case .cerceve, .renkli: ic = "\(yazar)<div class=\"orta\">\(ad)\(sus)\(alt)</div>\(tarih)"
        case .sade: ic = "<div class=\"orta\"><div class=\"serit\"></div>\(ad)\(alt)</div><div>\(yazar)\(m.tarih.isEmpty ? "" : tarih)</div>"
        case .resimli:
            ic = "<div class=\"gorsel\(doldur ? " dolu" : "")\"><img src=\"\(gorsel!.adres)\"></div>"
                + "<div class=\"orta\">\(ad)\(alt)</div><div>\(yazar)\(m.tarih.isEmpty ? "" : tarih)</div>"
        }
        let yazi = arkaYazi.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n").filter { !$0.isEmpty }.map { "<p>\(kacis($0))</p>" }.joined()
        return ("<div class=\"kapak \(t.rawValue)\"><div class=\"pano\">\(ic)</div></div>",
                "<div class=\"kapak arka \(t.rawValue)\"><div class=\"pano\"><div class=\"yazi\">\(yazi)</div>\(sus)</div></div>")
    }

    static let stil = """
    #kenar .kapak { position: absolute; left: 0; top: 0; width: 840px; height: 1190px; }
    .pano { position: absolute; left: 96px; top: 112px; width: 648px; height: 960px; overflow: hidden;
            display: flex; flex-direction: column; justify-content: space-between; text-align: center; }
    .kapak .uc { font-size: 25px; line-height: 34px; min-height: 34px; letter-spacing: .06em; }
    .kapak .ad { line-height: 1.14; font-weight: 700; color: var(--k); text-wrap: balance; overflow-wrap: anywhere; }
    .kapak .alt { font-style: italic; font-size: 28px; line-height: 40px; text-wrap: balance; }
    .kapak .orta .sus { margin: 44px 0 36px; }

    .cerceve .pano { border: 2.5px solid var(--r); padding: 76px 62px; }
    .cerceve .pano::after { content: ""; position: absolute; inset: 10px; border: 1px solid var(--r); }
    .cerceve .orta { padding-bottom: 60px; }

    .sade .pano { text-align: left; }
    .sade .serit { width: 104px; height: 10px; background: var(--r); margin: 170px 0 44px; }
    .sade .ad { color: #1c1917; } .sade .alt { margin-top: 30px; color: #57534e; }

    .renkli .pano { left: 45px; top: 45px; width: 750px; height: 1100px; background: var(--r); color: var(--u); padding: 120px 90px; }
    .renkli .pano::after { content: ""; position: absolute; inset: 24px; border: 1.5px solid var(--u); opacity: .6; }
    .renkli .ad { color: var(--u); } .renkli .orta { padding-bottom: 60px; }
    .renkli .sus i, .renkli .sus::before, .renkli .sus::after { background: var(--u); }

    .resimli .pano { left: 45px; top: 45px; width: 750px; height: 1100px; padding-bottom: 48px; }
    .resimli .gorsel { height: 700px; flex: none; display: flex; align-items: center; justify-content: center; }
    .resimli .gorsel img { max-width: 100%; max-height: 100%; }
    .resimli .gorsel.dolu img { width: 100%; height: 100%; object-fit: cover; }
    .resimli .orta { padding: 0 40px; } .resimli .alt { margin-top: 16px; }

    .arka .pano { justify-content: center; }
    .arka.cerceve .pano, .arka.resimli .pano { left: 96px; top: 112px; width: 648px; height: 960px; border: 0; padding: 0 62px; }
    .arka.cerceve .pano::after { display: none; }
    .arka .yazi { font-size: 24px; line-height: 37px; } .arka .yazi p { text-align: center; text-indent: 0; text-wrap: pretty; }
    .arka .yazi p + p { margin-top: 18px; } .arka .yazi:not(:empty) + .sus { margin-top: 48px; }
    .arka.sade .yazi p { text-align: left; } .arka.sade .sus { justify-content: flex-start; }
    """
}
