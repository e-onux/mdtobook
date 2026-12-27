// Mermaid akış şemalarını (flowchart / graph) kitaba uygun SVG'ye çevirir.
// Tanınmayan bir yazım görülürse null döner; çağıran kodu olduğu gibi basar.

const YAZI = '19px "Iowan Old Style", Charter, "Sitka Text", Cambria, "Noto Serif", Georgia, serif', SATIR = 25;
const kacis = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
let tuval;
const genislik = s => { if (!tuval) { tuval = document.createElement('canvas').getContext('2d'); } tuval.font = YAZI; return tuval.measureText(s).width; };

export const semaMi = (dil, kod) => /^mermaid/i.test(dil) || /^\s*(flowchart|graph)\s+(TB|TD|BT|LR|RL)\b/.test(kod);

export function semaSvg(kod) {
  const s = oku(kod);
  if (!s || !s.dugumler.length) return null;
  const r = ciz(s, s.yon);
  // Yana akan uzun şema A5'e sığarken okunmaz hâle geliyorsa aşağı doğru dizilir.
  if (/LR|RL/.test(s.yon) && r.en > 648 / 0.7) {
    const d = ciz(s, 'TD');
    if (Math.min(1, 648 / d.en, 760 / d.boy) > 648 / r.en) return d.svg;
  }
  return r.svg;
}

// MARK: Okuma

const BICIMLER = [['(((', ')))', 'daire'], ['((', '))', 'daire'], ['([', '])', 'hap'], ['(', ')', 'yuvarlak'], ['[[', ']]', 'kutu'], ['[(', ')]', 'yuvarlak'],
  ['[/', '/]', 'kutu'], ['[\\', '\\]', 'kutu'], ['[', ']', 'kutu'], ['{{', '}}', 'altigen'], ['{', '}', 'baklava'], ['>', ']', 'kutu']];

function temizle(s) {
  return s.replace(/<br\s*\/?>|\\n/gi, '\n').replace(/<[^>]*>/g, '').replace(/#quot;|&quot;/g, '"').replace(/&amp;/g, '&')
    .replace(/^["` ]+|["` ]+$/g, '').split('\n').map(x => x.trim());
}

function oku(kod) {
  const sema = { yon: 'TD', dugumler: [], oklar: [] }, sira = new Map();
  let s = '';
  const ara = r => { const m = r.exec(s); if (m) s = s.slice(m[0].length); return m; };

  function dugum() {
    const k = ara(/^\s*([\p{L}\p{N}_](?:[\p{L}\p{N}_]|[-.](?=[\p{L}\p{N}_]))*)/u);
    if (!k) return -1;
    let yeni = null;
    const b = BICIMLER.find(x => s.startsWith(x[0]));
    if (b) {
      let ic = s.slice(b[0].length).replace(/^ +/, ''), metin;
      if (ic[0] === '"') {
        const son = ic.indexOf('"', 1);
        if (son < 0) return -1;
        metin = ic.slice(1, son); ic = ic.slice(son + 1).replace(/^ +/, '');
        if (!ic.startsWith(b[1])) return -1;
        s = ic.slice(b[1].length);
      } else {
        const son = ic.indexOf(b[1]);
        if (son < 0) return -1;
        metin = ic.slice(0, son); s = ic.slice(son + b[1].length);
      }
      yeni = { satirlar: temizle(metin), bicim: b[2] };
    }
    ara(/^\s*:::[\w-]+/);
    if (sira.has(k[1])) { if (yeni) sema.dugumler[sira.get(k[1])] = yeni; return sira.get(k[1]); }
    sira.set(k[1], sema.dugumler.length);
    return sema.dugumler.push(yeni ?? { satirlar: [k[1]], bicim: 'kutu' }) - 1;
  }
  function grup() {
    const g = [];
    do { const d = dugum(); if (d < 0) return null; g.push(d); } while (ara(/^\s*&/));
    return g;
  }
  function satirOku() {
    let onceki = grup();
    if (!onceki) return false;
    while (s.trim()) {
      let isaret, bas, yazi, b;
      if ((b = ara(/^\s*(<?)(--+>|---+|--[xo](?=\s)|==+>|===+|-\.+->|-\.+-|~~~)(?:\s*\|([^|]*)\|)?/))) { bas = !!b[1]; isaret = b[2]; yazi = b[3] ?? ''; }
      else if ((b = ara(/^\s*(<?)(--|==|-\.)\s*(.+?)\s*(--+>|---*|==+>|===*|\.+->|\.+-)/))) { bas = !!b[1]; isaret = b[2] + b[4]; yazi = b[3]; }
      else return false;
      const sonraki = grup();
      if (!sonraki) return false;
      for (const a of onceki) for (const c of sonraki) {
        if (a === c) return false;
        sema.oklar.push({ a, b: c, bas, yazi: temizle(yazi).join(' '), kesik: isaret.includes('.'), kalin: isaret.includes('='), gizli: isaret === '~~~', uc: /[>xo]$/.test(isaret) });
      }
      onceki = sonraki;
    }
    return true;
  }

  let basladi = false;
  for (const ham of kod.split('\n')) for (const parca of ham.includes('"') ? [ham] : ham.split(';')) {
    s = parca.trim().replace(/;$/, '');
    if (!s || s.startsWith('%%')) continue;
    if (!basladi) {
      const b = /^(?:flowchart|graph)(?:-elk)?\s*(TB|TD|BT|LR|RL)?\s*$/.exec(s);
      if (!b) return null;
      sema.yon = !b[1] || b[1] === 'TB' ? 'TD' : b[1]; basladi = true; continue;
    }
    if (/^(style|classDef|class|click|linkStyle|accTitle|accDescr)\b/.test(s)) continue;
    if (/^(subgraph\b|direction\b|end$)/.test(s) || !satirOku()) return null;
  }
  return basladi ? sema : null;
}

// MARK: Yerleşim

function sar(satirlar, en) {
  return satirlar.flatMap(satir => {
    const w = genislik(satir);
    if (w <= en) return [satir];
    // Satırlar eşit dolsun diye hedef genişlik satır sayısına bölünür.
    const hedef = Math.max(w / Math.ceil(w / en) * 1.12, 60), h = [];
    let s = '';
    for (const k of satir.split(' ').filter(Boolean)) {
      const d = s ? s + ' ' + k : k;
      if (s && genislik(d) > hedef) { h.push(s); s = k; } else s = d;
    }
    return [...h, s];
  });
}

/** Sırayı ve en az aralığı koruyarak istenen yerlere en yakın yerleşimi bulur. */
function yerlestir(istek, boyut, aralik) {
  const kayma = [0], kume = [], h = [];
  for (let i = 1; i < istek.length; i++) kayma.push(kayma[i - 1] + (boyut[i - 1] + boyut[i]) / 2 + aralik);
  istek.forEach((x, i) => {
    kume.push({ t: x - kayma[i], n: 1 });
    while (kume.length > 1 && kume.at(-2).t / kume.at(-2).n > kume.at(-1).t / kume.at(-1).n) { const s = kume.pop(); kume.at(-1).t += s.t; kume.at(-1).n += s.n; }
  });
  for (const k of kume) for (let i = 0; i < k.n; i++) h.push(k.t / k.n + kayma[h.length]);
  return h;
}

const toplamla = (d, f) => d.reduce((t, x) => t + f(x), 0);
const enBuyuk = d => d.reduce((a, b) => Math.max(a, b), 0);

function ciz({ dugumler, oklar }, yon) {
  const yatay = yon === 'LR' || yon === 'RL', n = dugumler.length;
  const yazilar = dugumler.map(d => sar(d.satirlar, d.bicim === 'baklava' ? 150 : 215));
  const olcu = dugumler.map((d, i) => {
    const w = enBuyuk(yazilar[i].map(genislik)), h = yazilar[i].length * SATIR;
    if (d.bicim === 'kutu' || d.bicim === 'yuvarlak') return { w: Math.max(w + 40, 84), h: h + 19 };
    if (d.bicim === 'daire') { const c = Math.max(Math.hypot(w, h) + 18, 60); return { w: c, h: c }; }
    if (d.bicim === 'baklava') return { w: w * 1.5 + 50, h: h * 1.6 + 36 };
    return { w: Math.max(w + 56, 90), h: h + 19 };
  });

  // Döngüler: geri dönen oklar yerleşim için ters çevrilir.
  const komsu = dugumler.map(() => []), durum = Array(n).fill(0), ters = new Set(), girisi = new Set(oklar.map(o => o.b));
  oklar.forEach((o, i) => komsu[o.a].push(i));
  const gez = d => {
    durum[d] = 1;
    for (const i of komsu[d]) { const b = oklar[i].b; if (durum[b] === 1) ters.add(i); else if (!durum[b]) gez(b); }
    durum[d] = 2;
  };
  for (let d = 0; d < n; d++) if (!girisi.has(d) && !durum[d]) gez(d);
  for (let d = 0; d < n; d++) if (!durum[d]) gez(d);

  const kenar = oklar.map((o, i) => ters.has(i) ? [o.b, o.a] : [o.a, o.b]), kat = Array(n).fill(0);
  for (let i = 0; i < n; i++) for (const [a, b] of kenar) if (kat[b] <= kat[a]) kat[b] = kat[a] + 1;

  // Birden çok kat atlayan oklar ara duraklardan geçer.
  const yol = kenar.map(([a, b]) => {
    const y = [a];
    for (let k = kat[a] + 1; k < kat[b]; k++) { y.push(kat.length); kat.push(k); olcu.push({ w: 16, h: 16 }); }
    return [...y, b];
  });
  const toplam = kat.length, katSayisi = enBuyuk(kat) + 1;
  const ust = kat.map(() => []), alt = kat.map(() => []), katlar = Array.from({ length: katSayisi }, () => []);
  for (const y of yol) for (let i = 1; i < y.length; i++) { alt[y[i - 1]].push(y[i]); ust[y[i]].push(y[i - 1]); }
  for (let d = 0; d < toplam; d++) katlar[kat[d]].push(d);

  const konum = Array(toplam).fill(0), ort = (d, kom, yoksa) => kom[d].length ? toplamla(kom[d], x => konum[x]) / kom[d].length : yoksa;
  const sirala = (k, kom) => {
    const a = new Map(katlar[k].map((d, i) => [d, ort(d, kom, i)]));
    katlar[k].sort((x, y) => a.get(x) - a.get(y));
    katlar[k].forEach((d, i) => { konum[d] = i; });
  };
  katlar.forEach(k => k.forEach((d, i) => { konum[d] = i; }));
  for (let t = 0; t < 8; t++) {
    for (let k = 0; k < katSayisi; k++) sirala(k, ust);
    for (let k = katSayisi - 1; k >= 0; k--) sirala(k, alt);
  }

  const capraz = olcu.map(o => yatay ? o.h : o.w), uzunluk = olcu.map(o => yatay ? o.w : o.h), aralik = 22;
  const diz = (k, istek) => yerlestir(istek, katlar[k].map(d => capraz[d]), aralik).forEach((x, i) => { konum[katlar[k][i]] = x; });
  for (let k = 0; k < katSayisi; k++) diz(k, katlar[k].map(() => 0));
  const kaydir = (k, kom) => diz(k, katlar[k].map(d => ort(d, kom, konum[d])));
  for (let t = 0; t < 24; t++) {
    for (let k = katSayisi - 1; k >= 0; k--) kaydir(k, alt);
    for (let k = 0; k < katSayisi; k++) kaydir(k, ust);
  }

  const etiketEn = enBuyuk(oklar.map(o => o.yazi ? genislik(o.yazi) : 0));
  const bosluk = etiketEn ? (yatay ? etiketEn + 46 : 58) : 32, bas = [], boyu = [];
  let imlec = 3;
  for (const k of katlar) { const u = enBuyuk(k.map(d => uzunluk[d])); bas.push(imlec); boyu.push(u); imlec += u + bosluk; }
  const anaBoy = imlec - bosluk + 3;
  // Ok yazıları kenardaki bir okun dışına taşabilir.
  const pay = 3 + (yatay ? 0 : etiketEn / 2);
  const enAz = konum.reduce((a, x, i) => Math.min(a, x - capraz[i] / 2), Infinity) - pay;
  const enBoy = konum.reduce((a, x, i) => Math.max(a, x + capraz[i] / 2), -Infinity) + pay - enAz;

  const nokta = (c, m) => { const x = c - enAz, y = yon === 'BT' || yon === 'RL' ? anaBoy - m : m; return yatay ? [y, x] : [x, y]; };
  const f = (c, m) => nokta(c, m).map(v => v.toFixed(1)).join(' '), y1 = v => v.toFixed(1);
  const merkez = d => bas[kat[d]] + boyu[kat[d]] / 2;

  let h = '', etiketler = '';
  oklar.forEach((o, i) => {
    if (o.gizli) return;
    const y = yol[i], geri = ters.has(i);
    // Karşılıklı iki ok üst üste binmesin.
    const yan = oklar.some(x => x.a === o.b && x.b === o.a) ? (geri ? 12 : -12) : 0;
    const ucOk = geri ? o.bas : o.uc, basOk = geri ? o.uc : o.bas;
    let c = konum[y[0]] + yan, m = merkez(y[0]) + uzunluk[y[0]] / 2 + (basOk ? 9 : 0);
    const ilk = [c, m];
    let d = 'M' + f(c, m);
    for (let j = 1; j < y.length; j++) {
      const v = y[j], son = j === y.length - 1, hc = konum[v] + yan;
      const hm = son ? merkez(v) - uzunluk[v] / 2 - (ucOk ? 9 : 0) : bas[kat[v]], orta = (m + hm) / 2;
      d += Math.abs(c - hc) < 0.5 ? 'L' + f(hc, hm) : `C${f(c, orta)} ${f(hc, orta)} ${f(hc, hm)}`;
      if (j - 1 === Math.floor((y.length - 2) / 2) && o.yazi) {
        const p = nokta((c + hc) / 2, orta), w = genislik(o.yazi) * 0.88 + 10;
        etiketler += `<rect x="${y1(p[0] - w / 2)}" y="${y1(p[1] - 12)}" width="${y1(w)}" height="24" fill="#fff"/><text class="ok" x="${y1(p[0])}" y="${y1(p[1] + 5.5)}">${kacis(o.yazi)}</text>`;
      }
      c = hc; m = hm;
      if (!son) { m += boyu[kat[v]]; d += 'L' + f(c, m); }
    }
    h += `<path class="yol" d="${d}"${o.kesik ? ' stroke-dasharray="5 5"' : ''}${o.kalin ? ' style="stroke-width:3.5"' : ''}/>`;
    const uc = (c, m, yn) => { h += `<path class="uc" d="M${f(c, m + 9 * yn)}L${f(c - 6, m - 2 * yn)}L${f(c + 6, m - 2 * yn)}Z"/>`; };
    if (ucOk) uc(c, m, 1);
    if (basOk) uc(ilk[0], ilk[1], -1);
  });
  dugumler.forEach((g, i) => {
    const [px, py] = nokta(konum[i], merkez(i)), { w, h: b } = olcu[i], x = px - w / 2, y = py - b / 2;
    const cokgen = k => `<polygon class="sekil" points="${k.map(p => p.map(y1).join(',')).join(' ')}"/>`;
    if (g.bicim === 'daire') h += `<circle class="sekil" cx="${y1(px)}" cy="${y1(py)}" r="${y1(w / 2)}"/>`;
    else if (g.bicim === 'baklava') h += cokgen([[px, y], [x + w, py], [px, y + b], [x, py]]);
    else if (g.bicim === 'altigen') h += cokgen([[x + 16, y], [x + w - 16, y], [x + w, py], [x + w - 16, y + b], [x + 16, y + b], [x, py]]);
    else h += `<rect class="sekil" x="${y1(x)}" y="${y1(y)}" width="${y1(w)}" height="${y1(b)}" rx="${g.bicim === 'hap' ? b / 2 : g.bicim === 'yuvarlak' ? 14 : 4}"/>`;
    yazilar[i].forEach((s, j) => { h += `<text x="${y1(px)}" y="${y1(py - yazilar[i].length * SATIR / 2 + j * SATIR + SATIR * 0.72)}">${kacis(s)}</text>`; });
  });
  const en = yatay ? anaBoy : enBoy, boy = yatay ? enBoy : anaBoy;
  // Sayfaya sığmıyorsa oran korunarak küçültülür.
  const olcek = Math.min(1, 648 / en, 760 / boy);
  return { en, boy, svg: `<svg width="${Math.floor(en * olcek)}" height="${Math.floor(boy * olcek)}" viewBox="0 0 ${y1(en)} ${y1(boy)}">${h}${etiketler}</svg>` };
}
