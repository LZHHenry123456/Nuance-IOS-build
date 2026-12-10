(function () {
  if (window.__nzBooted) return;   // 同一文档只运行一次
  window.__nzBooted = true;
  var cfg = window.__NZ__ || {};
  var dict = cfg.dict || {};
  var enableTranslate = !!cfg.translate;
  var capMode = cfg.captionMode || 0;   // 0 关 / 1 英文 / 2 中文 / 3 双语

  var lower = {};
  for (var k in dict) { lower[k.toLowerCase()] = dict[k]; }

  /* ---------- 原生桥：Android / iOS 各一套 ---------- */

  var pendingCb = {};
  var bridge = (function () {
    var a = window.NuanceBridge;
    if (a && a.onCaption) {
      return {
        caption: function (t) { try { a.onCaption(t); } catch (e) { } },
        openSettings: function () { try { a.openSettings(); } catch (e) { } },
        canTranslate: !!a.translate,
        translate: function (text, id) { try { a.translate(text, id); } catch (e) { pendingCb[id](''); } }
      };
    }
    var w = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.NuanceBridge;
    if (w) {
      return {
        caption: function (t) { try { w.postMessage({ type: 'caption', text: t }); } catch (e) { } },
        openSettings: function () { try { w.postMessage({ type: 'settings' }); } catch (e) { } },
        canTranslate: true,
        translate: function (text, id) { try { w.postMessage({ type: 'translate', id: id, text: text }); } catch (e) { pendingCb[id](''); } }
      };
    }
    return {
      caption: function () { },
      openSettings: function () { },
      canTranslate: false,
      translate: function (text, id) { if (pendingCb[id]) pendingCb[id](''); }
    };
  })();

  /** 原生翻译结果回填（Android 与 iOS 都调这个） */
  window.__nzTr = function (id, text) {
    var cb = pendingCb[id];
    if (cb) { delete pendingCb[id]; cb(text || ''); }
  };

  var MONTHS = {
    january: '1', february: '2', march: '3', april: '4', may: '5', june: '6',
    july: '7', august: '8', september: '9', october: '10', november: '11', december: '12'
  };

  /** November 9, 2026 → 2026 年 11 月 9 日（已经是中文就原样返回） */
  function zhDate(s) {
    var t = normalize(s);
    var m = t.match(/^([A-Za-z]+)\s+(\d{1,2}),\s*(\d{4})$/);
    if (m) {
      var mo = MONTHS[m[1].toLowerCase()];
      if (mo) return m[3] + ' 年 ' + mo + ' 月 ' + m[2] + ' 日';
    }
    return t;
  }

  // 带变量/数字的文案用规则匹配（名字、数量、时间、日期）
  var rules = [
    [/^(\d+)\s+conversations?\s*[·•|]\s*last\s+(\d+)\s+days?$/i, '$1 个对话 · 最近 $2 天'],
    [/^(\d+)\s+conversations?\s*[·•|]\s*last\s+(\d+)\s+day$/i, '$1 个对话 · 最近 $2 天'],
    [/^(\d+)\s+conversations?$/i, '$1 个对话'],
    [/^(\d+)\s+conversations?\s+in\s+the\s+last\s+(\d+)\s+days?$/i, '最近 $2 天共 $1 个对话'],
    [/^Yesterday\s+at\s+(.+)$/i, '昨天 $1'],
    [/^Today\s+at\s+(.+)$/i, '今天 $1'],
    [/^Yesterday$/i, '昨天'],
    [/^Welcome,\s*(.+)$/i, '欢迎，$1'],
    [/^Tap the button below to connect with\s+(.+?)\.?$/i, '点击下方按钮，与 $1 开始对话。'],
    [/^Talk to\s+(.+)$/i, '与 $1 对话'],
    [/^Talk with\s+(.+)$/i, '与 $1 对话'],
    [/^Keep talking with\s+(.+)$/i, '继续与 $1 对话'],
    [/^Pick a time to talk with\s+(.+)$/i, '选择与 $1 交谈的时间'],
    [/^See recent conversations\s*→?$/i, '查看最近的对话 →'],
    [/^See all\s+(\d+)\s+conversations?$/i, '查看全部 $1 个对话'],
    [/^(\d+)\s+days?\s+ago$/i, '$1 天前'],
    [/^(\d+)\s+hours?\s+ago$/i, '$1 小时前'],
    [/^(\d+)\s+minutes?\s+ago$/i, '$1 分钟前'],
    [/^(.+)\s+left$/i, '剩余 $1'],
    [/^Last\s+Updated\s+Date:\s*(.+)$/i, '最后更新：'],
    [/^Last\s+updated:\s*(.+)$/i, '最后更新：'],
    [/^Effective\s+date:\s*(.+)$/i, '生效日期：'],
    [/^Effective\s+Date:\s*(.+)$/i, '生效日期：'],
    [/^(January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2},\s*\d{4}$/i, null]
  ];

  function normalize(s) {
    return String(s == null ? '' : s).replace(/\s+/g, ' ').trim();
  }

  function translateText(t) {
    var n = normalize(t);
    if (!n) return null;
    var m = n.match(/^(.*?)([.!?…]+)?$/);
    var core = normalize(m[1]);
    var tail = m[2] || '';
    var v = dict[n] || dict[core] || lower[n.toLowerCase()] || lower[core.toLowerCase()];
    if (v) {
      if (tail === '!' || tail === '！') return v + '！';
      if (tail === '?' || tail === '？') return v + '？';
      if (tail === '…' || tail === '...') return v + '…';
      return v;
    }
    for (var i = 0; i < rules.length; i++) {
      if (rules[i][0].test(n)) {
        if (rules[i][1] === null) return zhDate(n);
        return n.replace(rules[i][0], rules[i][1]) + '';
      }
    }
    // 日期后缀型：Last Updated Date: November 9, 2026
    var dm = n.match(/^((?:Last\s+Updated\s+Date|Last\s+updated|Effective\s+date|Effective\s+Date)\s*[:：]\s*)(.+)$/);
    if (dm) {
      var prefix = /Effective/i.test(dm[1]) ? '生效日期：' : '最后更新：';
      return prefix + zhDate(dm[2]);
    }
    return null;
  }

  function walk(node) {
    if (!node) return;
    if (node.nodeType === 3) {
      var p = node.parentNode;
      if (!p) return;
      var ptag = (p.tagName || '').toLowerCase();
      if (ptag === 'script' || ptag === 'style' || ptag === 'textarea') return;
      if (p.getAttribute && p.getAttribute('data-nz-zh') === '1') return;
      var out = translateText(node.nodeValue);
      if (out) node.nodeValue = out;
      return;
    }
    if (node.nodeType !== 1) return;
    var tag = node.tagName.toLowerCase();
    if (tag === 'script' || tag === 'style') return;
    var attrs = ['placeholder', 'title', 'aria-label', 'alt'];
    for (var a = 0; a < attrs.length; a++) {
      var v = node.getAttribute && node.getAttribute(attrs[a]);
      if (v) {
        var tv = translateText(v);
        if (tv) node.setAttribute(attrs[a], tv);
      }
    }
    var kids = node.childNodes;
    for (var i = 0; i < kids.length; i++) walk(kids[i]);
  }

  /** 文案被拆成多个 span 时（如“8 conversations · last 30 days”），整块替换 */
  function compositePass() {
    if (!document.body) return;
    var els;
    try {
      els = document.body.querySelectorAll('span,p,h1,h2,h3,h4,div,li,button');
    } catch (e) { return; }
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      if (el.getAttribute('data-nz-done') === '1') continue;
      if (el.getAttribute('data-nz-zh') === '1') continue;
      if (!el.childElementCount || el.childElementCount > 4) continue;
      if (el.querySelector('input,textarea,svg,img,video,a')) continue;
      var tag = el.tagName.toLowerCase();
      if (tag === 'button' || tag === 'a') continue;
      var t = normalize(el.textContent);
      if (!t || t.length > 90) continue;
      var out = translateText(t);
      if (!out) continue;
      el.textContent = out;
      el.setAttribute('data-nz-done', '1');
    }
  }

  function runTranslate() {
    if (!enableTranslate || !document.body) return;
    walk(document.body);
    compositePass();
    if (document.title) {
      var tt = translateText(document.title);
      if (tt) document.title = tt;
    }
    var html = document.documentElement;
    if (html && html.getAttribute('lang') !== 'zh-CN') html.setAttribute('lang', 'zh-CN');
  }

  var pending = null;
  function scheduleTranslate() {
    if (!enableTranslate || pending) return;
    pending = setTimeout(function () { pending = null; runTranslate(); }, 160);
  }

  /* ---------- 设置入口：接管站点账号菜单里的 Settings ---------- */

  function hookSettingsMenu() {
    if (window.__nzMenuHooked) return;
    window.__nzMenuHooked = true;
    document.addEventListener('click', function (e) {
      var t = e.target;
      if (!t || !t.closest) return;
      var item = t.closest('#account-menu-settings,[id^="account-menu-settings"],[data-nz-settings]');
      if (!item) return;
      e.preventDefault();
      e.stopPropagation();
      bridge.openSettings();
    }, true);
  }

  /* ---------- 长文档（协议/帮助）按需翻译 ---------- */

  var LEGAL_RE = /^\/(terms|privacy|acceptable-use|legal|recording-consent|developer-terms|help)(\/|$)/i;
  var legalBtn = null;

  function isLegalPage() {
    return LEGAL_RE.test(location.pathname || '');
  }

  function collectBlocks() {
    var out = [];
    var nodes;
    try {
      nodes = document.querySelectorAll('main p, main li, main h1, main h2, main h3, article p, article li, article h1, article h2, article h3');
    } catch (e) { return out; }
    if (!nodes.length) {
      try { nodes = document.querySelectorAll('p,li,h1,h2,h3'); } catch (e) { return out; }
    }
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      if (el.getAttribute('data-nz-zh') === '1') continue;
      if (el.querySelector('p,li,h1,h2,h3,img,svg,button,input')) continue;
      var t = normalize(el.innerText || el.textContent || '');
      if (t.length < 12) continue;
      if (/[\u4e00-\u9fff]/.test(t)) continue;
      if (!/[A-Za-z]{3}/.test(t)) continue;
      if (t.length > 1200) t = t.slice(0, 1200);
      out.push({ el: el, text: t });
    }
    return out;
  }

  function translateLegalPage(btn) {
    var blocks = collectBlocks();
    if (!blocks.length) { setLegalBtn(btn, '已是中文'); return; }
    var total = blocks.length;
    var done = 0;
    var idx = 0;
    var running = 0;
    var failed = 0;

    setLegalBtn(btn, '翻译中 0/' + total);

    function pump() {
      while (running < 3 && idx < total) {
        var b = blocks[idx++];
        running++;
        (function (block) {
          var id = 'b' + (++seq);
          pendingCb[id] = function (zh) {
            running--;
            done++;
            if (zh && zh.length) {
              block.el.textContent = zh;
              block.el.setAttribute('data-nz-zh', '1');
            } else {
              failed++;
            }
            setLegalBtn(btn, '翻译中 ' + done + '/' + total);
            if (done >= total) {
              setLegalBtn(btn, failed ? '部分失败（' + failed + '）' : '已译为中文');
            } else {
              pump();
            }
          };
          bridge.translate(block.text, id);
        })(b);
      }
    }
    pump();
  }

  var seq = 0;

  function setLegalBtn(btn, label) {
    btn.textContent = label;
  }

  function mountLegalButton() {
    if (!isLegalPage()) {
      if (legalBtn && legalBtn.parentNode) legalBtn.parentNode.removeChild(legalBtn);
      return;
    }
    if (!enableTranslate) return;
    if (legalBtn && legalBtn.parentNode) return;
    var btn = document.createElement('div');
    btn.textContent = '译成中文';
    btn.style.cssText = [
      'position:fixed', 'left:12px', 'bottom:96px', 'z-index:2147483000',
      'font:12px/1.4 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif',
      'color:#fff', 'background:rgba(0,0,0,.45)', 'border:1px solid rgba(255,255,255,.25)',
      'border-radius:14px', 'padding:6px 10px', 'cursor:pointer',
      'max-width:150px', 'text-align:center', 'opacity:.85'
    ].join(';');
    btn.addEventListener('click', function (e) {
      e.preventDefault();
      e.stopPropagation();
      if (!bridge.canTranslate) { setLegalBtn(btn, '需在设置里配置翻译'); return; }
      translateLegalPage(btn);
    });
    document.body.appendChild(btn);
    legalBtn = btn;
  }

  /* ---------- 字幕：只在通话中出现 ---------- */

  var CAP_SEL = '[data-transcript],[class*="transcript" i],[class*="caption" i],[class*="subtitle" i]';

  function bridgeEmit(t) {
    try { bridge.caption(String(t || '').slice(0, 600)); } catch (e) { }
  }

  /** 判断当前是否处于通话界面：有转写容器，或有正在播放的视频 */
  function inCall() {
    try {
      if (document.querySelector(CAP_SEL)) return true;
      var vids = document.querySelectorAll('video');
      for (var i = 0; i < vids.length; i++) {
        var v = vids[i];
        if (!v.paused && v.readyState > 1) return true;
      }
    } catch (e) { }
    return false;
  }

  var lastSent = '';
  function collectCaption() {
    if (!capMode) return;
    if (!inCall()) {
      if (lastSent) { lastSent = ''; bridgeEmit(''); }
      return;
    }
    var best = '';
    try {
      var nodes = document.querySelectorAll(CAP_SEL);
      for (var i = 0; i < nodes.length; i++) {
        var t = normalize(nodes[i].innerText || '');
        if (t && t.length <= 600) best = t;
      }
    } catch (e) { }
    if (!best) best = window.__nzRecent || '';
    if (best && best !== lastSent) {
      lastSent = best;
      bridgeEmit(best);
    }
  }

  function scanFallback(muts) {
    for (var i = 0; i < muts.length; i++) {
      var m = muts[i];
      var nodes = m.type === 'characterData' ? [m.target] : (m.addedNodes || []);
      for (var j = 0; j < nodes.length; j++) {
        var n = nodes[j];
        var txt = normalize(n.textContent || '');
        if (txt.length < 8 || txt.length > 200) continue;
        if (txt.indexOf(' ') < 0) continue;
        var host = n.nodeType === 1 ? n : n.parentNode;
        var tag = host && host.tagName ? host.tagName.toLowerCase() : '';
        if (tag === 'button' || tag === 'a' || tag === 'input' || tag === 'textarea'
          || tag === 'nav' || tag === 'header' || tag === 'footer') continue;
        window.__nzRecent = txt;
      }
    }
  }

  var capTimer = null;
  var mo = new MutationObserver(function (muts) {
    if (enableTranslate) scheduleTranslate();
    mountLegalButton();
    if (!capMode) return;
    scanFallback(muts);
    if (capTimer) return;
    capTimer = setTimeout(function () { capTimer = null; collectCaption(); }, 400);
  });

  /* ---------- 头像/账户菜单：给原生常驻按钮用 ---------- */
  window.__nzOpenMenu = function () {
    var cands;
    try { cands = document.querySelectorAll('button,[role="button"],a,div[tabindex]'); } catch (e) { return false; }
    var i, el, sig, r;
    for (i = 0; i < cands.length; i++) {
      el = cands[i];
      sig = ((el.getAttribute && el.getAttribute('aria-label')) || '') + ' '
        + ((el.getAttribute && el.getAttribute('title')) || '') + ' '
        + (typeof el.className === 'string' ? el.className : '');
      if (!/account|user|profile|avatar|account-menu|user-menu/i.test(sig)) continue;
      r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) { el.click(); return true; }
    }
    for (i = 0; i < cands.length; i++) {
      el = cands[i];
      r = el.getBoundingClientRect();
      if (r.width < 20 || r.width > 64 || r.top > 160) continue;
      if (r.left < window.innerWidth * 0.6) continue;
      var txt = (el.innerText || '').trim();
      if (el.querySelector('img') || (txt.length <= 2 && /^[A-Za-z\u4e00-\u9fff]?$/.test(txt))) {
        el.click();
        return true;
      }
    }
    return false;
  };

  function start() {
    if (!document.body) { setTimeout(start, 200); return; }
    hookSettingsMenu();
    runTranslate();
    mountLegalButton();
    mo.observe(document.body, {
      subtree: true, childList: true, characterData: true,
      attributes: true, attributeFilter: ['placeholder', 'title', 'aria-label']
    });
    if (capMode) {
      setTimeout(collectCaption, 1200);
      setInterval(collectCaption, 1500);
    }
    // SPA 路由切换后重新挂载
    var lastPath = location.pathname;
    setInterval(function () {
      if (location.pathname !== lastPath) {
        lastPath = location.pathname;
        scheduleTranslate();
        mountLegalButton();
      }
    }, 800);
  }

  start();
})();