// Kitabı A5 sayfalara böler ve sayfaları A4 yaprakların yüzlerine dağıtır.
import { kacis } from './metin.js?v=1';

const EN = 840;

// MARK: Renk

const bilesen = kod => [1, 3, 5].map(i => parseInt(kod.slice(i, i + 2), 16) / 255);
const isik = r => r.map(b => b <= 0.04045 ? b / 12.92 : ((b + 0.055) / 1.055) ** 2.4).reduce((t, b, i) => t + b * [0.2126, 0.7152, 0.0722][i], 0);
const karsitlik = (a, b) => { const [x, y] = [isik(a), isik(b)]; return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
const css = r => `rgb(${r.map(b => Math.round(b * 255)).join(' ')})`;

/** Doygunluğu koruyarak (HSL) istenen karşıtlığa kadar koyultur. */
function koyult(r, zemin, hedef) {
  const ust = Math.max(...r), alt = Math.min(...r), l = (ust + alt) / 2, yari = Math.min(l, 1 - l);
  let l2 = l, y = r;
  while (l2 > 0.06 && karsitlik(y, zemin) < hedef) {
    l2 -= 0.01;
    y = r.map(b => ust === alt ? l2 : l2 + (b - l) / yari * Math.min(l2, 1 - l2));
  }
  return y;
}

/** r: seçilen renk, k: beyaz üstünde okunan koyusu, u: rengin üstüne yazılan yazı. */
export function renkler(kod) {
  const r = bilesen(kod), krem = bilesen('#fbf6ec');
  return { r: css(r), k: css(koyult(r, [1, 1, 1], 4.6)), u: css(karsitlik(r, krem) >= 4 ? krem : koyult(r, r, 7)) };
}

// MARK: Yaprak sırası

/** Önce bütün yaprakların iç yüzleri, sonra arka (dış) yüzleri. Terslik iç yüzlere uygulanır:
    arka yüzler birinci yapraktan başlayınca biten deste, kapak en altta olacak şekilde sıralı çıkar. */
export function yuzSirasi(n, { forma, ters }) {
  const ic = [], arka = [], toplam = n / 4, boy = forma || toplam;
  for (let ilk = 0; ilk < toplam; ilk += boy) {
    const adet = Math.min(boy, toplam - ilk), bas = ilk * 4, son = bas + adet * 4;
    for (let i = 0; i < adet; i++) {
      ic.push({ yaprak: ilk + i + 1, ic: true, sol: bas + 2 * i + 2, sag: son - 2 * i - 1 });
      arka.push({ yaprak: ilk + i + 1, ic: false, sol: son - 2 * i, sag: bas + 2 * i + 1 });
    }
  }
  return { ic: ters ? ic.reverse() : ic, arka };
}

/** Yanlış çıkan bir baskıda kapağın arkasına düşen sayfadan doğru ayarı bulur. */
export function arkaSecenekleri(ic) {
  const s = [...ic].sort((a, b) => a.yaprak - b.yaprak), ilk = s[0], son = s.at(-1);
  const h = [{ sayfa: ilk.sol, ters: false, dondur: false }, { sayfa: ilk.sag, ters: false, dondur: true }];
  return s.length === 1 ? h : [...h, { sayfa: son.sol, ters: true, dondur: false }, { sayfa: son.sag, ters: true, dondur: true }];
}

// MARK: Kapak

function kapakHTML(m, kapak) {
  const t = kapak.tarz === 'resimli' && !kapak.resim ? 'cerceve' : kapak.tarz, u = [...m.baslik].length;
  const boyut = t === 'resimli' ? (u <= 24 ? 58 : 44) : u <= 18 ? 80 : u <= 45 ? 62 : 46;
  const ad = `<div class="ad" style="font-size:${boyut}px">${kacis(m.baslik)}</div>`, alt = m.altBaslik ? `<div class="alt">${kacis(m.altBaslik)}</div>` : '';
  const yazar = `<div class="uc">${kacis(m.yazar)}</div>`, tarih = `<div class="uc">${kacis(m.tarih)}</div>`, sus = '<div class="sus"><i></i></div>';
  const altta = `<div>${yazar}${m.tarih ? tarih : ''}</div>`;
  const ic = t === 'sade' ? `<div class="orta"><div class="serit"></div>${ad}${alt}</div>${altta}`
    : t === 'resimli' ? `<div class="gorsel${kapak.doldur ? ' dolu' : ''}"><img src="${kacis(kapak.resim)}" alt=""></div><div class="orta">${ad}${alt}</div>${altta}`
      : `${yazar}<div class="orta">${ad}${sus}${alt}</div>${tarih}`;
  const yazi = (kapak.arkaYazi || '').trim().split('\n').filter(Boolean).map(s => `<p>${kacis(s)}</p>`).join('');
  return [`<div class="kapak ${t}"><div class="pano">${ic}</div></div>`, `<div class="kapak arka ${t}"><div class="pano"><div class="yazi">${yazi}</div>${sus}</div></div>`];
}

/** Uzun kapak yazıları panoya sığana kadar küçülür. */
function sigdir(kapak, secici) {
  const p = kapak.querySelector('.pano'), e = p.querySelector(secici), c = getComputedStyle(p);
  const yer = p.clientHeight - parseFloat(c.paddingTop) - parseFloat(c.paddingBottom) - 90;
  let b = parseFloat(getComputedStyle(e).fontSize);
  while (b > 13 && [...p.children].reduce((t, x) => t + x.offsetHeight, 0) > yer) {
    e.style.fontSize = `${--b}px`;
    if (secici === '.yazi') e.style.lineHeight = '1.5';
  }
}

// MARK: Sayfalar

const olustur = html => { const t = document.createElement('template'); t.innerHTML = html; return t.content; };

function akisHTML(m, ayar) {
  const adi = { tr: 'İçindekiler', de: 'Inhalt' }[m.dil] ?? 'Contents';
  let h = '<section></section><section class="kunye"><div>';
  if (m.yazar || m.tarih) h += `<em>${kacis(m.baslik)}</em>` + [m.yazar, m.tarih].filter(Boolean).map(s => `<br>${kacis(s)}`).join('');
  h += '</div></section>';
  if (ayar.icindekiler && m.basliklar.filter(b => b.bolum).length >= 2) {
    const hepsi = m.basliklar.length <= 24;
    h += `<section class="icindekiler"><div class="tepe">${adi}<span class="sus"><i></i></span></div>`
      + m.basliklar.filter(b => b.bolum || hepsi).map(b => `<div class="satir${b.bolum ? '' : ' ikinci'}"><span>${b.html}</span><u></u><b id="n${b.id}"></b></div>`).join('') + '</section>';
  }
  return h + `<div class="yenisayfa basla"></div>${m.govde}<div class="son"></div>`;
}

/** Paragrafın içindeki resim paragrafı böler ve kalan yazı açıkta kalır; sayfalara dağıtılabilsin diye yeniden paragraf olur. */
function acikYaziyiSar(akis) {
  let p = null;
  for (const n of [...akis.childNodes]) {
    const satirIci = n.nodeType === 3 || /^(A|B|BR|CODE|DEL|EM|I|IMG|KBD|MARK|S|SMALL|SPAN|STRONG|SUB|SUP|U)$/.test(n.nodeName);
    if (!satirIci) { p = null; if (n.nodeName === 'P' && !n.hasChildNodes()) n.remove(); continue; }
    if (!p) { if (n.nodeType === 3 && !n.data.trim()) continue; p = document.createElement('p'); n.before(p); }
    p.append(n);
  }
}

/** m: metin, ayar: { icindekiler, yeniSayfa, notSayfasi, punto }, kapak: KapakAyari. Sayfa öğelerini döndürür. */
export async function diz(m, ayar, kapak) {
  const sinif = ayar.yeniSayfa ? 'kt yenibolum' : 'kt';
  const olcum = document.createElement('div');
  olcum.className = `${sinif} olcum`;
  olcum.lang = m.dil;
  olcum.style.cssText = `--p:${ayar.punto * 2}px;--s:${Math.round(ayar.punto * 2 * 1.44)}px`;
  const akis = document.createElement('div');
  akis.className = 'akis';
  akis.append(olustur(akisHTML(m, ayar)));
  acikYaziyiSar(akis);
  const kapaklar = olustur(kapakHTML(m, kapak).join(''));
  const [on, arka] = kapaklar.children;
  olcum.append(akis, on, arka);
  document.body.append(olcum);
  try {
    await Promise.all([...olcum.querySelectorAll('img')].map(i => i.decode().catch(() => {})));
    sigdir(on, '.ad'); sigdir(arka, '.yazi');

    // break-before: column tanımayan tarayıcıda (Firefox) sütunun kalanı boş bir kutuyla doldurulur.
    if (!CSS.supports('break-before', 'column')) for (const e of akis.querySelectorAll(ayar.yeniSayfa ? '.yenisayfa, h1.bolum' : '.yenisayfa')) {
      const y = e.getClientRects()[0].top - akis.getBoundingClientRect().top;
      if (y < 1 || e.previousElementSibling?.matches('.basla')) continue;
      const b = document.createElement('div');
      b.style.cssText = `height:${960 - y}px`;
      e.before(b);
    }

    // Akıştaki her öğenin hangi sayfada başlayıp nerede bittiği.
    const sol = akis.getBoundingClientRect().left, ust = akis.getBoundingClientRect().top;
    const sutun = r => Math.floor((r.left - sol + 40) / EN);
    const ogeler = [];
    for (const e of akis.children) {
      const r = [...e.getClientRects()];
      if (r.length) ogeler.push({ e, ilk: sutun(r[0]), son: Math.max(...r.map(sutun)), y: r[0].top - ust, r: r.map(q => [sutun(q), q.top - ust, q.height]) });
    }
    const sayfasi = e => sutun(e.getClientRects()[0]);
    const basla = sayfasi(akis.querySelector('.basla')), son = sayfasi(akis.querySelector('.son'));
    const yer = m.basliklar.map(b => sayfasi(akis.querySelector(`#b${b.id}`)));
    yer.forEach((s, i) => { const n = akis.querySelector(`#n${i}`); if (n) n.textContent = s + 1; });

    const toplam = Math.ceil((son + 2 + ayar.notSayfasi) / 4) * 4;
    const sayfalar = Array.from({ length: toplam }, () => {
      const s = document.createElement('div');
      s.className = `${sinif} sayfa`; s.lang = m.dil; s.style.cssText = olcum.style.cssText;
      return s;
    });
    const ekle = (i, ad, yazi) => { const d = document.createElement('div'); d.className = `kyazi ${ad}`; d.textContent = yazi; sayfalar[i].append(d); };

    // Bir sayfaya yalnızca o sayfaya değen öğeler konur. İlk öğe önceki sayfada başladıysa
    // aynı yükseklikten başlatılıp sütunlar aynı yerden bölünür ve görüntü o kadar kaydırılır.
    const kur = (i, bas) => {
      const ilk = ogeler[bas], a = document.createElement('div'), p = document.createElement('div'), es = [];
      a.className = 'akis'; p.className = 'pencere'; p.style.left = `${-(i - ilk.ilk) * EN}px`;
      if (ilk.y > 0.01) { const b = document.createElement('div'); b.style.height = `${ilk.y}px`; a.append(b); }
      for (let k = bas; k < ogeler.length && ogeler[k].ilk <= i; k++) {
        const o = ogeler[k], c = o.e.cloneNode(true);
        if (k === bas) { c.style.breakBefore = 'auto'; c.style.marginTop = '0'; c.style.textIndent = getComputedStyle(o.e).textIndent; }
        c.removeAttribute('id'); c.querySelectorAll('[id]').forEach(x => x.removeAttribute('id'));
        a.append(c); es.push([o, c]);
      }
      p.append(a);
      return { i, bas, p, a, es, kayma: ilk.ilk };
    };
    /** Kopya, asıl dizgiyle aynı sütunlara aynı yükseklikte bölünmüş mü? */
    const uyuyor = ({ i, a, es, kayma }) => {
      const k = a.getBoundingClientRect();
      return es.every(([o, c]) => o.son < i || o.r.every(([s, y, b]) => s > i || [...c.getClientRects()].some(q =>
        Math.floor((q.left - k.left + 40) / EN) === s - kayma && Math.abs(q.top - k.top - y) < 1 && (s === i && o.son > i || Math.abs(q.height - b) < 1))));
    };
    const alan = document.createElement('div');
    olcum.append(alan);
    let bekleyen = [], bas = 0;
    for (let i = 1; i <= son; i++) {
      while (bas < ogeler.length && ogeler[bas].son < i) bas++;
      if (bas < ogeler.length && ogeler[bas].ilk <= i) bekleyen.push(kur(i, bas));
    }
    while (bekleyen.length) {
      alan.replaceChildren(...bekleyen.map(b => b.p));
      const tutmayan = bekleyen.filter(b => b.bas > 0 && !uyuyor(b));
      for (const b of bekleyen) if (!tutmayan.includes(b)) sayfalar[b.i].append(b.p);
      // Kıl payı sığan satırlar kopyada başka yere düşebilir. O zaman sayfa başında duran bir önceki öğeden başlanır.
      bekleyen = tutmayan.map(b => { let k = b.bas - 1; while (k > 0 && ogeler[k].y > 0.01) k--; return kur(b.i, k); });
    }

    let bolum = -1;
    for (let i = basla; i <= son; i++) {
      let acilis = i === basla;
      yer.forEach((s, k) => { if (m.basliklar[k].bolum && s === i) { bolum = Math.max(bolum, k); acilis ||= ayar.yeniSayfa; } });
      if (!acilis) ekle(i, 'bas', i % 2 === 1 || bolum < 0 ? m.baslik : m.basliklar[bolum].duz);
      ekle(i, 'no', i + 1);
    }
    let notlar = 0;
    if (ayar.notSayfasi > 0) for (let i = son + 1; i < toplam - 1; i++, notlar++) {
      ekle(i, 'bas', { tr: 'Notlar', de: 'Notizen' }[m.dil] ?? 'Notes');
      ekle(i, 'no', i + 1);
      for (let y = 157; y <= 1072; y += 45) { const c = document.createElement('div'); c.className = 'cizgi'; c.style.top = `${y}px`; sayfalar[i].append(c); }   // 8 mm aralık
    }
    sayfalar[0].append(on); sayfalar[toplam - 1].append(arka);
    return { sayfalar, notSayfasi: notlar };
  } finally { olcum.remove(); }
}
