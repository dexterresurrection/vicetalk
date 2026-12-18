/*!
 * Cloud VPN / Vice — темы: единая кнопка быстрой смены и правило «тему модуля задаёт хост». Без зависимостей.
 * Подключать в <head> до первой отрисовки. Правило целиком — android/common/CvThemes.kt и README, «Смена темы».
 *
 * Программа со своей сменой темы (CMTheme, CVTheme, useTheme) — только кнопка и передача в модули:
 *   CvTheme.use({ get: () => id, set: id => … });              // set — выбор человека (запоминает программа)
 *   CvTheme.button(el);                                         // кнопка: нажатие — следующая тема, долгое — список
 *   CvTheme.changed();                                          // тема сменилась не кнопкой — обновить кнопки и модули
 * Программа без своей смены темы — набор делает всё сам:
 *   CvTheme.init({ key: 'cvpn_theme', line: 'vice', def: 'vice-night' });   // выбор в localStorage, классы на <html>
 *
 * Хост (открывает модуль в <iframe>, WebView, окне):
 *   frame.src = CvTheme.withTheme(url);  CvTheme.frame(frame);  // ?cv_theme= в адресе и сообщения при смене
 * Новогодние темы (с cv-xmas.js) — обычные пункты списка: «Новогодняя ночь», «Новогодний день», «Vice: новогодняя ночь»,
 *   «Vice: новогодний день» (id xmas-night, xmas-day, vice-xmas-night, vice-xmas-day). Пункт = базовая тема + праздник
 *   вкл; обычный пункт — праздник выкл. Хранятся по-прежнему два значения: тема (CvTheme) и праздник (CvSeason).
 *   CvTheme.choices()   // пункты для своего экрана настроек: [{ id, ru, en, base, xmas, dark, vice, dot }]
 *   CvTheme.choice()    // пункт сейчас ('dark' … или 'xmas-night' …);  CvTheme.choose(id) — выбор человека из списка
 *   Кнопка: нажатие — следующий пункт, долгое — список (новогодние под чертой, «Снег и огоньки» — в новогодней).
 *   Не показывать новогодние: CvTheme.init({ xmas: false }) или CvTheme.use({ …, xmas: false }).
 *   withTheme/frame передают модулям и праздник (?cv_season=, { cv: 'season' }); модуль получает базовую тему + праздник.
 * 12 тем оформления (с cv-skins.js, владелец 15.12.2026): список и кнопка — это 12 тем набора Vice Me (CvSkins.choices()),
 *   долгое нажатие — лист «Оформление» с живыми карточками; withTheme/frame передают и тему оформления (?cv_skin=,
 *   { cv: 'skin' }). Не показывать их: CvTheme.init({ skins: false }) или CvTheme.use({ …, skins: false }).
 * Модуль: тема хоста (?cv_theme=, сообщение { cv: 'theme' } от родителя, CvTheme.follow(id) из приложения) важнее своей
 *   и НЕ сохраняется; кнопки темы в модуле нет (CvTheme.hosted()). Понимает и прежние ?theme= и { cm: 'theme' }.
 *   CvTheme.onHost(id => …) — если тему применяет сама программа.
 */
(function () {
  'use strict';
  var G = typeof globalThis !== 'undefined' ? globalThis : window;
  if (G.CvTheme) return;
  var doc = G.document;
  var LIST = [
    { id: 'dark', ru: 'Тёмная', en: 'Dark', dark: true, vice: false, dot: 'linear-gradient(135deg,#0e1320,#2f8cff)' },
    { id: 'ff7', ru: 'Классика RPG', en: 'Classic RPG', dark: true, vice: false, dot: 'linear-gradient(180deg,#4266c8,#101f6e)' },
    { id: 'vice-night', ru: 'Vice ночь', en: 'Vice night', dark: true, vice: true, dot: 'linear-gradient(135deg,#ff2bd6,#7a1fd6 55%,#00e5ff)' },
    { id: 'vice-day', ru: 'Vice день', en: 'Vice day', dark: false, vice: true, dot: 'linear-gradient(135deg,#18c4ff,#fff3e2 55%,#ff6f61)' },
    { id: 'light', ru: 'Светлая', en: 'Light', dark: false, vice: false, dot: 'linear-gradient(135deg,#ffffff,#c9d4e6)' }
  ];
  // Новогодние пункты (cv-xmas.js): базовая тема + праздник. «Новогодняя ночь» — над тёмной и над «Классикой RPG»
  // (вид тот же — «Зимняя ночь»): из «Классики» она остаётся над «Классикой», иначе — над тёмной.
  var XMAS = [
    { id: 'xmas-night', ru: 'Новогодняя ночь', en: 'New Year night', base: ['dark', 'ff7'], xmas: true, dark: true, vice: false, dot: 'linear-gradient(135deg,#050a1c,#12305a 40%,#d02840 72%,#f4c552)' },
    { id: 'xmas-day', ru: 'Новогодний день', en: 'New Year day', base: ['light'], xmas: true, dark: false, vice: false, dot: 'linear-gradient(135deg,#cfe3ff,#ffffff 40%,#c21f38 72%,#16704a)' },
    { id: 'vice-xmas-night', ru: 'Vice: новогодняя ночь', en: 'Vice: New Year night', base: ['vice-night'], xmas: true, dark: true, vice: true, dot: 'linear-gradient(135deg,#1a0b4a,#ff2e63 45%,#18e08a 75%,#ffc83d)' },
    { id: 'vice-xmas-day', ru: 'Vice: новогодний день', en: 'Vice: New Year day', base: ['vice-day'], xmas: true, dark: false, vice: true, dot: 'linear-gradient(135deg,#0fb4ff,#fff3e2 40%,#d01e3a 72%,#0c7f45)' }
  ];
  var CLASSES = ['dark', 'light', 'ff7', 'vice', 'vice-night', 'vice-day'];
  var ICON = '<svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">' +
    '<circle cx="12" cy="12" r="5.2"/><path d="M12 1.8V4M12 20v2.2M1.8 12H4M4.8 4.8l1.6 1.6M4.8 19.2l1.6-1.6"/>' +
    '<g fill="currentColor" stroke="none"><path d="M12 6.8a5.2 5.2 0 0 1 0 10.4z"/><path d="M19 3.6l.7 1.7 1.7.7-1.7.7-.7 1.7-.7-1.7-1.7-.7 1.7-.7zM20.2 13l.5 1.3 1.3.5-1.3.5-.5 1.3-.5-1.3-1.3-.5 1.3-.5z"/></g></svg>';

  function byId(id) { for (var i = 0; i < LIST.length; i++) if (LIST[i].id === id) return LIST[i]; return null; }
  function ru() { var l = (doc && doc.documentElement.lang) || (G.navigator && G.navigator.language) || 'ru'; return /^(ru|uk|be|kk)/i.test(l); }
  function title(t) { return ru() ? t.ru : t.en; }

  // ── состояние ──
  var cfg = null, host = null, own = null, opts = {}, hostFns = [], frames = [], buttons = [];
  function cur() {
    if (host) return host;
    var id = cfg ? cfg.get() : own;
    return byId(id) ? id : readDom();
  }
  function readDom() {
    var r = doc.documentElement, th = r.getAttribute('data-theme');
    if (byId(th)) return th;
    for (var i = LIST.length - 1; i >= 0; i--) if (r.classList.contains(LIST[i].id)) return LIST[i].id;
    return 'dark';
  }
  /** Классы и data-theme на <html>, как в кабинете: ночь Vice — «dark vice vice-night», ff7 — «dark ff7». */
  function apply(id) {
    var t = byId(id), r = doc.documentElement;
    if (!t) return;
    var want = [t.dark ? 'dark' : 'light'];
    if (t.id === 'ff7') want.push('ff7');
    if (t.vice) want.push('vice', t.id);
    CLASSES.forEach(function (c) { r.classList.toggle(c, want.indexOf(c) >= 0); });
    r.setAttribute('data-theme', t.id);
    r.style.colorScheme = t.dark ? 'dark' : 'light';
  }
  function allowed() {
    var ids = (cfg && cfg.themes) || opts.themes;
    ids = typeof ids === 'function' ? ids() : ids;
    return ids && ids.length ? LIST.filter(function (t) { return ids.indexOf(t.id) >= 0; }) : LIST;
  }
  function next(id) {
    var ok = allowed(), i = LIST.indexOf(byId(id));
    for (var k = 1; k <= LIST.length; k++) { var t = LIST[(i + k) % LIST.length]; if (ok.indexOf(t) >= 0) return t.id; }
    return id;
  }

  // ── новогодние пункты ──
  function xmasOk() {
    var S = G.CvSeason;
    if (!S || (cfg && cfg.xmas === false) || opts.xmas === false) return false;
    return !(S.hosted && S.hosted());
  }
  function xmasById(id) { for (var i = 0; i < XMAS.length; i++) if (XMAS[i].id === id) return XMAS[i]; return null; }
  function xmasOf(theme) { for (var i = 0; i < XMAS.length; i++) if (XMAS[i].base.indexOf(theme) >= 0) return XMAS[i]; return null; }
  /** Базовая тема новогоднего пункта: нынешняя, если подходит, иначе первая разрешённая; null — программа её не знает. */
  function xmasBase(x, now) {
    var ok = allowed();
    if (now && x.base.indexOf(now) >= 0 && ok.indexOf(byId(now)) >= 0) return now;
    for (var i = 0; i < x.base.length; i++) if (ok.indexOf(byId(x.base[i])) >= 0) return x.base[i];
    return null;
  }
  /** Пункты списка тем: разрешённые обычные, за ними новогодние (если подключён cv-xmas.js). */
  function skins() { var K = G.CvSkins; return !!K && opts.skins !== false && !(cfg && cfg.skins === false); }
  function choices() {
    if (skins()) return G.CvSkins.choices();
    var out = allowed().slice();
    if (xmasOk()) XMAS.forEach(function (x) { if (xmasBase(x, null)) out.push(x); });
    return out;
  }
  function choiceById(id) {
    if (skins()) { var l = G.CvSkins.choices(); for (var i = 0; i < l.length; i++) if (l[i].id === id) return l[i]; }
    return byId(id) || xmasById(id);
  }
  /** Пункт сейчас: id обычной темы или новогодней ('xmas-night', 'xmas-day', 'vice-xmas-night', 'vice-xmas-day'). */
  function choice() {
    if (skins()) return G.CvSkins.current().id;
    var id = cur(), S = G.CvSeason;
    if (S && S.active()) { var x = xmasOf(id); if (x) return x.id; }
    return id;
  }
  /** Выбор человека из списка: новогодний пункт — базовая тема + праздник вкл; обычный — тема + праздник выкл. */
  function choose(id) {
    if (host) return;
    if (skins() && G.CvSkins.byId(id)) { G.CvSkins.choose(id); return; }
    var x = xmasById(id), S = G.CvSeason;
    if (x) {
      if (!S) return;
      var b = xmasBase(x, cur());
      if (!b) return;
      if (b !== cur()) set(b);
      S.set('on');
    } else if (byId(id)) {
      if (id !== cur()) set(id);
      if (S && S.mode() !== 'off') S.set('off');
    }
  }
  /** Следующий пункт по кругу (кнопка темы). */
  function nextChoice(id) {
    var list = choices(), i = -1;
    for (var k = 0; k < list.length; k++) if (list[k].id === id) i = k;
    return list.length ? list[(i + 1) % list.length].id : id;
  }
  /** Выбор человека. В модуле тему меняет только хост. */
  function set(id) {
    if (!byId(id) || host) return;
    if (cfg) cfg.set(id);
    else {
      own = id;
      apply(id);
      try { G.localStorage.setItem(opts.key || 'cvpn_theme', id); if (opts.line) G.localStorage.setItem((opts.key || 'cvpn_theme') + '_brand', opts.line); } catch (e) { /* */ }
    }
    changed();
  }
  /** Тему задаёт хост: применить, не запоминая. null — снова своя. */
  function follow(id) {
    if (id && !byId(id)) return;
    var t = id || null;
    if (t === host) return;
    host = t;
    if (hostFns.length) hostFns.forEach(function (f) { f(t); });
    else apply(cur());
    changed();
  }
  function changed() {
    buttons.forEach(function (b) { b.update(); });
    frames.forEach(tell);
    try { doc.dispatchEvent(new G.CustomEvent('cv-theme', { detail: { theme: cur(), choice: choice(), skin: G.CvSkins ? G.CvSkins.current().id : null, hosted: !!host } })); } catch (e) { /* */ }
  }

  // ── модули ──
  function withTheme(url, id) {
    id = id || cur();
    var h = url.indexOf('#'), hash = h < 0 ? '' : url.slice(h), base = h < 0 ? url : url.slice(0, h);
    base = base.replace(/([?&])cv_theme=[^&]*&?/, '$1').replace(/[?&]$/, '');
    base = base + (base.indexOf('?') >= 0 ? '&' : '?') + 'cv_theme=' + encodeURIComponent(id);
    var u = G.CvSeason ? G.CvSeason.withSeason(base + hash) : base + hash;   // праздник (cv-xmas.js) — тоже от хоста
    return G.CvSkins ? G.CvSkins.withSkin(u) : u;                            // и тема оформления (cv-skins.js)
  }
  function originOf(f) { try { return new G.URL(f.node.src, G.location.href).origin; } catch (e) { return ''; } }
  function tell(f) {
    var w = f.node.contentWindow, o = f.origin || originOf(f);
    if (!w || !o || o === 'null') return;
    var id = cur();
    w.postMessage({ cv: 'theme', theme: id }, o);
    w.postMessage({ cm: 'theme', theme: id }, o);      // почта до перехода на cv-theme.js
    if (G.CvSeason) w.postMessage({ cv: 'season', season: G.CvSeason.hostValue() }, o);
    if (G.CvSkins) w.postMessage({ cv: 'skin', skin: G.CvSkins.current().id }, o);
  }
  function frame(node, origin) {
    var f = { node: node, origin: origin || '' };
    frames.push(f);
    node.addEventListener('load', function () { tell(f); });
    return function () { var i = frames.indexOf(f); if (i >= 0) frames.splice(i, 1); };
  }
  if (G.addEventListener) G.addEventListener('message', function (e) {
    var d = e.data;
    if (!d || typeof d !== 'object') return;
    if (d.cv === 'theme-hello') {
      frames.forEach(function (f) { if (f.node.contentWindow === e.source) tell(f); });
      return;
    }
    // тему принимаем только от страницы, в которой открыты
    if (G.parent === G || e.source !== G.parent) return;
    if ((d.cv === 'theme' || d.cm === 'theme' || d.cm === 'host') && byId(d.theme)) follow(d.theme);
  });
  function fromUrl() {
    try {
      var q = new G.URLSearchParams(G.location.search), a = q.get('cv_theme');
      if (byId(a)) return a;
      a = G.parent !== G ? q.get('theme') : null;
      return byId(a) ? a : null;
    } catch (e) { return null; }
  }

  // ── кнопка ──
  var CSS = '.cvt{position:relative;display:inline-flex;align-items:center;justify-content:center;width:40px;height:40px;padding:0;border-radius:12px;border:1px solid var(--cvt-edge,rgba(127,140,170,.35));background:var(--cvt-bg,transparent);color:var(--cvt-fg,currentColor);cursor:pointer;-webkit-tap-highlight-color:transparent;touch-action:manipulation;flex:none}' +
    '.cvt:hover{background:var(--cvt-hover,rgba(127,140,170,.16))}.cvt:focus-visible{outline:2px solid var(--cvt-focus,#2f8cff);outline-offset:2px}' +
    '.vice .cvt{border-color:rgba(255,43,214,.7);box-shadow:0 0 10px rgba(255,43,214,.25)}.vice-day .cvt{border-color:#18c4ff;box-shadow:none}.ff7 .cvt{border-color:#bcc2d6;border-radius:8px}' +
    '.cvt[hidden]{display:none}' +
    '.cvt i{position:absolute;right:3px;bottom:3px;width:9px;height:9px;border-radius:50%;box-shadow:0 0 0 1.5px rgba(255,255,255,.85),0 0 0 2.5px rgba(0,0,0,.35)}' +
    '.cvt-pop{position:fixed;z-index:2147482000;min-width:184px;padding:6px;border-radius:14px;background:#161b2b;color:#f2f4fa;border:1px solid rgba(255,255,255,.16);box-shadow:0 12px 34px rgba(0,0,0,.45);font:600 14px/1.3 var(--cvt-font,system-ui,-apple-system,Segoe UI,Roboto,sans-serif)}' +
    '.cvt-pop.cvt-day{background:#fff;color:#14213d;border-color:rgba(0,0,0,.12)}' +
    '.cvt-pop button{display:flex;align-items:center;gap:10px;width:100%;padding:9px 10px;border:0;border-radius:10px;background:none;color:inherit;font:inherit;text-align:left;cursor:pointer}' +
    '.cvt-pop button:hover,.cvt-pop button:focus-visible{background:rgba(127,140,170,.2);outline:0}' +
    '.cvt-pop i{width:20px;height:20px;border-radius:50%;flex:none;box-shadow:inset 0 0 0 1px rgba(127,140,170,.5)}.cvt-pop b{margin-left:auto}' +
    '.cvt-hr{border:0;border-top:1px solid rgba(127,140,170,.3);margin:6px 4px}' +
    '.cvt-pop i.cvt-tree,.cvt-pop i.cvt-flake{box-shadow:none;border-radius:0;background:center/contain no-repeat}' +
    '.cvt-pop i.cvt-x{position:relative}.cvt-pop i.cvt-x:after,.cvt i.cvt-x:after{content:"";position:absolute;right:-5px;bottom:-4px;width:13px;height:13px;background:center/contain no-repeat;' +
    'background-image:url("data:image/svg+xml,%3Csvg xmlns=%27http://www.w3.org/2000/svg%27 viewBox=%270 0 20 20%27%3E%3Cpath d=%27M10 1l3 5h-2l4 5h-2l4 5H3l4-5H5l4-5H7z%27 fill=%27%2322A45D%27 stroke=%27%23fff%27 stroke-width=%27.8%27/%3E%3Crect x=%279%27 y=%2716%27 width=%272%27 height=%273%27 fill=%27%238A5A2E%27/%3E%3Ccircle cx=%2710%27 cy=%271.6%27 r=%271.6%27 fill=%27%23F4C552%27/%3E%3C/svg%3E")}' +
    '.cvt i.cvt-x:after{right:-3px;bottom:-3px;width:8px;height:8px}' +
    '.cvt-pop i.cvt-tree{background-image:url("data:image/svg+xml,%3Csvg xmlns=%27http://www.w3.org/2000/svg%27 viewBox=%270 0 20 20%27%3E%3Cpath d=%27M10 1l3 5h-2l4 5h-2l4 5H3l4-5H5l4-5H7z%27 fill=%27%2322A45D%27/%3E%3Crect x=%279%27 y=%2716%27 width=%272%27 height=%273%27 fill=%27%238A5A2E%27/%3E%3Ccircle cx=%2710%27 cy=%271.6%27 r=%271.6%27 fill=%27%23F4C552%27/%3E%3Ccircle cx=%278%27 cy=%279%27 r=%271%27 fill=%27%23E0283F%27/%3E%3Ccircle cx=%2712.5%27 cy=%2713%27 r=%271%27 fill=%27%23F4C552%27/%3E%3C/svg%3E")}' +
    '.cvt-pop i.cvt-flake{background-image:url("data:image/svg+xml,%3Csvg xmlns=%27http://www.w3.org/2000/svg%27 viewBox=%270 0 20 20%27 stroke=%27%2362B9FF%27 stroke-width=%271.6%27 stroke-linecap=%27round%27%3E%3Cpath d=%27M10 2v16M3 6l14 8M3 14l14-8M8 3.5l2 2 2-2M8 16.5l2-2 2 2%27/%3E%3C/svg%3E")}' +
    '.cvt-name{position:fixed;z-index:2147482000;padding:5px 12px;border-radius:999px;background:#161b2b;color:#f2f4fa;font:700 13px/1.3 var(--cvt-font,system-ui,sans-serif);pointer-events:none;white-space:nowrap;transition:opacity .25s}' +
    '@media (pointer:coarse){.cvt{width:44px;height:44px}}';
  function css() {
    if (doc.getElementById('cvt-css')) return;
    var s = doc.createElement('style'); s.id = 'cvt-css'; s.textContent = CSS;
    (doc.head || doc.documentElement).appendChild(s);
  }
  /** Рядом с кнопкой, но целиком на экране. */
  function near(node, btn) {
    var r = btn.getBoundingClientRect(), w = node.offsetWidth, h = node.offsetHeight, W = G.innerWidth, H = G.innerHeight;
    node.style.left = Math.max(8, Math.min(W - w - 8, r.right - w)) + 'px';
    node.style.top = (r.bottom + 6 + h <= H - 8 ? r.bottom + 6 : Math.max(8, r.top - 6 - h)) + 'px';
  }
  var pop = null, bubble = null, bubbleTimer = 0;
  function closePop() { if (pop) { pop.remove(); pop = null; doc.removeEventListener('pointerdown', outside, true); doc.removeEventListener('keydown', esc, true); } }
  function outside(e) { if (pop && !pop.contains(e.target)) closePop(); }
  function esc(e) { if (e.key === 'Escape') { var b = pop && pop.btn; closePop(); if (b) b.focus(); } }
  function openPop(btn) {
    closePop();
    if (skins()) { G.CvSkins.picker({ onPick: function () { btn.focus(); } }); return; }
    pop = doc.createElement('div'); pop.btn = btn;
    pop.className = 'cvt-pop' + ((choiceById(choice()) || byId(cur())).dark ? '' : ' cvt-day');
    pop.setAttribute('role', 'menu');
    var now = choice(), wasX = false;
    choices().forEach(function (t) {
      if (t.xmas && !wasX) { wasX = true; var hr = doc.createElement('hr'); hr.className = 'cvt-hr'; pop.appendChild(hr); }
      var b = doc.createElement('button'), i = doc.createElement('i'), s = doc.createElement('span');
      b.type = 'button'; b.setAttribute('role', 'menuitemradio'); b.setAttribute('aria-checked', String(t.id === now));
      i.style.background = t.dot; s.textContent = title(t);
      if (t.xmas) i.className = 'cvt-x';
      b.appendChild(i); b.appendChild(s);
      if (t.id === now) { var c = doc.createElement('b'); c.textContent = '✓'; b.appendChild(c); }
      b.addEventListener('click', function () { closePop(); choose(t.id); btn.focus(); });
      pop.appendChild(b);
    });
    if (xmasOk() && G.CvSeason.active()) fxRow(pop);
    doc.body.appendChild(pop);
    near(pop, btn);
    var sel = pop.querySelector('[aria-checked="true"]') || pop.firstChild;
    if (sel) sel.focus();
    doc.addEventListener('pointerdown', outside, true);
    doc.addEventListener('keydown', esc, true);
  }
  /** В новогодней теме — «Снег и огоньки» (анимации праздника) под списком. Список не закрывается. */
  function fxRow(p) {
    var S = G.CvSeason, hr = doc.createElement('hr'), f = doc.createElement('button');
    hr.className = 'cvt-hr';
    f.type = 'button';
    f.setAttribute('role', 'menuitemcheckbox');
    function upd() {
      f.innerHTML = '<i class="cvt-flake"></i><span></span><b></b>';
      f.children[1].textContent = S.fxTitle();
      f.lastChild.textContent = S.fx() ? '✓' : '';
      f.setAttribute('aria-checked', String(S.fx()));
    }
    f.addEventListener('click', function () { S.setFx(!S.fx()); upd(); });
    upd();
    p.appendChild(hr); p.appendChild(f);
  }
  function say(btn, text) {
    if (!bubble) { bubble = doc.createElement('div'); bubble.className = 'cvt-name'; bubble.setAttribute('role', 'status'); }
    bubble.textContent = text;
    bubble.style.opacity = '1';
    doc.body.appendChild(bubble);
    near(bubble, btn);
    clearTimeout(bubbleTimer);
    bubbleTimer = setTimeout(function () { bubble.style.opacity = '0'; setTimeout(function () { if (bubble && bubble.style.opacity === '0') bubble.remove(); }, 300); }, 1300);
  }
  /** Кнопка темы. Нажатие — следующая тема (имя на секунду рядом), долгое нажатие, правая кнопка или ↓ — список. */
  function button(el, o) {
    o = o || {};
    css();
    var b = doc.createElement('button'), dot = doc.createElement('i'), timer = 0, held = false;
    b.type = 'button'; b.className = 'cvt' + (o.className ? ' ' + o.className : '');
    b.innerHTML = ICON; b.appendChild(dot);
    b.setAttribute('aria-haspopup', 'menu');
    function update() {
      var t = choiceById(choice()) || LIST[0];
      b.hidden = !!host || choices().length < 2;         // в модуле тему задаёт хост
      dot.style.background = t.dot;
      dot.className = t.xmas ? 'cvt-x' : '';
      b.title = (ru() ? 'Тема: ' : 'Theme: ') + title(t);
      b.setAttribute('aria-label', b.title + (ru() ? '. Нажмите — следующая, удерживайте — список' : '. Tap — next, hold — list'));
    }
    b.addEventListener('pointerdown', function (e) { held = false; if (e.button) return; clearTimeout(timer); timer = setTimeout(function () { held = true; openPop(b); }, 450); });
    ['pointerup', 'pointerleave', 'pointercancel'].forEach(function (n) { b.addEventListener(n, function () { clearTimeout(timer); }); });
    b.addEventListener('contextmenu', function (e) { e.preventDefault(); clearTimeout(timer); held = true; openPop(b); });
    b.addEventListener('keydown', function (e) { if (e.key === 'ArrowDown') { e.preventDefault(); openPop(b); } });
    b.addEventListener('click', function () {
      if (held) { held = false; return; }
      closePop();
      choose(nextChoice(choice()));
      say(b, title(choiceById(choice()) || byId(cur())));
    });
    el.appendChild(b);
    var rec = { el: b, update: update };
    buttons.push(rec);
    update();
    return { el: b, update: update, destroy: function () { var i = buttons.indexOf(rec); if (i >= 0) buttons.splice(i, 1); b.remove(); } };
  }

  // ── начало ──
  function init(o) {
    opts = o || {};
    var key = opts.key || 'cvpn_theme', t = null;
    try {
      t = G.localStorage.getItem(key);
      if (opts.line) { var l = G.localStorage.getItem(key + '_brand'); if (l && l !== opts.line) t = null; }   // другая линия — снова её тема
    } catch (e) { /* */ }
    own = byId(t) ? t : (byId(opts.def) ? opts.def : (opts.line === 'vice' ? 'vice-night' : 'dark'));
    apply(cur());
    return cur();
  }
  host = doc ? fromUrl() : null;
  if (doc && host) apply(host);
  if (doc && G.parent !== G) { try { G.parent.postMessage({ cv: 'theme-hello' }, '*'); } catch (e) { /* */ } }

  G.CvTheme = {
    list: LIST, byId: byId, icon: ICON,
    init: init, use: function (o) { cfg = o; changed(); },
    get: cur, set: set, next: next, apply: apply, changed: changed, allowed: allowed,
    xmas: XMAS, choices: choices, choice: choice, choose: choose, nextChoice: nextChoice, byChoice: choiceById,
    follow: follow, hosted: function () { return !!host; },
    onHost: function (fn) { hostFns.push(fn); if (host) fn(host); },
    withTheme: withTheme, frame: frame, button: button
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = G.CvTheme;
})();
