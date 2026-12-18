/*!
 * Cloud VPN / Vice — 12 тем оформления (набор Vice Me, владелец 15.12.2026: все программы и аддон — к единому виду).
 * Без зависимостей. Рядом — cv-skins.css и папки skins-art/, xmas-art/ (картинки сцен). Подключать в <head> ПОСЛЕ
 * cv-theme.js и cv-xmas.js (без cv-xmas.js новогодних тем в списке нет).
 *
 * Тема = базовая тема (CvTheme: dark, ff7, vice-night, vice-day, light) + праздник (CvSeason) + свой вид: небо на весь
 * экран и движение в нём, сцена внизу, «стекло» и рамка окон, акценты. Хранится три значения: тема, праздник и id темы
 * оформления; id годится, только пока сходится с темой и праздником (программа, знающая лишь базовую тему, ничего не ломает).
 *
 *   CvSkins.init({ key: 'cvpn_skin' })        // id в localStorage; со своим хранилищем — CvSkins.use({ get, set })
 *   CvSkins.background()                      // фон страницы: небо, движение, сцена (слой под содержимым)
 *   CvSkins.background(el, { skin: 'vice-ocean', still: true })   // фон внутри элемента (превью, карточка)
 *   CvSkins.current() / list / groups / byId(id) / choices()
 *   CvSkins.choose(id)                        // выбор человека: базовая тема + праздник + своя
 *   CvSkins.picker()                          // лист «Оформление»: живые карточки 12 тем по группам (как в Vice Me)
 *   CvSkins.onChange(fn)                      // fn(skin) — сменилась тема (выбор, хост, тема или праздник)
 * Классы на <html>: cv-skin, cv-skin-<id>; data-skin; переменные --sk-* (cv-skins.css). Окно — класс cvsk-win.
 * Хост: адрес модуля — CvTheme.withTheme(url) (с cv-skins.js добавляет ?cv_skin=), CvTheme.frame(iframe) шлёт { cv: 'skin' }.
 * Модуль: тема хоста (?cv_skin=, { cv: 'skin' } от родителя, CvSkins.follow(id) из приложения) важнее своей и не
 * сохраняется; выбора темы в модуле нет (CvSkins.hosted()).
 * Кнопка темы (CvTheme.button) с cv-skins.js: нажатие — следующая из 12, долгое — лист «Оформление».
 * Движение ≤ 25 кадров/с, стоит, когда страница скрыта, и не идёт при «уменьшить движение» в системе.
 */
(function () {
  'use strict';
  var G = typeof globalThis !== 'undefined' ? globalThis : window;
  if (G.CvSkins) return;
  var doc = G.document;

  // Данные — tokens/skins.json (skins/build_skins.py), руками не править.
  /* <skins> */
  var GROUPS = [{"id":"vice","ru":"Vice","en":"Vice","hint_ru":"Майами 80-х: неон, закаты, океан","hint_en":"Miami in the 80s: neon, sunsets, ocean"},{"id":"classic","ru":"Классические","en":"Classic","hint_ru":"Линия Cloud: значок и имена — Cloud","hint_en":"Cloud line: Cloud icon and names"}];
  var SKINS = [
    {"id":"vice-night","ru":"Vice ночь","en":"Vice night","group":"vice","base":"vice-night","xmas":false,"dark":true,"fx":"synth","sky":["#07041C","#1E0B55","#5A137F","#C21FB0","#FF2BD6","#FF7A1A"],"scene":{"web":"skins-art/vice-night.webp","w":1600,"h":900},"horizon":0.624,"sceneHeight":0.44,"accent":"#FF2BD6","accent2":"#00E5FF","glass":"#E0140A33","border":["#FF2BD6","#FF7A1A","#00E5FF"],"text":"#F5ECFF","dim":"#C9B6E8"},
    {"id":"vice-day","ru":"Vice день","en":"Vice day","group":"vice","base":"vice-day","xmas":false,"dark":false,"fx":"clouds","sky":["#0FB4FF","#3FCFFF","#9FEAFF","#E6FBFF"],"scene":{"web":"skins-art/vice-day.webp","w":1600,"h":900},"horizon":0.81,"sceneHeight":0.37,"accent":"#FF2E93","accent2":"#18C4FF","glass":"#EBFFFBF4","border":["#18C4FF","#FF6FB0","#FFC83D"],"text":"#1A0A33","dim":"#5A4A7A"},
    {"id":"vice-sunset","ru":"Vice закат","en":"Vice sunset","group":"vice","base":"vice-night","xmas":false,"dark":true,"fx":"birds","sky":["#1A0633","#4A0F55","#A3236E","#F0457A","#FF8A3D","#FFC46B"],"scene":{"web":"skins-art/vice-sunset.webp","w":1600,"h":900},"horizon":0.624,"sceneHeight":0.44,"accent":"#FF8A3D","accent2":"#FF2B8A","glass":"#E02A0D33","border":["#FFC46B","#FF8A3D","#FF2B8A"],"text":"#FFF1E6","dim":"#F0C4B8"},
    {"id":"vice-ocean","ru":"Vice океан","en":"Vice ocean","group":"vice","base":"vice-night","xmas":false,"dark":true,"fx":"moon","sky":["#010814","#04203D","#073B5C","#0B5F7A","#1F9AA3","#5FD8CF"],"scene":{"web":"skins-art/vice-ocean.webp","w":1600,"h":900},"horizon":0.624,"sceneHeight":0.44,"accent":"#19E3C8","accent2":"#3FA9FF","glass":"#E0041A2E","border":["#19E3C8","#3FA9FF","#7C5CFF"],"text":"#E8FBFF","dim":"#A9D6E0"},
    {"id":"vice-noir","ru":"Неон-нуар","en":"Neon noir","group":"vice","base":"vice-night","xmas":false,"dark":true,"fx":"rain","sky":["#020106","#06040F","#0D0820","#1E0B33","#3A0D3F","#6E1240"],"scene":{"web":"skins-art/vice-noir.webp","w":1600,"h":900},"horizon":0.624,"sceneHeight":0.44,"accent":"#FF2E63","accent2":"#00E5FF","glass":"#E607060C","border":["#FF2E63","#F4C552","#00E5FF"],"text":"#F4F1FA","dim":"#B7AFC9"},
    {"id":"vice-tropics","ru":"Тропики","en":"Tropics","group":"vice","base":"vice-day","xmas":false,"dark":false,"fx":"petals","sky":["#19B6E8","#5FD6EE","#B8F0E8","#FFF0C8"],"scene":{"web":"skins-art/vice-tropics.webp","w":1600,"h":900},"horizon":0.81,"sceneHeight":0.37,"accent":"#FF4F8B","accent2":"#14B88A","glass":"#EBFFFDF6","border":["#14B88A","#FF7BB0","#FFD45E"],"text":"#0F2A22","dim":"#4C6A5E"},
    {"id":"vice-xmas-night","ru":"Vice: новогодняя ночь","en":"Vice: New Year night","group":"vice","base":"vice-night","xmas":true,"dark":true,"fx":"stars","sky":["#07041C","#1A0B4A","#3A0F5E"],"scene":{"web":"xmas-art/scene-vice-night.webp","w":1600,"h":600},"horizon":0.86,"sceneHeight":0.3,"accent":"#FF2E63","accent2":"#18E08A","glass":"#E0140A33","border":["#FF2E63","#FFC83D","#18E08A"],"text":"#F5ECFF","dim":"#C9B6E8"},
    {"id":"vice-xmas-day","ru":"Vice: новогодний день","en":"Vice: New Year day","group":"vice","base":"vice-day","xmas":true,"dark":false,"fx":"none","sky":["#0FB4FF","#7FE3FF","#FFF3E2"],"scene":{"web":"xmas-art/scene-vice-day.webp","w":1600,"h":600},"horizon":0.86,"sceneHeight":0.3,"accent":"#D01E3A","accent2":"#0C7F45","glass":"#EBFFFBF4","border":["#D01E3A","#FFC83D","#0C7F45"],"text":"#1A0A33","dim":"#5A4A7A"},
    {"id":"dark","ru":"Тёмная · Матрица","en":"Dark · Matrix","group":"classic","base":"dark","xmas":false,"dark":true,"fx":"matrix","sky":["#000301","#010804","#031209","#041A0D"],"scene":null,"horizon":1.0,"sceneHeight":0.0,"accent":"#2CAF08","accent2":"#4DDF30","glass":"#E6020B05","border":["#1F7A12","#4DDF30","#1F7A12"],"text":"#DDFFD4","dim":"#8FC98A"},
    {"id":"ff7","ru":"Классика RPG","en":"Classic RPG","group":"classic","base":"ff7","xmas":false,"dark":true,"fx":"lifestream","sky":["#02040F","#050A24","#08113A","#0B1850"],"scene":null,"horizon":1.0,"sceneHeight":0.0,"accent":"#7FD1FF","accent2":"#7CFFCB","glass":"#F0101F6E","border":["#E2E6F1","#969CB2","#E2E6F1"],"text":"#F2F4FA","dim":"#A9B6DD"},
    {"id":"xmas-night","ru":"Новогодняя ночь","en":"New Year night","group":"classic","base":"dark","xmas":true,"dark":true,"fx":"stars","sky":["#050A1C","#0A1A3A","#12305A"],"scene":{"web":"xmas-art/scene-cloud-night.webp","w":1600,"h":600},"horizon":0.86,"sceneHeight":0.3,"accent":"#FF4D63","accent2":"#F4C552","glass":"#E00B1730","border":["#D02840","#F4C552","#16704A"],"text":"#EEF4FF","dim":"#AFC0DD"},
    {"id":"xmas-day","ru":"Новогодний день","en":"New Year day","group":"classic","base":"light","xmas":true,"dark":false,"fx":"none","sky":["#CFE3FF","#E9F2FF","#FFFFFF"],"scene":{"web":"xmas-art/scene-cloud-day.webp","w":1600,"h":600},"horizon":0.86,"sceneHeight":0.3,"accent":"#C21F38","accent2":"#16704A","glass":"#F0FFFFFF","border":["#C21F38","#F4C552","#16704A"],"text":"#10203A","dim":"#4A5A78"}
  ];
  /* </skins> */

  var BASE = (function () {
    try { var s = doc && doc.currentScript && doc.currentScript.src; return s ? s.replace(/[^/]*$/, '') : ''; } catch (e) { return ''; }
  })();
  function byId(id) { for (var i = 0; i < SKINS.length; i++) if (SKINS[i].id === id) return SKINS[i]; return null; }
  function ofTheme(t, x) {
    var m = x ? { 'vice-night': 'vice-xmas-night', 'vice-day': 'vice-xmas-day', ff7: 'xmas-night', dark: 'xmas-night', light: 'xmas-day' }
      : { 'vice-night': 'vice-night', 'vice-day': 'vice-day', ff7: 'ff7', dark: 'dark', light: 'vice-day' };
    return byId(m[t] || (x ? 'xmas-night' : 'dark'));
  }
  function ru() { var l = (doc && doc.documentElement.lang) || (G.navigator && G.navigator.language) || 'ru'; return /^(ru|uk|be|kk)/i.test(l); }
  function title(s) { return ru() ? s.ru : s.en; }

  // ── состояние ──
  var cfg = null, opts = {}, own = null, host = null, fns = [];
  function theme() { return G.CvTheme ? G.CvTheme.get() : (own ? own.base : 'vice-night'); }
  function xmas() { return !!(G.CvSeason && G.CvSeason.active()); }
  function saved() { return cfg ? cfg.get() : own && own.id; }
  /** Тема сейчас: хоста (если сходится с темой и праздником), своя сохранённая (так же), иначе — по теме и празднику. */
  function current() {
    var t = theme(), x = xmas();
    var h = byId(host);
    if (h && h.base === t && h.xmas === x) return h;
    var s = byId(saved());
    if (s && s.base === t && s.xmas === x) return s;
    return ofTheme(t, x);
  }
  function allowedBase(b) {
    var C = G.CvTheme;
    if (!C || !C.choices) return true;
    var list = C.allowed ? C.allowed() : C.list;
    for (var i = 0; i < list.length; i++) if (list[i].id === b) return true;
    return false;
  }
  function xmasOk() { var S = G.CvSeason; return !!S && opts.xmas !== false && !(S.hosted && S.hosted()); }
  /** Пункты списка: темы, чья базовая тема разрешена программе; новогодние — если подключён cv-xmas.js. */
  function choices() {
    return SKINS.filter(function (s) { return allowedBase(s.base) && (!s.xmas || xmasOk()); }).map(function (s) {
      return { id: s.id, ru: s.ru, en: s.en, base: s.base, xmas: s.xmas, dark: s.dark, vice: s.base.indexOf('vice') === 0,
        group: s.group, skin: true, dot: dot(s) };
    });
  }
  function dot(s) { return 'linear-gradient(135deg,' + s.sky[Math.floor(s.sky.length / 2)] + ',' + s.accent + ' 55%,' + s.accent2 + ')'; }

  /** Выбор человека. В модуле тему меняет только хост. */
  function choose(id) {
    var s = byId(id);
    if (!s || host || (G.CvTheme && G.CvTheme.hosted())) return;
    if (cfg) cfg.set(s.id);
    else {
      own = s;
      try { G.localStorage.setItem(opts.key || 'cvpn_skin', s.id); } catch (e) { /* */ }
    }
    var C = G.CvTheme, S = G.CvSeason;
    if (C && C.get() !== s.base) C.set(s.base);
    if (S) { var want = s.xmas ? 'on' : 'off'; if (S.mode() !== want) S.set(want); }
    sync();
  }
  /** Тему задаёт хост: применить, не запоминая. null — снова своя. */
  function follow(id) {
    var s = byId(id);
    if (id && !s) return;
    host = s ? s.id : null;
    if (s) {
      if (G.CvTheme && G.CvTheme.follow) G.CvTheme.follow(s.base);
      if (G.CvSeason && G.CvSeason.follow) G.CvSeason.follow(s.xmas ? 'xmas' : 'none');
    }
    sync();
  }

  // ── классы, переменные, фон ──
  var last = null;
  function apply() {
    if (!doc) return;
    var s = current(), r = doc.documentElement;
    if (last && last !== s.id) r.classList.remove('cv-skin-' + last);
    r.classList.add('cv-skin', 'cv-skin-' + s.id);
    r.setAttribute('data-skin', s.id);
    var changed = last !== s.id;
    last = s.id;
    pages.forEach(function (b) { if (!b.fixed) b.set(s); });
    if (changed) fns.slice().forEach(function (f) { try { f(s); } catch (e) { /* */ } });
  }
  function sync() { apply(); if (G.CvTheme && G.CvTheme.changed) G.CvTheme.changed(); }

  // ── движение (как CvSkinSky в android/common/CvSkins.kt) ──
  function seed(str) { var h = 0; for (var i = 0; i < str.length; i++) h = (h * 31 + str.charCodeAt(i)) | 0; return h >>> 0; }
  function rnd(a) { var t = a; return function () { t = (t + 0x6D2B79F5) | 0; var x = Math.imul(t ^ (t >>> 15), 1 | t); x = (x + Math.imul(x ^ (x >>> 7), 61 | x)) ^ x; return ((x ^ (x >>> 14)) >>> 0) / 4294967296; }; }
  function parts(s) {
    var r = rnd(seed(s.id)), f = function (n) { var a = new Float32Array(n); for (var i = 0; i < n; i++) a[i] = r(); return a; };
    return { stars: f(360), clouds: f(24), birds: f(20), drops: f(330), petals: f(88), columns: f(120), motes: f(184),
      glyphs: '01アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホ7Z42ΞΣΛ' };
  }
  function col(hex, a) {
    var h = hex.replace('#', ''), al = 1;
    if (h.length === 8) { al = parseInt(h.slice(0, 2), 16) / 255; h = h.slice(2); }
    a = a == null ? al : a;
    return 'rgba(' + parseInt(h.slice(0, 2), 16) + ',' + parseInt(h.slice(2, 4), 16) + ',' + parseInt(h.slice(4, 6), 16) + ',' + Math.max(0, Math.min(1, a)).toFixed(3) + ')';
  }
  function wave(t, speed, phase) { return 0.5 + 0.5 * Math.sin(t * speed + phase * 2 * Math.PI); }
  function geom(s, img, w, h) {
    if (!img || !img.width || s.sceneHeight <= 0) return { top: h, h: 0, scale: 1, horizon: h };
    var sh = h * s.sceneHeight, scale = sh / img.height;
    if (img.width * scale < w) { scale = w / img.width; sh = img.height * scale; }
    var top = h - sh;
    return { top: top, h: sh, scale: scale, horizon: top + sh * s.horizon };
  }
  function circle(c, x, y, r, fill) { c.beginPath(); c.arc(x, y, Math.max(0, r), 0, 6.2832); c.fillStyle = fill; c.fill(); }
  function glowAt(c, x, y, r, hex, a) {
    if (r <= 0) return;
    var g = c.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, col(hex, a)); g.addColorStop(1, 'rgba(0,0,0,0)');
    circle(c, x, y, r, g);
  }
  function stars(c, P, t, w, bottom, strength, hex) {
    var st = P.stars;
    for (var i = 0; i < 90; i++) {
      var x = st[i * 4] * w, y = st[i * 4 + 1] * bottom * 0.92, sz = 0.5 + st[i * 4 + 2] * 1.3;
      var a = strength * (0.25 + 0.75 * wave(t, 0.8 + st[i * 4 + 2] * 2.2, st[i * 4 + 3])) * (1 - y / Math.max(1, bottom) * 0.6);
      circle(c, x, y, sz, col(hex || '#FFFFFF', a));
    }
  }
  function glow(c, s, g, t, at, w, hex) {
    if (g.h <= 0) return;
    glowAt(c, w / 2, g.top + g.h * at * s.horizon, g.h * 0.55, hex || '#FF7A3D', 0.16 + 0.10 * wave(t, 0.6, 0));
  }
  function shooting(c, t, w, bottom, head, tail) {
    var k = Math.floor(t / 6.5), f = (t - k * 6.5) / 1.1;
    if (f > 1) return;
    var rx = Math.abs(Math.sin(k * 12.9898)) % 1, ry = Math.abs(Math.sin(k * 78.233)) % 1;
    var sx = w * (0.15 + rx * 0.8), sy = bottom * (0.05 + ry * 0.45), len = w * 0.35;
    var hx = sx - len * f, hy = sy + len * 0.45 * f, a = f < 0.8 ? 1 : (1 - f) / 0.2;
    var x1 = hx + len * 0.35, y1 = hy - len * 0.16, gr = c.createLinearGradient(x1, y1, hx, hy);
    gr.addColorStop(0, col(tail, 0)); gr.addColorStop(1, col(tail, 0.8 * a));
    c.lineCap = 'round'; c.lineWidth = 2.2; c.strokeStyle = gr;
    c.beginPath(); c.moveTo(x1, y1); c.lineTo(hx, hy); c.stroke();
    circle(c, hx, hy, 2.4, col(head, a));
  }
  function oval(c, l, tp, w, h, fill, deg, px, py) {
    c.save();
    if (deg) { c.translate(px, py); c.rotate(deg * Math.PI / 180); c.translate(-px, -py); }
    c.beginPath(); c.ellipse(l + w / 2, tp + h / 2, w / 2, h / 2, 0, 0, 6.2832); c.fillStyle = fill; c.fill();
    c.restore();
  }
  function clouds(c, P, t, w, horizon) {
    var cl = P.clouds;
    for (var i = 0; i < 6; i++) {
      var y = horizon * (0.22 + cl[i * 4] * 0.42), v = 6 + cl[i * 4 + 1] * 10, s = 13 + cl[i * 4 + 2] * 17;
      var span = w + s * 6, x = ((cl[i * 4 + 3] * span + t * v) % span) - s * 3;
      oval(c, x - s * 0.2, y - s * 0.05, s * 3.2, s * 1.05, '#DDEFFA');
      oval(c, x - s * 0.2, y - s * 0.25, s * 3.2, s * 1.05, '#F7FCFF');
      circle(c, x + s * 0.6, y - s * 0.3, s * 0.75, '#F7FCFF');
      circle(c, x + s * 1.5, y - s * 0.55, s, '#F7FCFF');
      circle(c, x + s * 2.35, y - s * 0.25, s * 0.7, '#F7FCFF');
    }
  }
  function birds(c, P, t, w, horizon) {
    var b = P.birds;
    c.lineCap = 'round'; c.lineWidth = 1.8; c.strokeStyle = 'rgba(42,10,51,.75)';
    for (var i = 0; i < 5; i++) {
      var y = horizon * (0.25 + b[i * 4] * 0.45) + Math.sin(t * 0.7 + i) * 6, v = 14 + b[i * 4 + 1] * 12, s = 7 + b[i * 4 + 2] * 6;
      var span = w + s * 8, x = w + s * 4 - ((b[i * 4 + 3] * span + t * v) % span), flap = Math.sin(t * (5 + i)) * 0.5 * s;
      c.beginPath(); c.moveTo(x - s, y - flap);
      c.quadraticCurveTo(x - s * 0.4, y - s * 0.3, x, y); c.quadraticCurveTo(x + s * 0.4, y - s * 0.3, x + s, y - flap);
      c.stroke();
    }
  }
  function moonPath(c, t, w, h, horizon, gh) {
    if (gh <= 0) return;
    c.lineCap = 'round'; c.lineWidth = 2;
    for (var k = 0; k < 12; k++) {
      var y = horizon + (h - horizon) * (0.04 + k * 0.075);
      if (y > h) break;
      var lw = w * (0.18 - k * 0.008) * (0.6 + 0.4 * wave(t, 1.3 + k * 0.2, k * 0.17));
      c.strokeStyle = col('#E6F7FF', 0.18 + 0.22 * wave(t, 2 + k * 0.3, k * 0.31));
      c.beginPath(); c.moveTo(w / 2 - lw / 2, y); c.lineTo(w / 2 + lw / 2, y); c.stroke();
    }
  }
  function rain(c, P, t, w, h) {
    var d = P.drops, sl = 0.18;
    c.lineCap = 'round'; c.lineWidth = 1.2;
    for (var i = 0; i < 110; i++) {
      var len = 14 + d[i * 3 + 2] * 22, v = h * (0.9 + d[i * 3 + 2] * 0.6);
      var y = ((d[i * 3 + 1] * h + t * v) % (h + len)) - len, x = d[i * 3] * (w + h * sl) - y * sl;
      c.strokeStyle = col('#BFE9FF', 0.16 + d[i * 3 + 2] * 0.14);
      c.beginPath(); c.moveTo(x, y); c.lineTo(x - len * sl, y + len); c.stroke();
    }
  }
  function neon(c, t, w, h) {
    var a = (0.06 + 0.04 * wave(t, 1.7, 0.2)) * (Math.sin(t * 23) > 0.93 ? 0.4 : 1);
    var g = c.createLinearGradient(0, 0, w, 0);
    g.addColorStop(0, col('#FF2E63', a)); g.addColorStop(1 / 3, 'rgba(0,0,0,0)'); g.addColorStop(2 / 3, 'rgba(0,0,0,0)'); g.addColorStop(1, col('#00E5FF', a));
    c.fillStyle = g; c.fillRect(0, 0, w, h);
    var k = t % 17;
    if (k < 0.12 || (k > 0.22 && k < 0.3)) { c.fillStyle = 'rgba(255,255,255,.1)'; c.fillRect(0, 0, w, h); }
  }
  function petals(c, P, t, w, h) {
    var p = P.petals, cs = ['#FFD45E', '#FF7BB0', '#FF3E7F'];
    for (var i = 0; i < 22; i++) {
      var v = 22 + p[i * 4 + 1] * 26, s = 4 + p[i * 4 + 2] * 4;
      var y = ((p[i * 4 + 3] * h + t * v) % (h + s * 4)) - s * 2, x = p[i * 4] * w + Math.sin(t * 0.9 + i) * 24;
      oval(c, x - s, y - s * 0.55, s * 2, s * 1.1, col(cs[i % 3], 0.85), t * 60 * (i % 2 === 0 ? 1 : -1) + i * 40, x, y);
    }
  }
  function digitalRain(c, P, t, w, h) {
    var step = 18, cols = Math.min(40, Math.floor(w / step) + 1), trail = 14, co = P.columns, gl = P.glyphs;
    c.font = '13px monospace';
    for (var k0 = 0; k0 < cols; k0++) {
      var v = 40 + co[k0 * 3] * 70, span = h + trail * step, head = (co[k0 * 3 + 1] * span + t * v) % span, x = k0 * step + step * 0.2;
      for (var k = 0; k < trail; k++) {
        var y = head - k * step;
        if (y < -step || y > h + step) continue;
        var gi = (Math.floor(co[k0 * 3 + 2] * 997) + k * 7 + Math.floor(t * 3 + k0)) % gl.length;
        var a = k === 0 ? 0.55 : 0.22 * (1 - k / trail);
        c.fillStyle = k === 0 ? 'rgba(200,255,190,' + a.toFixed(3) + ')' : 'rgba(44,175,8,' + a.toFixed(3) + ')';
        c.fillText(gl.charAt(gi), x, y);
      }
    }
  }
  function lifestream(c, P, t, w, h) {
    for (var layer = 0; layer < 2; layer++) {
      var y0 = h * (0.62 + layer * 0.12);
      c.beginPath(); c.moveTo(0, y0);
      for (var x = 0; x <= w; x += w / 24) c.lineTo(x, y0 + Math.sin(x / w * 3 * Math.PI + t * (0.25 + layer * 0.12)) * h * 0.05);
      c.lineTo(w, h); c.lineTo(0, h); c.closePath();
      var g = c.createLinearGradient(0, y0 - h * 0.05, 0, h);
      g.addColorStop(0, col('#7CFFCB', 0.10 - layer * 0.03)); g.addColorStop(1, col('#0E8F8F', 0.02));
      c.fillStyle = g; c.fill();
    }
    var m = P.motes;
    for (var i = 0; i < 46; i++) {
      var v = 10 + m[i * 4 + 1] * 22, r = 1.2 + m[i * 4 + 2] * 2.6;
      var y = h - ((m[i * 4 + 3] * h + t * v) % (h * 0.8)), xx = m[i * 4] * w + Math.sin(t * 0.6 + i * 1.7) * 18;
      var a = 0.25 + 0.5 * wave(t, 1.1 + m[i * 4 + 2], m[i * 4]), hc = i % 4 === 0 ? '#9DFFEA' : '#7CFFCB';
      glowAt(c, xx, y, r * 4, hc, a);
      circle(c, xx, y, r * 0.6, col(hc, Math.min(1, a + 0.2)));
    }
  }
  function back(c, s, P, t, g, w, h) {
    switch (s.fx) {
      case 'synth': stars(c, P, t, w, g.horizon, 0.9); glow(c, s, g, t, 0.62, w); shooting(c, t, w, g.horizon, '#FF2BD6', '#00E5FF'); break;
      case 'clouds': case 'petals': clouds(c, P, t, w, g.horizon); break;
      case 'birds': stars(c, P, t, w, g.horizon * 0.55, 0.45); glow(c, s, g, t, 0.66, w); birds(c, P, t, w, g.horizon); break;
      case 'moon': stars(c, P, t, w, g.horizon, 1); glow(c, s, g, t, 0.62, w, '#BFE9F7'); break;
      case 'rain': stars(c, P, t, w, g.horizon * 0.6, 0.35); break;
      case 'stars': stars(c, P, t, w, g.horizon, 0.9); break;
      case 'matrix': stars(c, P, t, w, h, 0.5, '#8FFF7A'); digitalRain(c, P, t, w, h); shooting(c, t, w, h * 0.7, '#2CAF08', '#4DDF30'); break;
      case 'lifestream': lifestream(c, P, t, w, h); break;
    }
  }
  function hasFront(s) { return s.fx === 'moon' || s.fx === 'rain' || s.fx === 'petals'; }
  function front(c, s, P, t, g, w, h) {
    if (s.fx === 'moon') moonPath(c, t, w, h, g.horizon, g.h);
    else if (s.fx === 'rain') { rain(c, P, t, w, h); neon(c, t, w, h); }
    else if (s.fx === 'petals') petals(c, P, t, w, h);
  }
  function skyCss(s, g) {
    return 'linear-gradient(180deg,' + s.sky.join(',') + ') 0 0/100% ' + Math.max(1, g.horizon).toFixed(1) + 'px no-repeat,' + s.sky[s.sky.length - 1];
  }

  // ── картинки сцен ──
  var imgs = {};
  function scene(s, cb) {
    if (!s.scene) return null;
    var url = (opts.base != null ? opts.base : BASE) + s.scene.web, im = imgs[url];
    if (!im) {
      im = imgs[url] = new G.Image();
      im.decoding = 'async';
      im.cbs = [];
      im.onload = function () { im.ok = true; im.cbs.splice(0).forEach(function (f) { f(); }); };
      im.src = url;
    }
    if (!im.ok && cb) im.cbs.push(cb);
    return im.ok ? im : null;
  }
  function stillSys() { try { return G.matchMedia && G.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch (e) { return false; } }

  // ── фон ──
  var pages = [];
  /**
   * Фон темы в элементе [el] (по умолчанию — слой под всей страницей). o.skin — своя тема (превью), o.still — без движения.
   * Вернёт { el, set(skin), destroy() }.
   */
  function background(el, o) {
    o = o || {};
    var fixed = !!o.skin, page = !el;
    var root = doc.createElement('div');
    root.className = 'cvsk-bg' + (page ? ' cvsk-page' : '');
    root.setAttribute('aria-hidden', 'true');
    var cb = doc.createElement('canvas'), cs = doc.createElement('canvas'), cf = doc.createElement('canvas');
    cb.className = 'cvsk-back'; cs.className = 'cvsk-scene'; cf.className = 'cvsk-front';
    root.appendChild(cb); root.appendChild(cs); root.appendChild(cf);
    (el || doc.body || doc.documentElement).insertBefore(root, (el || doc.body || doc.documentElement).firstChild);
    if (page) doc.documentElement.classList.add('cvsk-on');
    var s = null, P = null, W = 0, H = 0, dpr = 1, g = null, img = null, start = 0, raf = 0, lastT = 0, dead = false;
    function size() {
      var r = page ? { width: G.innerWidth, height: G.innerHeight } : root.getBoundingClientRect();
      var w = Math.max(1, Math.round(r.width)), h = Math.max(1, Math.round(r.height)), d = Math.min(G.devicePixelRatio || 1, 2);
      if (w === W && h === H && d === dpr) return false;
      W = w; H = h; dpr = d;
      [cb, cs, cf].forEach(function (c) { c.width = Math.round(w * d); c.height = Math.round(h * d); });
      return true;
    }
    function ctx(c) { var x = c.getContext('2d'); x.setTransform(dpr, 0, 0, dpr, 0, 0); return x; }
    function drawStatic() {
      g = geom(s, img, W, H);
      root.style.background = skyCss(s, g);
      var x = ctx(cs);
      x.clearRect(0, 0, W, H);
      if (img && g.h > 0) {
        var srcW = Math.min(img.width, W / g.scale), srcX = (img.width - srcW) / 2;
        x.imageSmoothingQuality = 'high';
        x.drawImage(img, srcX, 0, srcW, img.height, 0, g.top, W, g.h);
      }
      cf.style.display = hasFront(s) ? '' : 'none';
    }
    function frame(t) {
      var b = ctx(cb); b.clearRect(0, 0, W, H); back(b, s, P, t, g, W, H);
      if (hasFront(s)) { var f = ctx(cf); f.clearRect(0, 0, W, H); front(f, s, P, t, g, W, H); }
    }
    function moving() { return !o.still && !stillSys() && s.fx !== 'none'; }
    function tick(now) {
      raf = 0;
      if (dead) return;
      if (doc.hidden) return;
      if (now - lastT >= 40) { lastT = now; frame((now - start) / 1000); }
      raf = G.requestAnimationFrame(tick);
    }
    function run() {
      if (raf) { G.cancelAnimationFrame(raf); raf = 0; }
      size(); drawStatic(); frame(0);
      if (moving()) raf = G.requestAnimationFrame(tick);
    }
    function set(sk) {
      sk = typeof sk === 'string' ? byId(sk) : sk;
      if (!sk || (s && s.id === sk.id)) return;
      s = sk; P = parts(s); start = G.performance ? G.performance.now() : Date.now(); lastT = 0;
      img = scene(s, function () { if (!dead && s === sk) { img = scene(s); run(); } });
      run();
    }
    function onResize() { if (s && size()) { drawStatic(); frame(lastT ? (lastT - start) / 1000 : 0); } }
    function onVis() { if (!doc.hidden && s && moving() && !raf) raf = G.requestAnimationFrame(tick); }
    G.addEventListener('resize', onResize);
    doc.addEventListener('visibilitychange', onVis);
    var ro = !page && G.ResizeObserver ? new G.ResizeObserver(onResize) : null;
    if (ro) ro.observe(root);
    var rec = {
      el: root, fixed: fixed, set: set,
      destroy: function () {
        dead = true;
        if (raf) G.cancelAnimationFrame(raf);
        G.removeEventListener('resize', onResize);
        doc.removeEventListener('visibilitychange', onVis);
        if (ro) ro.disconnect();
        root.remove();
        var i = pages.indexOf(rec);
        if (i >= 0) pages.splice(i, 1);
        if (page) doc.documentElement.classList.remove('cvsk-on');
      }
    };
    pages.push(rec);
    set(o.skin ? byId(o.skin) : current());
    return rec;
  }

  // ── лист «Оформление» ──
  var sheet = null;
  function closePicker() { if (sheet) { sheet.cards.forEach(function (c) { c.destroy(); }); sheet.el.remove(); doc.removeEventListener('keydown', sheet.esc, true); sheet = null; } }
  /** Лист выбора темы: группы «Vice» и «Классические», живые карточки (небо, сцена, частицы), ✓ у текущей. */
  function picker(o) {
    o = o || {};
    closePicker();
    if (host || (G.CvTheme && G.CvTheme.hosted())) return;
    var cur = current(), list = choices();
    var wrap = doc.createElement('div'), box = doc.createElement('div'), h = doc.createElement('div');
    wrap.className = 'cvsk-sheet-wrap'; box.className = 'cvsk-sheet';
    box.setAttribute('role', 'dialog'); box.setAttribute('aria-label', ru() ? 'Оформление' : 'Appearance');
    box.style.setProperty('--cvsk-sheet-bg', 'linear-gradient(180deg,' + cur.sky[0] + ',' + cur.sky[Math.floor(cur.sky.length / 2)] + ')');
    box.style.setProperty('--cvsk-edge', 'linear-gradient(90deg,' + cur.border.join(',') + ')');
    box.style.setProperty('--cvsk-sheet-fg', cur.dark ? '#fff' : cur.text);   // на светлом небе — цвет текста темы
    h.className = 'cvsk-sheet-h'; h.textContent = ru() ? 'Оформление' : 'Appearance';
    box.appendChild(doc.createElement('i')).className = 'cvsk-grip';
    box.appendChild(h);
    var cards = [];
    GROUPS.forEach(function (gr) {
      var items = list.filter(function (c) { return c.group === gr.id; });
      if (!items.length) return;
      var t = doc.createElement('div'), hint = doc.createElement('div'), grid = doc.createElement('div');
      t.className = 'cvsk-group'; t.textContent = (ru() ? gr.ru : gr.en).toUpperCase();
      hint.className = 'cvsk-hint'; hint.textContent = ru() ? gr.hint_ru : gr.hint_en;
      grid.className = 'cvsk-grid';
      box.appendChild(t); box.appendChild(hint); box.appendChild(grid);
      items.forEach(function (c) {
        var s = byId(c.id), b = doc.createElement('button'), lab = doc.createElement('span'), dotEl = doc.createElement('i'), name = doc.createElement('b');
        b.type = 'button'; b.className = 'cvsk-card' + (s.id === cur.id ? ' cvsk-on' : '');
        b.setAttribute('aria-pressed', String(s.id === cur.id)); b.setAttribute('aria-label', title(s));
        if (s.id === cur.id) b.style.setProperty('--cvsk-edge', 'linear-gradient(135deg,' + s.border.join(',') + ')');
        lab.className = 'cvsk-label'; dotEl.style.background = s.accent; name.textContent = title(s);
        lab.appendChild(dotEl); lab.appendChild(name);
        if (s.id === cur.id) { var ok = doc.createElement('em'); ok.textContent = '✓'; ok.style.color = s.accent2; lab.appendChild(ok); }
        b.appendChild(lab);
        grid.appendChild(b);
        cards.push(background(b, { skin: s.id, still: true }));
        b.addEventListener('click', function () { closePicker(); choose(s.id); if (o.onPick) o.onPick(s); });
      });
    });
    // в новогодней теме — «Снег и огоньки» (анимации праздника, cv-xmas.js); лист не закрывается
    var S = G.CvSeason;
    if (cur.xmas && S && S.setFx && !(S.hosted && S.hosted())) {
      var fx = doc.createElement('button');
      fx.type = 'button'; fx.className = 'cvsk-fx'; fx.setAttribute('role', 'switch');
      var fxUpd = function () {
        fx.textContent = '';
        var t = doc.createElement('span'); t.textContent = '❄ ' + S.fxTitle(); fx.appendChild(t);
        var m = doc.createElement('b'); m.textContent = S.fx() ? '✓' : ''; fx.appendChild(m);
        fx.setAttribute('aria-checked', String(!!S.fx()));
      };
      fx.addEventListener('click', function () { S.setFx(!S.fx()); fxUpd(); });
      fxUpd();
      box.appendChild(fx);
    }
    wrap.appendChild(box);
    wrap.addEventListener('click', function (e) { if (e.target === wrap) closePicker(); });
    doc.body.appendChild(wrap);
    var esc = function (e) { if (e.key === 'Escape') closePicker(); };
    doc.addEventListener('keydown', esc, true);
    sheet = { el: wrap, cards: cards, esc: esc };
    var on = box.querySelector('.cvsk-on');
    if (on) { on.focus(); if (on.scrollIntoView) on.scrollIntoView({ block: 'nearest' }); }
    return { close: closePicker };
  }

  // ── хост и модули ──
  function withSkin(url, id) {
    id = id || current().id;
    var h = url.indexOf('#'), hash = h < 0 ? '' : url.slice(h), base = h < 0 ? url : url.slice(0, h);
    base = base.replace(/([?&])cv_skin=[^&]*&?/, '$1').replace(/[?&]$/, '');
    return base + (base.indexOf('?') >= 0 ? '&' : '?') + 'cv_skin=' + encodeURIComponent(id) + hash;
  }
  if (G.addEventListener) G.addEventListener('message', function (e) {
    var d = e.data;
    if (!d || typeof d !== 'object' || d.cv !== 'skin') return;
    if (G.parent === G || e.source !== G.parent) return;    // только от страницы, в которой открыты
    if (byId(d.skin)) follow(d.skin);
  });
  function fromUrl() {
    try { var a = new G.URLSearchParams(G.location.search).get('cv_skin'); return byId(a) ? a : null; } catch (e) { return null; }
  }

  // ── начало ──
  function init(o) {
    opts = o || {};
    var id = null;
    try { id = G.localStorage.getItem(opts.key || 'cvpn_skin'); } catch (e) { /* */ }
    own = byId(id);
    apply();
    return current();
  }
  host = doc ? fromUrl() : null;
  if (doc && host) {
    var hs = byId(host);
    if (G.CvTheme && G.CvTheme.follow) G.CvTheme.follow(hs.base);
    if (G.CvSeason && G.CvSeason.follow) G.CvSeason.follow(hs.xmas ? 'xmas' : 'none');
  }
  if (doc) {
    // тема или праздник сменились не здесь (кнопка, хост, настройки программы) — пересчитать
    doc.addEventListener('cv-theme', function () { apply(); });
    if (G.CvSeason && G.CvSeason.onChange) G.CvSeason.onChange(function () { apply(); });
    apply();
  }

  G.CvSkins = {
    list: SKINS, groups: GROUPS, byId: byId, of: ofTheme, title: title,
    init: init, use: function (o) { cfg = o; apply(); }, current: current, choices: choices, choose: choose,
    follow: follow, hosted: function () { return !!host; }, background: background, picker: picker, closePicker: closePicker,
    withSkin: withSkin, onChange: function (f) { fns.push(f); return function () { var i = fns.indexOf(f); if (i >= 0) fns.splice(i, 1); }; },
    refresh: apply
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = G.CvSkins;
})();
