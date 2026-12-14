/* Twelve Days: the packing plan page.
 *
 * A static page with no data of its own. Everything it shows comes from two APIs on the same
 * IRIS server, called with the SCO login typed into the sign-in form:
 *   /api/twelvedays/v1   the plan, day sheets, lots, humidity and the printable PDF (this project)
 *   /api/SC/...          SCO's own KPI and Issue APIs
 * The file is plain ASCII; other characters are written as \u escapes.
 */
(function () {
  "use strict";

  var TD = "/api/twelvedays/v1";
  var SCO_BI = "/api/SC/scbi/v1";
  var SCO_DATA = "/api/SC/scdata/v1";
  var KPIS = ["ChristmasOrdersOnShelf", "OrdersLateForChristmas", "OrdersPastDue", "SupplierOnTimeDelivery",
              "ExpiringInventoryShare", "ZoneHumidityPeak", "ZoneHoursAtRisk"];
  var OUTCOMES = {
    OnShelf: "On the shelf in time",
    ShipEarly: "In time if packed early",
    Misses: "Misses Christmas",
    AfterChristmas: "Not wanted by Christmas"
  };
  var SECTIONS = [
    ["scoreboard", "Scoreboard: Christmas orders on the shelf"],
    ["decisions", "Today's decisions"],
    ["humidity", "Damp zones: lots to move or pack first"],
    ["days", "Day sheets: receive, pick, pack"]
  ];
  var VIEWS = ["plan", "decisions", "suppliers", "lots", "humidity", "math", "print"];
  var NDASH = "\u2013", TIMES = "\u00d7", MIDDOT = "\u00b7";

  var state = { auth: sessionStorage.getItem("td-auth"), plan: null, loaded: {}, orderFilter: "Christmas", orderLimit: 25, day: null };
  var $ = function (id) { return document.getElementById(id); };

  // ---------------------------------------------------------------- helpers
  function esc(v) {
    return String(v == null ? "" : v).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }
  function num(v, digits) {
    if (v == null || v === "") return NDASH;
    return Number(v).toLocaleString("en-US", { maximumFractionDigits: digits || 0, minimumFractionDigits: digits || 0 });
  }
  function usd(v) { return v == null ? NDASH : "$" + num(v, 0); }
  // A share as a percentage: whole when it is whole, else to one decimal (89.5%).
  function pctText(v) {
    if (v == null) return NDASH;
    var r = Math.round(Number(v) * 10) / 10;
    return num(r, r % 1 ? 1 : 0) + "%";
  }
  function parseDay(s) { var p = String(s).slice(0, 10).split("-"); return new Date(+p[0], +p[1] - 1, +p[2]); }
  function dayName(s, withWeekday) {
    if (!s) return NDASH;
    var d = parseDay(s), o = withWeekday === false ? { day: "numeric", month: "short" } : { weekday: "short", day: "numeric", month: "short" };
    // Dates within about six months of the data's day read without a year; others (old lots, long expiries) need it.
    if (Math.abs(d - parseDay(state.asOf || "2026-12-11")) > 180 * 864e5) o.year = "numeric";
    return d.toLocaleDateString("en-GB", o);
  }
  function shortId(uid) { return String(uid).slice(0, 8); }
  function table(head, rows, opts) {
    opts = opts || {};
    var h = "<div class='table-wrap'><table><thead><tr>" + head.map(function (c) {
      return "<th" + (c.num ? " class='num'" : "") + ">" + esc(c.label || c) + "</th>";
    }).join("") + "</tr></thead><tbody>";
    if (!rows.length) h += "<tr><td colspan='" + head.length + "' class='muted'>" + esc(opts.empty || "Nothing here.") + "</td></tr>";
    rows.forEach(function (r) {
      h += "<tr>" + r.map(function (cell, i) {
        return "<td" + (head[i].num ? " class='num'" : "") + ">" + cell + "</td>";
      }).join("") + "</tr>";
    });
    return h + "</tbody></table></div>";
  }
  function flash(text, bad) {
    var f = $("flash");
    f.textContent = text;
    f.className = "flash" + (bad ? " bad" : "");
    f.hidden = !text;
    if (text && !bad) setTimeout(function () { if (f.textContent === text) f.hidden = true; }, 6000);
  }

  // ---------------------------------------------------------------- API
  function api(path, opts) {
    opts = opts || {};
    var headers = { Authorization: "Basic " + state.auth };
    if (opts.body) headers["Content-Type"] = "application/json";
    return fetch(path, { method: opts.method || "GET", headers: headers, body: opts.body ? JSON.stringify(opts.body) : undefined })
      .then(function (r) {
        if (r.status === 401) { signOut("Your login was not accepted. Sign in again."); throw new Error("not signed in"); }
        if (opts.blob && r.ok) return r.blob();
        return r.text().then(function (t) {
          var body;
          try { body = t ? JSON.parse(t) : {}; } catch (e) { body = { error: r.status + " " + r.statusText }; }
          if (!r.ok && !opts.allowError) throw new Error(body.error || body.summary || (r.status + " " + r.statusText));
          if (opts.allowError) return { status: r.status, body: body };
          return body;
        });
      });
  }
  function failed(where) {
    return function (e) {
      if (e.message === "not signed in") return;
      where.innerHTML = "<p class='error'>Could not load this: " + esc(e.message) + "</p>";
    };
  }

  // ---------------------------------------------------------------- sign in
  function signOut(message) {
    sessionStorage.removeItem("td-auth");
    state.auth = null; state.plan = null; state.loaded = {};
    $("app").hidden = true;
    $("signin").hidden = false;
    $("signin-error").textContent = message || "";
  }
  $("signin-form").addEventListener("submit", function (ev) {
    ev.preventDefault();
    var f = ev.target;
    state.auth = btoa(f.user.value + ":" + f.password.value);
    $("signin-error").textContent = "";
    fetch(TD + "/plan", { headers: { Authorization: "Basic " + state.auth } }).then(function (r) {
      if (!r.ok) throw new Error(r.status === 401 ? "User or password not accepted." : "The server answered " + r.status + ".");
      sessionStorage.setItem("td-auth", state.auth);
      f.password.value = "";
      start();
    }).catch(function (e) { state.auth = null; $("signin-error").textContent = e.message; });
  });
  $("signout").addEventListener("click", function () { signOut(""); });

  // ---------------------------------------------------------------- routing
  function route() {
    var name = (location.hash || "#plan").slice(1);
    if (VIEWS.indexOf(name) < 0) name = "plan";
    VIEWS.forEach(function (v) { $("view-" + v).hidden = v !== name; });
    document.querySelectorAll(".tabs a").forEach(function (a) {
      if (a.getAttribute("href") === "#" + name) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    load(name);
    if (name === "print" && state.printFrom) $("print-form").from.value = state.printFrom;
  }
  window.addEventListener("hashchange", route);

  function load(name) {
    if (state.loaded[name]) return;
    state.loaded[name] = true;
    ({ plan: loadPlanView, decisions: loadDecisions, suppliers: loadSuppliers, lots: loadLots,
       humidity: loadHumidity, math: loadMath, print: loadPrint })[name]();
  }
  function plan() {
    if (!state.plan) state.plan = api(TD + "/plan");
    return state.plan;
  }

  function start() {
    $("signin").hidden = true;
    $("app").hidden = false;
    plan().then(function (p) {
      state.asOf = p.asOf;
      $("asof").textContent = "Data as of " + dayName(p.asOf) + " " + MIDDOT + " Christmas Eve " + dayName(p.christmasEve, false);
    }).catch(function () {});
    route();
  }

  // ---------------------------------------------------------------- KPIs
  // SCO rounds a percentage KPI's value; the status is judged on the exact share when SCO gives
  // the numerator and denominator, so 89.5% is not called "On target" against a 90% threshold.
  function kpiExact(v) {
    var d = v.details;
    return d && Number(d.baseValue) > 0 ? 100 * Number(d.rawValue) / Number(d.baseValue) : v.value;
  }
  function kpiStatus(def, value) {
    var watch = Number(def.watchingThreshold), warn = Number(def.warningThreshold);
    if (value == null || watch === warn) return { cls: "none", text: "No threshold" };
    var higherIsBetter = watch > warn;
    var ok = higherIsBetter ? value >= watch : value < watch;
    var watching = higherIsBetter ? value >= warn : value < warn;
    return ok ? { cls: "ok", text: "On target" } : watching ? { cls: "watch", text: "Watch" } : { cls: "warn", text: "Act" };
  }
  function kpiCard(name) {
    return Promise.all([api(SCO_BI + "/kpi/definitions/" + name), api(SCO_BI + "/kpi/values/" + name)]).then(function (r) {
      var def = r[0], v = (r[1].values || [])[0] || {};
      var pct = def.deepseeKpiSpec && def.deepseeKpiSpec.valueType === "percentage";
      var exact = pct ? kpiExact(v) : v.value;
      var st = kpiStatus(def, exact);
      var detail = pct && v.details ? num(v.details.rawValue) + " of " + num(v.details.baseValue) : "";
      return "<div class='kpi' title='" + esc(def.description) + "'><div class='label'>" + esc(def.label) + "</div>" +
        "<div class='value'>" + (v.value == null ? NDASH : pct ? pctText(exact) : num(v.value)) + "</div>" +
        "<span class='status " + st.cls + "'><i></i>" + st.text + "</span>" +
        (detail ? " <span class='detail'>" + detail + "</span>" : "") + "</div>";
    }).catch(function (e) {
      return "<div class='kpi'><div class='label'>" + esc(name) + "</div><p class='error small'>" + esc(e.message) + "</p></div>";
    });
  }

  // ---------------------------------------------------------------- plan view
  function loadPlanView() {
    Promise.all(KPIS.map(kpiCard)).then(function (cards) { $("kpis").innerHTML = cards.join(""); });
    plan().then(function (p) {
      var s = p.summary;
      $("hero-number").textContent = num(s.withDecisions) + " of " + num(s.christmasOrders);
      $("hero-text").textContent = "orders wanted by Christmas Eve are on the shelf in time with today's decisions.";
      $("steps").innerHTML =
        "<li><b>" + num(s.asPromised) + "</b><span>promised in time today</span></li>" +
        "<li><b>" + num(s.plan) + "</b><span>in time as the orders stand: the plan packs them when they are due</span></li>" +
        "<li class='final'><b>" + num(s.withDecisions) + "</b><span>in time after " + num(s.shipEarly) + " orders are packed early, and " +
        num(s.repromise) + " orders promised after Christmas can be re-promised for Christmas Eve</span></li>";
      drawDays(p);
      drawOrderChips(p);
      drawOrders(p);
    }).catch(failed($("view-plan")));
  }

  function drawDays(p) {
    var days = p.days.filter(function (d) { return d.baskets > 0 || d.day <= p.christmasEve; });
    var W = Math.max(640, days.length * 22 + 60), H = 230, left = 44, bottom = 34, top = 14;
    var max = Math.max.apply(null, days.map(function (d) { return Math.max(d.baskets, d.capacity || 0); }).concat([10]));
    var y = function (v) { return top + (H - top - bottom) * (1 - v / max); };
    var bw = (W - left - 10) / days.length;
    var svg = "<svg width='" + W + "' height='" + H + "' role='img' aria-label='Baskets packed each day'>";
    for (var t = 0; t <= max; t += max > 400 ? 100 : 50) {
      svg += "<line class='gridline' x1='" + left + "' x2='" + W + "' y1='" + y(t) + "' y2='" + y(t) + "'/>" +
             "<text x='" + (left - 6) + "' y='" + (y(t) + 4) + "' text-anchor='end'>" + t + "</text>";
    }
    days.forEach(function (d, i) {
      var x = left + i * bw + 2, w = Math.max(3, bw - 4);
      var xmas = d.christmasBaskets || 0, other = d.baskets - xmas;
      var sel = state.day === d.day ? " sel" : "";
      if (sel) svg += "<rect class='day-sel' x='" + (x - 2) + "' y='" + top + "' width='" + (w + 4) + "' height='" + (H - top - bottom) + "'/>";
      svg += "<rect class='bar-hit' data-day='" + d.day + "' x='" + (x - 2) + "' y='" + top + "' width='" + (w + 4) + "' height='" + (H - top - bottom) + "'/>";
      svg += "<g class='" + sel + "' pointer-events='none'>" +
        "<rect x='" + x + "' y='" + y(xmas) + "' width='" + w + "' height='" + (y(0) - y(xmas)) + "' fill='var(--series-1)' rx='1'/>" +
        "<rect x='" + x + "' y='" + y(xmas + other) + "' width='" + w + "' height='" + (y(xmas) - y(xmas + other)) + "' fill='var(--series-2)' rx='1'/></g>";
      var dt = parseDay(d.day);
      if (dt.getDay() === 1 || i === 0) {
        svg += "<text x='" + (x + w / 2) + "' y='" + (H - bottom + 14) + "' text-anchor='middle'>" + dayName(d.day, false) + "</text>";
      }
      if (d.day === p.christmasEve) {
        svg += "<line class='ref' x1='" + (x + w + 2) + "' x2='" + (x + w + 2) + "' y1='" + top + "' y2='" + y(0) + "'/>" +
               "<text class='ref-label' x='" + (x + w + 5) + "' y='" + (top + 10) + "'>Christmas Eve</text>";
      }
    });
    var cap = p.summary.capacity;
    svg += "<line class='ref' x1='" + left + "' x2='" + W + "' y1='" + y(cap) + "' y2='" + y(cap) + "'/>" +
           "<text class='ref-label' x='" + (W - 4) + "' y='" + (y(cap) - 4) + "' text-anchor='end'>Typical day: " + cap + " baskets</text>";
    svg += "<line class='axis-line' x1='" + left + "' x2='" + W + "' y1='" + y(0) + "' y2='" + y(0) + "'/></svg>";
    $("days-legend").innerHTML = "<span><i style='background:var(--series-1)'></i>Wanted by Christmas</span>" +
      "<span><i style='background:var(--series-2)'></i>Other orders</span><span><i class='dash'></i>Typical day shipped (median)</span>";
    $("days-chart").innerHTML = svg;
    $("days-table").innerHTML = table(["Day", { label: "Baskets", num: 1 }, { label: "Wanted by Christmas", num: 1 }],
      days.map(function (d) { return [dayName(d.day), num(d.baskets), num(d.christmasBaskets)]; }));
    var tip = $("tooltip");
    $("days-chart").querySelectorAll(".bar-hit").forEach(function (r) {
      var d = days.filter(function (x) { return x.day === r.getAttribute("data-day"); })[0];
      r.addEventListener("mousemove", function (ev) {
        tip.innerHTML = "<b>" + dayName(d.day) + "</b><br>" + num(d.baskets) + " baskets, " + num(d.christmasBaskets) + " wanted by Christmas";
        tip.hidden = false; tip.style.left = (ev.clientX + 12) + "px"; tip.style.top = (ev.clientY + 12) + "px";
      });
      r.addEventListener("mouseleave", function () { tip.hidden = true; });
      r.addEventListener("click", function () { showDay(d.day); });
    });
    if (!state.day) {
      var first = days.filter(function (d) { return d.baskets > 0; })[0];
      if (first) showDay(first.day, true);
    }
  }

  function showDay(day, quiet) {
    state.day = day;
    plan().then(drawDays);
    var box = $("day-sheet");
    box.innerHTML = "<p class='muted'>Loading " + esc(dayName(day)) + NDASH + "</p>";
    api(TD + "/plan/day/" + day).then(function (d) {
      var zones = {};
      d.pick.forEach(function (x) { (zones[x.zone] = zones[x.zone] || []).push(x); });
      var h = "<div class='card day-sheet'><header><h3>" + esc(dayName(d.day)) + ": " + num(d.baskets) + " baskets (" +
        num(d.christmasBaskets) + " wanted by Christmas)</h3><a class='button' href='#print' data-from='" + d.day +
        "'>Print this day</a></header>";
      h += "<h3>Receive</h3>" + table(["Delivery", "Supplier", "Part", { label: "Units used today", num: 1 }, "Due"],
        d.receive.map(function (r) {
          return [esc(shortId(r.receiptId)), esc(r.supplier), esc(r.part), num(r.quantity), dayName(r.due)];
        }), { empty: "Nothing to receive for today's baskets." });
      h += "<h3>Pick</h3>";
      Object.keys(zones).sort().forEach(function (z) {
        h += "<p class='small muted'>Zone " + esc(z) + "</p>" + table(["Part", "Lot", "Expires", { label: "Units", num: 1 }],
          zones[z].map(function (x) { return [esc(x.part), esc(x.lotNumber), dayName(x.expires), num(x.quantity)]; }));
      });
      if (!d.pick.length) h += "<p class='muted'>Nothing to pick.</p>";
      h += "<h3>Pack</h3>" + table(["Order", "Customer", "Basket", { label: "Baskets", num: 1 }, "On the shelf", ""],
        d.pack.map(function (x) {
          return [esc(shortId(x.salesOrderId)), esc(x.customer), esc(x.product), num(x.baskets), dayName(x.onShelf),
                  x.shipEarly ? "<span class='badge open'>packed early</span>" : (x.wantedByChristmas ? "<span class='badge'>Christmas</span>" : "")];
        }), { empty: "Nothing to pack." });
      box.innerHTML = h + "</div>";
      box.querySelector("[data-from]").addEventListener("click", function () { state.printFrom = d.day; });
      if (!quiet) box.scrollIntoView({ behavior: "smooth", block: "start" });
    }).catch(failed(box));
  }

  function drawOrderChips(p) {
    var counts = { All: p.orders.length, Christmas: 0 };
    p.orders.forEach(function (o) { counts[o.outcome] = (counts[o.outcome] || 0) + 1; if (o.wantedByChristmas) counts.Christmas++; });
    var chips = [["Christmas", "Wanted by Christmas"], ["ShipEarly", OUTCOMES.ShipEarly], ["Repromise", "To re-promise"],
                 ["Misses", OUTCOMES.Misses], ["All", "All open orders"]];
    counts.Repromise = p.orders.filter(function (o) { return o.repromise; }).length;
    $("order-chips").innerHTML = chips.map(function (c) {
      return "<button type='button' data-f='" + c[0] + "' aria-pressed='" + (state.orderFilter === c[0]) + "'>" + esc(c[1]) +
        " (" + num(counts[c[0]] || 0) + ")</button>";
    }).join("");
    $("order-chips").querySelectorAll("button").forEach(function (b) {
      b.addEventListener("click", function () { state.orderFilter = b.getAttribute("data-f"); state.orderLimit = 25; drawOrderChips(p); drawOrders(p); });
    });
  }
  $("order-search").addEventListener("input", function () { state.orderLimit = 25; plan().then(drawOrders); });

  function drawOrders(p) {
    var q = $("order-search").value.trim().toLowerCase(), f = state.orderFilter;
    var list = p.orders.filter(function (o) {
      if (f === "Christmas" && !o.wantedByChristmas) return false;
      if (f === "Repromise" && !o.repromise) return false;
      if ((f === "ShipEarly" || f === "Misses") && o.outcome !== f) return false;
      return !q || (o.customer + " " + o.salesOrderId + " " + o.customerId).toLowerCase().indexOf(q) >= 0;
    });
    var rows = list.slice(0, state.orderLimit).map(function (o) {
      var moved = o.decidedPackDay && o.decidedPackDay !== o.packDay;
      return [esc(shortId(o.salesOrderId)), esc(o.customer), num(o.baskets), usd(o.orderValue),
        dayName(o.committedDelivery), (moved ? "<s>" + dayName(o.packDay) + "</s> " : "") + dayName(o.decidedPackDay || o.packDay),
        dayName(o.decidedOnShelf || o.onShelf),
        esc(OUTCOMES[o.outcome] || o.outcome) + (o.repromise ? " <span class='badge open'>re-promise</span>" : "")];
    });
    $("orders").innerHTML = table(["Order", "Customer", { label: "Baskets", num: 1 }, { label: "Value", num: 1 }, "Promised",
      "Pack", "On the shelf", "Outcome"], rows, { empty: "No orders match." }) +
      (list.length > state.orderLimit ? "<p class='more'><button type='button' id='more-orders'>Show " +
        num(Math.min(50, list.length - state.orderLimit)) + " more of " + num(list.length - state.orderLimit) + "</button></p>" : "");
    var more = $("more-orders");
    if (more) more.addEventListener("click", function () { state.orderLimit += 50; drawOrders(p); });
  }

  // ---------------------------------------------------------------- decisions
  var GROUPS = [
    ["PLAN-SHIPEARLY-", "Pack early", "Orders whose requested ship day is too late for the trip to the store. Packing them a day or two earlier gets them on the shelf by Christmas Eve."],
    ["PLAN-REPROMISE-", "Re-promise", "Customers whose orders are promised after Christmas but that the plan gets there in time. One Issue per customer, listing the new dates."],
    ["PLAN-CHASE-", "Chase", "Inbound deliveries that Christmas baskets wait for and that would be too late if the supplier ran as late as it ever has."]
  ];
  function loadDecisions() {
    var box = $("decisions");
    box.innerHTML = "<p class='muted'>Loading" + NDASH + "</p>";
    api(SCO_DATA + "/issues").then(function (all) {
      var mine = all.filter(function (i) { return i.uid.indexOf("PLAN-") === 0; });
      var h = "";
      GROUPS.forEach(function (g) {
        var list = mine.filter(function (i) { return i.uid.indexOf(g[0]) === 0; })
          .sort(function (a, b) { return (a.status === "closed" ? 1 : 0) - (b.status === "closed" ? 1 : 0) || a.urgency - b.urgency; });
        var open = list.filter(function (i) { return i.status !== "closed"; }).length;
        h += "<section class='decision-group'><h3>" + esc(g[1]) + " <span class='badge'>" + open + " open of " + list.length + "</span></h3>" +
          "<p class='muted small'>" + esc(g[2]) + "</p>";
        if (!list.length) h += "<p class='muted'>None today.</p>";
        list.forEach(function (i) {
          var closed = i.status === "closed";
          h += "<div class='card decision" + (closed ? " closed" : "") + "'><p>" + esc(i.description) + "</p>" +
            "<span class='badge " + (closed ? "" : "open") + "'>" + (closed ? "done" : esc(i.status)) + "</span>" +
            "<span class='meta'>" + esc(i.impactedObjectType) + " " + esc(i.impactedObjectId) + " " + MIDDOT + " urgency " + esc(i.urgency) +
            (closed && i.resolutionNote ? " " + MIDDOT + " note: " + esc(i.resolutionNote) : "") + "</span>" +
            (closed ? "" : "<form data-uid='" + esc(i.uid) + "'><input name='note' placeholder='Note for SCO, e.g. who did it' aria-label='Note'>" +
              "<button type='submit'>Mark done</button></form>") + "</div>";
        });
        h += "</section>";
      });
      box.innerHTML = h;
      box.querySelectorAll("form[data-uid]").forEach(function (f) {
        f.addEventListener("submit", function (ev) {
          ev.preventDefault();
          var b = f.querySelector("button");
          b.disabled = true;
          api(SCO_BI + "/closeissue/" + encodeURIComponent(f.getAttribute("data-uid")), {
            method: "POST", body: { comment: f.note.value.trim() || "Done" }
          }).then(function () {
            flash("Closed in SCO. Re-planning keeps it closed.");
            state.loaded.decisions = false; load("decisions");
          }).catch(function (e) { b.disabled = false; flash("SCO did not close it: " + e.message, true); });
        });
      });
    }).catch(failed(box));
  }

  // ---------------------------------------------------------------- suppliers
  function loadSuppliers() {
    Promise.all([api(SCO_BI + "/kpi/definitions/SupplierOnTimeDelivery"),
                 api(SCO_BI + "/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier")]).then(function (r) {
      var def = r[0], vals = r[1].values.slice().sort(function (a, b) { return b.value - a.value; });
      var W = Math.max(480, $("supplier-chart").clientWidth || 640), rowH = 30, left = 190, H = vals.length * rowH + 30;
      var x = function (v) { return left + (W - left - 40) * v / 100; };
      var svg = "<svg width='" + W + "' height='" + H + "' role='img' aria-label='On-time delivery by supplier'>";
      [0, 25, 50, 75, 100].forEach(function (t) {
        svg += "<line class='gridline' x1='" + x(t) + "' x2='" + x(t) + "' y1='0' y2='" + (H - 20) + "'/><text x='" + x(t) +
          "' y='" + (H - 6) + "' text-anchor='middle'>" + t + "%</text>";
      });
      vals.forEach(function (v, i) {
        var y = i * rowH + 6, st = kpiStatus(def, kpiExact(v));
        svg += "<text x='" + (left - 8) + "' y='" + (y + 15) + "' text-anchor='end' style='fill:var(--ink)'>" + esc(v.label) + "</text>" +
          "<rect x='" + left + "' y='" + y + "' width='" + (x(v.value) - left) + "' height='" + (rowH - 10) + "' rx='2' fill='" +
          (st.cls === "ok" ? "var(--series-1)" : st.cls === "watch" ? "var(--warning)" : "var(--critical)") + "'/>" +
          "<text class='value-label' x='" + (x(v.value) + 4) + "' y='" + (y + 15) + "'>" + pctText(kpiExact(v)) + "</text>";
      });
      // Thresholds come from SCO's KPI definition; Number() keeps anything else out of the page.
      var watchAt = Number(def.watchingThreshold), warnAt = Number(def.warningThreshold);
      [watchAt, warnAt].forEach(function (t) {
        svg += "<line class='ref' x1='" + x(t) + "' x2='" + x(t) + "' y1='0' y2='" + (H - 20) + "'/>";
      });
      $("supplier-chart").innerHTML = svg + "</svg><p class='small muted'>Dashed lines: on target from " + num(watchAt) +
        "%, act below " + num(warnAt) + "%.</p>";
      $("supplier-table").innerHTML = table(["Supplier", { label: "On time", num: 1 }, { label: "Shipments", num: 1 }, { label: "On-time rate", num: 1 }, "Status"],
        vals.map(function (v) {
          var st = kpiStatus(def, kpiExact(v));
          return [esc(v.label), num(v.details.rawValue), num(v.details.baseValue), pctText(kpiExact(v)),
                  "<span class='status " + st.cls + "'><i></i>" + st.text + "</span>"];
        }));
    }).catch(failed($("supplier-chart")));
    plan().then(function (p) {
      $("receipts").innerHTML = "<p class='muted small'>Each delivery the plan packs a Christmas basket from, tested with its supplier as late as it has " +
        "ever been (the worst slip: delivered minus expected, from the shipment history).</p>" +
        table(["Delivery", "Supplier", "Parts", "Expected", "Needed by", { label: "Worst slip", num: 1 }, { label: "Orders at risk", num: 1 }],
          p.receipts.map(function (r) {
            return [esc(shortId(r.receiptId)), esc(r.supplier), esc(r.parts), dayName(r.expected) + (r.overdue ? " <span class='badge'>overdue</span>" : ""),
                    dayName(r.neededBy), num(r.worstSlipDays) + " d", num(r.ordersAtRisk)];
          }), { empty: "No Christmas basket waits for inbound." });
    }).catch(failed($("receipts")));
  }

  // ---------------------------------------------------------------- lots
  function loadLots() {
    var f = $("lot-form");
    plan().then(function (p) { f.shipDate.value = p.asOf; });
    api(SCO_DATA + "/products").then(function (products) {
      // Only parts are stocked in lots; the baskets are made to order.
      products = products.filter(function (x) { return x.type === "Part"; });
      products.sort(function (a, b) { return a.uid < b.uid ? -1 : 1; });
      f.item.innerHTML = products.map(function (x) {
        return "<option value='" + esc(x.uid) + "'>" + esc(x.uid + " " + MIDDOT + " " + x.name) + "</option>";
      }).join("");
      f.item.value = "PART008";
    }).catch(failed($("lot-result")));
    if (f.dataset.bound) return;
    f.dataset.bound = "1";
    f.addEventListener("submit", function (ev) {
      ev.preventDefault();
      var qs = "?shipDate=" + encodeURIComponent(f.shipDate.value) + "&minDays=" + encodeURIComponent(f.minDays.value) +
               (f.quantity.value ? "&quantity=" + encodeURIComponent(f.quantity.value) : "");
      api(TD + "/lots/next/" + encodeURIComponent(f.item.value) + qs, { allowError: true }).then(function (r) {
        var d = r.body, h = "<div class='card lot-pick'>";
        if (d.lot) {
          h += "<p class='muted small'>" + esc(d.name) + ": " + esc(d.rule) + "</p><p class='big'>Ship lot " + esc(d.lot.lotNumber) + "</p>" +
            "<p>" + num(d.lot.quantity) + " units, expires " + dayName(d.lot.expires) + " (" + num(d.lot.daysLeft) + " days after the ship date). " +
            num(d.shippableLots) + " lots, " + num(d.shippableQuantity) + " units can ship.</p>";
        } else {
          h += "<p class='big'>" + esc(d.error || "No lot") + "</p><p class='muted'>" + esc(d.rule || "") + "</p>";
        }
        if (d.pick && d.pick.requested) {
          h += "<p><b>For " + num(d.pick.requested) + " units, pick " + num(d.pick.picked) + "</b>" +
            (d.pick.short ? ", <span class='bad'>" + num(d.pick.short) + " short</span>: no other lot can ship by this rule" : "") + ".</p>" +
            table(["Lot", { label: "Take", num: 1 }, "Expires"], d.pick.lots.map(function (l) {
              return [esc(l.lotNumber), num(l.take), dayName(l.expires.slice(0, 10))];
            }));
        }
        h += "</div>";
        if (d.skipped && d.skipped.length) {
          h += "<h3>Skipped because they expire sooner</h3>" + table(["Lot", { label: "Units", num: 1 }, "Expires", { label: "Days left", num: 1 }, "Why"],
            d.skipped.map(function (s) { return [esc(s.lotNumber), num(s.quantity), dayName(s.expires), num(s.daysLeft), esc(s.reason)]; }));
        }
        $("lot-result").innerHTML = h;
      }).catch(failed($("lot-result")));
    });
  }

  // ---------------------------------------------------------------- humidity
  var ZONE_COLOURS = ["var(--series-1)", "var(--series-2)", "#7b4fbf", "#2a9d8f"];
  function loadHumidity() {
    var box = $("zones");
    api(TD + "/humidity").then(function (d) {
      $("hum-source").innerHTML = esc("Forecast " + d.from + " to " + d.to + " " + MIDDOT + " source: " + d.source + ". " + d.rule + ".") +
        " Weather data by <a href='https://open-meteo.com/' target='_blank' rel='noopener'>Open-Meteo.com</a>, CC BY 4.0.";
      drawHumidity(d);
      box.innerHTML = d.zones.map(function (z) {
        var lots = z.lotsAtRisk || [];
        return "<div class='card zone'><h3>" + esc(z.name) + "</h3><p class='muted small'>" + esc(z.description) + "</p>" +
          "<div class='value'>" + num(z.peakHumidity) + "% peak</div><p class='small'>" +
          (z.hoursAtRisk ? num(z.hoursAtRisk) + " hours with lots above their limit, " + esc(z.riskFrom) + " to " + esc(z.riskTo)
                         : "No lot above its limit") + "</p>" +
          (lots.length ? "<ul>" + byProduct(lots).slice(0, 5).map(function (g) {
            return "<li><b>" + esc(g.name) + "</b>: " + g.lots + (g.lots === 1 ? " lot, " : " lots, ") + num(g.units) + " units. " +
              esc(g.effect) + " above " + g.maxHumidity + "%.</li>";
          }).join("") + (byProduct(lots).length > 5 ? "<li>and " + (byProduct(lots).length - 5) + " more products (" + lots.length +
              " lots in all, in the printed plan)</li>" : "") + "</ul>" : "") +
          (z.issue ? "<p class='small'><span class='badge " + (z.issue.status === "open" ? "open" : "") + "'>SCO Issue " + esc(z.issue.status) + "</span></p>" : "") +
          "</div>";
      }).join("");
    }).catch(failed(box));
    api(SCO_DATA + "/issues").then(function (all) {
      var list = all.filter(function (i) { return i.uid.indexOf("HUMIDITY-") === 0; });
      $("hum-issues").innerHTML = table(["Issue", "Status", "What", "Note"], list.map(function (i) {
        return [esc(i.uid), esc(i.status), esc(i.description), esc(i.resolutionNote || "")];
      }), { empty: "No humidity Issues." });
    }).catch(failed($("hum-issues")));
  }
  function byProduct(lots) {
    var groups = {};
    lots.forEach(function (l) {
      var g = groups[l.productId] = groups[l.productId] || { name: l.name, effect: l.effect, maxHumidity: l.maxHumidity, lots: 0, units: 0 };
      g.lots++; g.units += l.quantity;
    });
    return Object.keys(groups).map(function (k) { return groups[k]; }).sort(function (a, b) { return b.units - a.units; });
  }
  function drawHumidity(d) {
    var hours = d.zones[0].hourly.map(function (h) { return h.hour; });
    var W = Math.max(640, $("hum-chart").clientWidth || 0), H = 240, left = 40, bottom = 30, top = 12;
    var x = function (i) { return left + (W - left - 10) * i / (hours.length - 1); };
    var y = function (v) { return top + (H - top - bottom) * (1 - v / 100); };
    var svg = "<svg width='" + W + "' height='" + H + "' role='img' aria-label='Humidity by zone'>";
    [0, 20, 40, 60, 80, 100].forEach(function (t) {
      svg += "<line class='gridline' x1='" + left + "' x2='" + W + "' y1='" + y(t) + "' y2='" + y(t) + "'/><text x='" + (left - 6) +
        "' y='" + (y(t) + 4) + "' text-anchor='end'>" + t + "%</text>";
    });
    hours.forEach(function (h, i) {
      if (h.slice(11, 13) === "00") {
        svg += "<line class='gridline' x1='" + x(i) + "' x2='" + x(i) + "' y1='" + top + "' y2='" + y(0) + "'/>";
        // A day that starts too near the right edge has no room for its name.
        if (x(i) + 70 <= W) svg += "<text x='" + (x(i) + 3) + "' y='" + (H - bottom + 14) + "'>" + dayName(h) + "</text>";
      }
    });
    d.zones.forEach(function (z, k) {
      svg += "<polyline fill='none' stroke='" + ZONE_COLOURS[k % 4] + "' stroke-width='2' points='" +
        z.hourly.map(function (h, i) { return x(i).toFixed(1) + "," + y(h.humidity).toFixed(1); }).join(" ") + "'/>";
    });
    svg += "</svg>";
    $("hum-chart").innerHTML = "<div class='legend'>" + d.zones.map(function (z, k) {
      return "<span><i style='background:" + ZONE_COLOURS[k % 4] + "'></i>" + esc(z.name) + "</span>";
    }).join("") + "</div>" + svg;
  }
  $("hum-refresh").addEventListener("click", function () {
    var b = this;
    b.disabled = true;
    api(TD + "/humidity/refresh", { method: "POST" }).then(function () {
      flash("Forecast requested. The page reloads the zones in a few seconds.");
      setTimeout(function () { b.disabled = false; state.loaded.humidity = false; load("humidity"); }, 4000);
    }).catch(function (e) { b.disabled = false; flash("Could not start the refresh: " + e.message, true); });
  });

  // ---------------------------------------------------------------- re-plan
  $("replan").addEventListener("click", function () {
    var b = this;
    b.disabled = true;
    flash("Planning again from the current SCO data" + NDASH);
    api(TD + "/plan/refresh", { method: "POST" }).then(function (r) {
      state.plan = null; state.day = null; state.loaded = {};
      flash("Plan updated: " + r.summary.withDecisions + " of " + r.summary.christmasOrders + " Christmas orders on the shelf in time.");
      route();
    }).catch(function (e) { flash("Re-planning failed: " + e.message, true); })
      .then(function () { b.disabled = false; });
  });

  // ---------------------------------------------------------------- the math
  function loadMath() {
    plan().then(function (p) {
      var s = p.summary;
      var items = [
        ["Christmas orders", "Open sales orders (Open or partly shipped) whose requested delivery is on or before " + dayName(p.christmasEve) +
          ": " + num(s.christmasOrders) + ". \"Promised in time\" counts those whose committed delivery is also on or before it: " + num(s.asPromised) + "."],
        ["Trip to the store", "The longest trip any delivered sales shipment took (arrival minus ship date): " + s.transitDays +
          " days. An order is on the shelf in time when it is packed at least that many days before Christmas Eve."],
        ["Packing capacity", "The median number of baskets shipped per day in the shipment history: " + s.capacity +
          ". The plan never packs more than that in a day; it never needed to."],
        ["Which stock a basket uses", "Lots first expiring first out, only if the lot still has more than 21 days to go on the day it is packed (the contest rule), " +
          "then inbound deliveries in the order they are expected. A basket is packed only when every part is there."],
        ["The plan", "Day by day from " + dayName(p.asOf) + ", each basket is packed on its order's requested ship day, or today if that is past. " +
          num(s.plan) + " Christmas orders reach the shelf in time that way."],
        ["Decisions", "Pack early: a Christmas order packed on the last day its trip still arrives, if stock allows (" + num(s.shipEarly) +
          "). Re-promise: an order promised after Christmas that the plan gets there in time (" + num(s.repromise) + "). Chase: a delivery that a Christmas basket " +
          "needs and that would be too late if its supplier were as late as it has ever been (" + num(s.toChase) + " of " + num(s.receiptsChecked) + " checked)."],
        ["Stress tests", "Planned again with every supplier as late as it has ever been: " + num(s.stress.suppliersAtWorst) + " on time. With all " +
          num(s.stress.dampLots) + " lots in zones forecast to get damp lost: " + num(s.stress.dampLotsLost) + ". Both at once: " + num(s.stress.both) + "."],
        ["Supplier on-time", "Delivered supply shipments that arrived on or before the requested day, counted by day (the warehouse receives by the day)."],
        ["Damp zones", "Indoor humidity per zone from the outdoor forecast: the same water content (dew point), warmed to the zone's winter temperature " +
          "(Magnus formula). A zone is at risk when a stored lot is above its own humidity limit for 3 hours or more."]
      ];
      $("math").innerHTML = items.map(function (it) {
        return "<div class='card math-item'><h3>" + esc(it[0]) + "</h3><p>" + esc(it[1]) + "</p></div>";
      }).join("") + "<div class='card math-item'><h3>The data behind it</h3><p class='small'>Every number here comes from these calls, " +
        "which any SCO user can make:</p><ul class='small'>" + [TD + "/plan", TD + "/plan/day/" + p.asOf, TD + "/humidity",
        TD + "/lots/next/PART008", SCO_BI + "/kpi/values/ChristmasOrdersOnShelf", SCO_DATA + "/issues"].map(function (u) {
          return "<li><code>GET " + esc(u) + "</code></li>";
        }).join("") + "</ul><details><summary>Plan summary as JSON</summary><pre>" + esc(JSON.stringify(s, null, 2)) + "</pre></details></div>";
    }).catch(failed($("math")));
  }

  // ---------------------------------------------------------------- print
  function loadPrint() {
    var f = $("print-form"), list = $("print-sections");
    list.innerHTML = SECTIONS.map(function (sct) {
      return "<li data-s='" + sct[0] + "'><label><input type='checkbox' checked> " + esc(sct[1]) + "</label>" +
        "<button type='button' data-move='-1' aria-label='Move up'>\u2191</button><button type='button' data-move='1' aria-label='Move down'>\u2193</button></li>";
    }).join("");
    plan().then(function (p) { f.from.value = state.printFrom || p.asOf; });
    if (f.dataset.bound) return;
    f.dataset.bound = "1";
    list.addEventListener("click", function (ev) {
      var b = ev.target.closest("button[data-move]");
      if (!b) return;
      var li = b.closest("li");
      if (b.getAttribute("data-move") === "-1" && li.previousElementSibling) list.insertBefore(li, li.previousElementSibling);
      if (b.getAttribute("data-move") === "1" && li.nextElementSibling) list.insertBefore(li.nextElementSibling, li);
      b.focus();
    });
    f.addEventListener("submit", function (ev) {
      ev.preventDefault();
      var sections = Array.prototype.filter.call(list.children, function (li) { return li.querySelector("input").checked; })
        .map(function (li) { return li.getAttribute("data-s"); });
      if (!sections.length) { $("print-status").textContent = "Pick at least one part to print."; return; }
      // Open the tab now, while the click still counts as the user's, then point it at the PDF.
      var win = window.open("", "_blank");
      $("print-status").textContent = "Building the PDF" + NDASH;
      api(TD + "/plan/sheet?sections=" + sections.join(",") + "&from=" + f.from.value + "&days=" + f.days.value, { blob: true })
        .then(function (blob) {
          var url = URL.createObjectURL(blob);
          if (win) { win.location = url; $("print-status").textContent = "Opened in a new tab."; }
          else { $("print-status").innerHTML = "<a href='" + url + "' download='packing-plan-" + esc(f.from.value) + ".pdf'>Download the PDF</a>"; }
        }).catch(function (e) { if (win) win.close(); $("print-status").textContent = "Could not build it: " + e.message; });
    });
  }
  document.addEventListener("click", function (ev) {
    var a = ev.target.closest && ev.target.closest("a[data-from]");
    if (a) state.printFrom = a.getAttribute("data-from");
  });

  // ---------------------------------------------------------------- go
  if (state.auth) start(); else signOut("");
})();
