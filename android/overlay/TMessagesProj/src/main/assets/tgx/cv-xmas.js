/*!
 * Cloud VPN / Vice — праздник «Новый год и Рождество». Без зависимостей; рядом — cv-xmas.css и папка xmas-art/.
 * Подключать в <head> (после cv-theme.js, если он есть), до первой отрисовки.
 *
 * Праздник — это новогодние ТЕМЫ в общем списке тем (cv-theme.js): «Новогодняя ночь», «Новогодний день»,
 * «Vice: новогодняя ночь», «Vice: новогодний день». Внутри — прежний слой: базовая тема + праздник вкл (класс cv-xmas
 * на <html>). Дат нет: что человек выбрал, то и стоит, само не меняется; новый человек — праздник выкл.
 * Сохранённое раньше 'auto' читается как 'off'. Отдельно — анимации (снег, мигание гирлянды, салют): человек может
 * выключить; сами выключаются при prefers-reduced-motion, режиме экономии трафика, батарее ≤ 20 % без зарядки; на слабых
 * устройствах снега меньше и кадров реже; снег затихает, если человек ничего не делает 40 с, и пропадает, когда вкладка скрыта.
 *
 *   CvSeason.init({ key: 'cv_season' });               // выбор в localStorage ('on' | 'off'); классы на <html>: cv-xmas, cvx-still
 *   CvSeason.use({ get, set, getFx, setFx, getGreet, setGreet }); // программа хранит выбор сама (как CvTheme.use);
 *                                                     // getGreet/setGreet — отметка «поздравление показано сегодня»
 *   CvSeason.set('on' | 'off'); CvSeason.setFx(true | false);   // обычно не нужно: выбор делает список тем (CvTheme.choose)
 *   CvSeason.active();  CvSeason.mode();  CvSeason.fx();  CvSeason.onChange(fn)
 *   CvSeason.onIconChange(fn)  // значок программы по теме: fn({ line: 'cloud'|'vice', festive, key, theme, choice, hosted })
 *                              // сразу при подписке и потом при каждой смене набора; key: 'cloud'|'cloud-xmas'|'vice'|'vice-xmas'
 *   CvSeason.icon()            // тот же объект сейчас
 *   CvSeason.favicon({ cloud: 'i/cloud.ico', 'cloud-xmas': 'i/cloud-xmas.ico', vice: …, 'vice-xmas': … })  // или { icon, apple }
 *                              // favicon и apple-touch-icon страницы по теме (недостающий набор — ближайший имеющийся)
 *   CvSeason.row(el)           // «🎄 Новогодняя тема: Вкл · Выкл» + «Снег и огоньки» (для прежних экранов настроек)
 *   CvSeason.start({ garland: 'top' | false | element, snow: true, greet: true })  // эффекты (по умолчанию так)
 * Хост и модуль (как у тем): хост добавляет ?cv_season= в адрес (CvTheme.withTheme делает это сам) и шлёт
 *   { cv: 'season', season: 'xmas' | 'none' } — модуль следует хосту, не сохраняя. Из приложения:
 *   evaluateJavascript("window.CvSeason&&CvSeason.follow('xmas')").
 * Эффекты по отдельности: CvXmas.snow(on), CvXmas.garland(el), CvXmas.hat(el, o), CvXmas.fireworks(o),
 *   CvXmas.greet(text), CvXmas.countdown(el). Даты нужны только поздравлению (текст), салюту в полночь и отсчёту.
 */
(function () {
  'use strict';
  var G = typeof globalThis !== 'undefined' ? globalThis : window;
  if (G.CvSeason) return;
  var doc = G.document;
  var MODES = ['on', 'off'];

  function ru() { var l = (doc && doc.documentElement.lang) || (G.navigator && G.navigator.language) || 'ru'; return /^(ru|uk|be|kk)/i.test(l); }
  /** Выбор: 'on' | 'off'. Прежнее 'auto' (режим по датам, его больше нет) и всё непонятное — 'off'. */
  function norm(m) { return m === 'on' || m === true || m === 'xmas' ? 'on' : 'off'; }

  // ── состояние ──
  var cfg = null, opts = {}, own = 'off', fxOwn = true, host = null, fns = [], started = null;
  function store(k, v) { try { G.localStorage.setItem(k, v); } catch (e) { /* */ } }
  function load(k) { try { return G.localStorage.getItem(k); } catch (e) { return null; } }
  function mode() { return norm(cfg ? cfg.get() : own); }
  function active() {
    if (host != null) return host === 'xmas';
    return mode() === 'on';
  }
  function fx() { return cfg && cfg.getFx ? cfg.getFx() !== false : fxOwn; }

  // экономия: системная настройка, трафик, батарея
  var mqReduce = null, lowBattery = false, saveData = false;
  try { mqReduce = G.matchMedia && G.matchMedia('(prefers-reduced-motion: reduce)'); } catch (e) { /* */ }
  try { saveData = !!(G.navigator.connection && G.navigator.connection.saveData); } catch (e) { /* */ }
  function still() { return !fx() || (mqReduce && mqReduce.matches) || saveData || lowBattery; }
  function weak() {
    var n = G.navigator || {};
    return (n.deviceMemory && n.deviceMemory <= 2) || (n.hardwareConcurrency && n.hardwareConcurrency <= 2);
  }

  function apply() {
    if (!doc) return;
    var r = doc.documentElement, on = active();
    r.classList.toggle('cv-xmas', on);
    r.classList.toggle('cvx-still', on && still());
    if (on) r.setAttribute('data-season', 'xmas'); else r.removeAttribute('data-season');
    if (opts.background === false) r.classList.add('cvx-nobg');
    runFx();
  }
  function changed() {
    apply();
    var st = { active: active(), mode: mode(), fx: fx(), hosted: host != null };
    fns.forEach(function (f) { try { f(st); } catch (e) { /* */ } });
    rows.forEach(function (u) { u(); });
    try { doc.dispatchEvent(new G.CustomEvent('cv-season', { detail: st })); } catch (e) { /* */ }
    if (G.CvTheme && G.CvTheme.changed) { try { G.CvTheme.changed(); } catch (e) { /* */ } }   // модулям и кнопке темы
    iconLater();
  }
  /** Выбор человека: 'on' | 'off' (true | false; прежнее 'auto' — 'off'). В модуле праздник задаёт хост.
   *  Из списка тем выбирают CvTheme.choose(id) — он сам ставит и тему, и праздник. */
  function set(m) {
    if (host != null) return;
    m = norm(m);
    if (m === mode()) return;
    if (cfg) cfg.set(m); else { own = m; store(opts.key || 'cv_season', m); }
    changed();
  }
  function setFx(on) {
    if (cfg && cfg.setFx) cfg.setFx(!!on); else { fxOwn = !!on; store((opts.key || 'cv_season') + '_fx', on ? '1' : '0'); }
    changed();
  }
  /** Модуль: праздник как у хоста ('xmas' | 'none'); null — снова свой. */
  function follow(v) {
    var t = v === 'xmas' || v === true ? 'xmas' : (v === 'none' || v === false ? 'none' : null);
    if (t === host) return;
    host = t;
    changed();
  }
  /** Значение для модулей: 'xmas' | 'none'. */
  function hostValue() { return active() ? 'xmas' : 'none'; }
  function withSeason(url) {
    var h = url.indexOf('#'), hash = h < 0 ? '' : url.slice(h), base = h < 0 ? url : url.slice(0, h);
    base = base.replace(/([?&])cv_season=[^&]*&?/, '$1').replace(/[?&]$/, '');
    return base + (base.indexOf('?') >= 0 ? '&' : '?') + 'cv_season=' + hostValue() + hash;
  }
  if (G.addEventListener) G.addEventListener('message', function (e) {
    var d = e.data;
    if (!d || typeof d !== 'object' || d.cv !== 'season') return;
    if (G.parent === G || e.source !== G.parent) return;   // только от страницы, в которой открыты
    follow(d.season);
  });
  function fromUrl() {
    try { var a = new G.URLSearchParams(G.location.search).get('cv_season'); return a === 'xmas' || a === 'none' ? a : null; } catch (e) { return null; }
  }

  function init(o) {
    opts = o || {};
    var m = load(opts.key || 'cv_season');
    own = m == null ? norm(opts.def) : norm(m);      // новый человек — выкл (opts.def: 'on' — только для превью)
    var f = load((opts.key || 'cv_season') + '_fx');
    fxOwn = f == null ? true : f === '1';
    apply();
    return active();
  }

  // ── строка для настроек и меню темы ──
  var rows = [];
  function names() { var R = ru(); return { on: R ? 'Вкл' : 'On', off: R ? 'Выкл' : 'Off' }; }
  function label() { return names()[mode()]; }
  function title() { return ru() ? 'Новогодняя тема' : 'New Year theme'; }
  function fxTitle() { return ru() ? 'Снег и огоньки' : 'Snow and lights'; }
  /** Сегменты «Вкл · Выкл» (новогодний вариант нынешней темы) + переключатель анимаций. Возвращает { el, destroy }.
   *  Для прежних экранов настроек; новые показывают новогодние темы в своём списке тем (CvTheme.choices()). */
  function row(el) {
    css();
    var box = doc.createElement('div'), h = doc.createElement('span'), seg = doc.createElement('div'), fxb = doc.createElement('label'), cb = doc.createElement('input');
    box.className = 'cvs-row';
    h.className = 'cvs-title';
    seg.className = 'cvs-seg';
    seg.setAttribute('role', 'radiogroup');
    var btns = MODES.map(function (m) {
      var b = doc.createElement('button');
      b.type = 'button';
      b.setAttribute('role', 'radio');
      b.addEventListener('click', function () { set(m); });
      seg.appendChild(b);
      return b;
    });
    cb.type = 'checkbox';
    cb.addEventListener('change', function () { setFx(cb.checked); });
    fxb.className = 'cvs-fx';
    fxb.appendChild(cb);
    var ft = doc.createElement('span');
    fxb.appendChild(ft);
    box.appendChild(h); box.appendChild(seg); box.appendChild(fxb);
    function upd() {
      var R = ru(), n = names();
      h.textContent = '🎄 ' + title();
      btns.forEach(function (b, i) { b.textContent = n[MODES[i]]; b.setAttribute('aria-checked', String(MODES[i] === mode())); b.disabled = host != null; });
      cb.checked = fx();
      ft.textContent = fxTitle();
      fxb.style.display = active() ? '' : 'none';
      box.title = host != null ? (R ? 'Задаёт программа, в которой открыто' : 'Set by the host app') : label();
    }
    rows.push(upd);
    upd();
    el.appendChild(box);
    return { el: box, destroy: function () { var i = rows.indexOf(upd); if (i >= 0) rows.splice(i, 1); box.remove(); } };
  }
  var CSS = '.cvs-row{display:flex;flex-wrap:wrap;align-items:center;gap:8px 12px}.cvs-title{font-weight:800}' +
    '.cvs-seg{display:inline-flex;border-radius:999px;padding:2px;background:rgba(127,140,170,.18)}' +
    '.cvs-seg button{border:0;background:none;color:inherit;font:inherit;font-weight:700;padding:6px 12px;border-radius:999px;cursor:pointer}' +
    '.cvs-seg button[aria-checked="true"]{background:var(--cvx-red,#D02840);color:#fff}.cvs-seg button:disabled{opacity:.6;cursor:default}' +
    '.cvs-fx{display:inline-flex;align-items:center;gap:6px;font-weight:600;cursor:pointer}';
  function css() {
    if (!doc || doc.getElementById('cvs-css')) return;
    var s = doc.createElement('style'); s.id = 'cvs-css'; s.textContent = CSS;
    (doc.head || doc.documentElement).appendChild(s);
  }

  // ══════════════ эффекты ══════════════
  var X = {};
  var snowState = null, garlandEl = null, midnightTimer = 0;

  function runFx() {
    if (!started) return;
    var on = active();
    X.snow(on && started.snow !== false);
    if (on && started.garland !== false) X.garland(started.garland === 'top' || started.garland == null || started.garland === true ? null : started.garland, started);
    else if (garlandEl) { garlandEl.remove(); garlandEl = null; }
    clearTimeout(midnightTimer);
    if (on && started.midnight !== false) scheduleMidnight();
    if (on && started.greet !== false) greetOnce();
  }
  function start(o) {
    started = o || {};
    if (!doc.body) { doc.addEventListener('DOMContentLoaded', function () { runFx(); }, { once: true }); return; }
    runFx();
  }
  function stop() { started = null; X.snow(false); if (garlandEl) { garlandEl.remove(); garlandEl = null; } clearTimeout(midnightTimer); }

  /** Гирлянда: el = null — вверху экрана; элемент — свисает из-под его нижнего края (шапка, панель). */
  X.garland = function (el, o) {
    o = o || {};
    if (garlandEl && garlandEl.__host === (el || null)) return garlandEl;
    if (garlandEl) garlandEl.remove();
    var g = doc.createElement('div');
    g.className = 'cvx-garland' + (el ? ' cvx-garland--in' : '') + (o.compact ? ' cvx-garland--compact' : '');
    g.setAttribute('aria-hidden', 'true');
    g.innerHTML = '<i class="cvx-g0"></i><i class="cvx-g1"></i><i class="cvx-g2"></i>';
    g.__host = el || null;
    if (el) {
      if (G.getComputedStyle(el).position === 'static') el.style.position = 'relative';
      el.appendChild(g);
    } else doc.body.appendChild(g);
    garlandEl = g;
    return g;
  };

  // снег: один canvas, спрайты снежинок нарисованы заранее; 30 кадров (на слабых 20), пауза в фоне и при бездействии
  X.snow = function (on) {
    if (!doc || !doc.body) return;
    if (!on || still()) { if (snowState) snowState.stop(); return; }
    if (snowState) { snowState.wake(); return; }
    snowState = makeSnow();
  };
  function makeSnow() {
    var cv = doc.createElement('canvas'), ctx = cv.getContext('2d');
    if (!ctx) return null;
    cv.className = 'cvx-snow';
    cv.setAttribute('aria-hidden', 'true');
    doc.body.appendChild(cv);
    var dpr = Math.min(2, G.devicePixelRatio || 1), W = 0, H = 0, flakes = [], raf = 0, last = 0, lastAct = Date.now(), quiet = false;
    var low = weak(), FPS = low ? 20 : 30, IDLE = 40000;
    var sprites = [];
    function sprite(r, star) {
      var s = doc.createElement('canvas'), d = Math.ceil(r * 2 + 4) * dpr;
      s.width = s.height = d;
      var c = s.getContext('2d'), m = d / 2;
      c.scale(dpr, dpr);
      var mm = m / dpr;
      if (star) {
        c.strokeStyle = 'rgba(255,255,255,.95)'; c.lineWidth = Math.max(0.8, r * 0.22); c.lineCap = 'round';
        for (var i = 0; i < 6; i++) {
          var a = i * Math.PI / 3;
          c.beginPath(); c.moveTo(mm, mm); c.lineTo(mm + Math.cos(a) * r, mm + Math.sin(a) * r); c.stroke();
        }
      } else {
        var gr = c.createRadialGradient(mm, mm, 0, mm, mm, r);
        gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.6, 'rgba(255,255,255,.85)'); gr.addColorStop(1, 'rgba(255,255,255,0)');
        c.fillStyle = gr; c.beginPath(); c.arc(mm, mm, r, 0, Math.PI * 2); c.fill();
      }
      return { img: s, r: r + 2 };
    }
    [1.4, 2.2, 3.2].forEach(function (r) { sprites.push(sprite(r, false)); });
    sprites.push(sprite(4.5, true), sprite(6, true));
    function size() {
      W = G.innerWidth; H = G.innerHeight;
      cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr);
      var want = Math.max(16, Math.min(low ? 40 : 90, Math.round(W * H / (low ? 26000 : 15000))));
      while (flakes.length < want) flakes.push(flake(true));
      flakes.length = want;
    }
    function flake(any) {
      var k = Math.random(), sp = k < 0.82 ? sprites[(Math.random() * 3) | 0] : sprites[3 + ((Math.random() * 2) | 0)];
      return { x: Math.random() * W, y: any ? Math.random() * H : -10, s: sp, v: 18 + sp.r * 7 + Math.random() * 14,
        sw: 8 + Math.random() * 22, ph: Math.random() * 6.28, w: 0.4 + Math.random() * 0.9, a: 0.55 + Math.random() * 0.45, rot: Math.random() * 6.28 };
    }
    function frame(t) {
      raf = 0;
      if (doc.hidden) return;
      if (!quiet && Date.now() - lastAct > IDLE) { quiet = true; cv.classList.add('cvx-quiet'); setTimeout(function () { if (quiet) ctx.clearRect(0, 0, cv.width, cv.height); }, 1300); return; }
      if (t - last < 1000 / FPS - 2) { raf = G.requestAnimationFrame(frame); return; }
      var dt = Math.min(0.1, last ? (t - last) / 1000 : 0.033);
      last = t;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, W, H);
      for (var i = 0; i < flakes.length; i++) {
        var f = flakes[i];
        f.y += f.v * dt;
        f.ph += f.w * dt;
        var x = f.x + Math.sin(f.ph) * f.sw;
        if (f.y > H + 10) { flakes[i] = flake(false); continue; }
        ctx.globalAlpha = f.a;
        ctx.drawImage(f.s.img, x - f.s.r, f.y - f.s.r, f.s.r * 2, f.s.r * 2);
      }
      ctx.globalAlpha = 1;
      raf = G.requestAnimationFrame(frame);
    }
    function go() { if (!raf && !doc.hidden && !quiet) { last = 0; raf = G.requestAnimationFrame(frame); } }
    function act() { lastAct = Date.now(); if (quiet) { quiet = false; cv.classList.remove('cvx-quiet'); go(); } }
    var evs = ['pointerdown', 'keydown', 'wheel', 'touchstart', 'scroll'];
    evs.forEach(function (n) { G.addEventListener(n, act, { passive: true, capture: true }); });
    function vis() { if (!doc.hidden) go(); }
    doc.addEventListener('visibilitychange', vis);
    G.addEventListener('resize', size);
    size();
    go();
    return {
      wake: function () { act(); go(); },
      stop: function () {
        if (raf) G.cancelAnimationFrame(raf);
        evs.forEach(function (n) { G.removeEventListener(n, act, { capture: true }); });
        doc.removeEventListener('visibilitychange', vis);
        G.removeEventListener('resize', size);
        cv.remove();
        snowState = null;
      }
    };
  }

  /** Салют на несколько секунд (успешная оплата, полночь). { duration: 3500, bursts: 7 } */
  X.fireworks = function (o) {
    o = o || {};
    if (!doc || !doc.body || still()) return Promise.resolve();
    var cv = doc.createElement('canvas'), ctx = cv.getContext('2d'), dpr = Math.min(2, G.devicePixelRatio || 1);
    var W = G.innerWidth, H = G.innerHeight;
    cv.className = 'cvx-fw'; cv.width = W * dpr; cv.height = H * dpr;
    doc.body.appendChild(cv);
    var cs = getComputedStyle(doc.documentElement), cols = [];
    for (var i = 1; i <= 5; i++) cols.push((cs.getPropertyValue('--cvx-bulb' + i) || '').trim() || ['#FF4D63', '#FFD25A', '#5BE39A', '#62B9FF', '#FFF1CF'][i - 1]);
    var parts = [], dur = o.duration || 3600, n = o.bursts || (weak() ? 4 : 7), t0 = 0, fired = 0;
    function burst() {
      var x = W * (0.15 + Math.random() * 0.7), y = H * (0.12 + Math.random() * 0.35), c = cols[(Math.random() * 5) | 0], k = weak() ? 26 : 44;
      for (var j = 0; j < k; j++) {
        var a = j / k * 6.283, s = 120 + Math.random() * 140;
        parts.push({ x: x, y: y, vx: Math.cos(a) * s, vy: Math.sin(a) * s, life: 1, c: c });
      }
    }
    return new Promise(function (done) {
      var last = 0;
      function fr(t) {
        if (!t0) t0 = t;
        var el = t - t0, dt = last ? Math.min(0.05, (t - last) / 1000) : 0.016;
        last = t;
        while (fired < n && el > fired * (dur * 0.6 / n)) { burst(); fired++; }
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, W, H);
        for (var i = parts.length - 1; i >= 0; i--) {
          var p = parts[i];
          p.vy += 160 * dt; p.vx *= 0.985; p.vy *= 0.985;
          p.x += p.vx * dt; p.y += p.vy * dt; p.life -= dt * 0.75;
          if (p.life <= 0) { parts.splice(i, 1); continue; }
          ctx.globalAlpha = Math.min(1, p.life * 1.4);
          ctx.fillStyle = p.c;
          ctx.beginPath(); ctx.arc(p.x, p.y, 2.2, 0, 6.283); ctx.fill();
        }
        if (el < dur || parts.length) G.requestAnimationFrame(fr);
        else { cv.remove(); done(); }
      }
      G.requestAnimationFrame(fr);
    });
  };

  var toastEl = null;
  /** Короткое поздравление внизу экрана. */
  X.greet = function (text, ms) {
    if (!doc || !doc.body) return;
    if (!toastEl) { toastEl = doc.createElement('div'); toastEl.className = 'cvx-toast'; toastEl.setAttribute('role', 'status'); }
    toastEl.textContent = text;
    doc.body.appendChild(toastEl);
    G.requestAnimationFrame(function () { toastEl.classList.add('cvx-in'); });
    clearTimeout(toastEl.__t);
    toastEl.__t = setTimeout(function () { toastEl.classList.remove('cvx-in'); setTimeout(function () { if (toastEl) toastEl.remove(); }, 400); }, ms || 4200);
  };
  function greetingText(d) {
    d = d || new Date();
    var m = d.getMonth() + 1, day = d.getDate(), R = ru();
    if (m === 1 && day <= 2) return R ? 'С Новым годом! Пусть всё задуманное сбудется ✨' : 'Happy New Year! ✨';
    if (m === 1 && day >= 6 && day <= 8) return R ? 'С Рождеством! Тепла и уюта вашему дому 🎄' : 'Merry Christmas! 🎄';
    if (m === 12 && day >= 24 && day <= 26) return R ? 'С Рождеством! 🎄' : 'Merry Christmas! 🎄';
    if (m === 12 && day === 31) return R ? 'Сегодня Новый год! Хорошего праздника 🎆' : 'New Year’s Eve! 🎆';
    return R ? 'Праздничная тема включена: снег, огни и подарки 🎁' : 'Holiday theme is on: snow, lights and gifts 🎁';
  }
  /** Поздравление — раз в день и только в главном окне (не в модулях). */
  function greetOnce() {
    if (host != null) return;
    var k = 'cv_season_greet', today = new Date().toDateString();
    var was = cfg && cfg.getGreet ? cfg.getGreet() : load(k);    // программа может хранить отметку сама (localStorage
    if (was === today) return;                                   // на 127.0.0.1 со случайным портом не живёт между запусками)
    if (cfg && cfg.setGreet) cfg.setGreet(today); else store(k, today);
    setTimeout(function () { if (active()) X.greet(greetingText()); }, 1800);
  }
  /** В полночь 1 января — салют и поздравление (если программа открыта). */
  function scheduleMidnight() {
    var now = new Date(), ny = new Date(now.getFullYear() + (now.getMonth() === 11 ? 1 : 0), 0, 1, 0, 0, 0), ms = ny - now;
    if (now.getMonth() !== 11 || ms > 864e5 || ms < 0) return;
    midnightTimer = setTimeout(function () {
      X.fireworks({ duration: 6000, bursts: 12 });
      X.greet(greetingText(new Date(ny.getTime() + 1000)), 8000);
    }, ms);
  }
  /** Отсчёт до Нового года в элементе (обновляется раз в секунду, только пока виден). */
  X.countdown = function (el) {
    el.classList.add('cvx-count');
    var t = 0;
    function upd() {
      if (!el.isConnected) { clearInterval(t); return; }
      var now = new Date(), ny = new Date(now.getFullYear() + 1, 0, 1), ms = ny - now, R = ru();
      if (now.getMonth() === 0 && now.getDate() <= 15) { el.innerHTML = R ? 'С Новым годом! <b>' + now.getFullYear() + '</b>' : 'Happy <b>' + now.getFullYear() + '</b>!'; return; }
      var d = Math.floor(ms / 864e5), h = Math.floor(ms / 36e5) % 24, m = Math.floor(ms / 6e4) % 60, s = Math.floor(ms / 1e3) % 60;
      function p(v) { return (v < 10 ? '0' : '') + v; }
      el.innerHTML = (R ? 'До Нового года ' : 'New Year in ') + '<b>' + (d ? d + (R ? ' д ' : 'd ') : '') + p(h) + ':' + p(m) + ':' + p(s) + '</b>';
    }
    upd();
    t = setInterval(upd, 1000);
    return function () { clearInterval(t); };
  };
  /** Шапка Санты (или рожки: { antlers: true }) на логотипе или аватаре. Видна только в праздник. */
  X.hat = function (el, o) {
    o = o || {};
    el.classList.add('cvx-hat-host');
    var h = doc.createElement('span');
    h.className = 'cvx-hat' + (o.antlers ? ' cvx-hat--antlers' : '');
    h.setAttribute('aria-hidden', 'true');
    if (o.size) h.style.setProperty('--cvx-hat-size', o.size);
    if (o.x) h.style.setProperty('--cvx-hat-x', o.x);
    if (o.y) h.style.setProperty('--cvx-hat-y', o.y);
    if (o.rot != null) h.style.setProperty('--cvx-hat-rot', o.rot + 'deg');
    el.appendChild(h);
    return h;
  };

  // реакция на систему: «меньше движения», батарея
  if (mqReduce && mqReduce.addEventListener) mqReduce.addEventListener('change', function () { changed(); });
  try {
    if (G.navigator && G.navigator.getBattery) G.navigator.getBattery().then(function (b) {
      function upd() { var was = lowBattery; lowBattery = b.level <= 0.2 && !b.charging; if (was !== lowBattery) changed(); }
      b.addEventListener('levelchange', upd); b.addEventListener('chargingchange', upd); upd();
    }).catch(function () { /* */ });
  } catch (e) { /* */ }

  // ══════════════ значок программы по теме ══════════════
  // Набор значков = линия темы (vice-night / vice-day — 'vice', остальные — 'cloud') × праздник. Программа вешает
  // на onIconChange смену значка: окно Windows (WM_SETICON), дополнение (chrome.action.setIcon), страница (favicon).
  var iconFns = [], iconQueued = false, iconWatch = false;
  function themeNow() {
    var T = G.CvTheme;
    if (T && T.get) { try { return String(T.get() || 'dark'); } catch (e) { /* */ } }
    if (!doc) return 'dark';
    var r = doc.documentElement, th = r.getAttribute('data-theme');
    if (th) return th;
    if (r.classList.contains('vice')) return r.classList.contains('vice-day') ? 'vice-day' : 'vice-night';
    return r.classList.contains('light') ? 'light' : 'dark';
  }
  /** Набор значков сейчас: { line, festive, key, theme, choice, hosted }. */
  function icon() {
    var t = themeNow(), line = /^vice/.test(t) ? 'vice' : 'cloud', on = active(), ch = null;
    try { ch = G.CvTheme && G.CvTheme.choice ? G.CvTheme.choice() : null; } catch (e) { /* */ }
    return { line: line, festive: on, key: line + (on ? '-xmas' : ''), theme: t, choice: ch, hosted: host != null };
  }
  function iconCheck() {
    iconQueued = false;
    if (!iconFns.length) return;
    var s = icon();
    iconFns.slice().forEach(function (l) { if (l.last !== s.key) { l.last = s.key; try { l.fn(s); } catch (e) { /* */ } } });
  }
  // смены темы и праздника в одном действии (CvTheme.choose) — одним вызовом, после них
  function iconLater() {
    if (iconQueued || !iconFns.length) return;
    iconQueued = true;
    if (G.Promise) G.Promise.resolve().then(iconCheck); else setTimeout(iconCheck, 0);
  }
  /** Подписка на набор значков: fn сразу и при каждой смене набора; возвращает отписку. */
  function onIconChange(fn) {
    var l = { fn: fn, last: null };
    iconFns.push(l);
    if (doc && !iconWatch) {
      iconWatch = true;
      doc.addEventListener('cv-theme', iconLater);           // CvTheme.set / changed
      try {                                                 // программа меняет классы темы сама
        new G.MutationObserver(iconLater).observe(doc.documentElement, { attributes: true, attributeFilter: ['class', 'data-theme'] });
      } catch (e) { /* */ }
    }
    var s = icon();
    l.last = s.key;
    try { fn(s); } catch (e) { /* */ }
    return function () { var i = iconFns.indexOf(l); if (i >= 0) iconFns.splice(i, 1); };
  }
  /** Из карты наборов — нужный, а если его нет — ближайший: та же линия без праздника, другая линия, любой. */
  function pickIcon(map, s) {
    var other = s.line === 'vice' ? 'cloud' : 'vice', keys = [s.key, s.line, other + (s.festive ? '-xmas' : ''), other, 'cloud'];
    for (var i = 0; i < keys.length; i++) if (map[keys[i]]) return map[keys[i]];
    for (var k in map) if (map[k]) return map[k];
    return null;
  }
  /** favicon и apple-touch-icon по теме. map: { cloud, 'cloud-xmas', vice, 'vice-xmas' } → адрес или { icon, apple }. */
  function favicon(map) {
    function put(sel, rel, href) {
      var list = doc.querySelectorAll(sel);
      if (!list.length) { var n = doc.createElement('link'); n.rel = rel; (doc.head || doc.documentElement).appendChild(n); list = [n]; }
      for (var i = 0; i < list.length; i++) {
        if (list[i].getAttribute('href') === href) continue;
        list[i].removeAttribute('type');                    // .ico вместо .png и наоборот
        list[i].setAttribute('href', href);
      }
    }
    return onIconChange(function (s) {
      var v = pickIcon(map, s);
      if (!v || !doc) return;
      var ic = typeof v === 'string' ? v : v.icon, ap = typeof v === 'string' ? null : v.apple;
      if (ic) put('link[rel~="icon"]', 'icon', ic);
      if (ap) put('link[rel="apple-touch-icon"]', 'apple-touch-icon', ap);
    });
  }

  host = doc ? fromUrl() : null;
  if (doc && G.parent !== G) { try { G.parent.postMessage({ cv: 'theme-hello' }, '*'); } catch (e) { /* */ } }

  G.CvSeason = {
    init: init, use: function (o) { cfg = o; changed(); }, set: set, setFx: setFx, mode: mode, fx: fx, still: still,
    active: active, follow: follow, hosted: function () { return host != null; },
    hostValue: hostValue, withSeason: withSeason, onChange: function (f) { fns.push(f); return function () { var i = fns.indexOf(f); if (i >= 0) fns.splice(i, 1); }; },
    onIconChange: onIconChange, icon: icon, pickIcon: pickIcon, favicon: favicon,
    row: row, label: label, title: title, fxTitle: fxTitle, start: start, stop: stop, apply: apply, greeting: greetingText,
    /** Устарело: праздник больше не включается по датам — всегда false (оставлено, чтобы старые вызовы не падали). */
    inSeason: function () { return false; }
  };
  G.CvXmas = X;
  if (doc) init({});   // выбор человека с прошлого раза; программа может вызвать init со своим ключом
  if (typeof module !== 'undefined' && module.exports) module.exports = G.CvSeason;
})();
