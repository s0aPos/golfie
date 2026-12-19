"use strict";
// Golfie Video Studio.
// Film from a tripod; the microphone hears each strike and keeps the swing around it.
// Lines and angles live in one layer shared by the live view and every saved swing, so they stay in the same spot.
// Clips are JPEG frames held in memory for this tab only: ending the session or closing the tab deletes them.
(() => {
  const $ = (sel, el = document) => el.querySelector(sel);
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const uid = () => Math.random().toString(36).slice(2, 10);
  const fmtMB = (b) => (b >= 1e9 ? (b / 1e9).toFixed(2) + " GB" : Math.max(0.1, b / 1e6).toFixed(1) + " MB");
  const clock = (d) => d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit", second: "2-digit" });
  const speedLabel = (s) => ({ 0.125: "⅛×", 0.25: "¼×", 0.5: "½×", 1: "1×" }[s] || s + "×");

  const KEY = "golfie.studio.v1";
  const DEFAULTS = { pre: 2, post: 1.5, sens: 55, fps: 30, quality: "standard", mirror: false, auto: true, replay: false, syncMs: 0, deviceId: "", listen: true };
  const WIDTHS = { standard: 960, high: 1280, max: 1920 };
  const PALETTE = ["#FFD93D", "#4DDE85", "#FF6E6E", "#5AC8FA", "#FFFFFF"];
  const TOOLS = [["select", "Move"], ["line", "Line"], ["angle", "Angle"], ["circle", "Circle"], ["box", "Box"], ["vline", "Vertical"], ["hline", "Horizontal"], ["free", "Draw"]];
  const ICONS = {
    select: '<path d="M6 3l12 9-5.5 1.2 3.2 6-2.6 1.3-3.2-6.1L6 18z" fill="currentColor" stroke="none"/>',
    line: '<path d="M5 19L19 5"/><circle cx="5" cy="19" r="1.7" fill="currentColor"/><circle cx="19" cy="5" r="1.7" fill="currentColor"/>',
    angle: '<path d="M4 19h16M4 19L14 5"/><path d="M10 19a6 6 0 0 0-2.6-4.9"/>',
    circle: '<circle cx="12" cy="12" r="7.5"/>',
    box: '<rect x="4.5" y="6" width="15" height="12" rx="1.5"/>',
    vline: '<path d="M12 3v18" stroke-dasharray="3 2.6"/>',
    hline: '<path d="M3 12h18" stroke-dasharray="3 2.6"/>',
    free: '<path d="M4 16c2.5-5 4.5 3 7.5-2s4-6 8.5-4"/>',
    undo: '<path d="M9 6L4 11l5 5"/><path d="M4 11h9a6 6 0 0 1 6 6v1"/>',
    redo: '<path d="M15 6l5 5-5 5"/><path d="M20 11h-9a6 6 0 0 0-6 6v1"/>',
    trash: '<path d="M5 7h14M10 7V4h4v3M7 7l1 13h8l1-13"/>',
    eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
    eyeoff: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><path d="M4 4l16 16"/>',
  };
  const icon = (k) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[k]}</svg>`;

  // Measures peak and RMS of each 128-sample block on the audio thread; posts 4 blocks (~10 ms) at a time.
  const WORKLET = `class P extends AudioWorkletProcessor{constructor(){super();this.b=new Float32Array(12);this.n=0}
process(i){const c=i[0]&&i[0][0];if(c){let pk=0,ss=0;for(let k=0;k<c.length;k++){const v=c[k],a=v<0?-v:v;if(a>pk)pk=a;ss+=v*v}
const o=this.n*3;this.b[o]=currentTime;this.b[o+1]=pk;this.b[o+2]=Math.sqrt(ss/c.length);if(++this.n===4){this.port.postMessage(this.b.slice(0));this.n=0}}return true}}
registerProcessor('golfie-peak',P);`;

  function loadSettings() {
    try { return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(KEY) || "{}") }; } catch { return { ...DEFAULTS }; }
  }
  function saveSettings() { try { localStorage.setItem(KEY, JSON.stringify(S.set)); } catch { /* private mode */ } }

  const S = {
    set: loadSettings(),
    // session
    clips: [], nextN: 1, startedAt: null, drill: "", drills: [],
    // drawings (normalised 0–1 coordinates, shared by every view)
    shapes: [], undo: [], redo: [], tool: "line", color: PALETTE[0], width: 3, showShapes: true, selected: null, draft: null, drag: null,
    // view
    mode: "live", sel: null, cmpA: null, cmpB: null, cmpMode: "side", pos: 0, playing: false, speed: 0.25, loop: true,
    // capture
    src: null, captureOn: false, ring: [], enc: 0, nextGrab: 0, grabCanvas: null, pending: [],
    // audio
    ac: null, det: null, listenGain: null, workletReady: false, env: [], recent: [], floor: 0.003, level: 0, lastTrig: -1e9,
    // dom
    root: null, raf: 0, lastTick: 0, overlays: [], panels: [], wake: null, toastT: 0, playShown: null,
  };

  // ---------- decoded frame cache ----------
  const cache = new Map();
  const decoding = new Set();
  function bitmap(clip, i) {
    if (i < 0 || i >= clip.frames.length) return null;
    const key = clip.id + ":" + i;
    const hit = cache.get(key);
    if (hit) { cache.delete(key); cache.set(key, hit); return hit; }
    if (!decoding.has(key) && window.createImageBitmap) {
      decoding.add(key);
      createImageBitmap(clip.frames[i].blob).then((b) => {
        decoding.delete(key);
        if (!S.clips.includes(clip)) { b.close(); return; }
        cache.set(key, b);
        while (cache.size > 120) { const [k, v] = cache.entries().next().value; v.close(); cache.delete(k); }
      }).catch(() => decoding.delete(key));
    }
    return null;
  }
  function purge(clip) {
    for (const [k, v] of cache) if (!clip || k.startsWith(clip.id + ":")) { v.close(); cache.delete(k); }
  }
  const imp = (clip) => clip.impactT + (clip.offset || 0);
  function indexAt(clip, t) {
    const f = clip.frames;
    let lo = 0, hi = f.length - 1;
    t += 0.01;
    if (t <= f[0].t) return 0;
    while (lo < hi) { const m = (lo + hi + 1) >> 1; if (f[m].t <= t) lo = m; else hi = m - 1; }
    return lo;
  }
  const clipById = (id) => S.clips.find((c) => c.id === id) || null;
  const current = () => clipById(S.sel) || S.clips[S.clips.length - 1] || null;
  const frameMs = (clip) => (clip.frames.length > 1 ? (clip.t1 - clip.t0) / (clip.frames.length - 1) : 33);

  // ---------- mount / unmount ----------
  function mount(root, ctx = {}) {
    S.root = root;
    S.drills = ctx.drills || [];
    if (ctx.drill && S.drills.some((d) => d.id === ctx.drill)) S.drill = ctx.drill;
    root.innerHTML = `
      <section class="studio">
        <div class="studio-head">
          <h1>Video studio</h1>
          <p class="muted">Put your phone or laptop on a tripod and hit balls. The microphone hears each strike and keeps the swing around it.
          Lines and angles you draw stay in the same spot on every swing. Videos stay in this tab only and are deleted when you end the session.</p>
        </div>
        <div class="studio-grid">
          <div class="studio-main">
            <div class="seg" role="tablist" aria-label="Studio view">
              <button role="tab" data-mode="live">Live</button><button role="tab" data-mode="review">Review</button><button role="tab" data-mode="compare">Compare</button>
            </div>
            <div class="toolbar raised" id="st-tools"></div>
            <div class="stage-box"><div class="stage" id="st-stage"></div><div id="st-mini"></div></div>
            <div id="st-under"></div>
          </div>
          <aside class="studio-side">
            <section class="card raised" id="st-session"></section>
            <section class="card raised" id="st-settings"></section>
          </aside>
        </div>
      </section>`;
    root.querySelectorAll("[data-mode]").forEach((b) => b.addEventListener("click", () => setMode(b.dataset.mode)));
    renderMode();
    renderSession();
    renderSettings();
    S.lastTick = performance.now();
    S.raf = requestAnimationFrame(tick);
    document.addEventListener("keydown", onKey);
  }

  function unmount() {
    if (!S.root) return;
    stopSource();
    cancelAnimationFrame(S.raf);
    document.removeEventListener("keydown", onKey);
    S.root = null; S.playing = false; S.overlays = []; S.panels = [];
    if (S.mode === "live") S.mode = S.clips.length ? "review" : "live";
  }

  window.addEventListener("beforeunload", (e) => { if (S.clips.length) { e.preventDefault(); e.returnValue = ""; } });
  document.addEventListener("visibilitychange", () => { if (document.visibilityState === "visible" && S.src) keepAwake(); });

  function setMode(m) {
    if (m === S.mode) return;
    S.mode = m; S.draft = null; S.drag = null; S.selected = null; S.playing = false;
    if (m === "review") S.pos = 0;
    if (m === "compare") {
      const n = S.clips.length;
      if (!clipById(S.cmpA)) S.cmpA = (current() || {}).id || null;
      if (!clipById(S.cmpB) || S.cmpB === S.cmpA) S.cmpB = (S.clips.slice().reverse().find((c) => c.id !== S.cmpA) || {}).id || null;
      S.pos = 0;
      if (n < 2) S.cmpB = null;
    }
    renderMode();
  }

  function renderMode() {
    if (!S.root) return;
    S.root.querySelectorAll("[data-mode]").forEach((b) => b.setAttribute("aria-selected", String(b.dataset.mode === S.mode)));
    renderTools();
    renderStage();
    renderUnder();
  }

  // ---------- toolbar ----------
  function renderTools() {
    const el = $("#st-tools");
    const editable = S.mode !== "compare";
    el.innerHTML = `
      <div class="tool-group" role="group" aria-label="Drawing tools">${TOOLS.map(([k, label]) =>
        `<button class="tool" data-tool="${k}" aria-pressed="${S.tool === k}" title="${label}" ${editable ? "" : "disabled"}>${icon(k)}<span>${label}</span></button>`).join("")}</div>
      <div class="tool-group" role="group" aria-label="Colour and width">${PALETTE.map((c) =>
        `<button class="swatch" data-color="${c}" style="--c:${c}" aria-pressed="${S.color === c}" aria-label="Colour"></button>`).join("")}
        <select id="st-width" aria-label="Line width"><option value="2">Thin</option><option value="3">Medium</option><option value="5">Thick</option></select></div>
      <div class="tool-group" role="group" aria-label="Edit">
        <button class="tool" id="st-undo" title="Undo (Ctrl/⌘ Z)" aria-label="Undo">${icon("undo")}</button>
        <button class="tool" id="st-redo" title="Redo (Shift Ctrl/⌘ Z)" aria-label="Redo">${icon("redo")}</button>
        <button class="tool" id="st-del" title="Delete selected (Delete)" aria-label="Delete selected drawing">${icon("trash")}</button>
        <button class="tool" id="st-eye" aria-pressed="${!S.showShapes}" title="${S.showShapes ? "Hide" : "Show"} drawings" aria-label="Hide drawings">${icon(S.showShapes ? "eye" : "eyeoff")}</button>
        <button class="tool text" id="st-clear" title="Remove all drawings">Clear</button>
      </div>`;
    $("#st-width").value = String(S.width);
    el.querySelectorAll("[data-tool]").forEach((b) => b.addEventListener("click", () => {
      S.tool = b.dataset.tool; S.draft = null;
      el.querySelectorAll("[data-tool]").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
    }));
    el.querySelectorAll("[data-color]").forEach((b) => b.addEventListener("click", () => {
      S.color = b.dataset.color;
      el.querySelectorAll("[data-color]").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
      if (S.selected) { snapshot(); S.selected.color = S.color; }
    }));
    $("#st-width").addEventListener("change", (e) => { S.width = +e.target.value; if (S.selected) { snapshot(); S.selected.width = S.width; } });
    $("#st-undo").addEventListener("click", undo);
    $("#st-redo").addEventListener("click", redo);
    $("#st-del").addEventListener("click", deleteSelected);
    $("#st-eye").addEventListener("click", () => { S.showShapes = !S.showShapes; renderTools(); });
    $("#st-clear").addEventListener("click", () => {
      if (!S.shapes.length || !confirm("Remove all lines and angles?")) return;
      snapshot(); S.shapes = []; S.selected = null;
    });
  }

  // ---------- stage ----------
  function setAspect(el, a, scale = 1) {
    el.style.aspectRatio = String(a * scale);
    el.style.width = `min(100%, calc(70vh * ${a * scale}))`;
  }

  function overlayCanvas(interactive) {
    const c = document.createElement("canvas");
    c.className = "layer overlay" + (interactive ? "" : " passive");
    S.overlays.push({ canvas: c, interactive });
    if (interactive) bindOverlay(c);
    return c;
  }

  function panelCanvas(clip) {
    const c = document.createElement("canvas");
    c.className = "layer";
    c.width = clip.w; c.height = clip.h;
    return c;
  }

  function renderStage() {
    const st = $("#st-stage");
    S.overlays = []; S.panels = [];
    st.className = "stage";
    st.removeAttribute("style");
    st.innerHTML = "";
    if (S.mode === "live") {
      if (!S.src) {
        st.classList.add("empty");
        st.innerHTML = `
          <div class="stage-start">
            <h2>Start filming</h2>
            <p class="muted">Tripod at hip height, 3–4 m away, with your whole body and the ball in frame. Face-on or down-the-line.</p>
            <div class="start-btns">
              <button class="btn big" id="st-cam">Start camera</button>
              <label class="btn big ghost">Open a video<input type="file" accept="video/*" id="st-file" hidden></label>
              <button class="btn ghost" id="st-demo">Try the demo</button>
            </div>
            <p class="muted tiny">Uses your camera and microphone in this tab only. Nothing is uploaded. An opened video is cut into swings by its sound.</p>
            <p class="stage-err" id="st-err" role="alert"></p>
          </div>`;
        $("#st-cam").addEventListener("click", startCamera);
        $("#st-demo").addEventListener("click", startDemo);
        $("#st-file").addEventListener("change", (e) => { const f = e.target.files[0]; if (f) startFile(f); });
      } else {
        st.appendChild(S.src.el);
        S.src.el.className = "layer media";
        S.src.el.style.transform = S.src.kind === "camera" && S.set.mirror ? "scaleX(-1)" : "";
        st.appendChild(overlayCanvas(true));
        setAspect(st, S.src.w / S.src.h);
      }
    } else if (S.mode === "review") {
      const clip = current();
      if (!clip) emptyStage(st, "No swings yet. Go to Live, start the camera and hit a shot.");
      else {
        const c = panelCanvas(clip);
        st.append(c, overlayCanvas(true));
        S.panels = [{ canvas: c, clip }];
        setAspect(st, clip.w / clip.h);
      }
    } else {
      const a = clipById(S.cmpA), b = clipById(S.cmpB);
      if (!a || !b) emptyStage(st, "Save at least two swings to compare them.");
      else if (S.cmpMode === "side") {
        st.classList.add("split");
        for (const clip of [a, b]) {
          const sub = document.createElement("div");
          sub.className = "sub";
          sub.style.aspectRatio = String(clip.w / clip.h);
          const c = panelCanvas(clip);
          sub.append(c, overlayCanvas(false));
          st.appendChild(sub);
          S.panels.push({ canvas: c, clip });
        }
        setAspect(st, a.w / a.h, 2);
        st.style.aspectRatio = "";
      } else {
        const c = panelCanvas(a);
        st.append(c, overlayCanvas(false));
        S.panels = [{ canvas: c, clip: a, ghost: b }];
        setAspect(st, a.w / a.h);
      }
    }
    st.insertAdjacentHTML("beforeend", `<div class="stage-flash" id="st-flash"></div><div class="stage-toast" id="st-toast" aria-live="polite"></div>`);
    renderMini();
  }

  function emptyStage(st, text) {
    st.classList.add("empty");
    st.innerHTML = `<div class="stage-start"><p class="muted">${esc(text)}</p></div>`;
  }

  // While reviewing, the live picture moves to a small corner view and keeps recording.
  function renderMini() {
    const box = $("#st-mini");
    box.innerHTML = "";
    if (!S.src || S.mode === "live") return;
    const b = document.createElement("button");
    b.className = "mini-live";
    b.title = "Back to live";
    b.innerHTML = `<span>${S.src.kind === "file" ? "Playing" : "Recording"}</span>`;
    S.src.el.className = "media";
    S.src.el.style.transform = S.src.kind === "camera" && S.set.mirror ? "scaleX(-1)" : "";
    b.prepend(S.src.el);
    b.addEventListener("click", () => setMode("live"));
    box.appendChild(b);
  }

  // ---------- under the stage ----------
  function renderUnder() {
    const el = $("#st-under");
    if (S.mode === "live") {
      if (!S.src) { el.innerHTML = ""; return; }
      const file = S.src.kind === "file";
      el.innerHTML = `
        <div class="live-bar raised">
          <div class="row">
            <button class="btn big" id="st-mark" title="Space bar">Save last swing</button>
            <label class="check"><input type="checkbox" id="st-auto" ${S.set.auto ? "checked" : ""}> Save on impact sound</label>
            <label class="check"><input type="checkbox" id="st-replay" ${S.set.replay ? "checked" : ""}> Instant replay</label>
          </div>
          <div class="row">
            <div class="meter inset" title="Microphone level. The white line is the trigger level."><i id="st-level"></i><b id="st-thr"></b></div>
            <small class="muted" id="st-status">${S.det ? "Listening for impact" : "No sound: use Save last swing"}</small>
            <span class="grow"></span>
            ${file ? `<button class="btn ghost" id="st-fileplay">${S.src.el.paused ? "Play" : "Pause"}</button>` : ""}
            <button class="btn ghost" id="st-stop">${file ? "Close video" : S.src.kind === "demo" ? "Stop demo" : "Stop camera"}</button>
          </div>
        </div>`;
      $("#st-mark").addEventListener("click", markNow);
      $("#st-auto").addEventListener("change", (e) => { S.set.auto = e.target.checked; saveSettings(); });
      $("#st-replay").addEventListener("change", (e) => { S.set.replay = e.target.checked; saveSettings(); });
      $("#st-stop").addEventListener("click", () => { stopSource(); renderMode(); });
      const fp = $("#st-fileplay");
      if (fp) fp.addEventListener("click", () => { const v = S.src.el; v.paused ? v.play() : v.pause(); fp.textContent = v.paused ? "Play" : "Pause"; });
      return;
    }
    const review = S.mode === "review";
    const clip = review ? current() : clipById(S.cmpA);
    const other = review ? null : clipById(S.cmpB);
    if (!clip || (!review && !other)) {
      el.innerHTML = review ? "" : compareControls();
      if (!review) bindCompare();
      return;
    }
    const idx = S.clips.indexOf(clip);
    el.innerHTML = `
      <div class="transport raised">
        <div class="row">
          ${review ? `<span class="clip-nav"><button class="tool" id="st-pclip" ${idx > 0 ? "" : "disabled"} aria-label="Previous swing">‹</button>
            <b>Swing ${clip.n}</b><button class="tool" id="st-nclip" ${idx < S.clips.length - 1 ? "" : "disabled"} aria-label="Next swing">›</button></span>` : ""}
          <button class="tool" id="st-prev" title="Previous frame (←)" aria-label="Previous frame">◂</button>
          <button class="play" id="st-play" title="Play / pause (Space)" aria-label="Play">▶</button>
          <button class="tool" id="st-next" title="Next frame (→)" aria-label="Next frame">▸</button>
          <span class="speeds">${[0.125, 0.25, 0.5, 1].map((s) => `<button class="chip small" data-speed="${s}" aria-pressed="${S.speed === s}">${speedLabel(s)}</button>`).join("")}</span>
          <button class="chip small" id="st-loop" aria-pressed="${S.loop}">Loop</button>
          <button class="chip small" id="st-imp" title="Jump to impact (I)">Impact</button>
          <span class="time" id="st-time"></span>
        </div>
        <canvas class="scrub" id="st-scrub" aria-label="Timeline"></canvas>
        ${review ? `
        <div class="clip-actions">
          <button class="chip small" id="st-star" aria-pressed="${clip.star}">★ Star</button>
          <button class="chip small" id="st-setimp" title="Use the frame on screen as impact">Set impact here</button>
          <input class="note" id="st-note" placeholder="Note: e.g. pulled it, felt quick" value="${esc(clip.note)}" aria-label="Note">
          <button class="btn" id="st-save" title="Download this swing with your drawings">Save video</button>
          <button class="btn danger" id="st-delclip">Delete</button>
        </div>` : compareControls()}
      </div>`;
    $("#st-play").addEventListener("click", togglePlay);
    $("#st-prev").addEventListener("click", () => step(-1));
    $("#st-next").addEventListener("click", () => step(1));
    $("#st-loop").addEventListener("click", (e) => { S.loop = !S.loop; e.currentTarget.setAttribute("aria-pressed", String(S.loop)); });
    $("#st-imp").addEventListener("click", () => { S.pos = 0; S.playing = false; });
    el.querySelectorAll("[data-speed]").forEach((b) => b.addEventListener("click", () => {
      S.speed = +b.dataset.speed;
      el.querySelectorAll("[data-speed]").forEach((x) => x.setAttribute("aria-pressed", String(x === b)));
    }));
    bindScrub($("#st-scrub"));
    S.playShown = null;
    if (review) {
      $("#st-pclip").addEventListener("click", () => openClip(S.clips[idx - 1].id));
      $("#st-nclip").addEventListener("click", () => openClip(S.clips[idx + 1].id));
      $("#st-star").addEventListener("click", (e) => { clip.star = !clip.star; e.currentTarget.setAttribute("aria-pressed", String(clip.star)); renderSession(); });
      $("#st-setimp").addEventListener("click", () => {
        const i = indexAt(clip, imp(clip) + S.pos);
        clip.offset = clip.frames[i].t - clip.impactT; S.pos = 0;
        toast("Impact set to this frame");
      });
      $("#st-note").addEventListener("input", (e) => { clip.note = e.target.value; });
      $("#st-save").addEventListener("click", (e) => exportClip(clip, e.currentTarget));
      $("#st-delclip").addEventListener("click", () => { if (confirm(`Delete swing ${clip.n}?`)) deleteClip(clip); });
    } else bindCompare();
  }

  function compareControls() {
    const opts = (sel) => S.clips.map((c) => `<option value="${c.id}" ${c.id === sel ? "selected" : ""}>Swing ${c.n}${c.star ? " ★" : ""}</option>`).join("");
    if (S.clips.length < 2) return "";
    return `
      <div class="cmp-controls">
        <label class="cmp-pick"><span>Left</span><select id="st-a">${opts(S.cmpA)}</select>
          <button class="tool" data-nudge="a,-1" title="Move this swing one frame earlier" aria-label="Nudge left swing earlier">‹</button><button class="tool" data-nudge="a,1" aria-label="Nudge left swing later">›</button></label>
        <label class="cmp-pick"><span>Right</span><select id="st-b">${opts(S.cmpB)}</select>
          <button class="tool" data-nudge="b,-1" aria-label="Nudge right swing earlier">‹</button><button class="tool" data-nudge="b,1" aria-label="Nudge right swing later">›</button></label>
        <span class="chips" style="padding:0;margin:0">
          <button class="chip small" data-cmp="side" aria-pressed="${S.cmpMode === "side"}">Side by side</button>
          <button class="chip small" data-cmp="overlay" aria-pressed="${S.cmpMode === "overlay"}">Overlay</button>
        </span>
        <small class="muted">Both swings are lined up at impact.</small>
      </div>`;
  }

  function bindCompare() {
    const a = $("#st-a"), b = $("#st-b");
    if (!a) return;
    a.addEventListener("change", () => { S.cmpA = a.value; S.pos = 0; renderStage(); renderUnder(); });
    b.addEventListener("change", () => { S.cmpB = b.value; S.pos = 0; renderStage(); renderUnder(); });
    S.root.querySelectorAll("[data-cmp]").forEach((x) => x.addEventListener("click", () => { S.cmpMode = x.dataset.cmp; renderStage(); renderUnder(); }));
    S.root.querySelectorAll("[data-nudge]").forEach((x) => x.addEventListener("click", (e) => {
      e.preventDefault();
      const [w, d] = x.dataset.nudge.split(",");
      const clip = clipById(w === "a" ? S.cmpA : S.cmpB);
      if (clip) clip.offset = (clip.offset || 0) - (+d) * frameMs(clip);
    }));
  }

  // ---------- session + settings panels ----------
  function renderSession() {
    const el = S.root && $("#st-session");
    if (!el) return;
    const bytes = S.clips.reduce((s, c) => s + c.bytes, 0);
    const drillName = (id) => (S.drills.find((d) => d.id === id) || {}).name || "";
    const groups = [...new Set(S.drills.map((d) => d.group))];
    const list = S.clips.slice().reverse().map((c) => `
      <div class="clip-item ${S.mode === "review" && current() === c ? "on" : ""}">
        <button class="clip-open" data-open="${c.id}"><img src="${c.thumb}" alt="">
          <span><b>Swing ${c.n}${c.star ? " ★" : ""}</b><small>${clock(c.at)} · ${c.how === "sound" ? "heard" : "saved"}${c.drill ? " · " + esc(drillName(c.drill)) : ""}${c.note ? " · " + esc(c.note) : ""}</small></span></button>
        <button class="mini-btn" data-star="${c.id}" aria-pressed="${c.star}" title="Star" aria-label="Star swing ${c.n}">★</button>
        <button class="mini-btn" data-del="${c.id}" title="Delete" aria-label="Delete swing ${c.n}">✕</button>
      </div>`).join("");
    el.innerHTML = `
      <div class="sess-head"><h2 class="section-title" style="margin:0">This session</h2>
        <span class="muted tiny">${S.clips.length} swing${S.clips.length === 1 ? "" : "s"}${S.clips.length ? " · " + fmtMB(bytes) : ""}</span></div>
      ${S.startedAt ? `<p class="muted tiny" style="margin:4px 0 0">Started ${clock(S.startedAt)}</p>` : ""}
      <label class="field" style="margin-top:12px"><span>Drill for new swings</span>
        <select id="st-drill"><option value="">No drill</option>${groups.map((g) => `<optgroup label="${esc(g)}">${S.drills.filter((d) => d.group === g).map((d) =>
          `<option value="${d.id}" ${d.id === S.drill ? "selected" : ""}>${esc(d.name)}</option>`).join("")}</optgroup>`).join("")}</select></label>
      <div class="clip-list">${list || `<p class="muted tiny" style="margin:6px 4px">No swings yet. Each strike the microphone hears is saved here.</p>`}</div>
      <div class="sess-actions">
        ${S.clips.length >= 2 ? `<button class="btn" id="st-cmp">Compare last two</button>` : ""}
        <button class="btn danger" id="st-end" ${S.clips.length ? "" : "disabled"}>End session</button>
      </div>
      <p class="muted tiny" style="margin:12px 0 0">Videos are kept in this browser tab only. Ending the session or closing the tab deletes them. Use Save video to keep one.</p>`;
    $("#st-drill").addEventListener("change", (e) => { S.drill = e.target.value; });
    el.querySelectorAll("[data-open]").forEach((b) => b.addEventListener("click", () => openClip(b.dataset.open)));
    el.querySelectorAll("[data-star]").forEach((b) => b.addEventListener("click", () => { const c = clipById(b.dataset.star); c.star = !c.star; renderSession(); if (S.mode !== "live") renderUnder(); }));
    el.querySelectorAll("[data-del]").forEach((b) => b.addEventListener("click", () => { const c = clipById(b.dataset.del); if (confirm(`Delete swing ${c.n}?`)) deleteClip(c); }));
    const cmp = $("#st-cmp");
    if (cmp) cmp.addEventListener("click", () => {
      const n = S.clips.length;
      S.cmpA = S.clips[n - 1].id; S.cmpB = S.clips[n - 2].id;
      S.mode = "live"; setMode("compare");
    });
    $("#st-end").addEventListener("click", endSession);
  }

  function renderSettings() {
    const el = $("#st-settings");
    const s = S.set;
    el.innerHTML = `
      <h2 class="section-title">Settings</h2>
      <div class="fields">
        <label class="field"><span>Camera</span><select id="st-dev"><option value="">Back camera (default)</option></select></label>
        <label class="field"><span>Quality</span><select id="st-q">
          <option value="standard">Standard (960 px)</option><option value="high">High (1280 px)</option><option value="max">Full HD (1920 px)</option></select></label>
        <label class="field"><span>Frame rate</span><select id="st-fps"><option value="30">30 fps</option><option value="60">60 fps (if the camera allows)</option></select></label>
        <label class="field"><span>Keep before impact <b id="v-pre"></b></span><input type="range" id="st-pre" min="1" max="4" step="0.5" value="${s.pre}"></label>
        <label class="field"><span>Keep after impact <b id="v-post"></b></span><input type="range" id="st-post" min="0.5" max="3" step="0.5" value="${s.post}"></label>
        <label class="field"><span>Impact sensitivity <b id="v-sens"></b></span><input type="range" id="st-sens" min="0" max="100" step="1" value="${s.sens}"></label>
        <label class="field"><span>Sound / video sync <b id="v-sync"></b></span><input type="range" id="st-sync" min="-250" max="250" step="10" value="${s.syncMs}"></label>
        <label class="check"><input type="checkbox" id="st-mirror" ${s.mirror ? "checked" : ""}> Mirror the camera picture</label>
        <label class="check"><input type="checkbox" id="st-listen" ${s.listen ? "checked" : ""}> Play sound from opened videos</label>
      </div>
      <p class="muted tiny" style="margin:14px 0 0">Practice swings are quiet, so only real strikes get saved. If it misses shots, raise the sensitivity; if it saves when people talk or hit next to you, lower it. The meter's white line is the trigger level. If impact looks a frame or two off, adjust the sync.</p>`;
    $("#st-q").value = s.quality;
    $("#st-fps").value = String(s.fps);
    const labels = () => {
      $("#v-pre").textContent = `${(+s.pre).toFixed(1)} s`;
      $("#v-post").textContent = `${(+s.post).toFixed(1)} s`;
      $("#v-sens").textContent = String(s.sens);
      $("#v-sync").textContent = `${s.syncMs > 0 ? "+" : ""}${s.syncMs} ms`;
    };
    labels();
    const restart = () => { saveSettings(); if (S.src && S.src.kind === "camera") { stopSource(); startCamera(); } };
    $("#st-dev").addEventListener("change", (e) => { s.deviceId = e.target.value; restart(); });
    $("#st-q").addEventListener("change", (e) => { s.quality = e.target.value; restart(); });
    $("#st-fps").addEventListener("change", (e) => { s.fps = +e.target.value; restart(); });
    for (const [id, k] of [["st-pre", "pre"], ["st-post", "post"], ["st-sens", "sens"], ["st-sync", "syncMs"]]) {
      $("#" + id).addEventListener("input", (e) => { s[k] = +e.target.value; labels(); saveSettings(); });
    }
    $("#st-mirror").addEventListener("change", (e) => {
      s.mirror = e.target.checked; saveSettings();
      if (S.src && S.src.kind === "camera") S.src.el.style.transform = s.mirror ? "scaleX(-1)" : "";
    });
    $("#st-listen").addEventListener("change", (e) => { s.listen = e.target.checked; saveSettings(); if (S.listenGain) S.listenGain.gain.value = s.listen ? 1 : 0; });
    listDevices();
  }

  async function listDevices() {
    const sel = S.root && $("#st-dev");
    if (!sel || !navigator.mediaDevices?.enumerateDevices) return;
    try {
      const cams = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === "videoinput" && d.deviceId);
      sel.innerHTML = `<option value="">Back camera (default)</option>` + cams.map((d, i) =>
        `<option value="${esc(d.deviceId)}">${esc(d.label || `Camera ${i + 1}`)}</option>`).join("");
      sel.value = cams.some((d) => d.deviceId === S.set.deviceId) ? S.set.deviceId : "";
    } catch { /* ignore */ }
  }

  // ---------- sources ----------
  function stageError(msg) {
    const e = $("#st-err");
    if (e) e.textContent = msg; else toast(msg);
  }

  const videoReady = (el) => new Promise((res) => {
    if (el.videoWidth) return res();
    const done = () => res();
    el.addEventListener("loadedmetadata", done, { once: true });
    setTimeout(done, 4000);
  });

  async function startCamera() {
    if (!navigator.mediaDevices?.getUserMedia) {
      return stageError(window.isSecureContext ? "This browser can't use the camera." : "The camera only works on https:// pages or localhost.");
    }
    stageError("Starting the camera…");
    const s = S.set;
    const long = Math.max(1280, WIDTHS[s.quality]);
    const video = { width: { ideal: long }, height: { ideal: Math.round(long * 9 / 16) }, frameRate: { ideal: s.fps } };
    if (s.deviceId) video.deviceId = { exact: s.deviceId }; else video.facingMode = { ideal: "environment" };
    // Noise suppression and auto gain would flatten the click of impact, so they're off.
    const audio = { echoCancellation: false, noiseSuppression: false, autoGainControl: false };
    let stream, mic = true;
    try {
      stream = await navigator.mediaDevices.getUserMedia({ video, audio });
    } catch (e) {
      if (e.name === "OverconstrainedError" && s.deviceId) { s.deviceId = ""; saveSettings(); return startCamera(); }
      try { stream = await navigator.mediaDevices.getUserMedia({ video }); mic = false; } catch (e2) {
        return stageError(e2.name === "NotAllowedError" ? "Camera access was blocked. Allow it in your browser's site settings, then try again."
          : e2.name === "NotFoundError" ? "No camera found." : `Couldn't start the camera (${e2.name}).`);
      }
    }
    const el = document.createElement("video");
    el.playsInline = true; el.muted = true; el.autoplay = true; el.srcObject = stream;
    await el.play().catch(() => {});
    await videoReady(el);
    el.addEventListener("resize", () => { if (S.src && S.src.el === el) { S.src.w = el.videoWidth; S.src.h = el.videoHeight; if (S.mode === "live") renderStage(); } });
    setSource({ kind: "camera", el, w: el.videoWidth || 1280, h: el.videoHeight || 720, stop: () => stream.getTracks().forEach((t) => t.stop()) });
    if (mic && stream.getAudioTracks().length) await startAudio("mic", new MediaStream(stream.getAudioTracks()));
    else toast("No microphone: tap Save last swing after each shot");
    renderUnder();
    listDevices();
  }

  async function startFile(file) {
    const el = document.createElement("video");
    el.playsInline = true; el.preload = "auto"; el.src = URL.createObjectURL(file);
    await videoReady(el);
    if (!el.videoWidth) { URL.revokeObjectURL(el.src); return stageError("That file couldn't be played in this browser."); }
    setSource({ kind: "file", el, w: el.videoWidth, h: el.videoHeight, stop: () => { el.pause(); URL.revokeObjectURL(el.src); } });
    await startAudio("file", el);
    el.addEventListener("ended", () => { toast("End of video"); if (S.mode === "live") renderUnder(); });
    await el.play().catch(() => toast("Press Play to start the video"));
    renderUnder();
  }

  async function startDemo() {
    const ac = audioContext();
    if (!ac) return stageError("This browser has no Web Audio.");
    await ac.resume().catch(() => {});
    const c = document.createElement("canvas");
    c.width = 960; c.height = 540;
    const input = ac.createGain();
    const sr = ac.sampleRate;
    const noise = ac.createBuffer(1, sr * 2, sr);
    const nd = noise.getChannelData(0);
    for (let i = 0; i < nd.length; i++) nd[i] = Math.random() * 2 - 1;
    const bg = ac.createBufferSource(); bg.buffer = noise; bg.loop = true;
    const bgGain = ac.createGain(); bgGain.gain.value = 0.004;
    bg.connect(bgGain).connect(input); bg.start();
    const strike = () => {
      const b = ac.createBuffer(1, Math.round(sr * 0.05), sr), d = b.getChannelData(0);
      for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * Math.exp(-i / (sr * 0.006)) * 0.7;
      const s = ac.createBufferSource(); s.buffer = b; s.connect(input); s.start();
    };
    const demo = { t0: performance.now(), phase: 0, raf: 0 };
    const loop = (now) => {
      demo.raf = requestAnimationFrame(loop);
      const t = ((now - demo.t0) / 1000) % 6;
      if (demo.phase < 2.8 && t >= 2.8) strike();   // the "click" of impact goes through the real detector
      demo.phase = t;
      drawDemo(c.getContext("2d"), t);
      grab(c, now);
    };
    setSource({ kind: "demo", el: c, w: 960, h: 540, stop: () => { cancelAnimationFrame(demo.raf); try { bg.stop(); } catch { /* stopped */ } } });
    await startAudio("demo", input);
    demo.raf = requestAnimationFrame(loop);
    renderUnder();
  }

  function setSource(src) {
    stopSource();
    S.src = src; S.captureOn = true; S.ring = []; S.env = []; S.lastTrig = -1e9; S.nextGrab = 0;
    S.startedAt = S.startedAt || new Date();
    if (src.el.tagName === "VIDEO") grabLoop(src.el);
    keepAwake();
    if (S.mode === "live") renderStage(); else renderMini();
    renderSession();
  }

  function stopSource() {
    const src = S.src;
    if (!src) return;
    for (const p of S.pending.slice()) finalize(p);   // keep swings that were still waiting for their follow-through
    S.src = null; S.captureOn = false;
    try { src.stop(); } catch { /* already stopped */ }
    src.el.remove();
    if (S.det) { S.det.stop(); S.det = null; }
    S.listenGain = null; S.ring = []; S.env = []; S.enc = 0;
    if (S.wake) { S.wake.release().catch(() => {}); S.wake = null; }
    if (S.root) renderMini();
  }

  async function keepAwake() {
    try { if (navigator.wakeLock && !S.wake) { S.wake = await navigator.wakeLock.request("screen"); S.wake.addEventListener("release", () => { S.wake = null; }); } } catch { /* not allowed */ }
  }

  // ---------- frame capture ----------
  function grabLoop(el) {
    const rvfc = "requestVideoFrameCallback" in HTMLVideoElement.prototype;
    const step = (now, meta) => {
      if (!S.src || S.src.el !== el) return;
      if (!el.paused) {
        const ct = meta && meta.captureTime;
        grab(el, ct && Math.abs(ct - performance.now()) < 1000 ? ct : performance.now());
      }
      if (rvfc) el.requestVideoFrameCallback(step); else requestAnimationFrame(step);
    };
    if (rvfc) el.requestVideoFrameCallback(step); else requestAnimationFrame(step);
  }

  function grab(el, t) {
    if (!S.captureOn || !S.src) return;
    // Aim for the chosen frame rate on a schedule, with some slack, so a 34 Hz source still gives ~30 fps.
    const interval = 1000 / S.set.fps;
    if (t < S.nextGrab - interval * 0.45 || S.enc > 3) return;   // drop frames rather than fall behind
    const sw = el.videoWidth || el.width, sh = el.videoHeight || el.height;
    if (!sw || !sh) return;
    const w = Math.min(WIDTHS[S.set.quality], sw), h = Math.round((w * sh) / sw);
    const c = S.grabCanvas || (S.grabCanvas = document.createElement("canvas"));
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
    const g = c.getContext("2d");
    if (S.src.kind === "camera" && S.set.mirror) g.setTransform(-1, 0, 0, 1, w, 0); else g.setTransform(1, 0, 0, 1, 0, 0);
    g.drawImage(el, 0, 0, w, h);
    S.nextGrab = t - S.nextGrab < interval ? S.nextGrab + interval : t + interval;
    S.enc++;
    c.toBlob((b) => {
      S.enc--;
      if (!b || !S.captureOn) return;
      S.ring.push({ t, blob: b, w, h });
      const keep = t - (S.set.pre + S.set.post + 2) * 1000;
      let i = 0;
      while (i < S.ring.length && S.ring[i].t < keep) i++;
      if (i) S.ring.splice(0, i);
    }, "image/jpeg", 0.8);
  }

  // ---------- impact detection ----------
  function audioContext() {
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return null;
    return S.ac || (S.ac = new AC());
  }

  async function startAudio(kind, arg) {
    const ac = audioContext();
    if (!ac) return;
    if (ac.state !== "running") await ac.resume().catch(() => {});
    const nodes = [];
    let input;
    if (kind === "mic") input = ac.createMediaStreamSource(arg);
    else if (kind === "file") {
      input = ac.createMediaElementSource(arg);
      const g = ac.createGain(); g.gain.value = S.set.listen ? 1 : 0;
      input.connect(g).connect(ac.destination);
      nodes.push(g); S.listenGain = g;
    } else input = arg;
    // Impact is a sharp, bright click; a high-pass filter ignores voices, wind and footsteps.
    const hp = ac.createBiquadFilter(); hp.type = "highpass"; hp.frequency.value = 1500; hp.Q.value = 0.7;
    const sink = ac.createGain(); sink.gain.value = 0; sink.connect(ac.destination);
    input.connect(hp);
    nodes.push(input, hp, sink);
    let node = null, poll = 0;
    try {
      if (!ac.audioWorklet) throw new Error("no worklet");
      if (!S.workletReady) {
        const url = URL.createObjectURL(new Blob([WORKLET], { type: "text/javascript" }));
        await ac.audioWorklet.addModule(url);
        URL.revokeObjectURL(url);
        S.workletReady = true;
      }
      node = new AudioWorkletNode(ac, "golfie-peak");
      node.port.onmessage = (e) => onBlocks(e.data);
      hp.connect(node).connect(sink);
      nodes.push(node);
    } catch {
      const an = ac.createAnalyser(); an.fftSize = 1024;
      hp.connect(an); nodes.push(an);
      const buf = new Float32Array(an.fftSize);
      const loop = () => {
        an.getFloatTimeDomainData(buf);
        let pk = 0, ss = 0;
        for (const v of buf) { const a = Math.abs(v); if (a > pk) pk = a; ss += v * v; }
        onBlocks([ac.currentTime, pk, Math.sqrt(ss / buf.length)]);
        poll = requestAnimationFrame(loop);
      };
      poll = requestAnimationFrame(loop);
    }
    S.det = {
      stop() {
        cancelAnimationFrame(poll);
        if (node) node.port.onmessage = null;
        for (const n of nodes) { try { n.disconnect(); } catch { /* fine */ } }
      },
    };
  }

  function threshold() {
    const s = S.set.sens / 100;
    return Math.max(0.3 - 0.29 * s, S.floor * (30 - 24 * s));
  }

  function onBlocks(a) {
    const ac = S.ac;
    if (!ac || !S.captureOn) return;
    const nowP = performance.now(), nowA = ac.currentTime, thr = threshold();
    for (let k = 0; k + 2 < a.length; k += 3) {
      const t = a[k], pk = a[k + 1], rms = a[k + 2];
      const tp = nowP - (nowA - t) * 1000 - S.set.syncMs;
      S.env.push({ t: tp, v: pk });
      let avg = 0;
      for (const v of S.recent) avg += v;
      avg = S.recent.length ? avg / S.recent.length : 0;
      S.recent.push(pk);
      if (S.recent.length > 16) S.recent.shift();
      if (pk > S.level) S.level = pk;
      if (pk > thr && pk > avg * 3) { if (S.set.auto) trigger(tp, "sound"); }
      else if (pk < thr * 0.5) S.floor = Math.max(2e-4, S.floor * 0.997 + rms * 0.003);
    }
    const keep = nowP - (S.set.pre + S.set.post + 3) * 1000;
    let i = 0;
    while (i < S.env.length && S.env[i].t < keep) i++;
    if (i) S.env.splice(0, i);
  }

  function trigger(impact, how) {
    if (!S.captureOn) return;
    if (impact - S.lastTrig < Math.max(1800, S.set.post * 1000)) return;
    S.lastTrig = impact;
    flash();
    const p = { impact, how, timer: 0 };
    p.timer = setTimeout(() => finalize(p), Math.max(0, impact + S.set.post * 1000 + 350 - performance.now()));
    S.pending.push(p);
    const st = S.root && $("#st-status");
    if (st) st.textContent = how === "sound" ? "Impact heard, saving…" : "Saving…";
  }

  // "Save last swing": use the loudest strike in the recent window as impact, or assume it just happened.
  function markNow() {
    if (!S.src) return;
    const now = performance.now(), win = (S.set.pre + S.set.post) * 1000;
    let best = null;
    for (const e of S.env) if (e.t >= now - win && (!best || e.v > best.v)) best = e;
    const heard = best && best.v > Math.max(0.03, S.floor * 6);
    S.lastTrig = -1e9;
    trigger(heard ? best.t : now - S.set.post * 1000, heard ? "sound" : "manual");
  }

  function finalize(p) {
    clearTimeout(p.timer);
    S.pending = S.pending.filter((x) => x !== p);
    const a = p.impact - S.set.pre * 1000, b = p.impact + S.set.post * 1000;
    const frames = S.ring.filter((f) => f.t >= a && f.t <= b).sort((x, y) => x.t - y.t);
    const st = S.root && $("#st-status");
    if (st) st.textContent = S.det ? "Listening for impact" : "No sound: use Save last swing";
    if (frames.length < 8) { toast("Not enough video for that swing"); return; }
    let key = frames[0];
    for (const f of frames) if (Math.abs(f.t - p.impact) < Math.abs(key.t - p.impact)) key = f;
    const clip = {
      id: uid(), n: S.nextN++, frames, impactT: p.impact, offset: 0, t0: frames[0].t, t1: frames[frames.length - 1].t,
      w: frames[0].w, h: frames[0].h, wave: S.env.filter((e) => e.t >= a && e.t <= b).map((e) => [e.t, e.v]),
      at: new Date(), how: p.how, star: false, note: "", drill: S.drill, thumb: URL.createObjectURL(key.blob),
      bytes: frames.reduce((s, f) => s + f.blob.size, 0),
    };
    S.clips.push(clip);
    toast(`Swing ${clip.n} saved`);
    const total = S.clips.reduce((s, c) => s + c.bytes, 0);
    if (total > 1.5e9) setTimeout(() => toast("This session is using a lot of memory. Delete swings you don't need."), 2400);
    if (S.root && S.set.replay) {
      S.sel = clip.id; S.mode = "review"; S.pos = clip.t0 - imp(clip); S.playing = true;
      renderMode();
    } else if (S.root && S.mode === "compare" && S.clips.length === 2) renderMode();
    renderSession();
  }

  // ---------- clips ----------
  function openClip(id) {
    S.sel = id; S.pos = 0; S.playing = false;
    if (S.mode !== "review") { S.mode = "live"; setMode("review"); } else { renderStage(); renderUnder(); }
    renderSession();
  }

  function deleteClip(clip) {
    URL.revokeObjectURL(clip.thumb);
    purge(clip);
    S.clips = S.clips.filter((c) => c !== clip);
    if (S.sel === clip.id) S.sel = null;
    if (S.cmpA === clip.id) S.cmpA = null;
    if (S.cmpB === clip.id) S.cmpB = null;
    if (S.mode === "compare") { const m = "compare"; S.mode = "live"; setMode(m); } else if (S.mode === "review") renderMode();
    renderSession();
  }

  function endSession() {
    const n = S.clips.length;
    if (!n || !confirm(`Delete all ${n} swing${n === 1 ? "" : "s"} from this session? This can't be undone.`)) return;
    for (const c of S.clips) URL.revokeObjectURL(c.thumb);
    purge(null);
    S.clips = []; S.nextN = 1; S.sel = S.cmpA = S.cmpB = null; S.playing = false;
    S.startedAt = S.src ? new Date() : null;
    S.mode = "live";
    renderMode(); renderSession();
    toast("Session ended. All videos deleted.");
  }

  // ---------- playback ----------
  function range() {
    if (S.mode === "review") { const c = current(); return c ? [c.t0 - imp(c), c.t1 - imp(c)] : [0, 0]; }
    const a = clipById(S.cmpA), b = clipById(S.cmpB);
    if (!a || !b) return [0, 0];
    return [Math.max(a.t0 - imp(a), b.t0 - imp(b)), Math.min(a.t1 - imp(a), b.t1 - imp(b))];
  }
  const refClip = () => (S.mode === "review" ? current() : clipById(S.cmpA));

  function togglePlay() {
    const [lo, hi] = range();
    if (!S.playing && S.pos >= hi - 1) S.pos = lo;
    S.playing = !S.playing;
  }

  function step(dir) {
    const c = refClip();
    if (!c) return;
    const i = clamp(indexAt(c, imp(c) + S.pos) + dir, 0, c.frames.length - 1);
    S.pos = c.frames[i].t - imp(c);
    S.playing = false;
  }

  function tick(now) {
    S.raf = requestAnimationFrame(tick);
    const dt = Math.min(100, now - S.lastTick);
    S.lastTick = now;
    if (S.mode !== "live") {
      const [lo, hi] = range();
      if (S.playing) {
        S.pos += dt * S.speed;
        if (S.pos > hi) { if (S.loop) S.pos = lo; else { S.pos = hi; S.playing = false; } }
      }
      S.pos = clamp(S.pos, lo, hi);
      for (const p of S.panels) drawPanel(p);
      drawScrub();
      if (S.playShown !== S.playing) {
        const b = $("#st-play");
        if (b) { b.textContent = S.playing ? "❚❚" : "▶"; b.setAttribute("aria-label", S.playing ? "Pause" : "Play"); }
        S.playShown = S.playing;
      }
    }
    for (const o of S.overlays) drawOverlay(o);
    drawMeter();
  }

  function drawPanel(p) {
    const { canvas, clip, ghost } = p;
    const i = indexAt(clip, imp(clip) + S.pos);
    const bmp = bitmap(clip, i);
    for (let k = 1; k <= 5; k++) bitmap(clip, i + k);
    let g = null, gi = -1;
    if (ghost) { gi = indexAt(ghost, imp(ghost) + S.pos); g = bitmap(ghost, gi); for (let k = 1; k <= 5; k++) bitmap(ghost, gi + k); }
    if (!bmp || (ghost && !g)) return;
    const key = clip.id + i + (ghost ? ghost.id + gi : "");
    if (canvas._key === key) return;
    canvas._key = key;
    const ctx = canvas.getContext("2d");
    ctx.globalAlpha = 1;
    ctx.drawImage(bmp, 0, 0, canvas.width, canvas.height);
    if (g) { ctx.globalAlpha = 0.5; ctx.drawImage(g, 0, 0, canvas.width, canvas.height); ctx.globalAlpha = 1; }
  }

  function bindScrub(cv) {
    let down = false;
    const set = (e) => {
      const r = cv.getBoundingClientRect(), [lo, hi] = range();
      S.pos = lo + clamp((e.clientX - r.left) / r.width, 0, 1) * (hi - lo);
      S.playing = false;
    };
    cv.addEventListener("pointerdown", (e) => { down = true; cv.setPointerCapture(e.pointerId); set(e); });
    cv.addEventListener("pointermove", (e) => { if (down) set(e); });
    cv.addEventListener("pointerup", () => { down = false; });
    cv.addEventListener("pointercancel", () => { down = false; });
  }

  function drawScrub() {
    const cv = S.root && $("#st-scrub");
    const c = refClip();
    if (!cv || !c) return;
    const dpr = window.devicePixelRatio || 1, W = Math.round(cv.clientWidth * dpr), H = Math.round(cv.clientHeight * dpr);
    if (!W || !H) return;
    const [lo, hi] = range();
    const key = [W, H, c.id, c.offset, S.pos.toFixed(1), lo.toFixed(1), hi.toFixed(1), S.mode].join("|");
    if (cv._key === key) return;
    cv._key = key;
    if (cv.width !== W) cv.width = W;
    if (cv.height !== H) cv.height = H;
    const g = cv.getContext("2d");
    g.clearRect(0, 0, W, H);
    const x = (rel) => ((rel - lo) / (hi - lo || 1)) * W;
    // sound waveform: the tall spike is impact
    const waves = S.mode === "review" ? [[c, "rgba(255,255,255,.4)"]] : [[c, "rgba(77,222,133,.55)"], [clipById(S.cmpB), "rgba(255,217,61,.45)"]];
    waves.forEach(([clip, color], n) => {
      if (!clip || !clip.wave.length) return;
      const max = clip.wave.reduce((m, [, v]) => Math.max(m, v), 1e-4);
      const bars = new Float32Array(W);
      for (const [t, v] of clip.wave) { const px = Math.floor(x(t - imp(clip))); if (px >= 0 && px < W) bars[px] = Math.max(bars[px], v / max); }
      g.fillStyle = color;
      const half = waves.length > 1 ? H / 2 : H, top = n * half;
      for (let px = 0; px < W; px++) if (bars[px] > 0.02) { const h = Math.max(1, Math.sqrt(bars[px]) * (half - 8 * dpr)); g.fillRect(px, top + (half - h) / 2, Math.max(1, dpr), h); }
    });
    // impact marker
    const ix = x(0);
    g.fillStyle = "#4DDE85";
    g.fillRect(ix - dpr, 0, 2 * dpr, H);
    g.font = `700 ${10 * dpr}px ui-rounded, system-ui, sans-serif`;
    g.fillText("IMPACT", Math.min(W - 44 * dpr, ix + 4 * dpr), 12 * dpr);
    // playhead
    const px = x(S.pos);
    g.fillStyle = "#fff";
    g.fillRect(px - dpr, 0, 2 * dpr, H);
    g.beginPath(); g.arc(px, H - 6 * dpr, 5 * dpr, 0, Math.PI * 2); g.fill();
    const t = $("#st-time");
    if (t) {
      const i = indexAt(c, imp(c) + S.pos);
      t.textContent = `${S.pos >= 0 ? "+" : "−"}${(Math.abs(S.pos) / 1000).toFixed(2)} s from impact · frame ${i + 1}/${c.frames.length}`;
    }
  }

  function drawMeter() {
    const lv = S.root && $("#st-level");
    if (!lv) return;
    const pos = (v) => clamp((20 * Math.log10(Math.max(v, 1e-5)) + 60) / 60, 0, 1) * 100;
    lv.style.width = pos(S.level) + "%";
    $("#st-thr").style.left = pos(threshold()) + "%";
    S.level *= 0.85;
  }

  // ---------- drawings ----------
  function snapshot() { S.undo.push(JSON.stringify(S.shapes)); if (S.undo.length > 80) S.undo.shift(); S.redo = []; }
  function restore(json) {
    const selId = S.selected && S.selected.id;
    S.shapes = JSON.parse(json);
    S.selected = S.shapes.find((s) => s.id === selId) || null;
  }
  function undo() { if (!S.undo.length) return; S.redo.push(JSON.stringify(S.shapes)); restore(S.undo.pop()); S.draft = null; }
  function redo() { if (!S.redo.length) return; S.undo.push(JSON.stringify(S.shapes)); restore(S.redo.pop()); }
  function deleteSelected() {
    if (!S.selected) return;
    snapshot();
    S.shapes = S.shapes.filter((s) => s !== S.selected);
    S.selected = null;
  }
  function commit(d) {
    snapshot();
    const s = { id: d.id, kind: d.kind, color: d.color, width: d.width, pts: d.pts.map((p) => [p[0], p[1]]) };
    S.shapes.push(s);
    S.selected = s;
  }

  function bindOverlay(cv) {
    const norm = (e) => { const r = cv.getBoundingClientRect(); return [clamp((e.clientX - r.left) / r.width, 0, 1), clamp((e.clientY - r.top) / r.height, 0, 1)]; };
    const px = (a, b) => { const r = cv.getBoundingClientRect(); return Math.hypot((a[0] - b[0]) * r.width, (a[1] - b[1]) * r.height); };
    const tolOf = (e) => (e.pointerType === "touch" ? 22 : 12);

    function hitHandle(p, tol) {
      for (let i = S.shapes.length - 1; i >= 0; i--) {
        const s = S.shapes[i];
        if (s.kind === "free") continue;
        for (let j = 0; j < s.pts.length; j++) if (px(s.pts[j], p) < tol) return { s, j };
      }
      return null;
    }
    function segDist(p, a, b) {
      const r = cv.getBoundingClientRect();
      const P = [p[0] * r.width, p[1] * r.height], A = [a[0] * r.width, a[1] * r.height], B = [b[0] * r.width, b[1] * r.height];
      const dx = B[0] - A[0], dy = B[1] - A[1], L = dx * dx + dy * dy;
      const t = L ? clamp(((P[0] - A[0]) * dx + (P[1] - A[1]) * dy) / L, 0, 1) : 0;
      return Math.hypot(P[0] - (A[0] + t * dx), P[1] - (A[1] + t * dy));
    }
    function hitShape(p, tol) {
      const r = cv.getBoundingClientRect();
      for (let i = S.shapes.length - 1; i >= 0; i--) {
        const s = S.shapes[i], q = s.pts;
        let d = Infinity;
        if (s.kind === "line") d = segDist(p, q[0], q[1]);
        else if (s.kind === "angle") d = Math.min(segDist(p, q[1], q[0]), segDist(p, q[1], q[2]));
        else if (s.kind === "circle") d = Math.abs(px(p, q[0]) - px(q[1], q[0]));
        else if (s.kind === "box") { const [a, b] = q, c = [b[0], a[1]], e = [a[0], b[1]]; d = Math.min(segDist(p, a, c), segDist(p, c, b), segDist(p, b, e), segDist(p, e, a)); }
        else if (s.kind === "vline") d = Math.abs(p[0] - q[0][0]) * r.width;
        else if (s.kind === "hline") d = Math.abs(p[1] - q[0][1]) * r.height;
        else if (s.kind === "free") for (let k = 1; k < q.length; k++) d = Math.min(d, segDist(p, q[k - 1], q[k]));
        if (d < tol) return s;
      }
      return null;
    }

    cv.addEventListener("pointerdown", (e) => {
      e.preventDefault();
      cv.setPointerCapture(e.pointerId);
      if (!S.showShapes) { S.showShapes = true; renderTools(); }
      const p = norm(e), tol = tolOf(e);
      if (S.draft && S.draft.kind === "angle") { S.draft.pts[S.draft.pts.length - 1] = p; S.draft.down = true; return; }
      const h = hitHandle(p, tol);
      if (h) { S.selected = h.s; S.drag = { kind: "handle", s: h.s, j: h.j, before: JSON.stringify(S.shapes) }; return; }
      if (S.tool === "select") {
        const s = hitShape(p, tol);
        S.selected = s;
        if (s) S.drag = { kind: "move", s, last: p, before: JSON.stringify(S.shapes) };
        return;
      }
      S.selected = null;
      const base = { id: uid(), kind: S.tool, color: S.color, width: S.width };
      if (S.tool === "vline" || S.tool === "hline") { commit({ ...base, pts: [p] }); return; }
      S.draft = { ...base, pts: S.tool === "free" ? [p] : [p, p], stage: 1, down: true };
    });
    cv.addEventListener("pointermove", (e) => {
      const p = norm(e);
      if (S.drag) {
        const s = S.drag.s;
        if (S.drag.kind === "handle") s.pts[S.drag.j] = p;
        else { const dx = p[0] - S.drag.last[0], dy = p[1] - S.drag.last[1]; s.pts = s.pts.map(([x, y]) => [x + dx, y + dy]); S.drag.last = p; }
        return;
      }
      const d = S.draft;
      if (!d) return;
      if (d.kind === "free") { if (d.down && px(d.pts[d.pts.length - 1], p) > 2) d.pts.push(p); }
      else if (d.down || d.kind === "angle") d.pts[d.pts.length - 1] = p;
    });
    const up = () => {
      if (S.drag) {
        if (S.drag.before !== JSON.stringify(S.shapes)) { S.undo.push(S.drag.before); S.redo = []; }
        S.drag = null;
        return;
      }
      const d = S.draft;
      if (!d) return;
      d.down = false;
      if (d.kind === "free") { if (d.pts.length > 2) commit(d); S.draft = null; return; }
      if (d.kind === "angle") {
        // Angle: drag (or tap) the first arm, then tap where the second arm ends.
        if (d.pts.length === 2) {
          if (d.stage === 1 && px(d.pts[0], d.pts[1]) < 6) { d.stage = 2; return; }
          d.pts.push([d.pts[1][0], d.pts[1][1]]); d.stage = 3; return;
        }
        commit(d); S.draft = null; return;
      }
      if (px(d.pts[0], d.pts[1]) >= 6) commit(d);
      S.draft = null;
    };
    cv.addEventListener("pointerup", up);
    cv.addEventListener("pointercancel", () => { S.drag = null; if (S.draft && S.draft.kind !== "angle") S.draft = null; });
  }

  function drawOverlay(o) {
    const cv = o.canvas;
    const dpr = window.devicePixelRatio || 1, W = Math.round(cv.clientWidth * dpr), H = Math.round(cv.clientHeight * dpr);
    if (!W || !H) return;
    if (cv.width !== W) cv.width = W;
    if (cv.height !== H) cv.height = H;
    const g = cv.getContext("2d");
    g.clearRect(0, 0, W, H);
    if (S.showShapes) drawShapes(g, W, H, dpr, o.interactive);
  }

  function drawShapes(g, W, H, k, withUI) {
    for (const s of S.shapes) drawShape(g, s, W, H, k, withUI && s === S.selected);
    if (withUI && S.draft) drawShape(g, S.draft, W, H, k, false);
  }

  function drawShape(g, s, W, H, k, selected) {
    const P = s.pts.map(([x, y]) => [x * W, y * H]);
    g.save();
    g.strokeStyle = s.color; g.fillStyle = s.color;
    g.lineWidth = s.width * k; g.lineCap = "round"; g.lineJoin = "round";
    g.shadowColor = "rgba(0,0,0,.6)"; g.shadowBlur = 3 * k;
    const seg = (a, b) => { g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]); g.stroke(); };
    const label = (x, y, text) => {
      g.save();
      g.shadowBlur = 0;
      g.font = `700 ${13 * k}px ui-rounded, system-ui, sans-serif`;
      const w = g.measureText(text).width + 12 * k, h = 20 * k;
      x = clamp(x, w / 2, W - w / 2); y = clamp(y, h / 2, H - h / 2);
      g.fillStyle = "rgba(0,0,0,.7)";
      g.beginPath(); g.roundRect ? g.roundRect(x - w / 2, y - h / 2, w, h, 6 * k) : g.rect(x - w / 2, y - h / 2, w, h); g.fill();
      g.fillStyle = s.color; g.textAlign = "center"; g.textBaseline = "middle";
      g.fillText(text, x, y + k);
      g.restore();
    };
    switch (s.kind) {
      case "line": {
        seg(P[0], P[1]);
        let deg = Math.abs((Math.atan2(P[1][1] - P[0][1], P[1][0] - P[0][0]) * 180) / Math.PI);
        if (deg > 90) deg = 180 - deg;
        if (Math.hypot(P[1][0] - P[0][0], P[1][1] - P[0][1]) > 30 * k) label((P[0][0] + P[1][0]) / 2, (P[0][1] + P[1][1]) / 2 - 16 * k, `${deg.toFixed(0)}°`);
        break;
      }
      case "angle": {
        seg(P[1], P[0]);
        if (P[2]) {
          seg(P[1], P[2]);
          const a1 = Math.atan2(P[0][1] - P[1][1], P[0][0] - P[1][0]), a2 = Math.atan2(P[2][1] - P[1][1], P[2][0] - P[1][0]);
          let diff = Math.abs(a2 - a1);
          if (diff > Math.PI) diff = 2 * Math.PI - diff;
          const ccw = ((a2 - a1 + 2 * Math.PI) % (2 * Math.PI)) > Math.PI;
          g.lineWidth = Math.max(1.5, s.width - 1) * k;
          g.beginPath(); g.arc(P[1][0], P[1][1], 24 * k, a1, a2, ccw); g.stroke();
          const mid = a1 + (ccw ? -1 : 1) * diff / 2;
          label(P[1][0] + Math.cos(mid) * 46 * k, P[1][1] + Math.sin(mid) * 46 * k, `${((diff * 180) / Math.PI).toFixed(0)}°`);
        }
        break;
      }
      case "circle": {
        const r = Math.hypot(P[1][0] - P[0][0], P[1][1] - P[0][1]);
        g.beginPath(); g.arc(P[0][0], P[0][1], r, 0, Math.PI * 2); g.stroke();
        g.beginPath(); g.arc(P[0][0], P[0][1], 2 * k, 0, Math.PI * 2); g.fill();
        break;
      }
      case "box":
        g.strokeRect(Math.min(P[0][0], P[1][0]), Math.min(P[0][1], P[1][1]), Math.abs(P[1][0] - P[0][0]), Math.abs(P[1][1] - P[0][1]));
        break;
      case "vline": g.setLineDash([8 * k, 6 * k]); seg([P[0][0], 0], [P[0][0], H]); break;
      case "hline": g.setLineDash([8 * k, 6 * k]); seg([0, P[0][1]], [W, P[0][1]]); break;
      case "free":
        g.beginPath(); P.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); g.stroke();
        break;
    }
    if (selected) {
      g.setLineDash([]); g.shadowBlur = 0;
      const handles = s.kind === "free" ? [P[0]] : P;
      for (const [x, y] of handles) {
        g.beginPath(); g.arc(x, y, 6.5 * k, 0, Math.PI * 2);
        g.fillStyle = "#fff"; g.fill();
        g.lineWidth = 2 * k; g.strokeStyle = s.color; g.stroke();
      }
    }
    g.restore();
  }

  // ---------- demo source ----------
  function drawDemo(g, t) {
    const W = 960, H = 540, ground = H * 0.82;
    const sky = g.createLinearGradient(0, 0, 0, H);
    sky.addColorStop(0, "#27384a"); sky.addColorStop(0.55, "#3b5668"); sky.addColorStop(0.551, "#2f6b3e"); sky.addColorStop(1, "#22552f");
    g.fillStyle = sky; g.fillRect(0, 0, W, H);
    g.fillStyle = "rgba(255,255,255,.08)";
    for (let i = 0; i < 5; i++) g.fillRect(80 + i * 190, H * 0.53, 4, 18);
    g.fillStyle = "#1b4527"; g.fillRect(W * 0.3, ground - 4, W * 0.4, 30);
    const ease = (u) => (u <= 0 ? 0 : u >= 1 ? 1 : u * u * (3 - 2 * u));
    let th;
    if (t < 1.5) th = 0.03 * Math.sin(t * 6);
    else if (t < 2.5) th = -2.5 * ease((t - 1.5) / 1.0);
    else if (t < 2.8) { const u = (t - 2.5) / 0.3; th = -2.5 * (1 - u * u); }
    else if (t < 3.4) th = 2.7 * Math.sin(((t - 2.8) / 0.6) * (Math.PI / 2));
    else if (t < 4.6) th = 2.7;
    else th = 2.7 * (1 - ease((t - 4.6) / 1.4));
    const sx = W / 2 + 6 * Math.sin(th), sy = H * 0.4, hipY = H * 0.6;
    g.strokeStyle = "#e9e9e9"; g.lineWidth = 9; g.lineCap = "round";
    const line = (a, b, c, d) => { g.beginPath(); g.moveTo(a, b); g.lineTo(c, d); g.stroke(); };
    line(W / 2 - 46, ground, W / 2 - 12, hipY); line(W / 2 + 46, ground, W / 2 + 12, hipY);
    line(W / 2, hipY, sx, sy);
    g.fillStyle = "#e9e9e9"; g.beginPath(); g.arc(sx, H * 0.31, 22, 0, Math.PI * 2); g.fill();
    const hx = sx + 120 * Math.sin(th), hy = sy + 120 * Math.cos(th);
    g.lineWidth = 7; line(sx - 18, sy, hx, hy); line(sx + 18, sy, hx, hy);
    g.strokeStyle = "#b9c0c8"; g.lineWidth = 4;
    const cx = hx + 118 * Math.sin(th * 1.15), cy = hy + 118 * Math.cos(th * 1.15);
    line(hx, hy, cx, cy);
    g.fillStyle = "#fff";
    if (t < 2.8 || t > 5.4) { g.beginPath(); g.arc(W / 2 + 8, ground - 6, 6, 0, Math.PI * 2); g.fill(); }
    else { const u = t - 2.8, bx = W / 2 + 8 + u * 900, by = ground - 6 - u * 520 + u * u * 160; if (bx < W) { g.beginPath(); g.arc(bx, by, 6, 0, Math.PI * 2); g.fill(); } }
    g.fillStyle = "rgba(255,255,255,.6)"; g.font = "700 16px ui-rounded, system-ui, sans-serif";
    g.fillText("DEMO", 18, 30);
  }

  // ---------- export ----------
  async function exportClip(clip, btn) {
    const types = ["video/mp4;codecs=avc1.42E01E", "video/mp4", "video/webm;codecs=vp9", "video/webm;codecs=vp8", "video/webm"];
    const type = window.MediaRecorder && types.find((t) => MediaRecorder.isTypeSupported(t));
    const c = document.createElement("canvas");
    c.width = clip.w; c.height = clip.h;
    if (!type || !c.captureStream) { alert("This browser can't save videos. Try Chrome, Edge or Safari."); return; }
    const label = btn.textContent, slow = 1 / S.speed;
    btn.disabled = true; btn.textContent = "Saving…";
    try {
      const g = c.getContext("2d");
      const rec = new MediaRecorder(c.captureStream(), { mimeType: type, videoBitsPerSecond: 8e6 });
      const chunks = [];
      rec.ondataavailable = (e) => { if (e.data.size) chunks.push(e.data); };
      const stopped = new Promise((r) => { rec.onstop = r; });
      const draw = async (i) => {
        const b = await createImageBitmap(clip.frames[i].blob);
        g.drawImage(b, 0, 0, c.width, c.height); b.close();
        if (S.showShapes && S.shapes.length) drawShapes(g, c.width, c.height, c.width / 900, false);
      };
      await draw(0);
      rec.start();
      const start = performance.now(), base = clip.frames[0].t;
      for (let i = 1; i < clip.frames.length; i++) {
        const wait = (clip.frames[i].t - base) * slow - (performance.now() - start);
        if (wait > 0) await new Promise((r) => setTimeout(r, wait));
        await draw(i);
        btn.textContent = `Saving… ${Math.round((i / clip.frames.length) * 100)}%`;
      }
      await new Promise((r) => setTimeout(r, 150));
      rec.stop();
      await stopped;
      const blob = new Blob(chunks, { type: type.split(";")[0] });
      const a = document.createElement("a");
      a.href = URL.createObjectURL(blob);
      a.download = `golfie-swing-${clip.n}${S.speed < 1 ? "-slowmo" : ""}.${type.includes("mp4") ? "mp4" : "webm"}`;
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 5000);
    } catch (e) {
      alert(`Couldn't save the video (${e.message || e}).`);
    } finally {
      btn.disabled = false; btn.textContent = label;
    }
  }

  // ---------- feedback ----------
  function toast(msg) {
    const el = S.root && $("#st-toast");
    if (!el) return;
    el.textContent = msg;
    el.classList.add("show");
    clearTimeout(S.toastT);
    S.toastT = setTimeout(() => el.classList.remove("show"), 2200);
  }
  function flash() {
    const el = S.root && $("#st-flash");
    if (!el) return;
    el.classList.remove("go"); void el.offsetWidth; el.classList.add("go");
  }

  function onKey(e) {
    if (e.target.closest && e.target.closest("input, select, textarea")) return;
    const mod = e.metaKey || e.ctrlKey;
    if (mod && e.key.toLowerCase() === "z") { e.preventDefault(); e.shiftKey ? redo() : undo(); return; }
    if (e.key === "Escape") { S.draft = null; S.selected = null; return; }
    if ((e.key === "Delete" || e.key === "Backspace") && S.selected) { e.preventDefault(); deleteSelected(); return; }
    if (S.mode === "live") { if (e.key === " " && S.src) { e.preventDefault(); markNow(); } return; }
    if (e.key === " ") { e.preventDefault(); togglePlay(); }
    else if (e.key === "ArrowLeft") { e.preventDefault(); step(-1); }
    else if (e.key === "ArrowRight") { e.preventDefault(); step(1); }
    else if (e.key.toLowerCase() === "i") { S.pos = 0; S.playing = false; }
  }

  window.GolfieStudio = { mount, unmount, _state: S };
})();
