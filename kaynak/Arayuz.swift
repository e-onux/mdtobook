import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

let vurgu = Color(nsColor: NSColor(name: nil) {
    $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0.80, green: 0.36, blue: 0.34, alpha: 1)
        : NSColor(srgbRed: 0.486, green: 0.137, blue: 0.137, alpha: 1)
})

@MainActor
final class Model: ObservableObject {
    enum Bolum: String, CaseIterable { case baski = "Baskı", kapak = "Kapak", sayfalar = "Sayfalar" }

    struct Kitap {
        let kaynak: URL
        let ad: String
        let metin: Metin           // dosyadan okunan, kapak ayarı uygulanmamış bilgiler
        let notSayfasi: Int
        let yuzler: (ic: [Yuz], arka: [Yuz])
        let baski: PDFDocument
        let okuma: PDFDocument
        let baskiDosyasi: URL
        let okumaDosyasi: URL
        var sayfa: Int { okuma.pageCount }
        var yaprak: Int { yuzler.ic.count }
    }

    @Published var kitap: Kitap?
    @Published var calisiyor = false
    @Published var hata: String?
    @Published var surukleniyor = false
    @Published var resimSurukleniyor = false
    @Published var bolum = Bolum.baski { didSet { if bolum != oldValue { kitapGorunumu = bolum != .baski } } }
    @Published var kitapGorunumu = false
    @Published var kapak = KapakAyari() {
        didSet {
            guard kapak != oldValue, !kapakYukleniyor else { return }
            kapagiSakla()
            // Yazarken her harfte yeniden dizmemek için kısa bir bekleme.
            yenile(bekle: true)
        }
    }
    @Published var icBasildi = false
    @Published var arkaBasildi = false
    @Published var arkaYardimi = false
    @Published var arkaSonucu: String?
    @Published var dizgi = DizgiAyari() { didSet { if dizgi != oldValue { sakla(); yenile() } } }
    @Published var baski = BaskiAyari() { didSet { if baski != oldValue { sakla(); yerlestir(icDegisti: baski.formaYaprak != oldValue.formaYaprak || baski.tersSira != oldValue.tersSira) } } }

    weak var pencere: NSWindow?
    weak var pdf: PDFView?
    private var kaynak: URL?
    private var ham: Metin?
    private var kapakYukleniyor = false
    private var sonuc: Dizgi.Sonuc?
    private var is_: Task<Void, Never>?
    private var yaziciBilgisi: NSPrintInfo?
    private var basilanIc = false
    private var basilanAyar = BaskiAyari()
    private var sonArka = BaskiAyari()      // son arka yüz baskısında geçerli olan ayar
    private let kayit = UserDefaults.standard

    init() {
        kayit.register(defaults: ["punto": 10.5, "icindekiler": true, "yeniSayfa": true, "ters": true])
        dizgi = DizgiAyari(punto: kayit.double(forKey: "punto"), icindekiler: kayit.bool(forKey: "icindekiler"),
                           bolumYeniSayfa: kayit.bool(forKey: "yeniSayfa"), notSayfasi: kayit.integer(forKey: "notSayfasi"))
        baski = BaskiAyari(formaYaprak: kayit.integer(forKey: "forma"), tersSira: kayit.bool(forKey: "ters"),
                           arkaDondur: kayit.bool(forKey: "dondur"))
        sonArka = baski
        if kayit.object(forKey: "sonTers") != nil {
            sonArka.tersSira = kayit.bool(forKey: "sonTers")
            sonArka.arkaDondur = kayit.bool(forKey: "sonDondur")
        }
    }

    /// Kullanıcının kapağın arkasında gördüğü sayfaya göre ayarı düzeltir.
    func arkaDuzelt(_ s: ArkaSecenegi) {
        var yeni = baski
        yeni.tersSira = sonArka.tersSira != s.ters
        yeni.arkaDondur = sonArka.arkaDondur != s.dondur
        baski = yeni
        if s.dogru {
            arkaSonucu = "Ayar doğru ve kayıtlı. Desteyi hep bu seferki gibi koy."
        } else {
            icBasildi = false; arkaBasildi = false
            arkaSonucu = "Ayar düzeltildi. İki yüzü yeniden bastır, desteyi son seferki gibi koy."
        }
    }

    private func sakla() {
        kayit.set(dizgi.punto, forKey: "punto")
        kayit.set(dizgi.icindekiler, forKey: "icindekiler")
        kayit.set(dizgi.bolumYeniSayfa, forKey: "yeniSayfa")
        kayit.set(dizgi.notSayfasi, forKey: "notSayfasi")
        kayit.set(baski.formaYaprak, forKey: "forma")
        kayit.set(baski.tersSira, forKey: "ters")
        kayit.set(baski.arkaDondur, forKey: "dondur")
    }

    // Kapak her kitap için ayrı saklanır; yeni kitap son kullanılan tarz ve renkle başlar.
    private func kapakOku(_ url: URL) -> KapakAyari {
        let hepsi = kayit.dictionary(forKey: "kapaklar") as? [String: Data] ?? [:]
        if let v = hepsi[url.path], let k = try? JSONDecoder().decode(KapakAyari.self, from: v) { return k }
        var k = KapakAyari()
        k.renk = kayit.string(forKey: "sonRenk") ?? k.renk
        if let t = kayit.string(forKey: "sonTarz").flatMap(KapakAyari.Tarz.init), t != .resimli { k.tarz = t }
        return k
    }

    private func kapagiSakla() {
        guard let url = kaynak, let v = try? JSONEncoder().encode(kapak) else { return }
        var hepsi = kayit.dictionary(forKey: "kapaklar") as? [String: Data] ?? [:]
        hepsi[url.path] = v
        kayit.set(hepsi, forKey: "kapaklar")
        kayit.set(kapak.renk, forKey: "sonRenk")
        kayit.set(kapak.tarz.rawValue, forKey: "sonTarz")
    }

    private func kapagiYukle(_ url: URL) {
        kapakYukleniyor = true
        kapak = kapakOku(url)
        kapakYukleniyor = false
    }

    func ac(_ url: URL) {
        if kaynak != url { kaynak = url; kapagiYukle(url) }
        yenile()
    }

    func kapakResmi(_ url: URL) {
        guard kitap != nil else { return }
        guard NSImage(contentsOf: url) != nil else { hata = "\(url.lastPathComponent) resim olarak açılamadı."; return }
        var k = kapak
        k.resim = url.path
        k.tarz = .resimli
        kapak = k
        bolum = .kapak
    }

    func kapagaGit(arka: Bool) {
        kitapGorunumu = true
        DispatchQueue.main.async { [self] in
            guard let d = pdf?.document, let s = d.page(at: arka ? d.pageCount - 1 : 0) else { return }
            pdf?.go(to: s)
        }
    }

    func resimSec() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.message = "Kapak resmini seç"
        if p.runModal() == .OK, let u = p.url { kapakResmi(u) }
    }

    func yenile() { yenile(bekle: false) }

    private func yenile(bekle: Bool) {
        guard let url = kaynak else { return }
        is_?.cancel()
        calisiyor = true
        let ayar = dizgi, kapak = kapak
        is_ = Task {
            do {
                if bekle { try await Task.sleep(nanoseconds: 450_000_000) }
                let metin = try MetinOkuyucu.oku(url)
                let s = try await Dizgi().diz(metin, ayar, kapak)
                try Task.checkCancellation()
                sonuc = s
                ham = metin
                calisiyor = false
                icBasildi = false; arkaBasildi = false
                try kur(s, url)
            } catch {
                if Task.isCancelled { return }
                calisiyor = false
                // Ekranda eski kitap kalıyorsa ayarlar da onun kaynağına uygulansın.
                if let eski = kitap?.kaynak, eski != url { kaynak = eski; kapagiYukle(eski) }
                else if kitap == nil { kaynak = nil }
                hata = error.localizedDescription
            }
        }
    }

    private func yerlestir(icDegisti: Bool) {
        if icDegisti { icBasildi = false; arkaBasildi = false }
        guard !calisiyor, let s = sonuc, let url = kitap?.kaynak else { return }
        do { try kur(s, url) } catch { hata = error.localizedDescription }
    }

    private func kur(_ s: Dizgi.Sonuc, _ url: URL) throws {
        let y = yuzSirasi(sayfa: s.sayfalar.count, ayar: baski)
        let b = baskiPDF(s, y, dondur: baski.arkaDondur), o = okumaPDF(s)
        let klasor = url.deletingLastPathComponent(), ad = url.deletingPathExtension().lastPathComponent
        let bu = try kaydet(b, klasor: klasor, ad: ad + " - Baskı")
        let ou = try kaydet(o, klasor: klasor, ad: ad + " - Okuma")
        guard let bd = PDFDocument(data: b), let od = PDFDocument(data: o) else { throw KitapHatasi.dizgi("PDF açılamadı") }
        kitap = Kitap(kaynak: url, ad: s.metin.baslik, metin: ham ?? s.metin, notSayfasi: s.notSayfasi, yuzler: y, baski: bd, okuma: od, baskiDosyasi: bu, okumaDosyasi: ou)
    }

    func sec() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.init(filenameExtension: "md")!, .init(filenameExtension: "markdown")!, .plainText]
        p.message = "Kitaba çevrilecek Markdown dosyasını seç"
        if p.runModal() == .OK, let u = p.url { ac(u) }
    }

    // MARK: Yazdırma

    func yazdir(ic: Bool) {
        guard let k = kitap, let pencere else { return }
        let d = PDFDocument(), bas = ic ? 0 : k.yaprak
        for i in 0..<k.yaprak {
            guard let s = k.baski.page(at: bas + i)?.copy() as? PDFPage else { return }
            d.insert(s, at: i)
        }
        // Arka yüzler, iç yüzlerin basıldığı yazıcıya aynı ayarlarla, yeniden sormadan gider.
        let ayniIs = !ic && icBasildi ? yaziciBilgisi : nil
        let bilgi = (ayniIs ?? NSPrintInfo.shared).copy() as! NSPrintInfo
        guard let op = yazdirmaIslemi(d, bilgi) else { return }
        op.jobTitle = "\(k.ad), \(ic ? "iç" : "arka") yüzler"
        op.showsPrintPanel = ayniIs == nil
        op.printPanel.options = [.showsCopies, .showsPreview]
        basilanIc = ic
        basilanAyar = baski
        op.runModal(for: pencere, delegate: self, didRun: #selector(yazdirildi(_:basarili:baglam:)), contextInfo: nil)
    }

    @objc private func yazdirildi(_ op: NSPrintOperation, basarili: Bool, baglam: UnsafeMutableRawPointer?) {
        guard basarili else { return }
        if basilanIc {
            yaziciBilgisi = op.printInfo.copy() as? NSPrintInfo
            icBasildi = true; arkaBasildi = false
            arkaSonucu = nil
        } else {
            arkaBasildi = true
            sonArka = basilanAyar
            kayit.set(sonArka.tersSira, forKey: "sonTers")
            kayit.set(sonArka.arkaDondur, forKey: "sonDondur")
            arkaSonucu = nil
            arkaYardimi = true
        }
    }
}

// MARK: Görünümler

struct AnaGorunum: View {
    @ObservedObject var m: Model

    var body: some View {
        Group {
            if let k = m.kitap {
                HStack(spacing: 0) {
                    YanPanel(m: m, k: k).frame(width: 306)
                    Divider()
                    Onizleme(m: m, k: k)
                }
            } else { Karsilama(m: m) }
        }
        .overlay {
            if m.calisiyor, m.kitap == nil {
                ProgressView("Kitap diziliyor").padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if m.surukleniyor, m.kitap != nil {
                ZStack {
                    Rectangle().fill(.regularMaterial)
                    Text(m.resimSurukleniyor ? "Bırak, kapak resmi olsun" : "Bırak, yeni kitap hazırlansın").font(.system(size: 24, design: .serif))
                }
            }
        }
        .tint(vurgu)
        .alert("Olmadı", isPresented: Binding(get: { m.hata != nil }, set: { if !$0 { m.hata = nil } })) {
            Button("Tamam") {}
        } message: { Text(m.hata ?? "") }
        .frame(minWidth: 900, minHeight: 660)
    }
}

struct Karsilama: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "book").font(.system(size: 58, weight: .ultraLight)).foregroundStyle(vurgu)
            Text("Markdown dosyanı buraya bırak").font(.system(size: 28, weight: .semibold, design: .serif))
            Text("A4 kâğıda basılıp ortadan katlanan bir kitapçığa dönüşsün.").foregroundStyle(.secondary)
            Button("Dosya seç") { m.sec() }.controlSize(.large).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(m.surukleniyor ? vurgu.opacity(0.08) : .clear)
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(m.surukleniyor ? vurgu : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: m.surukleniyor ? 2 : 1, dash: [7, 5]))
        }
        .padding(28)
        .animation(.easeOut(duration: 0.15), value: m.surukleniyor)
    }
}

struct YanPanel: View {
    @ObservedObject var m: Model
    let k: Model.Kitap

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(k.ad).font(.system(size: 22, weight: .semibold, design: .serif)).lineLimit(3)
                    HStack(spacing: 8) {
                        Text("\(k.sayfa) sayfa, \(k.yaprak) yaprak A4").foregroundStyle(.secondary)
                        if m.calisiyor { ProgressView().controlSize(.small) }
                    }.frame(height: 18)
                }
                Picker("Bölüm", selection: $m.bolum) {
                    ForEach(Model.Bolum.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch m.bolum {
                    case .baski:
                        baski
                        Divider()
                        dosyalar
                    case .kapak: KapakPaneli(m: m, metin: k.metin)
                    case .sayfalar: dizgi
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var dosyalar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PDF dosyaları").font(.headline)
            HStack {
                Button("Baskı PDF'i") { NSWorkspace.shared.open(k.baskiDosyasi) }
                Button("Okuma PDF'i") { NSWorkspace.shared.open(k.okumaDosyasi) }
            }
            Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([k.baskiDosyasi, k.okumaDosyasi]) }
                .buttonStyle(.link)
            Text("Başka bir kitap için dosyayı pencereye bırak.").font(.callout).foregroundStyle(.secondary).padding(.top, 8)
        }
    }

    private var notAciklamasi: String {
        if m.dizgi.notSayfasi == 0 { return "Kitabın sonuna 8 mm aralıklı, çizgili sayfalar ekler." }
        if k.notSayfasi > m.dizgi.notSayfasi {
            return "Kitapta \(k.notSayfasi) çizgili sayfa var. Yaprak dört sayfadan oluştuğu için boş kalacak sayfalar da çizgili basılır."
        }
        return "Kitapta \(k.notSayfasi) çizgili sayfa var."
    }

    private var bitis: String {
        if !m.baski.tersSira { return "Birinci yaprak en altta, kapak yüzü aşağı baksın. Ötekileri sırayla üstüne koy, ortadan katla ve zımbala." }
        if m.baski.formaYaprak == 0 { return "Yapraklar sıralı: kapak en altta, yüzü aşağı bakıyor. Desteyi olduğu gibi al, ortadan katla ve zımbala." }
        return "Yapraklar sıralı. Alttan başlayarak \(m.baski.formaYaprak) yaprak say, her grubu kendi içinde katla."
    }

    private var baski: some View {
        VStack(alignment: .leading, spacing: 10) {
            if k.metin.cizilemeyenSema > 0 {
                Label("\(k.metin.cizilemeyenSema) şema çizilemedi, kod olarak basılacak.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(vurgu).fixedSize(horizontal: false, vertical: true)
            }
            dugme("1. İç yüzleri yazdır", bitti: m.icBasildi, one: !m.icBasildi) { m.yazdir(ic: true) }
            if m.icBasildi && !m.arkaBasildi {
                Text("Bütün yapraklar çıkınca desteyi olduğu gibi al, sırasını bozma. Boş yüzler üstte kalacak şekilde besleyiciye koy, sonra arka yüzleri bastır. Daha önce bastıysan aynı şekilde koy.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            dugme("2. Arka yüzleri de yazdır", bitti: m.arkaBasildi, one: m.icBasildi && !m.arkaBasildi) { m.yazdir(ic: false) }
            if m.arkaBasildi {
                Text(bitis)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Arka yüzler doğru mu?", isExpanded: $m.arkaYardimi) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Son baskıda kapağın olduğu yaprağı al, kapağı kitap gibi aç. Hemen arkasında hangi sayfa var?")
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(arkaSecenekleri(k.yuzler.ic), id: \.sayfa) { s in
                        Button { m.arkaDuzelt(s) } label: {
                            Text("Sayfa \(s.sayfa)" + (s.sayfa == 2 ? " (numarasız)" : "") + (s.dondur ? ", baş aşağı" : ""))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    if let r = m.arkaSonucu {
                        Text(r).fontWeight(.medium).foregroundStyle(vurgu).fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    Toggle("Yaprakları ters sırada bas", isOn: $m.baski.tersSira)
                    Toggle("Baş aşağı çevir (180°)", isOn: $m.baski.arkaDondur)
                }
                .padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.callout).padding(.top, 2)
        }
        .disabled(m.calisiyor)
    }

    @ViewBuilder
    private func dugme(_ ad: String, bitti: Bool, one: Bool, _ is_: @escaping () -> Void) -> some View {
        let etiket = Label(ad, systemImage: bitti ? "checkmark" : "printer").frame(maxWidth: .infinity)
        if one { Button(action: is_) { etiket }.buttonStyle(.borderedProminent).controlSize(.large) }
        else { Button(action: is_) { etiket }.buttonStyle(.bordered).controlSize(.large) }
    }

    private var dizgi: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Yazı", selection: $m.dizgi.punto) {
                Text("Küçük").tag(9.5); Text("Orta").tag(10.5); Text("Büyük").tag(12.0)
            }.pickerStyle(.segmented)
            Toggle("İçindekiler sayfası", isOn: $m.dizgi.icindekiler)
            Toggle("Her bölüm yeni sayfada başlasın", isOn: $m.dizgi.bolumYeniSayfa)
            Divider().padding(.vertical, 4)
            Stepper(value: $m.dizgi.notSayfasi, in: 0...60) {
                HStack {
                    Text("Sonda çizgili not sayfası")
                    Spacer()
                    Text("\(m.dizgi.notSayfasi)").monospacedDigit().fontWeight(.medium)
                }
            }
            Text(notAciklamasi).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 4)
            Picker("Ciltleme", selection: $m.baski.formaYaprak) {
                Text("Tek deste, zımba").tag(0)
                Text("4 yapraklık formalar").tag(4)
                Text("8 yapraklık formalar").tag(8)
            }
            if m.baski.formaYaprak == 0, k.yaprak > 15 {
                Text("\(k.yaprak) yaprak tek destede zor katlanır. Formalara bölmek daha iyi sonuç verir.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct KapakPaneli: View {
    @ObservedObject var m: Model
    let metin: Metin

    private var renk: Color { Self.renk(m.kapak.renk) }
    static func renk(_ kod: String) -> Color {
        let n = Int(kod, radix: 16) ?? 0
        return Color(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                ForEach(KapakAyari.Tarz.allCases, id: \.self) { t in
                    Button { m.kapak.tarz = t } label: {
                        VStack(spacing: 6) {
                            minik(t).frame(width: 50, height: 70)
                                .padding(3)
                                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(m.kapak.tarz == t ? vurgu : .clear, lineWidth: 2))
                            Text(t.ad).font(.caption).foregroundStyle(m.kapak.tarz == t ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(m.kapak.tarz == t ? .isSelected : [])
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 14), count: 5), alignment: .leading, spacing: 10) {
                ForEach(KapakAyari.renkler, id: \.kod) { r in
                    Button { m.kapak.renk = r.kod } label: {
                        Circle().fill(Self.renk(r.kod)).frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                            .padding(3)
                            .overlay(Circle().strokeBorder(m.kapak.renk == r.kod ? Color.primary : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain).help(r.ad).accessibilityLabel(r.ad)
                    .accessibilityAddTraits(m.kapak.renk == r.kod ? .isSelected : [])
                }
            }
            ColorPicker("Kendi rengin", selection: Binding(
                get: { Self.renk(m.kapak.renk) },
                set: { c in
                    guard let s = NSColor(c).usingColorSpace(.sRGB) else { return }
                    let b = [s.redComponent, s.greenComponent, s.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
                    m.kapak.renk = String(format: "%02x%02x%02x", b[0], b[1], b[2])
                }), supportsOpacity: false).font(.callout)
            if m.kapak.tarz == .resimli { resim }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                alan("Başlık", $m.kapak.baslik, metin.baslik)
                alan("Alt başlık", $m.kapak.altBaslik, metin.altBaslik)
                alan("Yazar", $m.kapak.yazar, metin.yazar)
                alan("Tarih", $m.kapak.tarih, metin.tarih)
                Text("Boş bıraktığın alan, Markdown dosyasındaki bilgiyi kullanır.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Arka kapak yazısı").font(.callout)
                    Spacer()
                    Button("Göster") { m.kapagaGit(arka: true) }.buttonStyle(.link).accessibilityLabel("Arka kapağı göster")
                }
                TextEditor(text: $m.kapak.arkaYazi).font(.body).frame(height: 96)
                    .scrollContentBackground(.hidden).padding(5)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
            }
        }
    }

    private var resim: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(m.kapak.resim == nil ? "Resim seç" : "Resmi değiştir") { m.resimSec() }
                if let r = m.kapak.resim {
                    Text(URL(fileURLWithPath: r).lastPathComponent).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            if let r = m.kapak.resim, !FileManager.default.fileExists(atPath: r) {
                Text("Bu resim artık yerinde değil, kapak çerçeveli basılır.").font(.callout).foregroundStyle(vurgu)
            } else if m.kapak.resim == nil {
                Text("Resmi pencereye de bırakabilirsin.").font(.callout).foregroundStyle(.secondary)
            }
            Picker("Resim", selection: $m.kapak.doldur) {
                Text("Tamamı görünsün").tag(false)
                Text("Alanı doldursun").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
        }
    }

    private func alan(_ ad: String, _ deger: Binding<String>, _ dosyadaki: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(ad).font(.callout).frame(width: 66, alignment: .leading)
            TextField(ad, text: deger, prompt: Text(dosyadaki.isEmpty ? "Yok" : dosyadaki)).labelsHidden().textFieldStyle(.roundedBorder)
        }
    }

    @ViewBuilder private func minik(_ t: KapakAyari.Tarz) -> some View {
        let cizgi = { (en: CGFloat, boy: CGFloat, r: Color) in Rectangle().fill(r).frame(width: en, height: boy) }
        ZStack {
            Rectangle().fill(.white)
            switch t {
            case .cerceve:
                Rectangle().strokeBorder(renk, lineWidth: 1).padding(5)
                VStack(spacing: 4) { cizgi(24, 4, renk); cizgi(16, 1.5, .gray) }
            case .sade:
                VStack(alignment: .leading, spacing: 4) { cizgi(10, 2, renk); cizgi(30, 4, .black.opacity(0.8)); cizgi(20, 1.5, .gray) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 7).padding(.top, 18)
            case .renkli:
                Rectangle().fill(renk).padding(3)
                VStack(spacing: 4) { cizgi(24, 4, .white); cizgi(16, 1.5, .white.opacity(0.7)) }
            case .resimli:
                VStack(spacing: 4) {
                    ZStack { Rectangle().fill(renk.opacity(0.25)); Image(systemName: "photo").foregroundStyle(renk) }.frame(height: 42)
                    cizgi(24, 4, renk); cizgi(16, 1.5, .gray)
                    Spacer(minLength: 0)
                }.padding(3)
            }
        }
        .overlay(Rectangle().strokeBorder(.gray.opacity(0.35), lineWidth: 0.5))
    }
}

struct Onizleme: View {
    @ObservedObject var m: Model
    let k: Model.Kitap
    private var okuma: Bool { m.kitapGorunumu }
    @State private var sayfa = 0

    private var aciklama: String {
        if okuma {
            let son = k.sayfa - 1
            if sayfa <= 0 { return "Ön kapak" }
            if sayfa >= son { return "Arka kapak" }
            let sol = sayfa % 2 == 1 ? sayfa + 1 : sayfa
            return "Sayfa \(sol) ve \(sol + 1)"
        }
        let hepsi = k.yuzler.ic + k.yuzler.arka
        guard hepsi.indices.contains(sayfa) else { return "" }
        let y = hepsi[sayfa]
        return "\(y.yaprak). yaprağın \(y.ic ? "iç" : "arka") yüzü: solda sayfa \(y.sol), sağda sayfa \(y.sag)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Görünüm", selection: $m.kitapGorunumu) {
                    Text("Baskı sırası").tag(false); Text("Kitap").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
                Spacer()
                Text(aciklama).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                if okuma {
                    Button { m.pdf?.goToPreviousPage(nil) } label: { Image(systemName: "chevron.left") }
                        .disabled(sayfa <= 0).accessibilityLabel("Önceki sayfalar")
                    Button { m.pdf?.goToNextPage(nil) } label: { Image(systemName: "chevron.right") }
                        .disabled(sayfa >= k.sayfa - 1).accessibilityLabel("Sonraki sayfalar")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            PDFGorunum(belge: okuma ? k.okuma : k.baski, kitapGibi: okuma, sayfa: $sayfa) { m.pdf = $0 }
        }
    }
}

struct PDFGorunum: NSViewRepresentable {
    let belge: PDFDocument
    let kitapGibi: Bool
    @Binding var sayfa: Int
    let hazir: (PDFView) -> Void

    final class Izleyici: NSObject {
        var degisti: ((Int) -> Void)?
        @objc func sayfaDegisti(_ n: Notification) {
            guard let v = n.object as? PDFView, let s = v.currentPage, let i = v.document?.index(for: s) else { return }
            DispatchQueue.main.async { self.degisti?(i) }
        }
    }
    func makeCoordinator() -> Izleyici { Izleyici() }
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.backgroundColor = .underPageBackgroundColor
        hazir(v)
        v.unregisterDraggedTypes()      // bırakılan dosyayı pencere karşılar
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Izleyici.sayfaDegisti),
                                               name: .PDFViewPageChanged, object: v)
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        context.coordinator.degisti = { sayfa = $0 }
        guard v.document !== belge else { return }
        // Ayar değişince aynı sayfada kalınır; görünüm değişince başa dönülür.
        let kal = v.document != nil && v.displaysAsBook == kitapGibi ? v.currentPage.flatMap { v.document?.index(for: $0) } : nil
        v.displayMode = kitapGibi ? .twoUp : .singlePageContinuous
        v.displaysAsBook = kitapGibi
        v.document = belge
        v.autoScales = true
        // Yeni görünüm yerleşmeden sayfaya gidilirse kaydırma yanlış yerde kalır.
        DispatchQueue.main.async {
            v.layoutDocumentView()
            if let s = belge.page(at: min(kal ?? 0, belge.pageCount - 1)) {
                v.go(to: CGRect(x: 0, y: s.bounds(for: .mediaBox).maxY, width: 1, height: 1), on: s)
            }
            sayfa = v.currentPage.map { belge.index(for: $0) } ?? 0
        }
    }
}

// MARK: Pencere

final class BirakmaAlani: NSView {
    var model: Model!
    private func dosya(_ s: NSDraggingInfo) -> (url: URL, resim: Bool)? {
        let u = s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if let m = u.first(where: { ["md", "markdown", "mdown", "mkd", "txt"].contains($0.pathExtension.lowercased()) }) { return (m, false) }
        if model.kitap != nil, let r = u.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }) { return (r, true) }
        return nil
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        guard let d = dosya(s) else { return [] }
        model.resimSurukleniyor = d.resim
        model.surukleniyor = true
        return .copy
    }
    override func draggingExited(_ s: NSDraggingInfo?) { model.surukleniyor = false }
    override func draggingEnded(_ s: NSDraggingInfo) { model.surukleniyor = false }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard let d = dosya(s) else { return false }
        model.surukleniyor = false
        if d.resim { model.kapakResmi(d.url) } else { model.ac(d.url) }
        return true
    }
}

@MainActor
final class Uygulama: NSObject, NSApplicationDelegate {
    let model = Model()
    var pencere: NSWindow!

    func applicationWillFinishLaunching(_ n: Notification) {
        pencere = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 780),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        pencere.title = "Kitapçık"
        pencere.isReleasedWhenClosed = false
        let alan = BirakmaAlani(frame: pencere.contentLayoutRect)
        alan.model = model
        alan.registerForDraggedTypes([.fileURL])
        let icerik = NSHostingView(rootView: AnaGorunum(m: model))
        icerik.frame = alan.bounds
        icerik.autoresizingMask = [.width, .height]
        alan.addSubview(icerik)
        pencere.contentView = alan
        pencere.contentMinSize = NSSize(width: 900, height: 660)
        pencere.center()
        pencere.setFrameAutosaveName("ana")
        model.pencere = pencere
        menu()
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        pencere.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { model.ac(u) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    @objc func ac() { model.sec() }
    @objc func yenile() { model.yenile() }

    private func menu() {
        let ana = NSMenu()
        func ekle(_ ad: String, _ ogeler: [(String, Selector, String, AnyObject?)]) {
            let m = NSMenu(title: ad)
            for (t, s, k, h) in ogeler { m.addItem(withTitle: t, action: s, keyEquivalent: k).target = h }
            let i = NSMenuItem(); i.submenu = m; ana.addItem(i)
        }
        ekle("Kitapçık", [("Kitapçık'ı Gizle", #selector(NSApplication.hide(_:)), "h", nil),
                          ("Kitapçık'tan Çık", #selector(NSApplication.terminate(_:)), "q", nil)])
        ekle("Dosya", [("Aç...", #selector(ac), "o", self), ("Dosyayı Yeniden Oku", #selector(yenile), "r", self),
                       ("Kapat", #selector(NSWindow.performClose(_:)), "w", nil)])
        ekle("Düzen", [("Geri Al", Selector(("undo:")), "z", nil), ("Yinele", Selector(("redo:")), "Z", nil),
                       ("Kes", #selector(NSText.cut(_:)), "x", nil), ("Kopyala", #selector(NSText.copy(_:)), "c", nil),
                       ("Yapıştır", #selector(NSText.paste(_:)), "v", nil), ("Tümünü Seç", #selector(NSText.selectAll(_:)), "a", nil)])
        NSApp.mainMenu = ana
    }
}
