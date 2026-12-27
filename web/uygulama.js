import { Cevirici } from './metin.js?v=1';
import { arkaSecenekleri, diz, renkler, yuzSirasi } from './dizgi.js?v=1';

const $ = id => document.getElementById(id);
const govde = document.body;

// MARK: Kayıt

const kayit = {
  oku(ad, yoksa) { try { return { ...yoksa, ...JSON.parse(localStorage.getItem(`mdtobook.${ad}`) || '{}') }; } catch { return yoksa; } },
  yaz(ad, v) { try { localStorage.setItem(`mdtobook.${ad}`, JSON.stringify(v)); } catch { /* gizli pencerede kayıt kapalı olabilir */ } },
};
const RENKLER = [['Mercan', 'ff6b57'], ['Turuncu', 'ff9a2e'], ['Güneş', 'ffd23f'], ['Fıstık', 'a8d94a'], ['Nane', '5fd6ad'],
  ['Turkuaz', '22c3d6'], ['Gök', '5bb8ff'], ['Lavanta', 'b39bff'], ['Pembe', 'ff8fb8'], ['Kiraz', 'd91e47'],
  ['Bordo', '7c2323'], ['Lacivert', '1f3a5f'], ['Yeşil', '2a5240'], ['Mürdüm', '55305c'], ['Antrasit', '2f3136']];
const TARZLAR = [['cerceve', 'Çerçeveli'], ['sade', 'Sade'], ['renkli', 'Renkli'], ['resimli', 'Resimli']];
const YAZILAR = ['baslik', 'altBaslik', 'yazar', 'tarih', 'arkaYazi'];

const ayar = kayit.oku('ayar', { punto: 10.5, icindekiler: true, yeniSayfa: true, notSayfasi: 0, forma: 0, ters: true, dondur: false, sonTers: true, sonDondur: false, renk: '#ffd23f', tarz: 'renkli', doldur: false });
if (!/^#[\da-f]{6}$/i.test(ayar.renk)) ayar.renk = '#ffd23f';
const sakla = () => kayit.yaz('ayar', ayar);

let kaynak = null;      // { ad, yazi, dosyalar: Map(yol, File), klasor }
let kitap = null;       // { metin, sayfalar, yuzler, notSayfasi }
let kapak = {};         // bu kitabın kapak yazıları ve resmi
let gorunum = 'baski';
let sira = 0;           // yalnızca son istenen dizgi ekrana gelir
const adresler = new Map();

// MARK: Dosyalar

const RESIM = /\.(png|jpe?g|gif|webp|avif|svg|bmp)$/i, METIN = /\.(md|markdown|mdown|mkd|txt)$/i;
const adresi = f => { if (!adresler.has(f)) adresler.set(f, URL.createObjectURL(f)); return adresler.get(f); };

function olc(adres) {
  return new Promise(bitti => {
    const i = new Image(), sure = setTimeout(() => bitti(null), 10000);
    i.onload = () => { clearTimeout(sure); const e = i.naturalWidth || 300, b = i.naturalHeight || 200; bitti({ adres, oran: e / b, simge: Math.max(e, b) <= 64 }); };
    i.onerror = () => { clearTimeout(sure); bitti(null); };
    i.src = adres;
  });
}

const duzYol = s => { const p = []; for (const x of s.split('/')) { if (x === '..') p.pop(); else if (x && x !== '.') p.push(x); } return p.join('/').normalize('NFC').toLowerCase(); };

function resimBul({ dosyalar, klasor }) {
  return adres => {
    if (/^https:\/\//i.test(adres) || /^data:image\//i.test(adres)) return olc(adres);
    if (/^http:\/\//i.test(adres)) return olc(adres.replace(/^http:/i, 'https:'));
    let yol = adres.replace(/[?#].*$/, '');
    try { yol = decodeURIComponent(yol); } catch { /* yüzde işareti addan */ }
    const tam = duzYol(`${klasor}/${yol}`), ad = tam.split('/').pop();
    const f = dosyalar.get(tam) ?? dosyalar.get(duzYol(yol)) ?? [...dosyalar].find(([y]) => y.split('/').pop() === ad)?.[1];
    return f ? olc(adresi(f)) : null;
  };
}

async function gez(giris, yol, cikti) {
  if (cikti.length > 3000) return;
  if (giris.isFile) cikti.push([yol + giris.name, await new Promise((a, b) => giris.file(a, b))]);
  else if (giris.isDirectory && !giris.name.startsWith('.') && giris.name !== 'node_modules') {
    const o = giris.createReader();
    for (;;) { const p = await new Promise((a, b) => o.readEntries(a, b)); if (!p.length) break; for (const g of p) await gez(g, `${yol}${giris.name}/`, cikti); }
  }
}

async function yaziOku(f) {
  if (f.size > 20e6) throw new Error(`${f.name} çok büyük. En fazla 20 MB olabilir.`);
  const v = new Uint8Array(await f.arrayBuffer());
  let s;
  if ((v[0] === 0xFF && v[1] === 0xFE) || (v[0] === 0xFE && v[1] === 0xFF)) s = new TextDecoder(v[0] === 0xFF ? 'utf-16le' : 'utf-16be').decode(v);
  else try { s = new TextDecoder('utf-8', { fatal: true }).decode(v); } catch { s = new TextDecoder('windows-1254').decode(v); }
  if (s.includes('\0')) throw new Error(`${f.name} okunamadı. Dosyanın düz metin (.md) olduğundan emin ol.`);
  return s;
}

/** liste: [yol, File] çiftleri. */
async function al(liste) {
  hata('');
  try {
    const resimler = liste.filter(([y]) => RESIM.test(y));
    const metinler = liste.filter(([y]) => METIN.test(y)).sort(([a], [b]) => a.split('/').length - b.split('/').length || /readme/i.test(a) - /readme/i.test(b) || a.localeCompare(b, 'tr'));
    const secilen = metinler.find(([y]) => !/\.txt$/i.test(y)) ?? metinler[0];
    if (secilen) {
      const [yol, f] = secilen, ad = f.name.replace(/\.[^.]+$/, '');
      const yeni = { ad, yazi: await yaziOku(f), dosyalar: new Map(resimler.map(([y, r]) => [duzYol(y), r])), klasor: yol.split('/').slice(0, -1).join('/') };
      await ac(yeni);
    } else if (resimler.length && kaynak && !govde.classList.contains('karsilamada')) {
      const eksik = new Set((kitap?.metin.eksikResim ?? []).map(a => { try { a = decodeURIComponent(a); } catch { /* olduğu gibi */ } return a.split('/').pop().toLowerCase().normalize('NFC'); }));
      if (resimler.some(([, r]) => eksik.has(r.name.toLowerCase().normalize('NFC')))) {
        for (const [y, r] of resimler) kaynak.dosyalar.set(duzYol(y), r);
        await yenile();
      } else kapakResmi(resimler[0][1]);
    } else throw new Error('Burada Markdown dosyası yok. Uzantısı .md olan bir dosya bırak.');
  } catch (e) { hata(e.message); }
}

function hata(s) { for (const id of ['karsilamaHata', 'genelHata']) { $(id).textContent = s; $(id).hidden = !s; } if (s) sekme('baski'); }

// MARK: Kitabı hazırla

const kapakAnahtari = () => `kapak.${kaynak.ad}`;

async function ac(yeni) {
  const onceki = [kaynak, kapak];
  kaynak = yeni;
  kapak = yeni.ornek ? {} : kayit.oku(kapakAnahtari(), {});
  try { await yenile(); } catch (e) { [kaynak, kapak] = onceki; throw e; }
  $('icNotu').hidden = $('arkaNotu').hidden = $('arkaSonuc').hidden = true;
  $('arkaYardim').open = false;
  adim(1);
  for (const a of YAZILAR) $(`k-${a}`).value = kapak[a] ?? '';
  if (yeni.ornek) return;
  goster();
}

function goster() {
  govde.classList.remove('karsilamada');
  $('karsilama').hidden = true; $('atolye').hidden = false;
  sekme('baski'); gorunumSec('baski');
  $('onizleme').scrollTop = 0; scrollTo(0, 0);
}

async function yenile() {
  const no = ++sira;
  govde.classList.add('calisiyor');
  try {
    const metin = await new Cevirici(resimBul(kaynak)).cevir(kaynak.yazi, kaynak.ad);
    const sec = a => (kapak[a] ?? '').trim() || metin[a];
    const m = { ...metin, baslik: sec('baslik').replace(/'/g, '\u2019'), altBaslik: sec('altBaslik'), yazar: sec('yazar'), tarih: sec('tarih') };
    const s = await diz(m, ayar, { ...kapak, tarz: ayar.tarz, doldur: ayar.doldur });
    if (no !== sira) return;
    kitap = { metin, m, ...s };
    yuzleriKur();
  } finally { if (no === sira) govde.classList.remove('calisiyor'); }
}
let bekleyen;
const gecikmeli = () => { clearTimeout(bekleyen); bekleyen = setTimeout(() => yenile().catch(e => hata(e.message)), 250); };
const simdi = () => yenile().catch(e => hata(e.message));

function yuzleriKur() {
  kitap.yuzler = yuzSirasi(kitap.sayfalar.length, ayar);
  onizle(gorunum);
  panel();
}

function panel() {
  const { m, metin, sayfalar, yuzler, notSayfasi } = kitap, yaprak = yuzler.ic.length;
  $('kitapAdi').textContent = m.baslik;
  if (kaynak && !kaynak.ornek) document.title = `${m.baslik} - Kitapçık`;
  $('kitapBilgi').textContent = `${sayfalar.length} sayfa, ${yaprak} yaprak A4`;
  $('semaUyari').hidden = !metin.cizilemeyenSema;
  $('semaUyari').textContent = `${metin.cizilemeyenSema} şema çizilemedi, kod olarak basılacak.`;
  $('resimUyari').hidden = !metin.eksikResim.length;
  $('resimUyari').textContent = `${metin.eksikResim.length} resim bulunamadı: ${metin.eksikResim.slice(0, 4).join(', ')}${metin.eksikResim.length > 4 ? '...' : ''}. Resim dosyalarını bu pencereye bırak.`;
  $('notBilgi').textContent = !ayar.notSayfasi ? 'Kitabın sonuna 8 mm aralıklı, çizgili sayfalar ekler.'
    : `Kitapta ${notSayfasi} çizgili sayfa var.` + (notSayfasi > ayar.notSayfasi ? ' Yaprak dört sayfadan oluştuğu için boş kalacak sayfalar da çizgili basılır.' : '');
  $('formaBilgi').hidden = !!ayar.forma || yaprak <= 15;
  $('formaBilgi').textContent = `${yaprak} yaprak tek destede zor katlanır. Formalara bölmek daha iyi sonuç verir.`;
  for (const a of YAZILAR.slice(0, 4)) $(`k-${a}`).placeholder = metin[a] || 'Yok';
  $('arkaSecenekler').replaceChildren(...arkaSecenekleri(yuzler.ic).map(s => {
    const b = document.createElement('button');
    b.type = 'button'; b.textContent = `Sayfa ${s.sayfa}${s.sayfa === 2 ? ' (numarasız)' : ''}${s.dondur ? ', baş aşağı' : ''}`;
    b.onclick = () => arkaDuzelt(s);
    return b;
  }));
}

// MARK: Önizleme

function yuzYap(sol, sag, { aciklama, tek, donuk } = {}) {
  const c = document.createElement('div'), t = document.createElement('div'), z = document.createElement('div'), y = document.createElement('div');
  c.className = `cerceveli${tek ? ' tekli' : ''}`; t.className = 'tuval'; y.className = `yuz${tek ? ' tek' : ''}${donuk ? ' donuk' : ''}`;
  if (aciklama) { const p = document.createElement('p'); p.textContent = aciklama; c.append(p); }
  for (const [n, yan] of tek ? [[sol, 'sol']] : [[sol, 'sol'], [sag, 'sag']]) {
    const h = document.createElement('div');
    h.className = `yarim ${yan}${n % 2 ? ' tekno' : ''}`;
    if (n) h.append(kitap.sayfalar[n - 1]);
    y.append(h);
  }
  z.append(y); t.append(z); c.append(t);
  return c;
}

function onizle(mod) {
  const { yuzler, sayfalar } = kitap, n = sayfalar.length;
  const yuz = y => yuzYap(y.sol, y.sag, { aciklama: `${y.yaprak}. yaprağın ${y.ic ? 'iç' : 'arka'} yüzü: solda sayfa ${y.sol}, sağda sayfa ${y.sag}`, donuk: !y.ic && ayar.dondur });
  let c;
  if (mod === 'kitap') {
    c = [yuzYap(1, 0, { tek: true, aciklama: 'Ön kapak' })];
    for (let i = 2; i < n; i += 2) c.push(yuzYap(i, i + 1, { aciklama: `Sayfa ${i} ve ${i + 1}` }));
    c.push(yuzYap(n, 0, { tek: true, aciklama: 'Arka kapak' }));
  } else if (mod === 'okuma') c = sayfalar.map((_, i) => yuzYap(i + 1, 0, { tek: true }));
  else c = [...(mod === 'arka' ? [] : yuzler.ic), ...(mod === 'ic' ? [] : yuzler.arka)].map(yuz);
  const o = $('onizleme'), yer = o.scrollTop;
  o.replaceChildren(...c);
  o.scrollTop = yer;
}

function gorunumSec(g) {
  if (gorunum !== g) { gorunum = g; onizle(g); $('onizleme').scrollTop = 0; }
  document.querySelector(`input[name="gorunum"][value="${g}"]`).checked = true;
}
new ResizeObserver(([e]) => {
  if (basiliyor) return;
  const mm = 96 / 25.4;
  $('onizleme').style.setProperty('--z', Math.min(1, e.contentRect.width / (297 * mm)).toFixed(4));
}).observe($('onizleme'));

// MARK: Yazdırma

let basiliyor = false;
const sayfaBoyu = document.createElement('style');
document.head.append(sayfaBoyu);
const boyutla = mod => { sayfaBoyu.textContent = `@page { size: ${mod === 'okuma' ? '148.5mm 210mm' : 'A4 landscape'}; margin: 0; }`; };
boyutla('baski');

function yazdir(mod, ad, sonra) {
  const eski = document.title;
  basiliyor = true;
  document.title = `${kitap.m.baslik} - ${ad}`;       // PDF'in önerilen adı
  boyutla(mod); onizle(mod);
  addEventListener('afterprint', () => {
    basiliyor = false; document.title = eski; boyutla('baski'); onizle(gorunum); sonra?.();
  }, { once: true });
  requestAnimationFrame(() => requestAnimationFrame(() => window.print()));
}
// Tarayıcının kendi yazdır komutu da yaprak düzenini bassın.
addEventListener('beforeprint', () => { if (!basiliyor && kitap && !$('atolye').hidden && gorunum !== 'baski') { gorunumSec('baski'); } });

function adim(n) {
  $('icYazdir').classList.toggle('ana', n === 1); $('arkaYazdir').classList.toggle('ana', n === 2);
  $('icNotu').hidden = n !== 2; $('pencereNotu').hidden = n === 3; $('arkaNotu').hidden = n !== 3;
}
$('icYazdir').onclick = () => yazdir('ic', 'İç yüzler', () => adim(2));
$('arkaYazdir').onclick = () => yazdir('arka', 'Arka yüzler', () => {
  ayar.sonTers = ayar.ters; ayar.sonDondur = ayar.dondur; sakla();
  $('arkaNotu').textContent = !ayar.ters ? 'Birinci yaprak en altta, kapak yüzü aşağı baksın. Ötekileri sırayla üstüne koy, ortadan katla ve zımbala.'
    : !ayar.forma ? 'Yapraklar sıralı: kapak en altta, yüzü aşağı bakıyor. Desteyi olduğu gibi al, ortadan katla ve zımbala.'
      : `Yapraklar sıralı. Alttan başlayarak ${ayar.forma} yaprak say, her grubu kendi içinde katla.`;
  adim(3);
});
$('baskiPdf').onclick = () => yazdir('baski', 'Baskı');
$('okumaPdf').onclick = () => yazdir('okuma', 'Okuma');

function arkaDuzelt(s) {
  const dogru = !s.ters && !s.dondur;
  ayar.ters = ayar.sonTers !== s.ters; ayar.dondur = ayar.sonDondur !== s.dondur; sakla();
  $('ters').checked = ayar.ters; $('dondur').checked = ayar.dondur;
  $('arkaSonuc').textContent = dogru ? 'Ayar doğru ve kayıtlı. Desteyi hep bu seferki gibi koy.' : 'Ayar düzeltildi. İki yüzü yeniden bastır, desteyi son seferki gibi koy.';
  $('arkaSonuc').hidden = false;
  if (!dogru) adim(1);
  yuzleriKur();
}

// MARK: Panel

const SEKMELER = ['baski', 'kapak', 'sayfalar'];
function sekme(ad, odak) {
  for (const s of SEKMELER) { const b = $(`s-${s}`), a = s === ad; b.setAttribute('aria-selected', a); b.tabIndex = a ? 0 : -1; $(`p-${s}`).hidden = !a; if (a && odak) b.focus(); }
}
SEKMELER.forEach((s, i) => {
  $(`s-${s}`).onclick = () => { sekme(s); if (kitap) gorunumSec(s === 'baski' ? 'baski' : 'kitap'); };
  $(`s-${s}`).onkeydown = e => { const y = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (y) { const h = SEKMELER[(i + y + 3) % 3]; $(`s-${h}`).click(); sekme(h, true); } };
});

/** Ok tuşlarıyla gezilen tek seçimli düğme grubu. */
function secmeli(kutu, ogeler, secili, secince) {
  const dugmeler = ogeler.map(([deger, yap]) => {
    const b = document.createElement('button');
    b.type = 'button'; b.setAttribute('role', 'radio'); b.dataset.deger = deger; yap(b);
    b.onclick = () => secince(deger);
    b.onkeydown = e => {
      const y = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      if (!y) return;
      e.preventDefault();
      const h = dugmeler[(dugmeler.indexOf(b) + y + dugmeler.length) % dugmeler.length];
      h.click(); h.focus();
    };
    return b;
  });
  kutu.replaceChildren(...dugmeler);
  const isaretle = () => {
    const s = secili(), var_ = dugmeler.some(b => b.dataset.deger === s);
    dugmeler.forEach((b, i) => { const a = b.dataset.deger === s; b.setAttribute('aria-checked', a); b.tabIndex = a || (!var_ && !i) ? 0 : -1; });
  };
  isaretle();
  return isaretle;
}

const renkOgesi = ([ad, kod]) => [`#${kod}`, b => { b.style.setProperty('--renk', `#${kod}`); b.title = ad; b.setAttribute('aria-label', ad); }];
const renkSec = kod => { ayar.renk = kod; sakla(); renkUygula(); };
const renkIsaretleri = [
  secmeli($('renklerKarsilama'), RENKLER.slice(0, 10).map(renkOgesi), () => ayar.renk, renkSec),
  secmeli($('renkler'), RENKLER.map(renkOgesi), () => ayar.renk, renkSec),
];
function renkUygula() {
  for (const [a, d] of Object.entries(renkler(ayar.renk))) document.documentElement.style.setProperty(`--${a}`, d);
  $('kendiRenk').value = ayar.renk;
  renkIsaretleri.forEach(f => f());
}
$('kendiRenk').oninput = e => renkSec(e.target.value);

const tarzIsaretle = secmeli($('tarzlar'), TARZLAR.map(([t, ad]) => [t, b => { b.innerHTML = `<span class="minik ${t}"><i></i><i></i></span>`; b.append(ad); }]), () => ayar.tarz, t => tarzSec(t));
function tarzSec(t) { ayar.tarz = t; sakla(); tarzIsaretle(); $('resimAlani').hidden = t !== 'resimli'; if (kitap) simdi(); }

function kapakResmi(f) { kapak.resim = adresi(f); $('resimSec').textContent = 'Kapak resmini değiştir'; sekme('kapak'); gorunumSec('kitap'); $('onizleme').scrollTop = 0; tarzSec('resimli'); }
$('resimSec').onclick = () => $('resimDosyasi').click();
$('resimDosyasi').onchange = e => { if (e.target.files[0]) kapakResmi(e.target.files[0]); e.target.value = ''; };

for (const a of YAZILAR) $(`k-${a}`).oninput = e => {
  kapak[a] = e.target.value;
  if (!kaynak.ornek) kayit.yaz(kapakAnahtari(), Object.fromEntries(YAZILAR.filter(x => kapak[x]).map(x => [x, kapak[x]])));
  gecikmeli();
};
$('k-arkaYazi').onfocus = () => { $('onizleme').scrollTop = $('onizleme').scrollHeight; };
for (const a of ['icindekiler', 'yeniSayfa', 'doldur']) { $(a).checked = ayar[a]; $(a).onchange = e => { ayar[a] = e.target.checked; sakla(); simdi(); }; }
for (const a of ['ters', 'dondur']) { $(a).checked = ayar[a]; $(a).onchange = e => { ayar[a] = e.target.checked; sakla(); yuzleriKur(); }; }
for (const r of document.querySelectorAll('input[name="punto"]')) { r.checked = +r.value === ayar.punto; r.onchange = () => { ayar.punto = +r.value; sakla(); simdi(); }; }
for (const r of document.querySelectorAll('input[name="gorunum"]')) r.onchange = () => gorunumSec(r.value);
$('forma').value = ayar.forma; $('forma').onchange = e => { ayar.forma = +e.target.value; sakla(); yuzleriKur(); };
$('notSayfasi').value = ayar.notSayfasi;
$('notSayfasi').oninput = e => { ayar.notSayfasi = Math.min(60, Math.max(0, Math.floor(+e.target.value) || 0)); sakla(); gecikmeli(); };
$('notSayfasi').onchange = e => { e.target.value = ayar.notSayfasi; };
$('resimAlani').hidden = ayar.tarz !== 'resimli';

// MARK: Açılış ve sürükle bırak

for (const id of ['sec', 'yeniKitap']) $(id).onclick = () => $('dosya').click();
$('dosya').onchange = e => { const l = [...e.target.files].map(f => [f.webkitRelativePath || f.name, f]); e.target.value = ''; if (l.length) al(l); };
$('ornekAc').onclick = () => { if (kitap) goster(); };

let derin = 0;
const dosyaMi = e => [...(e.dataTransfer?.types ?? [])].includes('Files');
addEventListener('dragenter', e => { if (dosyaMi(e)) { derin++; govde.classList.add('surukleniyor'); } });
addEventListener('dragleave', e => { if (dosyaMi(e) && --derin <= 0) { derin = 0; govde.classList.remove('surukleniyor'); } });
addEventListener('dragover', e => { if (dosyaMi(e)) { e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; } });
addEventListener('drop', async e => {
  if (!dosyaMi(e)) return;
  e.preventDefault(); derin = 0; govde.classList.remove('surukleniyor');
  const girisler = [...e.dataTransfer.items].map(i => i.webkitGetAsEntry?.()).filter(Boolean), duz = [...e.dataTransfer.files];
  const liste = [];
  try { for (const g of girisler) await gez(g, '', liste); } catch { liste.length = 0; }
  al(liste.length ? liste : duz.map(f => [f.name, f]));
});

renkUygula();
govde.classList.add('karsilamada');
const kagitBoyu = () => { const g = document.querySelector('.sahne').clientWidth, mm = 96 / 25.4; $('kagit').style.setProperty('--z', Math.min(.62, g / (297 * mm), (innerHeight - 220) / (210 * mm) || 1).toFixed(3)); };
addEventListener('resize', kagitBoyu); kagitBoyu();

// Karşılamadaki kâğıt bir çizim değil: örnek kitabın kapak yaprağı.
fetch('ornek.md?v=1').then(r => r.text()).then(async yazi => {
  if (kaynak) return;
  await ac({ ad: 'Örnek', yazi, dosyalar: new Map(), klasor: '', ornek: true });
  if (!kitap || $('karsilama').hidden) return;
  $('kagit').replaceChildren(...[[kitap.sayfalar.at(-1), 'a'], [kitap.sayfalar[0], 'b tekno']].map(([s, yan]) => {
    const y = document.createElement('div'), d = document.createElement('div');
    y.className = `yari yarim ${yan}`; d.append(s.cloneNode(true)); y.append(d);
    return y;
  }));
}).catch(() => { $('ornekAc').hidden = true; });
