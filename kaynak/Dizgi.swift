import AppKit
import PDFKit
import WebKit

// HTML'i A5 sayfalara dizer, sonra A4 yapraklara yerleştirir.

struct DizgiAyari: Equatable {
    var punto = 10.5
    var icindekiler = true
    var bolumYeniSayfa = true
    var notSayfasi = 0         // en az bu kadar çizgili sayfa
}

struct BaskiAyari: Equatable {
    var formaYaprak = 0        // 0: bütün kitap tek forma
    var tersSira = true        // besleyici, son basılan yaprağı önce çekiyor
    var arkaDondur = false
}

struct Yuz {
    let yaprak: Int
    let ic: Bool
    let sol: Int               // sayfa numaraları, 1'den başlar
    let sag: Int
}

/// Önce bütün yaprakların iç yüzleri, sonra arka (dış) yüzleri.
/// Terslik iç yüzlere uygulanır: arka yüzler birinci yapraktan başlayınca biten deste,
/// kapak en altta olacak şekilde katlamaya hazır sırada çıkar.
func yuzSirasi(sayfa n: Int, ayar: BaskiAyari) -> (ic: [Yuz], arka: [Yuz]) {
    var ic: [Yuz] = [], arka: [Yuz] = []
    let toplam = n / 4
    let forma = ayar.formaYaprak == 0 ? toplam : ayar.formaYaprak
    var ilk = 0
    while ilk < toplam {
        let adet = min(forma, toplam - ilk), bas = ilk * 4, son = bas + adet * 4
        for i in 0..<adet {
            ic.append(Yuz(yaprak: ilk + i + 1, ic: true, sol: bas + 2 * i + 2, sag: son - 2 * i - 1))
            arka.append(Yuz(yaprak: ilk + i + 1, ic: false, sol: son - 2 * i, sag: bas + 2 * i + 1))
        }
        ilk += adet
    }
    return (ayar.tersSira ? ic.reversed() : ic, arka)
}

/// Yanlış çıkan bir baskıda kapağın arkasına düşen sayfadan doğru ayarı bulur.
struct ArkaSecenegi: Equatable {
    let sayfa: Int
    let ters: Bool             // yaprak sırası değişmeli
    let dondur: Bool           // yön değişmeli
    var dogru: Bool { !ters && !dondur }
}

func arkaSecenekleri(_ ic: [Yuz]) -> [ArkaSecenegi] {
    guard let ilk = ic.min(by: { $0.yaprak < $1.yaprak }), let son = ic.max(by: { $0.yaprak < $1.yaprak }) else { return [] }
    let ayni = [ArkaSecenegi(sayfa: ilk.sol, ters: false, dondur: false), ArkaSecenegi(sayfa: ilk.sag, ters: false, dondur: true)]
    return ic.count == 1 ? ayni : ayni + [ArkaSecenegi(sayfa: son.sol, ters: true, dondur: false), ArkaSecenegi(sayfa: son.sag, ters: true, dondur: true)]
}

@MainActor
final class Dizgi: NSObject, WKNavigationDelegate {
    nonisolated static let en: CGFloat = 840, boy: CGFloat = 1190     // 2 piksel = 1 punto, A5
    private var web: WKWebView!
    private var bekleyen: CheckedContinuation<Void, Error>?

    struct Sonuc {
        let metin: Metin
        let sayfalar: [CGPDFPage]
        let notSayfasi: Int        // 4'ün katına tamamlandıktan sonraki sayı
    }

    func diz(_ ham: Metin, _ ayar: DizgiAyari, _ kapak: KapakAyari = KapakAyari()) async throws -> Sonuc {
        let metin = kapak.uygula(ham)
        let k = WKWebViewConfiguration()
        k.defaultWebpagePreferences.allowsContentJavaScript = false
        k.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: Self.en, height: Self.boy), configuration: k)
        web.appearance = NSAppearance(named: .aqua)
        web.navigationDelegate = self
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            bekleyen = c
            web.loadHTMLString(html(metin, ayar, kapak), baseURL: nil)
        }
        let r = try await web.callAsyncJavaScript(Self.yerlestir, arguments: [
            "baslik": metin.baslik, "notSayfasi": ayar.notSayfasi,
            "notAdi": ["tr": "Notlar", "de": "Notizen"][metin.dil] ?? "Notes", "yeniSayfa": ayar.bolumYeniSayfa,
            "adlar": metin.basliklar.map(\.duz), "bolumler": metin.basliklar.map(\.bolum),
        ], contentWorld: .defaultClient)
        guard let r = r as? [Int], r.count == 2, r[0] > 0 else { throw KitapHatasi.dizgi("sayfa sayısı bulunamadı") }

        let n = r[0]
        var sayfalar: [CGPDFPage] = []
        for i in 0..<n {
            try Task.checkCancellation()
            let p = WKPDFConfiguration()
            p.rect = CGRect(x: CGFloat(i) * Self.en, y: 0, width: Self.en, height: Self.boy)
            let v = try await web.pdf(configuration: p)
            guard let s = CGPDFDocument(CGDataProvider(data: v as CFData)!)?.page(at: 1) else {
                throw KitapHatasi.dizgi("sayfa \(i + 1)")
            }
            sayfalar.append(s)
        }
        return Sonuc(metin: metin, sayfalar: sayfalar, notSayfasi: r[1])
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { bekleyen?.resume(); bekleyen = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { bekleyen?.resume(throwing: e); bekleyen = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { bekleyen?.resume(throwing: e); bekleyen = nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        bekleyen?.resume(throwing: KitapHatasi.dizgi("dizgi işlemi durdu")); bekleyen = nil
    }

    private func html(_ m: Metin, _ a: DizgiAyari, _ kapak: KapakAyari) -> String {
        let ad = kacis(m.baslik)
        let (on, arka) = kapak.html(m)
        let icindekilerAdi = ["tr": "İçindekiler", "de": "Inhalt"][m.dil] ?? "Contents"
        var h = """
        <section></section>
        <section class="kunye"><div>
        """
        if !m.yazar.isEmpty || !m.tarih.isEmpty {
            h += "<em>\(ad)</em>" + [m.yazar, m.tarih].filter { !$0.isEmpty }.map { "<br>\(kacis($0))" }.joined()
        }
        h += "</div></section>"
        if a.icindekiler, m.basliklar.filter(\.bolum).count >= 2 {
            let hepsi = m.basliklar.count <= 24
            h += "<section class=\"icindekiler\"><div class=\"tepe\">\(icindekilerAdi)<span class=\"sus\"><i></i></span></div>"
            for b in m.basliklar where b.bolum || hepsi {
                h += "<div class=\"satir\(b.bolum ? "" : " ikinci")\"><span>\(b.html)</span><u></u><b id=\"n\(b.id)\"></b></div>"
            }
            h += "</section>"
        }
        h += "<div id=\"basla\" class=\"yenisayfa\"></div>\(m.govde)<div id=\"son\"></div>"
        return """
        <!DOCTYPE html><html lang="\(kacis(m.dil))"><head><meta charset="utf-8"><style>
        :root { --p: \(a.punto * 2)px; --s: \((a.punto * 2 * 1.44).rounded())px; \(kapak.renkDegiskenleri) }
        \(Self.stil)
        \(KapakAyari.stil)
        \(Sema.stil)
        \(a.bolumYeniSayfa ? "h1.bolum { break-before: column; padding-top: 96px; } #basla + h1.bolum { break-before: auto; }" : "")
        </style></head><body><div id="akis">\(h)</div><div id="kenar">\(on)\(arka)</div></body></html>
        """
    }

    private static let stil = """
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body { background: #fff; height: 1190px; }
    body { font: var(--p)/var(--s) "Iowan Old Style", Charter, Georgia, serif; color: #1c1917; position: relative;
           font-variant-ligatures: common-ligatures; font-kerning: normal; -webkit-print-color-adjust: exact; }
    #akis { position: absolute; left: 96px; top: 112px; width: 648px; height: 960px;
            columns: 648px auto; column-gap: 192px; column-fill: auto; orphans: 2; widows: 2;
            hyphens: auto; -webkit-hyphens: auto; }
    section { height: 960px; break-after: column; hyphens: none; -webkit-hyphens: none; }
    .yenisayfa { break-before: column; height: 0; }
    section + #basla { break-before: auto; }

    .sus { display: flex; align-items: center; justify-content: center; gap: 14px; }
    .sus i { width: 9px; height: 9px; background: var(--r); transform: rotate(45deg); flex: none; }
    .sus::before, .sus::after { content: ""; width: 62px; height: 2px; background: var(--r); opacity: .7; }
    .ayrac { height: calc(var(--s) * 2); }
    .ayrac::before, .ayrac::after { display: none; }
    .ayrac i { width: 7px; height: 7px; }

    .kunye { display: flex; align-items: flex-end; font-size: 18px; line-height: 27px; color: #57534e; }

    .icindekiler { height: auto; }
    .tepe { text-align: center; font-weight: 700; font-size: 41px; line-height: 51px; padding-top: 96px; margin-bottom: 58px; }
    .tepe .sus, h1.bolum .sus { margin-top: 26px; }
    .satir { display: flex; align-items: baseline; margin-top: 15px; break-inside: avoid; }
    .satir span { max-width: 530px; } .satir u { flex: 1; margin: 0 12px; border-bottom: 2.5px dotted #b5aea7; }
    .satir b { font-weight: 400; min-width: 34px; text-align: right; }
    .satir.ikinci { margin-top: 4px; padding-left: 34px; font-size: .92em; color: #57534e; }

    p { text-align: justify; overflow-wrap: break-word; }
    p + p { text-indent: 1.5em; }
    .ar { font-family: Damascus, "Geeza Pro", serif; font-weight: 400; font-size: 1.22em; line-height: calc(var(--s) * 1.35); hyphens: none; -webkit-hyphens: none; }
    p.arapca { text-align: center; text-indent: 0; padding: calc(var(--s) * .6) 0 calc(var(--s) * .4); break-inside: avoid; }
    p.arapca .ar { font-size: 1.5em; line-height: calc(var(--s) * 1.75); }
    p.arapca + p { text-indent: 0; }
    h1, h2, h3, h4 { hyphens: none; -webkit-hyphens: none; break-inside: avoid; font-weight: 700; text-wrap: balance; overflow-wrap: anywhere; }
    /* Başlığın sayfa dibinde tek başına kalmasını önler. */
    h1::after, h2::after, h3::after, h4::after { content: ""; display: block; height: calc(var(--s) * 3); margin-bottom: calc(var(--s) * -3); }
    h1.bolum { text-align: center; font-size: 41px; line-height: 51px; font-weight: 700; padding-top: 48px; margin-bottom: 50px; }
    h1.bolum > span:first-child { display: block; }
    h2 { font-size: 1.24em; line-height: 1.35; margin: var(--s) 0 calc(var(--s) * .4); color: var(--k); }
    h3 { font-size: 1.06em; margin: calc(var(--s) * .8) 0 calc(var(--s) * .25); }
    h4 { font-size: 1em; font-style: italic; font-weight: 400; margin: calc(var(--s) * .7) 0 0; }
    p.ilk::first-letter { float: left; font-size: calc(var(--s) * 2.86); line-height: calc(var(--s) * 2.3); padding: calc(var(--s) * .32) 9px 0 0; color: var(--k); }

    ul, ol { margin: calc(var(--s) * .5) 0; padding-left: 1.7em; }
    li { margin: calc(var(--s) * .14) 0; } li p { text-align: left; text-indent: 0; } li p + p { margin-top: .4em; }
    li > ul, li > ol { margin: 0; }
    li::marker { color: var(--k); }
    li.is { list-style: none; position: relative; }
    .kutu { position: absolute; left: -32px; top: calc((var(--s) - 18px) / 2 - 1px); width: 18px; height: 18px; border: 2px solid var(--r); border-radius: 3px;
            font: 14px/14px Menlo, monospace; text-align: center; color: var(--k); }
    blockquote { margin: calc(var(--s) * .7) 34px; font-style: italic; break-inside: avoid; }
    blockquote em { font-style: normal; } blockquote p + p { text-indent: 0; margin-top: .4em; }
    code, pre, kbd { font-family: Menlo, monospace; hyphens: none; -webkit-hyphens: none; }
    code, kbd { font-size: .8em; overflow-wrap: anywhere; }
    pre { font-size: 15.5px; line-height: 23px; white-space: pre-wrap; overflow-wrap: anywhere; tab-size: 4; background: #f6f3ef;
          padding: 17px 20px; border-radius: 6px; margin: calc(var(--s) * .6) 0; -webkit-box-decoration-break: clone; box-decoration-break: clone; }
    table { width: 100%; border-collapse: collapse; font-size: .88em; line-height: 1.4; margin: calc(var(--s) * .7) 0;
            border-top: 2.5px solid #1c1917; border-bottom: 2.5px solid #1c1917; }
    th, td { padding: 8px 10px; vertical-align: top; overflow-wrap: break-word; }
    .uzun { overflow-wrap: anywhere; }
    th { font-weight: 700; border-bottom: 1.5px solid #1c1917; } tr { break-inside: avoid; }
    tr + tr td { border-top: 1px solid #ddd6ce; }
    figure { margin: calc(var(--s) * .7) 0; text-align: center; break-inside: avoid; text-indent: 0; }
    img { max-width: 100%; max-height: 720px; }
    td img { max-height: 260px; }
    table.butun { break-inside: avoid; }
    img.simge { height: 1.1em; width: auto; vertical-align: -.18em; }
    .yan { display: flex; gap: 18px; align-items: flex-start; justify-content: center; margin: calc(var(--s) * .7) auto; break-inside: avoid; }
    .yan figure { flex: var(--o, 1) 1 0; min-width: 0; margin: 0; }
    .yan img { display: block; width: 100%; height: auto; max-height: none; aspect-ratio: var(--o, auto); }
    figcaption { font-size: .84em; line-height: 1.4; font-style: italic; color: #57534e; }
    .eksik { border: 1.5px dashed #b5aea7; padding: 24px; font-size: .84em; color: #57534e; }
    sup, sub { font-size: .66em; line-height: 0; }
    .notlar { margin-top: calc(var(--s) * 1.2); border-top: 1.5px solid #b5aea7; font-size: .84em; line-height: 1.42; }
    .notlar p { text-indent: 0; padding-left: 1.7em; margin-top: .35em; text-align: left; }
    .notlar p b { display: inline-block; width: 1.7em; margin-left: -1.7em; font-weight: 400; color: var(--k); }

    #kenar .kyazi { position: absolute; text-align: center; width: 648px; color: #57534e; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    #kenar .bas { top: 60px; font-size: 17px; line-height: 24px; font-style: italic; }
    #kenar .no { top: 1098px; font-size: 18px; line-height: 26px; }
    #kenar .cizgi { position: absolute; width: 648px; height: 1px; background: #a39c94; }
    """

    /// Başlıkların düştüğü sayfaları bulur, içindekileri ve sayfa kenarlarını doldurur, toplam sayfayı döndürür.
    private static let yerlestir = """
    const EN = 840, kenar = document.getElementById('kenar');
    const sayfa = e => Math.floor((e.getClientRects()[0].left + window.scrollX) / EN);
    const ekle = (i, sinif, yazi) => {
      const d = document.createElement('div');
      d.className = 'kyazi ' + sinif; d.textContent = yazi; d.style.left = (i * EN + 96) + 'px';
      kenar.appendChild(d); return d;
    };
    const ilk = sayfa(document.getElementById('basla')), son = sayfa(document.getElementById('son'));
    const yer = adlar.map((_, i) => sayfa(document.getElementById('b' + i)));
    yer.forEach((s, i) => { const n = document.getElementById('n' + i); if (n) n.textContent = s + 1; });
    let bolum = -1;
    for (let i = ilk; i <= son; i++) {
      let acilis = i === ilk;
      yer.forEach((s, k) => { if (bolumler[k] && s === i) { if (bolum < k) bolum = k; if (yeniSayfa) acilis = true; } });
      if (!acilis) ekle(i, 'bas', i % 2 === 1 || bolum < 0 ? baslik : adlar[bolum]);
      ekle(i, 'no', i + 1);
    }
    const toplam = Math.ceil((son + 2 + notSayfasi) / 4) * 4;
    let notlar = 0;
    if (notSayfasi > 0) for (let i = son + 1; i < toplam - 1; i++, notlar++) {
      ekle(i, 'bas', notAdi);
      ekle(i, 'no', i + 1);
      for (let y = 157; y <= 1072; y += 45) {      // 8 mm aralık
        const c = document.createElement('div');
        c.className = 'cizgi'; c.style.left = (i * EN + 96) + 'px'; c.style.top = y + 'px';
        kenar.appendChild(c);
      }
    }
    document.querySelector('.kapak.arka').style.left = ((toplam - 1) * EN) + 'px';
    // Uzun kapak yazıları panoya sığana kadar küçülür.
    for (const [pano, yazi] of [['.kapak:not(.arka) .pano', '.ad'], ['.arka .pano', '.yazi']]) {
      const p = document.querySelector(pano), e = p.querySelector(yazi);
      let b = parseFloat(getComputedStyle(e).fontSize);
      while (b > 13 && [...p.children].reduce((t, c) => t + c.offsetHeight, 0) > p.clientHeight
             - parseFloat(getComputedStyle(p).paddingTop) - parseFloat(getComputedStyle(p).paddingBottom) - 90) {
        b -= 1; e.style.fontSize = b + 'px'; if (yazi === '.yazi') e.style.lineHeight = '1.5';
      }
    }
    document.body.style.width = (toplam * EN) + 'px';
    return [toplam, notlar];
    """
}

// MARK: PDF üretimi

private let kagit = CGRect(x: 0, y: 0, width: 841.89, height: 595.276)     // A4 yatay
private let cilt: CGFloat = 4     // kat yerinden uzaklaştırma, punto

private func pdfYaz(_ kutu: CGRect, _ baslik: String, _ yazar: String, _ ciz: (CGContext, () -> Void) -> Void) -> Data {
    let v = NSMutableData()
    var k = kutu
    let bilgi = [kCGPDFContextTitle: baslik, kCGPDFContextAuthor: yazar, kCGPDFContextCreator: "Kitapçık"] as CFDictionary
    let c = CGContext(consumer: CGDataConsumer(data: v)!, mediaBox: &k, bilgi)!
    ciz(c) { c.beginPDFPage(nil) }
    c.closePDF()
    return v as Data
}

private func sayfaCiz(_ c: CGContext, _ s: CGPDFPage, no: Int, kutu: CGRect) {
    c.saveGState()
    c.clip(to: kutu)
    c.translateBy(x: kutu.midX - Dizgi.en / 4 + (no % 2 == 1 ? cilt : -cilt), y: kutu.midY - Dizgi.boy / 4)
    c.scaleBy(x: 0.5, y: 0.5)
    c.drawPDFPage(s)
    c.restoreGState()
}

@MainActor func okumaPDF(_ s: Dizgi.Sonuc) -> Data {
    let a5 = CGRect(x: 0, y: 0, width: kagit.width / 2, height: kagit.height)
    return pdfYaz(a5, s.metin.baslik, s.metin.yazar) { c, yeni in
        for (i, p) in s.sayfalar.enumerated() { yeni(); sayfaCiz(c, p, no: i + 1, kutu: a5); c.endPDFPage() }
    }
}

@MainActor func baskiPDF(_ s: Dizgi.Sonuc, _ yuzler: (ic: [Yuz], arka: [Yuz]), dondur: Bool) -> Data {
    let (sol, sag) = kagit.divided(atDistance: kagit.width / 2, from: .minXEdge)
    return pdfYaz(kagit, s.metin.baslik, s.metin.yazar) { c, yeni in
        for y in yuzler.ic + yuzler.arka {
            yeni()
            if dondur, !y.ic { c.translateBy(x: kagit.width, y: kagit.height); c.rotate(by: .pi) }
            sayfaCiz(c, s.sayfalar[y.sol - 1], no: y.sol, kutu: sol)
            sayfaCiz(c, s.sayfalar[y.sag - 1], no: y.sag, kutu: sag)
            c.endPDFPage()
        }
    }
}

/// Aynı adda, bu uygulamanın üretmediği bir dosya varsa üstüne yazmaz.
func kaydet(_ v: Data, klasor: URL, ad: String) throws -> URL {
    var hedef = klasor.appendingPathComponent(ad + ".pdf"), n = 2
    while FileManager.default.fileExists(atPath: hedef.path),
          PDFDocument(url: hedef)?.documentAttributes?[PDFDocumentAttribute.creatorAttribute] as? String != "Kitapçık" {
        hedef = klasor.appendingPathComponent("\(ad) \(n).pdf"); n += 1
    }
    do { try v.write(to: hedef, options: .atomic) } catch { throw KitapHatasi.yazilamadi(error.localizedDescription) }
    return hedef
}

@MainActor func yazdirmaIslemi(_ d: PDFDocument, _ bilgi: NSPrintInfo) -> NSPrintOperation? {
    bilgi.paperSize = NSSize(width: 595.276, height: 841.89)
    bilgi.orientation = .landscape
    bilgi.topMargin = 0; bilgi.bottomMargin = 0; bilgi.leftMargin = 0; bilgi.rightMargin = 0
    bilgi.isHorizontallyCentered = true; bilgi.isVerticallyCentered = true
    return d.printOperation(for: bilgi, scalingMode: .pageScaleNone, autoRotate: false)
}
