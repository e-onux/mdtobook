// Markdown metnini kitap için HTML parçalarına çevirir.
// Dosyadan gelen hiçbir HTML olduğu gibi geçmez: yazılar kaçırılır, yalnızca bilinen birkaç etikete izin verilir.
import { semaMi, semaSvg } from './sema.js?v=1';

export const kacis = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

const HARF = /\p{L}/u;
const varlikAlani = document.createElement('textarea');
const varlik = s => s.replace(/&(?:#\d{1,7}|#[xX][\da-fA-F]{1,6}|[a-zA-Z][\da-zA-Z]{1,31});/g, v => { varlikAlani.innerHTML = v; return varlikAlani.value; });

// MARK: Bloklar

const CIT = /^ {0,3}(`{3,}|~{3,})(.*)$/;
const BASLIK = /^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/;
const AYRAC = /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/;
const MADDE = /^( {0,3})([-+*]|\d{1,9}[.)])(?=[ \t]|$)/;
const HTML = /^ {0,3}<(?:!--|\/?(?:address|article|aside|blockquote|body|center|dd|details|div|dl|dt|fieldset|figcaption|figure|footer|form|h[1-6]|head|header|hr|html|iframe|img|li|link|main|menu|nav|ol|p|picture|pre|script|section|source|style|summary|table|tbody|td|tfoot|th|thead|tr|ul|video)(?=[\s/>]|$))/i;
const TABLO = /^ {0,3}\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$/;

const citMi = s => { const c = CIT.exec(s); return c && !(c[1][0] === '`' && c[2].includes('`')) ? c : null; };
const bos = s => !s.trim();
const girintisiz = (s, n) => { let i = 0; while (i < n && s[i] === ' ') i++; return s.slice(i); };
const sekme = s => s.replace(/^[ \t]+/, g => { let n = 0; for (const c of g) n += c === '\t' ? 4 - n % 4 : 1; return ' '.repeat(n); });

/** Paragrafı kesip yeni bir blok başlatan satırlar. */
function keser(s) {
  if (citMi(s) || BASLIK.test(s) || AYRAC.test(s) || /^ {0,3}>/.test(s) || HTML.test(s)) return true;
  const m = MADDE.exec(s);
  return !!m && !bos(s.slice(m[0].length)) && (!/\d/.test(m[2]) || parseInt(m[2]) === 1);
}

function hucreler(s) {
  const h = []; let k = '', kod = false;
  s = s.trim().replace(/^\|/, '').replace(/(^|[^\\])\|$/, '$1');
  for (let i = 0; i < s.length; i++) {
    if (s[i] === '\\' && s[i + 1] === '|') { k += '|'; i++; continue; }
    if (s[i] === '`') kod = !kod && s.indexOf('`', i + 1) > 0;
    if (s[i] === '|' && !kod) { h.push(k.trim()); k = ''; } else k += s[i];
  }
  return [...h, k.trim()];
}

export function bloklar(satirlar) {
  const cikti = [];
  let i = 0;
  while (i < satirlar.length) {
    const s = satirlar[i];
    if (bos(s)) { i++; continue; }
    let m;
    if ((m = citMi(s))) {
      const girinti = s.length - s.trimStart().length, k = [];
      const son = new RegExp('^ {0,3}' + (m[1][0] === '`' ? '`' : '~') + '{' + m[1].length + ',}[ \\t]*$');
      for (i++; i < satirlar.length && !son.test(satirlar[i]); i++) k.push(girintisiz(satirlar[i], girinti));
      i++;
      cikti.push({ tur: 'kod', dil: m[2].trim(), yazi: k.join('\n') });
    } else if (/^ {4}/.test(s)) {
      const k = [];
      for (; i < satirlar.length && (bos(satirlar[i]) || /^ {4}/.test(satirlar[i])); i++) k.push(satirlar[i].slice(4));
      cikti.push({ tur: 'kod', dil: '', yazi: k.join('\n').replace(/\s+$/, '') });
    } else if ((m = BASLIK.exec(s))) {
      cikti.push({ tur: 'baslik', seviye: m[1].length, yazi: (m[2] || '').replace(/^#+$/, '') }); i++;
    } else if (AYRAC.test(s)) {
      cikti.push({ tur: 'ayrac' }); i++;
    } else if (/^ {0,3}>/.test(s)) {
      const k = [];
      for (; i < satirlar.length; i++) {
        if (/^ {0,3}>/.test(satirlar[i])) k.push(sekme(satirlar[i].replace(/^ {0,3}> ?/, '')));
        else if (!bos(satirlar[i]) && k.length && !bos(k.at(-1)) && !keser(satirlar[i])) k.push(satirlar[i]);
        else break;
      }
      cikti.push({ tur: 'alinti', cocuklar: bloklar(k) });
    } else if (MADDE.test(s)) {
      const sirali = /\d/.test(MADDE.exec(s)[2]), isaret = MADDE.exec(s)[2].slice(-1);
      const liste = { tur: 'liste', sirali, ilk: sirali ? parseInt(MADDE.exec(s)[2]) : 1, cocuklar: [] };
      while (i < satirlar.length) {
        m = MADDE.exec(satirlar[i]);
        if (!m || /\d/.test(m[2]) !== sirali || m[2].slice(-1) !== isaret || AYRAC.test(satirlar[i])) break;
        const kalan = satirlar[i].slice(m[0].length), bosluk = kalan.length - kalan.trimStart().length;
        const en = m[0].length + (bos(kalan) || bosluk > 4 ? 1 : bosluk);
        const k = [satirlar[i].slice(en)];
        for (i++; i < satirlar.length; i++) {
          const t = satirlar[i];
          if (bos(t)) {
            // Boş satırdan sonra girintili devam varsa aynı maddedir.
            let j = i; while (j < satirlar.length && bos(satirlar[j])) j++;
            if (j < satirlar.length && satirlar[j].search(/\S/) >= en) { k.push(''); continue; }
            i = j; break;
          }
          if (t.search(/\S/) >= en) k.push(t.slice(en));
          else if (!bos(k.at(-1)) && !keser(t) && !MADDE.test(t)) k.push(t.trimStart());
          else break;
        }
        liste.cocuklar.push({ tur: 'madde', cocuklar: bloklar(k) });
      }
      cikti.push(liste);
    } else if (HTML.test(s)) {
      const k = [], ozel = /^ {0,3}<(script|style|pre)\b/i.exec(s);
      const son = /^ {0,3}<!--/.test(s) ? /-->/ : ozel ? new RegExp('</' + ozel[1] + '>', 'i') : null;
      for (; i < satirlar.length; i++) {
        if (!son && bos(satirlar[i])) break;
        k.push(satirlar[i]);
        if (son && son.test(satirlar[i])) { i++; break; }
      }
      cikti.push({ tur: 'html', yazi: k.join('\n') });
    } else if (s.includes('|') && TABLO.test(satirlar[i + 1] || '') && hucreler(s).length === hucreler(satirlar[i + 1]).length) {
      const yonler = hucreler(satirlar[i + 1]).map(h => /^:.*:$/.test(h) ? 'center' : /:$/.test(h) ? 'right' : 'left');
      const satir = [hucreler(s)];
      for (i += 2; i < satirlar.length && !bos(satirlar[i]) && !keser(satirlar[i]); i++) satir.push(hucreler(satirlar[i]));
      cikti.push({ tur: 'tablo', yonler, satirlar: satir });
    } else {
      const k = [s.trimStart()];
      let seviye = 0;
      for (i++; i < satirlar.length && !bos(satirlar[i]); i++) {
        const a = /^ {0,3}(=+|-+)[ \t]*$/.exec(satirlar[i]);
        if (a) { seviye = a[1][0] === '=' ? 1 : 2; i++; break; }
        if (keser(satirlar[i])) break;
        k.push(satirlar[i].trimStart());
      }
      const yazi = k.join('\n').replace(/[ \t]+$/, '');
      cikti.push(seviye ? { tur: 'baslik', seviye, yazi } : { tur: 'paragraf', yazi });
    }
  }
  return cikti;
}

// MARK: Satır içi

const NOKTALAMA = /[\p{P}\p{S}]/u;

export class Cevirici {
  /** resimBul(adres): { adres, oran, simge } ya da null döndürür (söz verebilir). */
  constructor(resimBul = () => null) {
    this.resimBul = resimBul; this.dil = 'tr'; this.notlar = new Map(); this.notSirasi = []; this.baglar = new Map();
    this.cizilemeyen = 0; this.eksikResim = []; this.resimler = new Map();
  }

  parcala(s) {
    const p = [];
    let yazi = '';
    const bitir = () => { if (yazi) p.push({ t: 'metin', s: varlik(yazi) }); yazi = ''; };
    const ham = (h, duz = '') => { bitir(); p.push({ t: 'ham', h, duz }); };
    for (let i = 0; i < s.length;) {
      const c = s[i], kalan = s.slice(i);
      let m;
      if (c === '\\') {
        if (s[i + 1] === '\n') { ham('<br>', ' '); i += 2; }
        else if (s[i + 1] && /[!-/:-@[-`{-~]/.test(s[i + 1])) { bitir(); p.push({ t: 'metin', s: s[i + 1] }); i += 2; }
        else { yazi += c; i++; }
      } else if (c === '`') {
        const n = /^`+/.exec(kalan)[0].length;
        const son = new RegExp('(?<!`)`{' + n + '}(?!`)').exec(kalan.slice(n));
        if (!son) { yazi += '`'.repeat(n); i += n; continue; }
        let k = kalan.slice(n, n + son.index).replace(/\n/g, ' ');
        if (/^ .*\S.* $/.test(k)) k = k.slice(1, -1);
        ham(`<code>${kacis(k)}</code>`, k); i += 2 * n + son.index;
      } else if (c === '\n') {
        const sert = / {2,}$/.test(yazi);
        yazi = yazi.replace(/ +$/, '');
        ham(sert ? '<br>' : ' ', ' '); i++;
        while (s[i] === ' ') i++;
      } else if (c === '<') {
        if ((m = /^<((?:https?|ftp|mailto):[^\s<>]*|[\w.+-]+@[\w-]+(?:\.[\w-]+)+)>/i.exec(kalan))) { ham(`<span class="bag">${kacis(m[1])}</span>`, m[1]); i += m[0].length; }
        else if ((m = /^<(?:!--[\s\S]*?--|\/?[a-zA-Z][\w-]*(?:\s+[\w:.-]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*\s*\/?)>/.exec(kalan))) { ham(this.satirIciHTML(m[0])); i += m[0].length; }
        else { yazi += c; i++; }
      } else if (c === '[' && (m = /^\[\^[^\]\s]+\]/.exec(kalan))) {
        yazi += m[0]; i += m[0].length;
      } else if (c === '[' || (c === '!' && s[i + 1] === '[')) {
        const b = this.bagOku(s, i + (c === '!' ? 1 : 0));
        if (!b) { yazi += c; i++; continue; }
        if (c === '!') ham(this.resim(b.adres, this.duz(b.yazi)));
        else { bitir(); p.push({ t: 'ham', h: '<span class="bag">', duz: '' }, ...this.vurgu(this.parcala(b.yazi)), { t: 'ham', h: '</span>', duz: '' }); }
        i = b.son;
      } else if (c === '*' || c === '_' || c === '~') {
        const n = new RegExp('^\\' + c + '+').exec(kalan)[0].length;
        const once = i ? String.fromCodePoint(s.codePointAt(i - 1) >= 0xDC00 && s.codePointAt(i - 1) <= 0xDFFF && i > 1 ? s.codePointAt(i - 2) : s.codePointAt(i - 1)) : ' ';
        const sonra = i + n < s.length ? String.fromCodePoint(s.codePointAt(i + n)) : ' ';
        if (c === '~' && n > 2) { yazi += '~'.repeat(n); i += n; continue; }
        const sol = !/\s/.test(sonra) && (!NOKTALAMA.test(sonra) || /\s/.test(once) || NOKTALAMA.test(once));
        const sag = !/\s/.test(once) && (!NOKTALAMA.test(once) || /\s/.test(sonra) || NOKTALAMA.test(sonra));
        bitir();
        p.push({ t: 'ayrac', c, n, tam: n, acar: c === '_' ? sol && (!sag || NOKTALAMA.test(once)) : sol, kapar: c === '_' ? sag && (!sol || NOKTALAMA.test(sonra)) : sag, ac: '', kapa: '' });
        i += n;
      } else { yazi += c; i++; }
    }
    bitir();
    return p;
  }

  /** [yazı](adres "başlık"), [yazı][ad] ve [ad] biçimleri. */
  bagOku(s, i) {
    let derin = 0, j = i;
    for (; j < s.length; j++) {
      if (s[j] === '\\') { j++; continue; }
      if (s[j] === '`') { const n = /^`+/.exec(s.slice(j))[0], son = s.indexOf(n, j + n.length); if (son > 0) { j = son + n.length - 1; continue; } }
      if (s[j] === '[') derin++;
      else if (s[j] === ']' && --derin === 0) break;
    }
    if (j >= s.length) return null;
    const yazi = s.slice(i + 1, j), kalan = s.slice(j + 1);
    const m = /^\(\s*(?:<([^<>\n]*)>|((?:\\.|[^\s()\\]|\((?:\\.|[^\s()\\])*\))*))(?:\s+(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\((?:\\.|[^()\\])*\)))?\s*\)/.exec(kalan);
    if (m) return { yazi, adres: varlik((m[1] ?? m[2] ?? '').replace(/\\([!-/:-@[-`{-~])/g, '$1')), son: j + 1 + m[0].length };
    const a = /^\[([^\]]*)\]/.exec(kalan), ad = (a && a[1] ? a[1] : yazi).trim().toLowerCase().replace(/\s+/g, ' ');
    return this.baglar.has(ad) ? { yazi, adres: this.baglar.get(ad), son: j + 1 + (a ? a[0].length : 0) } : null;
  }

  vurgu(p) {
    for (let k = 0; k < p.length; k++) {
      const son = p[k];
      if (son.t !== 'ayrac' || !son.kapar) continue;
      for (let a = k - 1; a >= 0 && son.n > 0; a--) {
        const ilk = p[a];
        if (ilk.t !== 'ayrac' || ilk.c !== son.c || !ilk.acar || !ilk.n) continue;
        if (son.c === '~' ? ilk.n !== son.n : (ilk.kapar || son.acar) && (ilk.tam + son.tam) % 3 === 0 && !(ilk.tam % 3 === 0 && son.tam % 3 === 0)) continue;
        const adet = son.c === '~' ? son.n : ilk.n > 1 && son.n > 1 ? 2 : 1;
        const e = son.c === '~' ? 's' : adet === 2 ? 'strong' : 'em';
        ilk.ac = `<${e}>` + ilk.ac; son.kapa += `</${e}>`;
        ilk.n -= adet; son.n -= adet;
        for (let o = a + 1; o < k; o++) if (p[o].t === 'ayrac') p[o].acar = p[o].kapar = false;
        a++;
      }
    }
    return p;
  }

  satirIci(s, hecele = true) {
    let html = '', duz = '';
    for (const p of this.vurgu(this.parcala(s))) {
      if (p.t === 'ham') { html += p.h; duz += p.duz; continue; }
      if (p.t === 'ayrac') { const k = p.c.repeat(p.n); html += p.kapa + k + p.ac; duz += k; continue; }
      html += this.bicimle(p.s, [...duz].at(-1), hecele); duz += p.s;
    }
    return { html, duz };
  }
  duz(s) { return this.vurgu(this.parcala(s)).map(p => p.t === 'metin' ? p.s : p.t === 'ham' ? p.duz : p.c.repeat(p.n)).join(''); }

  // MARK: Tipografi

  bicimle(s, onceki, hecele) {
    let h = '', son = 0;
    for (const m of s.matchAll(/\[\^([^\]\s]+)\]/g)) {
      h += this.duzenle(s.slice(son, m.index), onceki, hecele);
      if (this.notlar.has(m[1])) {
        if (!this.notSirasi.includes(m[1])) this.notSirasi.push(m[1]);
        h += `<sup>${this.notSirasi.indexOf(m[1]) + 1}</sup>`;
      } else h += kacis(m[0]);
      onceki = ']'; son = m.index + m[0].length;
    }
    return h + this.duzenle(s.slice(son), onceki, hecele);
  }

  duzenle(s, once, hecele) {
    let h = '', kelime = '';
    const cift = this.dil === 'de' ? ['\u201E', '\u201C'] : ['\u201C', '\u201D'];
    const bitir = () => { h += hecele && this.dil === 'tr' ? heceyeBol(kelime) : kelime; kelime = ''; };
    for (const c of s.replace(/\.\.\./g, '\u2026')) {
      if (HARF.test(c)) { kelime += c; once = c; continue; }
      bitir();
      const acilis = once === undefined || /[\s([{/\u2013\u2014\u201C\u2018"']/.test(once);
      h += c === '"' ? cift[acilis ? 0 : 1] : c === "'" ? (acilis ? '\u2018' : '\u2019') : kacis(c);
      once = c;
    }
    bitir();
    return h.replace(/[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFC]+(?:\s+[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFC]+)*/g, '<span class="ar" lang="ar" dir="rtl">$&</span>');
  }

  // MARK: HTML ve resimler

  satirIciHTML(s) {
    if (/^<\/?(sub|sup|u|b|i|em|strong|mark|small|s|del|kbd)>$/i.test(s)) return s.toLowerCase();
    if (/^<br\s*\/?>$/i.test(s)) return '<br>';
    return this.resimEtiketleri(s);
  }
  blokHTML(s) {
    if (/<!--\s*(pagebreak|sayfa)\s*-->/i.test(s)) return '<div class="yenisayfa"></div>\n';
    const duz = varlik(s.replace(/<!--[\s\S]*?-->|<(script|style)\b[\s\S]*?<\/\1>|<[^>]*>/gi, ' ')).replace(/\s+/g, ' ').trim();
    return this.resimEtiketleri(s) + (duz ? `<p>${kacis(duz)}</p>\n` : '');
  }
  resimEtiketleri(s) { return [...s.matchAll(/<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']/gi)].map(m => this.resim(m[1], '')).join(''); }

  /** Resimler sonradan yüklenir; yerine numaralı bir işaret konur. */
  resim(adres, aciklama) {
    const n = this.resimler.size;
    this.resimler.set(n, { adres, aciklama });
    return `\uE000${n}\uE001`;
  }
  async resimleriKoy(html) {
    const g = new Map();
    await Promise.all([...this.resimler].map(async ([n, r]) => {
      const b = await this.resimBul(r.adres);
      const alt = r.aciklama ? `<figcaption>${kacis(r.aciklama)}</figcaption>` : '';
      if (!b) { this.eksikResim.push(r.adres); g.set(n, `<figure><div class="eksik">Resim bulunamadı: ${kacis(r.adres)}</div></figure>`); }
      else if (b.simge) g.set(n, `<img class="simge" src="${kacis(b.adres)}" alt="">`);
      else g.set(n, `<figure style="--o:${b.oran.toFixed(4)}"><img src="${kacis(b.adres)}" alt="">${alt}</figure>`);
    }));
    const koy = s => s.replace(/\uE000(\d+)\uE001/g, (_, n) => g.get(+n));
    // Yalnızca resimden oluşan paragraf; aralarında yazı olmayan resimler yan yana dizilir.
    return koy(html.replace(/<p>((?:\s|<br>|\uE000\d+\uE001)+)<\/p>/g, (tam, ic) => {
      const p = [...ic.matchAll(/\uE000(\d+)\uE001/g)].map(m => g.get(+m[1]));
      if (!p.every(x => x.startsWith('<figure'))) return tam;
      if (p.length < 2 || p.length > 4) return p.join('\n');
      const oran = p.reduce((t, x) => t + (parseFloat(/--o:([\d.]+)/.exec(x)?.[1]) || 1), 0);
      return `<div class="yan" style="max-width:${Math.round(oran * 640)}px">${p.join('')}</div>`;
    }));
  }

  // MARK: Kitap

  yaz(d) {
    const ic = () => d.cocuklar.map(c => this.yaz(c)).join('');
    switch (d.tur) {
      case 'paragraf': {
        const { html, duz } = d.ic ??= this.satirIci(d.yazi);
        // Arapça ibareyle başlayan paragraf (altındaki okunuşuyla) ortalanır.
        const arapca = /[\u0600-\u06FF]/.test(HARF.exec(duz)?.[0] ?? '');
        return `<p${arapca ? ' class="arapca"' : ''}>${(d.on ?? '') + html}</p>\n`;
      }
      case 'baslik': { const s = Math.min(d.seviye + 1, 4); return `<h${s}>${this.satirIci(d.yazi, false).html}</h${s}>\n`; }
      case 'liste':
        // "28. Lem'a" gibi sıra sayısıyla başlayan paragraf, tek maddelik liste sanılmasın.
        if (d.sirali && d.ilk > 1 && d.cocuklar.length === 1 && d.cocuklar[0].cocuklar[0]?.tur === 'paragraf') {
          d.cocuklar[0].cocuklar[0].on = `${d.ilk}. `;
          return d.cocuklar[0].cocuklar.map(c => this.yaz(c)).join('');
        }
        return d.sirali ? `<ol start="${d.ilk}">${ic()}</ol>\n` : `<ul>${ic()}</ul>\n`;
      case 'madde': {
        const p = d.cocuklar[0], g = p?.tur === 'paragraf' ? /^\[([ xX])\]\s/.exec(p.yazi) : null;
        if (!g) return `<li>${ic()}</li>`;
        p.yazi = p.yazi.slice(g[0].length);
        return `<li class="is"><span class="kutu">${g[1] === ' ' ? '' : '&#10003;'}</span>${ic()}</li>`;
      }
      case 'alinti': return `<blockquote>${ic()}</blockquote>\n`;
      case 'kod':
        if (semaMi(d.dil, d.yazi)) {
          const s = semaSvg(d.yazi);
          if (s) return `<figure class="sema">${s}</figure>\n`;
          this.cizilemeyen++;
        }
        return `<pre>${kacis(d.yazi.replace(/^\n+|\n+$/g, ''))}</pre>\n`;
      case 'ayrac': return '<div class="sus ayrac"><i></i><i></i><i></i></div>\n';
      case 'html': return this.blokHTML(d.yazi);
      case 'tablo': return (d.satirlar.length <= 10 ? '<table class="butun">' : '<table>') + d.satirlar.map((satir, i) => {
        const e = i ? 'td' : 'th';
        const h = d.yonler.map((yon, j) => {
          const { html, duz } = this.satirIci(satir[j] ?? '');
          // Yalnızca satıra sığmayacak kadar uzun kelimeler (adresler gibi) ortadan bölünür.
          return `<${e}${duz.split(' ').some(k => k.length > 18) ? ' class="uzun"' : ''} style="text-align:${yon}">${html}</${e}>`;
        }).join('');
        return i ? `<tr>${h}</tr>` : `<thead><tr>${h}</tr></thead><tbody>`;
      }).join('') + '</tbody></table>\n';
    }
    return '';
  }

  async cevir(ham, dosyaAdi) {
    ham = ham.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').replace(/[\uE000\uE001]/g, '');
    const [bilgi, govde] = onBilgi(ham);
    const m = {
      altBaslik: bilgi.subtitle ?? bilgi.altbaslik ?? bilgi['altbaşlık'] ?? bilgi.description ?? '',
      yazar: bilgi.author ?? bilgi.yazar ?? '', tarih: bilgi.date ?? bilgi.tarih ?? '', govde: '', basliklar: [],
    };
    this.dil = m.dil = (bilgi.lang ?? bilgi.dil)?.slice(0, 2).toLowerCase() ?? dilBul(govde);
    const dugumler = bloklar(this.tanimlariAyikla(govde));
    if (!dugumler.length) throw new Error('Bu dosyada kitaba çevrilecek metin yok.');

    // Baştaki tek H1 kitabın adıdır; kapağa taşınır.
    const belirtilen = bilgi.title ?? bilgi.baslik ?? bilgi['başlık'];
    m.baslik = belirtilen ?? dosyaAdi;
    if (dugumler[0].tur === 'baslik' && dugumler[0].seviye === 1) {
      const duz = this.duz(dugumler[0].yazi);
      if (belirtilen === undefined || belirtilen === duz) { m.baslik = duz; dugumler.shift(); }
    }
    const bolumSeviyesi = Math.min(...dugumler.filter(d => d.tur === 'baslik').map(d => d.seviye), 7);
    let ilkParagraf = false, h = '';
    for (const d of dugumler) {
      if (d.tur === 'baslik') {
        const { html, duz } = this.satirIci(d.yazi, false), bolum = d.seviye === bolumSeviyesi;
        if (d.seviye <= bolumSeviyesi + 1) {
          const id = m.basliklar.length;
          m.basliklar.push({ id, html, duz, bolum });
          h += bolum ? `<h1 class="bolum" id="b${id}"><span>${html}</span><span class="sus"><i></i></span></h1>\n` : `<h2 id="b${id}">${html}</h2>\n`;
        } else { const s = Math.min(d.seviye - bolumSeviyesi + 1, 4); h += `<h${s}>${html}</h${s}>\n`; }
        ilkParagraf = bolum;
        continue;
      }
      if (ilkParagraf && d.tur === 'paragraf') {
        d.ic = this.satirIci(d.yazi);
        if (d.ic.duz.length > 170 && HARF.test(d.ic.duz[0]) && !/[\u0600-\u06FF]/.test(d.ic.duz[0])) { h += `<p class="ilk">${d.ic.html}</p>\n`; ilkParagraf = false; continue; }
      }
      h += this.yaz(d);
      ilkParagraf = false;
    }
    m.govde = await this.resimleriKoy(h + this.notlariYaz());
    // Başlıktaki resim içindekilere girmez.
    for (const b of m.basliklar) b.html = b.html.replace(/\uE000\d+\uE001/g, '');
    m.cizilemeyenSema = this.cizilemeyen; m.eksikResim = [...new Set(this.eksikResim)];
    return m;
  }

  /** Dipnotları ve bağlantı tanımlarını metinden ayırır. */
  tanimlariAyikla(s) {
    const cikti = [];
    let cit = null, acik = null;
    for (const ham of s.split('\n')) {
      const satir = sekme(ham), c = citMi(satir);
      if (cit) { if (c && c[1][0] === cit[0] && c[1].length >= cit.length && !c[2].trim()) cit = null; cikti.push(satir); continue; }
      if (c) { cit = c[1]; acik = null; cikti.push(satir); continue; }
      let m;
      if ((m = /^\[\^([^\]\s]+)\]:[ \t]*(.*)$/.exec(satir))) { this.notlar.set(m[1], m[2]); acik = m[1]; continue; }
      if (acik && /^ {2}/.test(satir) && !bos(satir)) { this.notlar.set(acik, this.notlar.get(acik) + ' ' + satir.trim()); continue; }
      acik = null;
      if ((m = /^ {0,3}\[([^\]^][^\]]*)\]:\s*<?([^\s>]+)>?(?:\s+(?:"[^"]*"|'[^']*'|\([^)]*\)))?\s*$/.exec(satir))) { this.baglar.set(m[1].trim().toLowerCase().replace(/\s+/g, ' '), m[2]); continue; }
      cikti.push(satir);
    }
    return cikti;
  }

  notlariYaz() {
    if (!this.notSirasi.length) return '';
    let h = `<div class="notlar"><h3>${{ tr: 'Notlar', de: 'Anmerkungen' }[this.dil] ?? 'Notes'}</h3>`;
    // Bir not başka bir nota gönderme yapabilir, liste dolaşırken uzayabilir.
    for (let i = 0; i < this.notSirasi.length; i++) h += `<p><b>${i + 1}</b>${this.satirIci(this.notlar.get(this.notSirasi[i])).html}</p>`;
    return h + '</div>\n';
  }
}

function onBilgi(s) {
  const satir = s.split('\n');
  if (satir[0].trim() !== '---') return [{}, s];
  const son = satir.findIndex((x, i) => i > 0 && ['---', '...'].includes(x.trim()));
  if (son < 0 || !satir.slice(1, son).some(x => x.includes(':'))) return [{}, s];
  const b = Object.create(null);
  for (const x of satir.slice(1, son)) {
    const i = x.indexOf(':');
    if (i < 1 || /^\s/.test(x)) continue;
    const deger = x.slice(i + 1).trim().replace(/^["']+|["']+$/g, '');
    if (deger) b[x.slice(0, i).trim().toLowerCase()] = deger;
  }
  return [b, satir.slice(son + 1).join('\n')];
}

function dilBul(s) {
  const t = s.slice(0, 6000).toLowerCase(), say = r => (t.match(r) || []).length;
  const puan = {
    tr: say(/[ğış]/g) + 3 * say(/(?<!\p{L})(ve|bir|bu|için|ile|da|de|olarak|değil)(?!\p{L})/gu),
    de: 2 * say(/ß/g) + 3 * say(/(?<!\p{L})(und|der|die|das|ist|nicht|ein|eine|mit|für)(?!\p{L})/gu),
    en: 3 * say(/(?<!\p{L})(the|and|of|to|is|in|that|for|with|a)(?!\p{L})/gu),
  };
  const [ad, p] = Object.entries(puan).sort((a, b) => b[1] - a[1])[0];
  return p ? ad : 'tr';
}

/** Tarayıcılar Türkçe hecelemediği için satır sonu bölme noktaları burada eklenir. */
export function heceyeBol(k) {
  const harf = [...k], unlu = 'aeıioöuüâîûAEIİOÖUÜÂÎÛ';
  if (harf.length < 6) return k;
  let h = '', gordu = false;
  harf.forEach((c, i) => {
    if (i >= 2 && harf.length - i >= 3 && !unlu.includes(c) && unlu.includes(harf[i + 1]) && gordu) h += '\u00AD';
    h += c; gordu ||= unlu.includes(c);
  });
  return h;
}
