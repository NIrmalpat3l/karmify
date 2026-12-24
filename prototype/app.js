// Karmify prototype: vanilla JS, no build step.
(function () {
  'use strict';

  var PPL = {
    me: { n: 'You', i: 'Y', c: '#F2F1EA' },
    rahul: { n: 'Rahul', i: 'R', c: '#8EC5FF', vpa: 'rahul.k@okicici' },
    amit: { n: 'Amit', i: 'A', c: '#FFB86B', vpa: 'amit99@ybl' },
    priya: { n: 'Priya', i: 'P', c: '#C9A7FF', vpa: 'priya.s@okaxis' },
    karan: { n: 'Karan', i: 'K', c: '#6BE3C1', vpa: 'karan@paytm' }
  };
  var APPS = [['gpay', 'GPay', 'G'], ['phonepe', 'PhonePe', 'Pe'], ['smoney', 'super.money', 's.m'], ['payzapp', 'PayZapp', 'PZ']];
  var SOURCES = [
    { title: 'Bank SMS', items: [['hdfc', 'HDFC Bank ••4421', 'Debits and credits'], ['sbi', 'SBI ••0937', 'Debits and credits']] },
    { title: 'App notifications', items: [['gpay', 'GPay', 'Fills in the payee name'], ['phonepe', 'PhonePe', 'Fills in the payee name'], ['smoney', 'super.money', 'Fills in the payee name'], ['payzapp', 'PayZapp', 'Fills in the payee name']] },
    { title: 'Email', items: [['email', 'Monthly statements', 'Backfill missed payments']] }
  ];

  function initial() {
    return {
      tab: 'home', sheet: null, mode: 'pay', amount: '900', note: '', app: 'gpay',
      pendingDone: false, reminded: {}, toast: '',
      bal: { rahul: 1240, amit: 860, karan: 550, priya: -310 },
      src: { hdfc: true, sbi: true, gpay: true, phonepe: true, smoney: false, payzapp: true, email: false },
      txns: [
        { title: 'Maggi run · canteen', sub: 'You, Rahul, Karan · PhonePe · 2h', amt: 180, mine: 60, mark: 'PP', kind: 'out' },
        { title: 'D-Mart groceries', sub: 'You, Rahul:400, Amit:300 · GPay · Tue', amt: 1120, mine: 420, mark: 'GP', kind: 'out' },
        { title: 'Amit paid you back', sub: 'Matched by UPI ID · SBI ••0937', amt: 500, mine: 0, mark: 'IN', kind: 'in' },
        { title: 'Auto to station', sub: 'Priya paid · your share', amt: 310, mine: 310, mark: 'PR', kind: 'owe' },
        { title: 'Pizza, Friday night', sub: 'You, Rahul, Amit, Karan · PayZapp', amt: 1600, mine: 400, mark: 'PZ', kind: 'out' }
      ],
      last: null
    };
  }
  var S = initial();

  // ---------- helpers ----------
  function inr(n) { return '₹' + Math.round(Math.abs(n)).toLocaleString('en-IN'); }
  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function who(k) {
    if (PPL[k]) return PPL[k];
    var n = k.charAt(0).toUpperCase() + k.slice(1);
    return { n: n, i: n.charAt(0), c: '#E8E6DC', vpa: 'add UPI ID' };
  }

  // "dinner at shop ### me rahul amit:200"
  function parse(note, amt) {
    var at = note.indexOf('###');
    var desc = (at < 0 ? note : note.slice(0, at)).trim() || 'Untitled payment';
    if (at < 0) return { desc: desc, shares: [{ k: 'me', v: amt }], personal: true };
    var toks = note.slice(at + 3).trim().toLowerCase().split(/\s+/).filter(Boolean);
    var out = [], fixed = 0, free = 0, seen = {};
    toks.forEach(function (t) {
      var p = t.split(':'), k = p[0].replace(/[^a-z0-9_.-]/g, ''), v = parseFloat(p[1]);
      if (!k || seen[k]) return; seen[k] = 1;
      if (!isNaN(v)) { fixed += v; out.push({ k: k, v: v }); } else { free++; out.push({ k: k, v: null }); }
    });
    var rest = Math.max(0, amt - fixed), each = free ? rest / free : 0;
    out.forEach(function (o) { if (o.v === null) o.v = each; });
    if (!free && rest > 0 && !seen.me) out.unshift({ k: 'me', v: rest });
    if (!out.length) return { desc: desc, shares: [{ k: 'me', v: amt }], personal: true };
    return { desc: desc, shares: out, personal: false };
  }

  var I = {
    bell: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M6 8a6 6 0 1 1 12 0c0 7 3 8 3 8H3s3-1 3-8"/><path d="M10 20a2 2 0 0 0 4 0"/></svg>',
    msg: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#FF8A6B" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 5h16v11H8l-4 4z"/></svg>',
    home: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 11 12 4l8 7v9h-5v-6H9v6H4z"/></svg>',
    list: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h10"/></svg>',
    users: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.5 3.3-5.5 6.5-5.5s5.7 2 6.5 5.5"/><path d="M16 4.8a3.5 3.5 0 0 1 0 6.4M18 14.8c1.8.8 3 2.6 3.5 5.2"/></svg>',
    plug: '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 3v5M15 3v5M6 8h12v3a6 6 0 0 1-12 0zM12 17v4"/></svg>',
    scan: '<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3M4 12h16"/></svg>',
    x: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>',
    arrow: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12h14m-5-5 5 5-5 5"/></svg>',
    dl: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 4v11m0 0-4-4m4 4 4-4M5 20h14"/></svg>'
  };

  // ---------- views ----------
  function txRow(t) {
    var tint = t.kind === 'out' ? '#D4FF3A' : t.kind === 'owe' ? '#FF8A6B' : '#8EC5FF';
    var sign = t.kind === 'in' ? '+' : '−';
    var col = t.kind === 'owe' ? '#FF8A6B' : t.kind === 'in' ? '#8EC5FF' : '#F2F1EA';
    var back = t.kind === 'out' && t.amt - t.mine > 0 ? '+' + inr(t.amt - t.mine) + ' back' : '';
    return '<div class="tx"><div class="mk" style="color:' + tint + '">' + esc(t.mark) + '</div>' +
      '<div style="flex:1;min-width:0"><div class="t">' + esc(t.title) + '</div><div class="s">' + esc(t.sub) + '</div></div>' +
      '<div class="r"><div class="a" style="color:' + col + '">' + sign + inr(t.amt) + '</div><div class="b">' + back + '</div></div></div>';
  }

  function totals() {
    var owed = 0, owe = 0;
    Object.keys(S.bal).forEach(function (k) { var v = S.bal[k]; if (v > 0) owed += v; else owe -= v; });
    return { owed: owed, owe: owe };
  }

  function vHome() {
    var t = totals();
    var pos = Object.keys(S.bal).filter(function (k) { return S.bal[k] > 0; });
    var shades = ['#0F100D', '#3D4A10', '#6B7F1E', '#9DB82B'];
    var bar = pos.map(function (k, i) { return '<i style="flex:' + S.bal[k] + ';background:' + shades[i % 4] + '" title="' + who(k).n + '"></i>'; }).join('');
    var legend = pos.map(function (k, i) { return '<span class="row" style="gap:6px"><i style="width:8px;height:8px;border-radius:2px;background:' + shades[i % 4] + '"></i>' + who(k).n + '</span>'; }).join('');
    var pending = S.pendingDone ? '' :
      '<div class="card rise row" style="animation-delay:.12s;padding:16px;gap:14px">' +
      '<div style="width:44px;height:44px;flex:none;border-radius:14px;background:#2A2016;display:grid;place-items:center">' + I.msg + '</div>' +
      '<div style="flex:1;min-width:0"><div class="row small" style="gap:6px;color:#FF8A6B;font-weight:600"><span class="blink" style="width:6px;height:6px;border-radius:3px;background:#FF8A6B"></span>Untagged · from bank SMS</div>' +
      '<div style="font-weight:600;margin-top:3px">₹450 to zomato@hdfcbank</div><div class="small muted mono" style="margin-top:2px">HDFC ••4421 · 9:42 PM</div></div>' +
      '<button class="pill-btn light press" data-act="openTag">Tag it</button></div>';
    return '<div class="page">' +
      '<div class="between rise"><div><div class="small muted" style="font-size:13px">Every rupee finds its way back</div><div class="brand-sm">karmify<span>.</span></div></div>' +
      '<button class="icon-btn" aria-label="Notifications" data-act="notif">' + I.bell + '<span style="position:absolute;top:11px;right:12px;width:8px;height:8px;border-radius:4px;background:#FF8A6B"></span></button></div>' +
      '<div class="hero rise" style="animation-delay:.06s"><div class="between"><span style="font-size:14px;font-weight:600">Hostel owes you</span><span class="tag">' + pos.length + ' people</span></div>' +
      '<div class="big pop">' + inr(t.owed) + '</div><div class="bar">' + bar + '</div>' +
      '<div class="row small" style="gap:12px;font-weight:500;flex-wrap:wrap">' + legend + '</div>' +
      '<div class="between" style="font-size:13px;font-weight:500;border-top:1px solid rgba(15,16,13,.15);padding-top:12px"><span>You owe ' + inr(t.owe) + '</span><span class="mono" style="font-weight:600">net +' + inr(t.owed - t.owe) + '</span></div></div>' +
      pending +
      '<div class="between rise" style="animation-delay:.18s;margin-top:4px"><h2 class="sub">Recent</h2><button class="muted" style="font-size:13px;min-height:44px" data-act="tab" data-v="activity">See all</button></div>' +
      '<div class="rise" style="animation-delay:.22s;margin-top:-10px">' + S.txns.slice(0, 4).map(txRow).join('') + '</div></div>';
  }

  function vActivity() {
    var spent = 0, mine = 0;
    S.txns.forEach(function (t) { if (t.kind === 'out') { spent += t.amt; mine += t.mine; } else if (t.kind === 'owe') mine += t.mine; });
    function stat(l, v, c) { return '<div class="card" style="border-radius:18px;padding:14px 12px"><div class="small muted">' + l + '</div><div class="mono" style="font-weight:600;font-size:16px;margin-top:6px;color:' + (c || 'inherit') + '">' + v + '</div></div>'; }
    return '<div class="page"><h1 class="title rise">December</h1>' +
      '<div class="rise" style="animation-delay:.06s;display:grid;grid-template-columns:repeat(3,1fr);gap:8px">' +
      stat('Paid out', inr(spent)) + stat('Your share', inr(mine)) + stat('Fronted', inr(Math.max(0, spent - mine)), '#D4FF3A') + '</div>' +
      '<p class="rise muted" style="animation-delay:.1s;margin:0;font-size:13px;line-height:1.5">Every payment is stored once. The part you paid for others becomes what they owe you, so nothing is entered twice.</p>' +
      '<div class="rise" style="animation-delay:.14s">' + S.txns.map(txRow).join('') + '</div></div>';
  }

  function vPeople() {
    var cards = Object.keys(S.bal).map(function (k, i) {
      var v = S.bal[k], p = who(k);
      var label = v > 0 ? 'owes you' : v < 0 ? 'you owe' : 'all square';
      var col = v > 0 ? '#D4FF3A' : v < 0 ? '#FF8A6B' : '#9C9A8F';
      var left = v < 0 ? 'Pay via UPI' : S.reminded[k] ? 'Reminder sent' : 'Remind';
      var btns = v === 0 ? '' : '<div style="display:grid;grid-template-columns:1fr 1fr;gap:8px">' +
        '<button class="pill-btn ghost press" data-act="remind" data-v="' + k + '">' + left + '</button>' +
        '<button class="pill-btn light press" data-act="settle" data-v="' + k + '">Mark settled</button></div>';
      return '<div class="card rise" style="animation-delay:' + (0.04 + i * 0.05) + 's;padding:16px;display:flex;flex-direction:column;gap:14px">' +
        '<div class="row"><div class="av" style="width:44px;height:44px;font-size:18px;background:' + p.c + '">' + esc(p.i) + '</div>' +
        '<div style="flex:1;min-width:0"><div style="font-weight:600">' + esc(p.n) + '</div><div class="small muted mono" style="margin-top:2px">' + esc(p.vpa) + '</div></div>' +
        '<div style="text-align:right"><div class="small muted">' + label + '</div><div class="mono" style="font-weight:600;font-size:17px;color:' + col + '">' + (v === 0 ? '₹0' : inr(v)) + '</div></div></div>' + btns + '</div>';
    }).join('');
    return '<div class="page" style="gap:12px"><h1 class="title rise" style="margin-bottom:6px">Hostel mates</h1>' + cards + '</div>';
  }

  function vSources() {
    var groups = SOURCES.map(function (g, gi) {
      var rows = g.items.map(function (it, ii) {
        var on = !!S.src[it[0]];
        return '<div class="row" style="min-height:60px;border-bottom:1px solid ' + (ii === g.items.length - 1 ? 'transparent' : '#24251F') + '">' +
          '<div style="flex:1"><div style="font-weight:600">' + it[1] + '</div><div class="small muted" style="margin-top:2px">' + (on ? it[2] : 'Off') + '</div></div>' +
          '<button class="tg" aria-label="' + it[1] + '" aria-pressed="' + on + '" data-act="src" data-v="' + it[0] + '"><span></span></button></div>';
      }).join('');
      return '<div class="rise" style="animation-delay:' + (0.06 + gi * 0.06) + 's"><div class="label" style="margin:0 0 8px 4px">' + g.title + '</div>' +
        '<div class="card" style="padding:4px 16px">' + rows + '</div></div>';
    }).join('');
    return '<div class="page" style="gap:16px"><div class="rise"><h1 class="title">Sources</h1><p class="muted" style="margin:6px 0 0;font-size:13px;line-height:1.5">Where Karmify picks up payments. Everything stays on this phone.</p></div>' +
      groups + '<button class="cta ghost press rise" style="animation-delay:.2s;height:52px;font-size:15px;font-weight:600" data-act="export">' + I.dl + 'Export month as CSV</button></div>';
  }

  function vNav() {
    function tb(id, label, icon) { return '<button class="tb" data-act="tab" data-v="' + id + '"' + (S.tab === id ? ' aria-current="page"' : '') + '>' + icon + label + '</button>'; }
    return '<nav class="tabs" aria-label="Main">' + tb('home', 'Home', I.home) + tb('activity', 'Activity', I.list) +
      '<div><button class="fab press" aria-label="Scan and pay" data-act="openPay">' + I.scan + '</button></div>' +
      tb('people', 'People', I.users) + tb('sources', 'Sources', I.plug) + '</nav>';
  }

  function appName() { return APPS.filter(function (a) { return a[0] === S.app; })[0][1]; }

  function vPreview() {
    var amt = parseFloat(S.amount) || 0, p = parse(S.note, amt);
    var back = p.shares.reduce(function (a, x) { return a + (x.k === 'me' ? 0 : x.v); }, 0);
    var chips = p.shares.map(function (x) { var w = who(x.k); return '<span class="chip pop-always"><span class="av" style="background:' + w.c + '">' + esc(w.i) + '</span>' + esc(w.n) + ' <span class="mono muted">' + inr(x.v) + '</span></span>'; }).join('');
    return '<div class="between" style="gap:8px"><span style="font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">' + esc(p.desc) + '</span>' +
      '<span class="small muted" style="white-space:nowrap">' + (p.personal ? 'Just you' : 'Split ' + p.shares.length + ' ways') + '</span></div>' +
      '<div style="display:flex;flex-wrap:wrap;gap:6px">' + chips + '</div>' +
      '<div class="between" style="border-top:1px dashed #3A3B35;padding-top:10px;font-size:13px"><span class="muted">Comes back to you</span><span class="mono" style="font-weight:600;color:#D4FF3A">' + inr(back) + '</span></div>';
  }
  function ctaText() { var amt = parseFloat(S.amount) || 0; return (S.mode === 'pay' ? 'Pay ' + inr(amt) + ' with ' + appName() : 'Save split') + I.arrow; }

  function vSheet(enter) {
    var pay = S.mode === 'pay';
    var apps = pay ? '<div class="apps" role="group" aria-label="Pay with">' + APPS.map(function (a) {
      return '<button class="app press" aria-pressed="' + (S.app === a[0]) + '" data-act="app" data-v="' + a[0] + '"><small>' + a[2] + '</small>' + a[1] + '</button>';
    }).join('') + '</div>' : '';
    return '<div class="sheet' + (enter ? ' in' : '') + '" role="dialog" aria-label="' + (pay ? 'Scan and pay' : 'Tag a payment') + '">' +
      '<div class="between"><button class="icon-btn" aria-label="Close" data-act="close">' + I.x + '</button>' +
      '<span style="font-family:var(--display);font-weight:700;font-size:17px">' + (pay ? 'Scan &amp; pay' : 'Tag a payment') + '</span><span style="width:44px"></span></div>' +
      '<div class="card row" style="border-radius:20px;padding:12px 14px"><div class="av" style="width:40px;height:40px;border-radius:12px;background:#F2F1EA">' + (pay ? 'S' : 'Z') + '</div>' +
      '<div style="flex:1"><div style="font-weight:600">' + (pay ? 'Sharma Dhaba' : 'Zomato') + '</div><div class="small muted mono">' + (pay ? 'sharmadhaba@okaxis' : 'zomato@hdfcbank') + '</div></div>' +
      '<span class="small muted">' + (pay ? 'from QR' : 'HDFC SMS') + '</span></div>' +
      '<label class="amt"><span>₹</span><input id="amount" aria-label="Amount" inputmode="decimal" value="' + esc(S.amount) + '"' + (pay ? '' : ' readonly') + '></label>' +
      '<div style="display:flex;flex-direction:column;gap:8px"><label class="label" for="note">What &amp; who</label>' +
      '<input id="note" class="note" autocomplete="off" spellcheck="false" placeholder="biryani night ### me karan priya" value="' + esc(S.note) + '">' +
      '<div class="small muted">After <span class="mono" style="color:#F2F1EA">###</span> list names. Use <span class="mono" style="color:#F2F1EA">name:120</span> for an exact amount.</div></div>' +
      '<div id="preview" class="card" style="border-radius:20px;padding:14px;display:flex;flex-direction:column;gap:12px">' + vPreview() + '</div>' +
      apps + '<div style="flex:1"></div><button id="cta" class="cta press" data-act="confirm">' + ctaText() + '</button></div>';
  }

  function vDone() {
    var L = S.last;
    var rows = L.rows.map(function (r, i) {
      return '<div class="card rise row" style="animation-delay:' + (0.35 + i * 0.08) + 's;border-radius:18px;padding:12px 14px;text-align:left">' +
        '<span class="av" style="width:32px;height:32px;font-size:13px;font-family:inherit;font-weight:700;background:' + r.c + '">' + esc(r.i) + '</span>' +
        '<span style="flex:1">' + esc(r.n) + ' now owes you</span><span class="mono" style="font-weight:600;color:#D4FF3A">+' + inr(r.v) + '</span></div>';
    }).join('');
    return '<div class="done anim" role="dialog" aria-label="Payment complete">' +
      '<div class="check pop"><svg width="44" height="44" viewBox="0 0 24 24" fill="none" stroke="#0F100D" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path class="draw" d="M5 12.5l4.5 4.5L19 7.5"/></svg></div>' +
      '<div class="rise muted" style="animation-delay:.2s;margin-top:28px;font-size:14px">' + esc(L.label) + '</div>' +
      '<div class="rise" style="animation-delay:.25s;font-family:var(--display);font-size:52px;font-weight:800;letter-spacing:-.04em;line-height:1.1">' + inr(L.amt) + '</div>' +
      '<div class="rise" style="animation-delay:.3s;font-weight:600;margin-top:4px">' + esc(L.desc) + '</div>' +
      '<div style="width:100%;margin-top:28px;display:flex;flex-direction:column;gap:8px">' + rows + '</div>' +
      '<div class="rise small muted mono" style="animation-delay:.6s;margin-top:18px;line-height:1.6;white-space:pre-line">' + esc(L.match) + '</div>' +
      '<div style="flex:1"></div><button class="cta ghost press" data-act="close">Done</button></div>';
  }

  // ---------- render ----------
  var app = document.getElementById('app');
  var scrollTop = 0;
  function render(opts) {
    opts = opts || {};
    var sc = app.querySelector('.scroll');
    if (sc && !opts.anim) scrollTop = sc.scrollTop;
    var body = S.tab === 'home' ? vHome() : S.tab === 'activity' ? vActivity() : S.tab === 'people' ? vPeople() : vSources();
    var html = '<div class="scroll' + (opts.anim ? ' anim' : '') + '">' + body + '</div>' + vNav();
    if (S.sheet === 'pay') html += vSheet(opts.enter);
    if (S.sheet === 'done') html += vDone();
    if (S.toast) html += '<div class="toast" role="status">' + esc(S.toast) + '</div>';
    app.innerHTML = html;
    var nsc = app.querySelector('.scroll');
    if (nsc) nsc.scrollTop = opts.anim ? 0 : scrollTop;
  }

  var toastTimer;
  function toast(msg) {
    S.toast = msg; render();
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { S.toast = ''; render(); }, 2200);
  }

  function confirmPay() {
    var amt = parseFloat(S.amount) || 0;
    if (!amt) { toast('Enter an amount first'); return; }
    var p = parse(S.note, amt), rows = [];
    p.shares.forEach(function (x) {
      if (x.k === 'me') return;
      if (!PPL[x.k]) PPL[x.k] = who(x.k);
      if (S.bal[x.k] === undefined) S.bal[x.k] = 0;
      S.bal[x.k] += Math.round(x.v);
      var w = who(x.k); rows.push({ n: w.n, i: w.i, c: w.c, v: x.v });
    });
    var mine = p.shares.reduce(function (a, x) { return a + (x.k === 'me' ? x.v : 0); }, 0);
    var pay = S.mode === 'pay', via = pay ? appName() : 'HDFC SMS';
    S.txns.unshift({ title: p.desc, sub: p.shares.map(function (x) { return who(x.k).n; }).join(', ') + ' · ' + via + ' · now', amt: amt, mine: mine, mark: pay ? 'NEW' : 'ZO', kind: 'out' });
    if (!pay) S.pendingDone = true;
    S.last = {
      rows: rows, amt: amt, desc: p.desc, label: pay ? 'Paid with ' + via : 'Split saved',
      match: pay ? 'Matched HDFC SMS ••4421\nUPI ref 4359 1180 2276' : 'Linked to HDFC SMS · 9:42 PM'
    };
    S.sheet = 'done'; S.tab = 'home';
    render();
  }

  app.addEventListener('click', function (e) {
    var b = e.target.closest('[data-act]'); if (!b) return;
    var act = b.getAttribute('data-act'), v = b.getAttribute('data-v');
    switch (act) {
      case 'tab': if (S.tab !== v) { S.tab = v; render({ anim: true }); } break;
      case 'openPay': S.sheet = 'pay'; S.mode = 'pay'; S.amount = '900'; S.note = 'dinner at shop ### me rahul amit'; render({ enter: true });
        setTimeout(function () { var n = document.getElementById('note'); if (n) { n.focus(); n.setSelectionRange(n.value.length, n.value.length); } }, 450); break;
      case 'openTag': S.sheet = 'pay'; S.mode = 'tag'; S.amount = '450'; S.note = 'biryani night ### me karan priya'; render({ enter: true }); break;
      case 'close': S.sheet = null; render({ anim: S.tab === 'home' }); break;
      case 'app': S.app = v; app.querySelectorAll('.app').forEach(function (x) { x.setAttribute('aria-pressed', x.getAttribute('data-v') === v); }); document.getElementById('cta').innerHTML = ctaText(); break;
      case 'confirm': confirmPay(); break;
      case 'src': S.src[v] = !S.src[v]; b.setAttribute('aria-pressed', S.src[v]); b.parentNode.querySelector('.small').textContent = S.src[v] ? SOURCES.reduce(function (a, g) { g.items.forEach(function (it) { if (it[0] === v) a = it[2]; }); return a; }, '') : 'Off'; break;
      case 'remind':
        if (S.bal[v] < 0) { toast('Opening UPI to pay ' + who(v).n + ' ' + inr(S.bal[v])); break; }
        S.reminded[v] = true; toast('Reminder sent to ' + who(v).n + ' for ' + inr(S.bal[v])); break;
      case 'settle':
        var was = S.bal[v]; S.bal[v] = 0;
        S.txns.unshift({ title: 'Settled with ' + who(v).n, sub: 'Marked by you · just now', amt: Math.abs(was), mine: 0, mark: 'OK', kind: 'in' });
        toast(who(v).n + ' is all square'); break;
      case 'export': toast('December exported · 6 rows'); break;
      case 'notif': toast('1 untagged payment waiting'); break;
    }
  });

  app.addEventListener('input', function (e) {
    if (e.target.id === 'note') S.note = e.target.value;
    else if (e.target.id === 'amount') { var c = e.target.value.replace(/[^0-9.]/g, ''); if (c !== e.target.value) e.target.value = c; S.amount = c; }
    else return;
    document.getElementById('preview').innerHTML = vPreview();
    document.getElementById('cta').innerHTML = ctaText();
  });
  app.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && (e.target.id === 'note' || e.target.id === 'amount')) confirmPay();
    if (e.key === 'Escape' && S.sheet) { S.sheet = null; render(); }
  });

  document.getElementById('reset').addEventListener('click', function () {
    Object.keys(PPL).forEach(function (k) { if (['me', 'rahul', 'amit', 'priya', 'karan'].indexOf(k) < 0) delete PPL[k]; });
    S = initial(); render({ anim: true });
  });

  // fit the phone to the window
  var wrap = document.getElementById('wrap');
  function fit() {
    var s = Math.min(1, (window.innerHeight - 32) / 860, (window.innerWidth - 16) / 406);
    wrap.style.transform = 'scale(' + s + ')';
    wrap.style.margin = (-(860 * (1 - s)) / 2) + 'px ' + (-(406 * (1 - s)) / 2) + 'px';
  }
  window.addEventListener('resize', fit); fit();

  render({ anim: true });
})();
