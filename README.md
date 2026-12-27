# Kitapçık

Markdown dosyasını, A4 kâğıda basılıp ortadan katlanan bir kitapçığa çevirir.

**Tarayıcıda kullan: [sidre.site/mdtobook](https://sidre.site/mdtobook/)**

![Kitapçık](web/onizleme.png)

*Turns a Markdown file into a print-ready A5 booklet, imposed two pages per A4 side. Runs entirely in the browser; there is also a native macOS app. The interface is in Turkish.*

## Ne yapar?

- Kapağı, içindekileri, sayfa numaralarını, dipnotları ve satır sonu hecelemeyi kendisi hazırlar.
- Her A4 yüzüne iki A5 sayfa yerleştirir. Önce bütün iç yüzler, sonra arka yüzler basılır; biten deste sıralı çıkar.
- Dört kapak biçimi, on beş hazır renk ve kendi seçtiğin bir renk. Yazılar seçilen renge göre okunaklı kalır.
- Mermaid akış şemalarını (`flowchart`, `graph`) çizer. Öteki şema türleri kod olarak basılır.
- Sona çizgili not sayfaları ekler, kalın kitapları 4 ya da 8 yapraklık formalara böler.
- Tarayıcı sürümünde dosya hiçbir yere yüklenmez, kitap bilgisayarında hazırlanır.

## Dosyanın başına yazabileceklerin

```yaml
---
title: Kitabın adı
subtitle: Alt başlık
author: Yazar
date: Aralık 2026
lang: tr
---
```

Bunlar yoksa ilk büyük başlık kitabın adı olur. `<!-- pagebreak -->` yeni sayfa başlatır.

## Baskı

1. **İç yüzleri yazdır.** A4 ve yatay seçili olsun, çift taraflı baskıyı kapat, ölçeği %100 bırak.
2. Desteyi sırasını bozmadan, boş yüzler üstte kalacak şekilde besleyiciye koy.
3. **Arka yüzleri yazdır.** Yanlış çıkarsa "Arka yüzler doğru mu?" bölümü doğru ayarı bulur ve hatırlar.
4. Ortadan katla, zımbala.

## Klasörler

- `web/`: tarayıcı sürümü. Düz HTML, CSS ve JavaScript; kurulum ya da derleme gerektirmez. Denemek için bir yerel sunucu yeter:

  ```bash
  python3 -m http.server -d web
  ```

- `kaynak/`: Mac uygulaması (Swift, macOS 13 ve sonrası). Xcode komut satırı araçlarıyla derlenir:

  ```bash
  ./kaynak/derle.sh
  ```

Hiçbirinde dış kitaplık kullanılmaz.
