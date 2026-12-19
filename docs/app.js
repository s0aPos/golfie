"use strict";
// Golfie Drills: a static browser for the same drill data the Golfie app ships with (docs/data/*.json).

const GROUPS = ["Driver", "Irons", "Wedges", "Chipping", "Bunker", "Putting"];
const FOCUS = ["Strike", "Path", "Face", "Tempo", "Sequencing", "Rotation", "Alignment", "Distance control", "Trajectory", "Start line", "Pressure game"];
const PLACES = ["Range", "Short-game area", "Bunker", "Practice green", "Home or range"];
const DIFFICULTY = ["Beginner", "Intermediate", "Advanced"];
const LEVELS = [["easier", "Easier"], ["standard", "Standard"], ["harder", "Harder"]];
const FAULT_GROUPS = [["Full swing", "🏌️"], ["Short game", "↗️"], ["Bunker", "⛱️"], ["Putting", "⛳"]];
const METRICS = {
  headSway: ["Head sway", "%", "How far your head moves sideways from address to impact, as a % of shoulder width."],
  hipSlide: ["Hip slide", "%", "How far your hips slide away from the target in the backswing, as a % of shoulder width."],
  leadWeightShift: ["Weight shift to lead side", "%", "How far your hips finish toward the target, as a % of shoulder width."],
  finishBalance: ["Finish balance", "/100", "How still you hold your finish for two seconds. 100 is rock solid."],
  tempoRatio: ["Tempo (back : down)", ":1", "Backswing time divided by downswing time. Tour players average about 3:1."],
  earlyExtension: ["Early extension", "%", "How far your hips move toward the ball by impact, as a % of torso length."],
  spineAngleChange: ["Spine angle change", "°", "How much your forward bend changes from address to impact."],
  headHeightChange: ["Head height change", "%", "How much your head rises or dips by impact, as a % of torso length."],
};
const PUTT_METRICS = { face: ["Face angle at impact", "°"], startLine: ["Start line", "°"], path: ["Path", "°"], tempo: ["Tempo ratio", ""] };
const VIEWS = { faceOn: "Face-on", downTheLine: "Down-the-line" };

const state = { drills: [], faults: [], plans: [], programs: [], filters: { q: "", group: null, focus: null, place: null, diff: null, camera: false }, levels: {} };
const $app = document.getElementById("app");

// ---------- utilities ----------
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const drill = (id) => state.drills.find((d) => d.id === id);
const fault = (id) => state.faults.find((f) => f.id === id);
const plan = (id) => state.plans.find((p) => p.id === id);
const program = (id) => state.programs.find((p) => p.id === id);
const planMinutes = (p) => p.blocks.reduce((a, b) => a + b.minutes, 0);
const stars = (n) => "★".repeat(n) + "☆".repeat(3 - n);
const fmt = (v) => (Math.round(v * 10) / 10).toString();
const faultsFixedBy = (id) => state.faults.filter((f) => f.causes.some((c) => c.drills.some((r) => r.id === id)));
const plansWith = (id) => state.plans.filter((p) => p.blocks.some((b) => b.drill === id));
const progression = (d, level) => (d.progressions || []).find((p) => p.level === level);
const pillList = (tags, accentFirst = true) => `<div class="pills">${tags.map((t, i) => `<span class="pill${accentFirst && i === 0 ? " accent" : ""}">${esc(t)}</span>`).join("")}</div>`;

function checkTarget(c, unit) {
  if (c.within != null) return `within ±${fmt(c.within)}${unit}`;
  if (c.min != null && c.max != null) return `${fmt(c.min)}–${fmt(c.max)}${unit}`;
  if (c.max != null) return `≤ ${fmt(c.max)}${unit}`;
  if (c.min != null) return `≥ ${fmt(c.min)}${unit}`;
  return "";
}

function scoringText(d, level) {
  const s = d.scoring || { type: "rate", attempts: 10 };
  if (s.type === "rate") return `Score: makes out of ${progression(d, level)?.attempts ?? s.attempts}`;
  if (s.type === "score") return `Score: ${s.unit} (${s.higherIsBetter ? "higher" : "lower"} is better)`;
  return "Log it as done";
}

// ---------- diagrams (same drawing rules as the app) ----------
const W = 290, H = 200;
const COLORS = { fairway: "#295436", green: "#336B42", sand: "#9E8C63", mat: "#21452E", tee: "#FFD959", stick: "#FF8C26", coin: "#F2C74D", headcover: "#8C3340", chair: "#737373", chairBack: "#4D4D4D", feet: "#D1D1D1", flag: "#FF6E6E" };

function diagramSVG(dg, { labels = true, title = "" } = {}) {
  const X = (x) => +(x * W).toFixed(1), Y = (y) => +(y * H).toFixed(1);
  const out = [];
  const s = dg.surface;
  if (s === "grass") {
    out.push(`<rect width="${W}" height="${H}" fill="${COLORS.fairway}"/>`);
    for (let y = 0; y < H; y += 26) out.push(`<rect y="${y}" width="${W}" height="13" fill="#fff" opacity=".025"/>`);
  } else if (s === "green") out.push(`<rect width="${W}" height="${H}" fill="${COLORS.green}"/>`);
  else if (s === "sand") out.push(`<rect width="${W}" height="${H}" fill="${COLORS.sand}"/>`);
  else if (s === "mat") out.push(`<rect width="${W}" height="${H}" fill="${COLORS.mat}"/>`);
  else if (s === "fringeToGreen") out.push(`<rect width="${W}" height="${H}" fill="${COLORS.fairway}"/><rect width="${W}" height="${H * 0.62}" fill="${COLORS.green}"/>`);
  else if (s === "bunkerToGreen") out.push(`<rect width="${W}" height="${H}" fill="${COLORS.green}"/><ellipse cx="${W / 2}" cy="${H * 0.93}" rx="${W * 0.6}" ry="${H * 0.35}" fill="${COLORS.sand}"/>`);

  const tee = (cx, cy, r) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${COLORS.tee}"/>`;
  for (const e of dg.elements) {
    switch (e.t) {
      case "zone": out.push(`<circle cx="${X(e.x)}" cy="${Y(e.y)}" r="${(e.r * W).toFixed(1)}" fill="var(--accent)" fill-opacity=".16" stroke="var(--accent)" stroke-opacity=".85" stroke-width="1.5" stroke-dasharray="5 4"/>`); break;
      case "ring": for (let i = 0; i < 12; i++) { const a = (i / 12) * 2 * Math.PI; out.push(tee((X(e.x) + e.r * W * Math.cos(a)).toFixed(1), (Y(e.y) + e.r * W * Math.sin(a)).toFixed(1), 3.2)); } break;
      case "line": out.push(`<line x1="${X(e.x1)}" y1="${Y(e.y1)}" x2="${X(e.x2)}" y2="${Y(e.y2)}" stroke="#fff" stroke-opacity=".75" stroke-width="2.5" stroke-linecap="round" stroke-dasharray="2 3"/>`); break;
      case "towel": {
        const x = X(e.x - e.w / 2), y = Y(e.y - e.h / 2), w = X(e.w), h = Y(e.h);
        out.push(`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="3" fill="#EDEDED"/>`);
        for (let i = 1; i <= 3; i++) { const yy = (y + (h * i) / 4).toFixed(1); out.push(`<line x1="${x}" y1="${yy}" x2="${(x + w).toFixed(1)}" y2="${yy}" stroke="var(--accent)" stroke-opacity=".55"/>`); }
        break;
      }
      case "stick": out.push(`<line x1="${X(e.x1)}" y1="${Y(e.y1)}" x2="${X(e.x2)}" y2="${Y(e.y2)}" stroke="${COLORS.stick}" stroke-width="4" stroke-linecap="round"/>`); break;
      case "path": {
        const p = e.pts; if (!p || p.length < 4) break;
        let d = `M${X(p[0])} ${Y(p[1])}`; for (let i = 2; i + 1 < p.length; i += 2) d += ` L${X(p[i])} ${Y(p[i + 1])}`;
        out.push(`<path d="${d}" fill="none" stroke="var(--accent)" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" stroke-dasharray="6 4"/>`);
        const ex = X(p[p.length - 2]), ey = Y(p[p.length - 1]), px = X(p[p.length - 4]), py = Y(p[p.length - 3]);
        const a = Math.atan2(ey - py, ex - px);
        const h1 = [ex - 10 * Math.cos(a - 0.45), ey - 10 * Math.sin(a - 0.45)], h2 = [ex - 10 * Math.cos(a + 0.45), ey - 10 * Math.sin(a + 0.45)];
        out.push(`<path d="M${h1[0].toFixed(1)} ${h1[1].toFixed(1)} L${ex} ${ey} L${h2[0].toFixed(1)} ${h2[1].toFixed(1)}" fill="none" stroke="var(--accent)" stroke-width="2" stroke-linecap="round"/>`);
        break;
      }
      case "hole": out.push(`<circle cx="${X(e.x)}" cy="${Y(e.y)}" r="7" fill="#000" fill-opacity=".85" stroke="#fff" stroke-opacity=".35"/>`); break;
      case "flag": {
        const cx = X(e.x), cy = Y(e.y);
        out.push(`<circle cx="${cx}" cy="${cy}" r="6" fill="#000" fill-opacity=".85"/><line x1="${cx}" y1="${cy}" x2="${cx}" y2="${cy - 26}" stroke="#fff" stroke-width="1.5"/><path d="M${cx} ${cy - 26} L${cx + 14} ${cy - 21} L${cx} ${cy - 16}Z" fill="${COLORS.flag}"/>`);
        break;
      }
      case "headcover": out.push(`<rect x="${X(e.x) - 10}" y="${Y(e.y) - 7}" width="20" height="14" rx="6" fill="${COLORS.headcover}" stroke="#fff" stroke-opacity=".3"/>`); break;
      case "chair": out.push(`<rect x="${X(e.x) - 9}" y="${Y(e.y) - 14}" width="18" height="28" rx="3" fill="${COLORS.chair}"/><rect x="${X(e.x) - 13}" y="${Y(e.y) - 14}" width="5" height="28" rx="2" fill="${COLORS.chairBack}"/>`); break;
      case "golfer": for (const dy of [-15, 15]) out.push(`<rect x="${X(e.x) - 6}" y="${Y(e.y) + dy - 9}" width="12" height="18" rx="5" fill="${COLORS.feet}"/>`); break;
      case "coin": out.push(`<circle cx="${X(e.x)}" cy="${Y(e.y)}" r="4.5" fill="${COLORS.coin}"/>`); break;
      case "tee": out.push(tee(X(e.x), Y(e.y), 4)); break;
      case "ball": out.push(`<circle cx="${X(e.x)}" cy="${Y(e.y)}" r="5.5" fill="#fff" stroke="#000" stroke-opacity=".25" stroke-width=".8"/>`); break;
      case "label": if (labels) out.push(`<text x="${X(e.x)}" y="${Y(e.y)}" text-anchor="middle" dominant-baseline="middle" font-size="10" font-weight="700" fill="#fff" fill-opacity=".9">${esc(e.text)}</text>`); break;
    }
  }
  if (labels) out.push(`<text x="${W - 32}" y="11" text-anchor="middle" font-size="9" font-weight="800" fill="#fff" fill-opacity=".55">TARGET ↑</text>`);
  const t = title ? `<title>${esc(title)}</title>` : "";
  return `<svg viewBox="0 0 ${W} ${H}" xmlns="http://www.w3.org/2000/svg" role="img" font-family="ui-rounded, system-ui, sans-serif">${t}${out.join("")}</svg>`;
}

function legend(dg) {
  const seen = new Map();
  const add = (k, sw) => { if (!seen.has(k)) seen.set(k, sw); };
  for (const e of dg.elements) {
    switch (e.t) {
      case "golfer": add("Your feet", `<i style="width:7px;height:11px;border-radius:3px;background:${COLORS.feet}"></i>`); break;
      case "ball": add("Ball", `<i style="width:10px;height:10px;border-radius:50%;background:#fff"></i>`); break;
      case "tee": case "ring": add("Tee", `<i style="width:8px;height:8px;border-radius:50%;background:${COLORS.tee}"></i>`); break;
      case "stick": add("Alignment stick", `<i style="width:18px;height:4px;border-radius:2px;background:${COLORS.stick}"></i>`); break;
      case "towel": add("Towel", `<i style="width:16px;height:9px;border-radius:2px;background:#EDEDED"></i>`); break;
      case "headcover": add("Headcover", `<i style="width:14px;height:10px;border-radius:4px;background:${COLORS.headcover}"></i>`); break;
      case "zone": add("Landing zone", `<i style="width:12px;height:12px;border-radius:50%;border:1.5px dashed var(--accent)"></i>`); break;
      case "path": add("Ball / club path", `<i style="width:16px;height:2px;background:var(--accent)"></i>`); break;
      case "line": add("Line", `<i style="width:16px;height:2px;background:rgba(255,255,255,.8)"></i>`); break;
      case "coin": add("Coin", `<i style="width:9px;height:9px;border-radius:50%;background:${COLORS.coin}"></i>`); break;
      case "hole": case "flag": add("Hole", `<i style="width:10px;height:10px;border-radius:50%;background:#000;border:1px solid rgba(255,255,255,.4)"></i>`); break;
      case "chair": add("Chair", `<i style="width:10px;height:13px;border-radius:2px;background:${COLORS.chair}"></i>`); break;
    }
  }
  return `<div class="legend" aria-hidden="true">${[...seen].map(([k, sw]) => `<span>${sw}${esc(k)}</span>`).join("")}</div>`;
}

// ---------- views ----------
function setTab(tab) {
  document.querySelectorAll(".tabs a").forEach((a) => a.classList.toggle("on", a.dataset.tab === tab));
}

function filteredDrills() {
  const f = state.filters, q = f.q.trim().toLowerCase();
  return state.drills.filter((d) =>
    (!f.group || d.group === f.group) && (!f.focus || d.focus.includes(f.focus)) && (!f.place || d.place === f.place) &&
    (!f.diff || d.level === f.diff) && (!f.camera || d.camera) &&
    (!q || [d.name, d.summary, d.why, ...d.equipment, ...d.focus, d.group].join(" ").toLowerCase().includes(q)));
}

function drillCard(d) {
  return `<a class="drill-card raised" href="#/drill/${esc(d.id)}">
    <div class="thumb">${diagramSVG(d.diagram, { labels: false, title: `${d.name} setup` })}</div>
    <h3>${esc(d.name)}${d.camera ? ` <span class="cam" title="The Golfie app can check this drill with the camera" aria-label="Camera supported">📷</span>` : ""}</h3>
    <p>${esc(d.summary)}</p>
    <div class="meta">${pillList([d.group, d.focus[0], `${d.minutes} min`])}<span class="stars" aria-label="${DIFFICULTY[d.level - 1]}">${stars(d.level)}</span></div>
  </a>`;
}

function chipRow(values, current, key, small = false, labels = null) {
  return `<div class="chips" role="group">${values.map((v, i) => `<button class="chip${small ? " small" : ""}" data-filter="${key}" data-value="${esc(v)}" aria-pressed="${current === v}">${esc(labels ? labels[i] : v)}</button>`).join("")}</div>`;
}

function renderDrills() {
  setTab("drills");
  const f = state.filters;
  $app.innerHTML = `
    <section class="hero">
      <h1>Golf practice drills</h1>
      <p>${state.drills.length} drills with setup diagrams, three difficulty levels, common mistakes and how to fix them. Not sure what to work on? Try the <a href="#/faults">fault finder</a>.</p>
    </section>
    <label class="search raised">
      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>
      <input id="q" type="search" placeholder="Search drills, faults or equipment (e.g. towel, slice, tempo)" value="${esc(f.q)}" aria-label="Search drills">
    </label>
    <div class="chips" role="group">
      <button class="chip" data-filter="all" aria-pressed="${!f.group && !f.camera}">All</button>
      <button class="chip" data-filter="camera" aria-pressed="${f.camera}">📷 Camera</button>
      ${GROUPS.map((g) => `<button class="chip" data-filter="group" data-value="${g}" aria-pressed="${f.group === g}">${g}</button>`).join("")}
    </div>
    ${chipRow(FOCUS, f.focus, "focus", true)}
    ${chipRow(PLACES, f.place, "place", true)}
    ${chipRow([1, 2, 3], f.diff, "diff", true, DIFFICULTY)}
    <div class="count" id="count"></div>
    <div class="grid" id="grid"></div>`;
  const q = document.getElementById("q");
  q.addEventListener("input", () => { f.q = q.value; renderGrid(); });
  $app.querySelectorAll("[data-filter]").forEach((b) => b.addEventListener("click", () => {
    const k = b.dataset.filter;
    let v = b.dataset.value;
    if (k === "diff") v = +v;
    if (k === "all") { f.group = null; f.camera = false; f.focus = null; f.place = null; f.diff = null; }
    else if (k === "camera") f.camera = !f.camera;
    else f[k] = f[k] === v ? null : v;
    renderDrills();
  }));
  renderGrid();
}

function renderGrid() {
  const list = filteredDrills();
  // Searching for a fault name also lists the drills that fix it.
  const q = state.filters.q.trim().toLowerCase();
  const byFault = q.length > 2 ? state.faults.filter((x) => x.name.toLowerCase().includes(q)).flatMap((x) => x.causes.flatMap((c) => c.drills.map((r) => r.id))) : [];
  const extra = byFault.map(drill).filter((d) => d && !list.includes(d));
  const all = list.concat(extra);
  document.getElementById("count").textContent = `${all.length} drill${all.length === 1 ? "" : "s"}`;
  document.getElementById("grid").innerHTML = all.length ? all.map(drillCard).join("") : `<div class="empty raised">No drills match. Try clearing a filter.</div>`;
}

function renderDrill(id) {
  setTab("drills");
  const d = drill(id);
  if (!d) return notFound();
  const level = state.levels[d.id] || "standard";
  const p = progression(d, level);
  const fixes = faultsFixedBy(d.id);
  const inPlans = plansWith(d.id);
  const cam = d.camera;
  document.title = `${d.name} · Golfie Drills`;

  let camHTML = "";
  if (cam) {
    const head = cam.mode === "pose" ? "The app scores this drill with the camera" : cam.mode === "putting" ? "The app's Putting Lab scores this drill" : "Film it and review";
    const blurb = cam.mode === "pose" ? (cam.note || "Body tracking checks every swing.")
      : cam.mode === "putting" ? (cam.note || "The Putting Lab measures each stroke.")
      : `The app counts your reps and measures your body; you judge each rep. ${cam.note || ""}`;
    const checks = cam.mode === "putting"
      ? (cam.putting || []).map((c) => [PUTT_METRICS[c.metric]?.[0] || c.metric, checkTarget(c, PUTT_METRICS[c.metric]?.[1] || "")])
      : (cam.checks || []).map((c) => [METRICS[c.metric]?.[0] || c.metric, checkTarget(c, METRICS[c.metric]?.[1] || "")]);
    camHTML = `<section class="card raised">
      <h2 class="section-title">📷 ${esc(head)}</h2>
      <p class="muted" style="margin:0">${esc(blurb)}</p>
      ${checks.length ? `<div class="checks inset">${checks.map(([a, b]) => `<div><span>${esc(a)}</span><b>${esc(b)}</b></div>`).join("")}</div>` : ""}
      ${cam.view ? `<p class="muted" style="margin:10px 0 0;font-size:13px">Camera: ${esc(VIEWS[cam.view])}, phone on a tripod at hip height, 3–4 m away, whole body in frame.</p>` : ""}
    </section>`;
  }

  $app.innerHTML = `
    <a class="back" href="#/">‹ All drills</a>
    <div class="detail">
      <div class="col">
        <div class="title-block">
          <h1>${esc(d.name)}</h1>
          <p>${esc(d.summary)}</p>
          ${pillList([d.group, ...d.focus, ...(cam ? ["Camera"] : [])])}
        </div>
        <section class="card raised">
          <h2 class="section-title">Setup</h2>
          <div class="diagram big inset">${diagramSVG(d.diagram, { title: `${d.name} setup diagram` })}</div>
          ${legend(d.diagram)}
        </section>
        <div class="stats">
          <div class="stat inset"><small>Difficulty</small><b>${DIFFICULTY[d.level - 1]}</b></div>
          <div class="stat inset"><small>Time</small><b>${d.minutes} min</b></div>
          <div class="stat inset"><small>Where</small><b>${esc(d.place)}</b></div>
        </div>
        <section class="card raised"><h2 class="section-title">What you need</h2><ul class="plain">${d.equipment.map((e) => `<li>${esc(e)}</li>`).join("")}</ul></section>
        <section class="card raised"><h2 class="section-title">Why it works</h2><p style="margin:0">${esc(d.why)}</p></section>
        ${camHTML}
      </div>
      <div class="col">
        <section class="card raised">
          <h2 class="section-title">Your level</h2>
          <div class="levels" role="group" aria-label="Level">${LEVELS.map(([k, l]) => `<button data-level="${k}" aria-pressed="${k === level}">${l}</button>`).join("")}</div>
          ${p ? `<h3 style="font-size:19px">${esc(p.name)}</h3><p class="muted" style="margin:6px 0 0">${esc(p.change)}</p><div class="goal inset">${esc(p.goal)}</div>` : `<div class="goal inset">${esc(d.goal)}</div>`}
          <p class="muted" style="margin:10px 0 0;font-size:13px">${esc(scoringText(d, level))}</p>
        </section>
        <section class="card raised"><h2 class="section-title">How to do it</h2><ol class="steps">${d.steps.map((s) => `<li><span>${esc(s)}</span></li>`).join("")}</ol></section>
        ${d.feel ? `<section class="card raised"><h2 class="section-title">✨ What good feels like</h2><p style="margin:0">${esc(d.feel)}</p></section>` : ""}
        ${(d.mistakes || []).length ? `<section class="card raised stack" style="gap:10px"><h2 class="section-title" style="margin:0">Common mistakes</h2>${d.mistakes.map((m) => `<div class="mistake inset"><div class="bad">${esc(m.mistake)}</div><div class="fix">${esc(m.fix)}</div></div>`).join("")}</section>` : ""}
        ${(d.tips || []).length ? `<section class="card raised"><h2 class="section-title">Tips</h2><ul class="plain tips">${d.tips.map((t) => `<li>${esc(t)}</li>`).join("")}</ul></section>` : ""}
        ${d.moveOnWhen ? `<section class="card raised"><h2 class="section-title">↗ Move on when</h2><p style="margin:0">${esc(d.moveOnWhen)}</p></section>` : ""}
        ${fixes.length ? `<section class="card raised stack" style="gap:10px"><h2 class="section-title" style="margin:0">Helps fix</h2>${fixes.map((f) => `<a class="link-row inset" href="#/fault/${esc(f.id)}"><span class="grow">${esc(f.name)}<small>${esc(f.group)}</small></span><span class="chev"></span></a>`).join("")}</section>` : ""}
        ${inPlans.length ? `<section class="card raised stack" style="gap:10px"><h2 class="section-title" style="margin:0">In these practice plans</h2>${inPlans.map((pl) => `<a class="link-row inset" href="#/plan/${esc(pl.id)}"><span class="grow">${esc(pl.name)}<small>${pl.blocks.length} drills · ${planMinutes(pl)} min</small></span><span class="chev"></span></a>`).join("")}</section>` : ""}
        <div class="actions">${d.group === "Putting" ? "" : `<a class="btn" href="#/studio/${esc(d.id)}">Film it in the video studio</a>`}<button class="btn" id="print">Print drill card</button><button class="btn" id="share">Copy link</button></div>
      </div>
    </div>`;
  $app.querySelectorAll("[data-level]").forEach((b) => b.addEventListener("click", () => { state.levels[d.id] = b.dataset.level; renderDrill(id); }));
  document.getElementById("print").addEventListener("click", () => window.print());
  const share = document.getElementById("share");
  share.addEventListener("click", async () => {
    try { await navigator.clipboard.writeText(location.href); share.textContent = "Link copied"; } catch { share.textContent = location.href; }
  });
}

function renderFaults() {
  setTab("faults");
  document.title = "Fault finder · Golfie Drills";
  $app.innerHTML = `
    <section class="hero"><h1>Fault finder</h1><p>Pick the problem you see most. Each one lists how to recognise it, the likely causes, and the drills that fix each cause.</p></section>
    ${FAULT_GROUPS.map(([g, icon]) => {
      const list = state.faults.filter((f) => f.group === g);
      return list.length ? `<h2 class="section-title" style="margin:28px 0 12px">${esc(g)}</h2><div class="fault-grid">${list.map((f) => `
        <a class="fault-card raised" href="#/fault/${esc(f.id)}"><span class="ico inset" aria-hidden="true">${icon}</span>
          <span><h3>${esc(f.name)}</h3><p>${esc(f.summary)}</p></span></a>`).join("")}</div>` : "";
    }).join("")}`;
}

function miniDrillRow(id, sub) {
  const d = drill(id);
  if (!d) return "";
  return `<a class="link-row inset" href="#/drill/${esc(d.id)}"><span class="mini">${diagramSVG(d.diagram, { labels: false })}</span>
    <span class="grow">${esc(d.name)}${d.camera ? " 📷" : ""}<small>${esc(sub)}</small></span><span class="chev"></span></a>`;
}

function renderFault(id) {
  setTab("faults");
  const f = fault(id);
  if (!f) return notFound();
  document.title = `${f.name} · Golfie Drills`;
  $app.innerHTML = `
    <a class="back" href="#/faults">‹ Fault finder</a>
    <section class="hero"><h1>${esc(f.name)}</h1><p>${esc(f.summary)}</p></section>
    <div class="two" style="margin-top:22px">
      <div class="stack">
        <section class="card raised"><h2 class="section-title">How to tell</h2><ul class="plain">${f.signs.map((s) => `<li>${esc(s)}</li>`).join("")}</ul></section>
      </div>
      <div class="stack">
        ${f.causes.map((c, i) => `<section class="card raised cause stack" style="gap:10px">
          <div><div class="cause-n">Cause ${i + 1}</div><h2>${esc(c.cause)}</h2><p class="muted" style="margin:0">${esc(c.explanation)}</p></div>
          ${c.drills.map((r) => miniDrillRow(r.id, r.why)).join("")}
        </section>`).join("")}
      </div>
    </div>`;
}

function renderPlans() {
  setTab("plans");
  document.title = "Practice plans · Golfie Drills";
  $app.innerHTML = `
    <section class="hero"><h1>Practice plans</h1><p>Ready-made sessions that string drills together with times and levels, and multi-week programs built from them.</p></section>
    <div class="two" style="margin-top:24px">
      <div class="stack"><h2 class="section-title" style="margin:0">Programs</h2>
        ${state.programs.map((p) => `<a class="plan-row raised" href="#/program/${esc(p.id)}"><span class="mins inset"><span><b>${p.weeks.length}</b><small>weeks</small></span></span>
          <span class="grow"><b>${esc(p.name)}</b><br><span class="muted" style="font-size:13px">${esc(p.summary)}</span></span><span class="chev"></span></a>`).join("")}
      </div>
      <div class="stack"><h2 class="section-title" style="margin:0">Sessions</h2>
        ${state.plans.map((p) => `<a class="plan-row raised" href="#/plan/${esc(p.id)}"><span class="mins inset"><span><b>${planMinutes(p)}</b><small>min</small></span></span>
          <span class="grow"><b>${esc(p.name)}</b><br><span class="muted" style="font-size:13px">${p.blocks.length} drills · ${esc(p.place)}</span></span><span class="chev"></span></a>`).join("")}
      </div>
    </div>`;
}

function renderPlan(id) {
  setTab("plans");
  const p = plan(id);
  if (!p) return notFound();
  document.title = `${p.name} · Golfie Drills`;
  const levelName = (k) => (LEVELS.find(([a]) => a === k) || [, "Standard"])[1];
  $app.innerHTML = `
    <a class="back" href="#/plans">‹ Plans</a>
    <section class="hero"><h1>${esc(p.name)}</h1><p>${esc(p.summary)}</p></section>
    <div class="stats" style="margin:20px 0">
      <div class="stat inset"><small>Time</small><b>${planMinutes(p)} min</b></div>
      <div class="stat inset"><small>Drills</small><b>${p.blocks.length}</b></div>
      <div class="stat inset"><small>Where</small><b>${esc(p.place)}</b></div>
    </div>
    <div class="stack">${p.blocks.map((b, i) => {
      const d = drill(b.drill);
      if (!d) return "";
      const pr = progression(d, b.level || "standard");
      return `<a class="link-row raised" href="#/drill/${esc(d.id)}" style="padding:12px">
        <span class="mins inset"><span><b>${i + 1}</b><small>${b.minutes} min</small></span></span>
        <span class="mini" style="width:96px">${diagramSVG(d.diagram, { labels: false })}</span>
        <span class="grow">${esc(d.name)} · <span class="muted">${levelName(b.level)}</span><small>${esc(b.note || pr?.goal || d.goal)}</small></span><span class="chev"></span></a>`;
    }).join("")}</div>`;
}

function renderProgram(id) {
  setTab("plans");
  const p = program(id);
  if (!p) return notFound();
  document.title = `${p.name} · Golfie Drills`;
  const total = p.weeks.reduce((a, w) => a + w.sessions.length, 0);
  $app.innerHTML = `
    <a class="back" href="#/plans">‹ Plans</a>
    <section class="hero"><h1>${esc(p.name)}</h1><p>${esc(p.summary)}</p></section>
    <div class="stats" style="margin:20px 0">
      <div class="stat inset"><small>Weeks</small><b>${p.weeks.length}</b></div>
      <div class="stat inset"><small>Sessions</small><b>${total}</b></div>
      <div class="stat inset"><small>Level</small><b>${esc(p.level)}</b></div>
    </div>
    <div class="grid">${p.weeks.map((w) => `<section class="week raised"><h3>${esc(w.title)}<span>${esc(w.focus)}</span></h3>
      <div class="stack" style="gap:8px">${w.sessions.map((sid, i) => { const pl = plan(sid); return pl ? `<a class="link-row inset" href="#/plan/${esc(pl.id)}"><span class="grow">Session ${i + 1}: ${esc(pl.name)}<small>${planMinutes(pl)} min</small></span><span class="chev"></span></a>` : ""; }).join("")}</div>
    </section>`).join("")}</div>`;
}

function renderAbout() {
  setTab("about");
  document.title = "About · Golfie Drills";
  const camCount = state.drills.filter((d) => d.camera).length;
  $app.innerHTML = `
    <section class="hero"><h1>About these drills</h1><p>This site shows the drill library from Golfie, a personal iPhone practice app. Everything here comes from the same data files the app uses, so the two always match.</p></section>
    <div class="two" style="margin-top:22px">
      <section class="card raised stack" style="gap:12px">
        <h2 class="section-title" style="margin:0">What's here</h2>
        <ul class="plain">
          <li>${state.drills.length} drills across driver, irons, wedges, chipping, bunker and putting</li>
          <li>Three levels for every drill, each with its own goal</li>
          <li>Common mistakes with fixes, what good feels like, and when to move on</li>
          <li>${state.faults.length} faults with causes and the drills that fix them</li>
          <li>${state.plans.length} practice sessions and ${state.programs.length} multi-week programs</li>
        </ul>
      </section>
      <section class="card raised stack" style="gap:12px">
        <h2 class="section-title" style="margin:0">In the app</h2>
        <p style="margin:0">The app adds practice logging, a session timer, progress charts, and camera checks for ${camCount} drills: live body tracking that counts reps and checks things like head sway, balance, tempo and early extension; slow-motion record and review with drawing tools; and Putting Lab stroke analysis for putting drills. Drills with a 📷 have camera support.</p>
        <p style="margin:0">The <a href="#/studio">video studio</a> on this site works in any modern browser: it records from your phone or laptop camera, uses the microphone to save each swing automatically, and keeps lines and angles in place from swing to swing. Videos never leave your device and are deleted when you end the session.</p>
        <p class="muted" style="margin:0">Diagrams are top-down with the target at the top. Instructions assume a right-handed golfer; left-handers can mirror them. This site has no tracking, cookies or accounts.</p>
      </section>
    </div>`;
}

function renderStudio(drillID) {
  setTab("studio");
  document.title = "Video studio · Golfie Drills";
  if (!window.GolfieStudio) return notFound();
  window.GolfieStudio.mount($app, { drills: state.drills, drill: drillID });
}

function notFound() {
  $app.innerHTML = `<div class="empty raised">That page doesn't exist. <a href="#/">See all drills</a>.</div>`;
}

// ---------- router ----------
function route() {
  const parts = location.hash.replace(/^#\/?/, "").split("/").map(decodeURIComponent);
  const [view, id] = parts;
  document.title = "Golfie Drills";
  if (view !== "studio" && window.GolfieStudio) window.GolfieStudio.unmount();
  if (!view) renderDrills();
  else if (view === "drill") renderDrill(id);
  else if (view === "faults") renderFaults();
  else if (view === "fault") renderFault(id);
  else if (view === "plans") renderPlans();
  else if (view === "plan") renderPlan(id);
  else if (view === "program") renderProgram(id);
  else if (view === "about") renderAbout();
  else if (view === "studio") renderStudio(id);
  else notFound();
  if (view) { window.scrollTo(0, 0); $app.focus({ preventScroll: true }); }
}

async function init() {
  try {
    const load = (n) => fetch(`data/${n}.json`, { cache: "no-cache" }).then((r) => { if (!r.ok) throw new Error(n); return r.json(); });
    [state.drills, state.faults, state.plans, state.programs] = await Promise.all(["drills", "faults", "plans", "programs"].map(load));
  } catch (e) {
    $app.innerHTML = `<div class="empty raised">Couldn't load the drill data. If you opened this file directly, serve the folder instead (for example <code>python3 -m http.server</code> in <code>docs/</code>).</div>`;
    return;
  }
  window.addEventListener("hashchange", route);
  route();
}
init();
