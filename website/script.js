const $ = query => document.querySelector(query), $$ = query => [...document.querySelectorAll(query)];
const notch = $("#notch"), root = document.documentElement.style, still = matchMedia("(prefers-reduced-motion: reduce)");
const time = seconds => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;

// The notch. It shows, in this order: the hour of the day, the feature being read, what is running, or its eyes.
const panels = Object.fromEntries($$(".panel").map(panel => [panel.dataset.panel, panel]));
const live = new Map(); // call, timer or music, in the order of importance below
let chapter, reading, quiet;
function write([label, detail, color = "#fff"]) {
  $(".line b").textContent = label;
  $(".line span").textContent = detail;
  notch.style.setProperty("--say", color);
}
function set(state, panel) {
  for (const [name, element] of Object.entries(panels)) element.classList.toggle("on", name === panel);
  if (panel) { notch.style.setProperty("--w", `${panels[panel].offsetWidth}px`); notch.style.setProperty("--h", `${panels[panel].offsetHeight}px`); }
  else { notch.style.removeProperty("--w"); notch.style.removeProperty("--h"); }
  notch.dataset.state = state;
  $(".camera").setAttribute("aria-expanded", state === "open");
}
function rest() {
  clearTimeout(quiet); quiet = undefined;
  if (panels[chapter]) return set("open", chapter);
  const now = reading ?? ["call", "timer", "music"].map(name => live.get(name)).find(Boolean);
  if (now) write(now);
  set(now ? "line" : "idle");
}
function say(label, detail, color, seconds = 2.8) {
  if (notch.dataset.state === "open") return; // the open view already shows it
  clearTimeout(quiet);
  write([label, detail, color]);
  set("line");
  quiet = setTimeout(rest, seconds * 1000);
}
function keep(name, line) {
  line ? live.set(name, line) : live.delete(name);
  if (!quiet && notch.dataset.state !== "open") rest();
}
const resized = new ResizeObserver(() => { const on = $(".panel.on"); if (on) notch.style.setProperty("--h", `${on.offsetHeight}px`); });
Object.values(panels).forEach(panel => resized.observe(panel));
const open = () => { clearTimeout(quiet); quiet = undefined; set("open", panels[chapter] ? chapter : "music"); };
notch.addEventListener("pointerenter", event => event.pointerType === "mouse" && open());
notch.addEventListener("pointerleave", event => event.pointerType === "mouse" && rest());
$(".camera").addEventListener("click", event => {
  if (event.detail && matchMedia("(hover: hover)").matches) return; // the pointer already opened it
  notch.dataset.state === "open" ? rest() : open();
});
addEventListener("keydown", event => { if (event.key === "Escape") rest(); });

// Scrolling moves the clock
const day = $("#day"), sky = $$("#sky img"), chapters = $$("#chapters li"), rail = $$("#rail button"), extras = $$("#extras li");
const order = ["music", "calls", "clipboard", "timer", "agents", "shelf", "servers", "night"];
const hours = rail.map(button => { const [hour, minute] = button.textContent.split(","); return [hour.slice(0, 2), hour.slice(3, 5)].reduce((sum, part) => sum * 60 + +part, 0); });
const light = [490, 660, 900, 1080, 1190, 1330]; // the minute each picture was "taken"
const between = (value, low, high) => Math.min(1, Math.max(0, (value - low) / (high - low)));
let face = "classic", waiting = false;
const clock = minutes => `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(Math.floor(minutes % 60)).padStart(2, "0")}`;
function scrolled() {
  waiting = false;
  const box = day.getBoundingClientRect(), height = innerHeight, into = -box.top / (box.height - height) * order.length;
  const near = between(box.top, 0, height * .7), inside = near < .5 && box.bottom > height * .75;
  root.setProperty("--near", near.toFixed(3));
  const at = Math.min(order.length - 1, Math.max(0, Math.floor(into))), part = Math.min(order.length - 1, Math.max(0, into - .5)), from = Math.floor(part), move = between(part - from, .2, .8);
  const now = hours[from] + ((hours[from + 1] ?? hours[from]) - hours[from]) * move * move * (3 - 2 * move);
  const under = element => { const { top, bottom } = element.getBoundingClientRect(); return top < 20 && bottom > 20; };
  document.body.dataset.tone = under(day) && now > 1040 || under($("#questions")) && !under($("footer")) ? "night" : "paper"; // the menu bar's text follows what is behind it
  $("#story-clock").textContent = clock(now);
  $("#menu-clock").textContent = inside ? clock(now) : new Date().toTimeString().slice(0, 5);
  sky.forEach((picture, index) => { picture.style.opacity = index ? between(now, light[index - 1], light[index]).toFixed(3) : 1; });
  let next = inside ? order[at] : undefined, line;
  chapters.forEach((item, index) => item.classList.toggle("on", index === at));
  rail.forEach((button, index) => index === at ? button.setAttribute("aria-current", "true") : button.removeAttribute("aria-current"));
  const list = $("#extras").getBoundingClientRect(), reads = list.top < height * .6 && list.bottom > height * .4;
  $("#extras").classList.toggle("live", reads);
  if (reads) {
    const middle = extras.map(item => { const b = item.getBoundingClientRect(); return Math.abs((b.top + b.bottom) / 2 - height * .5); }), best = middle.indexOf(Math.min(...middle));
    extras.forEach((item, index) => item.classList.toggle("on", index === best));
    line = [extras[best].dataset.label, extras[best].dataset.detail, extras[best].dataset.color];
  }
  if (next === chapter && line?.[0] === reading?.[0]) return;
  [chapter, reading] = [next, line];
  notch.dataset.face = chapter === "night" ? "sleepy" : face;
  rest();
}
const scroll = () => { if (!waiting) { waiting = true; requestAnimationFrame(scrolled); } };
addEventListener("scroll", scroll, { passive: true }); addEventListener("resize", scroll);
rail.forEach((button, index) => button.addEventListener("click", () => scrollTo({ top: day.offsetTop + (index + .5) / order.length * (day.offsetHeight - innerHeight) })));

// First screen: one thing after another falls into the notch
const chips = $$("#chips li"); let turn = 0;
chips.forEach(chip => chip.style.setProperty("--tint", chip.dataset.color));
setInterval(() => {
  if (still.matches || document.hidden || scrollY > innerHeight * .35 || notch.dataset.state === "open" || live.size) return;
  const shown = chips.filter(chip => chip.offsetWidth), chip = shown[turn++ % shown.length], box = chip.getBoundingClientRect();
  const x = innerWidth / 2 - box.left - box.width / 2, y = 14 - box.top - box.height / 2;
  seen = Date.now(); look(box.left + box.width / 2, box.top);
  chip.animate([{ translate: "0 0", scale: 1, opacity: 1 }, { translate: `${x * -.05}px 14px`, scale: 1.05, offset: .22 }, { translate: `${x * .8}px ${y * .72}px`, scale: .6, opacity: 1, offset: .78 }, { translate: `${x}px ${y}px`, scale: .15, opacity: 0 }], { duration: 950, easing: "cubic-bezier(.5, 0, .5, 1)" }).finished.then(() => {
    chip.animate([{ opacity: 0, scale: .9 }, { opacity: 0, scale: .9, offset: .6 }, { opacity: 1, scale: 1 }], { duration: 2400 });
    if (scrollY > innerHeight * .5 || notch.dataset.state === "open") return;
    notch.classList.remove("gulp"); void notch.offsetWidth; notch.classList.add("gulp");
    say(chip.dataset.label, chip.dataset.detail, "#ffd9a3", 1.9);
  });
}, 3100);

// Eyes
let looking = false, seen = 0;
function look(clientX, clientY) {
  if (looking) return;
  looking = true;
  requestAnimationFrame(() => {
    looking = false;
    const x = clientX - innerWidth / 2, y = clientY - 17, far = Math.max(1, Math.hypot(x, y));
    root.setProperty("--look-x", (x / far).toFixed(2)); root.setProperty("--look-y", (y / far).toFixed(2));
  });
}
addEventListener("pointermove", event => { seen = Date.now(); look(event.clientX, event.clientY); }, { passive: true });
setInterval(() => { if (!still.matches && !document.hidden && Date.now() - seen > 5000) look(Math.random() * innerWidth, Math.random() * innerHeight); }, 2200); // looks around when left alone, and on touch screens
$$(".pick button").forEach((button, _, all) => button.addEventListener("click", () => {
  all.forEach(other => other.setAttribute("aria-pressed", other === button));
  notch.dataset.face = face = button.dataset.face;
}));
$("#tint").addEventListener("input", event => root.setProperty("--eyes", event.target.value));

// Music: a slow pentatonic loop, made on the spot
const song = [0, 4, 7, 9, 7, 4, 2, 4, 0, 7, 12, 9, 7, 4, 2, -3], bass = [0, -3, 5, 7], length = 32 * .32;
let audio, output, step = 0, player;
function note(offset, at, long, volume, type) {
  const voice = audio.createOscillator(), level = audio.createGain();
  voice.type = type;
  voice.frequency.value = 330 * 2 ** (offset / 12);
  level.gain.setValueAtTime(0, at); level.gain.linearRampToValueAtTime(volume, at + .02); level.gain.exponentialRampToValueAtTime(.001, at + long);
  voice.connect(level).connect(output); voice.start(at); voice.stop(at + long);
}
function sound() {
  if (!audio) { audio = new AudioContext(); output = audio.createGain(); output.connect(audio.destination); }
  audio.resume();
  output.gain.value = .5;
}
function playPause() {
  const on = !player;
  $("#music").classList.toggle("playing", on);
  $$(".play").forEach(button => button.setAttribute("aria-pressed", on));
  if (!on) { clearInterval(player); player = undefined; output.gain.value = 0; return keep("music"); }
  sound();
  player = setInterval(() => {
    note(song[step % 16], audio.currentTime + .03, .9, .16, "triangle");
    if (step % 4 === 0) note(bass[step / 4 % 4] - 24, audio.currentTime + .03, 1.3, .3, "sine");
    step = (step + 1) % 32;
    $$(".track i").forEach(bar => { bar.style.width = `${step / 32 * 100}%`; });
    keep("music", ["Morning in Porto", time(step * length / 32), "#ff8b95"]);
  }, 320);
}
$$(".play").forEach(button => button.addEventListener("click", playPause));

// A call
let since, muted = false, calling;
const showCall = () => {
  $("#call-time").textContent = time((Date.now() - since) / 1000);
  keep("call", muted ? ["Microphone off", "FaceTime", "#ff9f0a"] : ["On a call", time((Date.now() - since) / 1000), "#4be39a"]);
};
$("#call").addEventListener("click", () => {
  const on = !calling;
  $("#calls").classList.toggle("oncall", on); $("#calls").classList.remove("muted");
  $("#mute").disabled = !on;
  $("#call").textContent = on ? "Hang up" : "Start a call";
  $("#call-name").textContent = on ? "FaceTime" : "No call right now";
  $("#call-state").textContent = on ? "Microphone on" : "Start one and try the mute";
  muted = false; $("#mute").setAttribute("aria-pressed", false); $("#mute").textContent = "Mute";
  if (on) { since = Date.now(); calling = setInterval(showCall, 1000); showCall(); } else { clearInterval(calling); calling = undefined; $("#call-time").textContent = ""; keep("call"); say("Call ended", "Microphone back on"); }
});
$("#mute").addEventListener("click", () => {
  muted = !muted;
  $("#mute").setAttribute("aria-pressed", muted); $("#mute").textContent = muted ? "Unmute" : "Mute";
  $("#calls").classList.toggle("muted", muted);
  $("#call-state").textContent = muted ? "Nobody can hear you" : "Microphone on";
  showCall();
});

// Timer
const minutes = $("#minutes"), dial = $("#clock");
let ends, left = 25 * 60, ticking;
const stopTimer = () => { clearInterval(ticking); ticking = undefined; keep("timer"); $("#start").textContent = "Start"; };
const tick = () => {
  left = Math.max(0, (ends - Date.now()) / 1000);
  dial.textContent = time(Math.ceil(left));
  if (left > 0) return keep("timer", ["Timer", time(Math.ceil(left)), "#c4abff"]);
  stopTimer(); left = minutes.value * 60; say("Time's up", `${minutes.value} min`, "#c4abff", 6);
};
minutes.addEventListener("input", () => { stopTimer(); left = minutes.value * 60; dial.textContent = time(left); });
$("#start").addEventListener("click", () => {
  if (ticking) return stopTimer();
  ends = Date.now() + left * 1000; ticking = setInterval(tick, 500); $("#start").textContent = "Pause"; tick();
});
$("#reset").addEventListener("click", () => { stopTimer(); left = minutes.value * 60; dial.textContent = time(left); });

// Clipboard: whatever you copy on this page joins the list, and stays in the page
function clip(text) {
  const item = document.createElement("li"), button = document.createElement("button");
  item.className = "fresh"; button.type = "button"; button.textContent = text.slice(0, 200);
  item.append(button); $("#clips").prepend(item);
  while ($("#clips").children.length > 4) $("#clips").lastElementChild.remove();
}
document.addEventListener("copy", () => { const text = String(getSelection()).trim(); if (text) { clip(text); say("Copied", text.slice(0, 40), "#ffd15c"); } });
$("#clips").addEventListener("click", async event => {
  const button = event.target.closest("button");
  if (!button) return;
  try { await navigator.clipboard.writeText(button.textContent); $("#clip-note").textContent = "Copied. Paste it anywhere."; say("Copied", button.textContent, "#ffd15c"); }
  catch { $("#clip-note").textContent = "Your browser didn't allow copying"; }
});
$("#find").addEventListener("input", event => {
  const word = event.target.value.toLowerCase();
  for (const item of $("#clips").children) item.hidden = !item.textContent.toLowerCase().includes(word);
});

// An agent that needs a yes
const log = $("#agent-log"), agent = $("#agent"), deny = $("#deny");
let stage = "idle";
const ring = () => {
  sound();
  for (const [offset, volume] of [[24, .22], [31, .1], [43, .05]]) note(offset, audio.currentTime + .02, 1.8, volume, "sine");
  if (!player) setTimeout(() => { if (!player) output.gain.value = 0; }, 2200);
};
const agentSays = (text, state) => { log.textContent = text; $("#agent-state").textContent = state; };
function finish(text, label) { stage = "idle"; agent.disabled = false; agent.textContent = "Deploy to production"; deny.hidden = true; agentSays(text, "Finished"); say(label, "payments-api", "#4be39a", 4); }
agent.addEventListener("click", () => {
  if (stage === "asking") { deny.hidden = true; agent.disabled = true; agentSays("✓ 214 tests pass\n› Deploying…", "Working"); return setTimeout(finish, 1800, "✓ 214 tests pass\n✓ Deployed, and it's a Friday", "Claude finished"); }
  stage = "working"; agent.disabled = true;
  agentSays("› Running the tests…", "Working");
  setTimeout(() => { stage = "asking"; agent.disabled = false; agent.textContent = "Yes, go ahead"; deny.hidden = false; agentSays("✓ 214 tests pass\n? Run deploy.sh --production", "Needs you"); say("Claude needs you", "payments-api", "#ff9f0a", 6); ring(); }, 1600);
});
deny.addEventListener("click", () => finish("✓ 214 tests pass\n✗ Not deployed. Probably wise.", "Claude finished"));

// Shelf
const shelf = $("#shelf"), things = $("#things");
let dragged;
const count = () => { const total = things.children.length; $("#shelf-count").textContent = total === 1 ? "1 thing" : `${total} things`; };
things.addEventListener("dragstart", event => { dragged = event.target; event.dataTransfer.setData("text/plain", event.target.textContent); });
things.addEventListener("dragend", () => { dragged = undefined; });
shelf.addEventListener("dragover", event => { event.preventDefault(); shelf.classList.add("over"); });
shelf.addEventListener("dragleave", event => { if (!shelf.contains(event.relatedTarget)) shelf.classList.remove("over"); });
shelf.addEventListener("drop", event => {
  event.preventDefault();
  shelf.classList.remove("over");
  if (dragged) return;
  const names = [...event.dataTransfer.files].map(file => file.name), text = event.dataTransfer.getData("text/plain").trim();
  for (const name of names.length ? names : text ? [text] : []) {
    const item = document.createElement("li");
    item.draggable = true; item.textContent = name.slice(0, 80);
    things.append(item);
    say("On the shelf", item.textContent, "#5fe9ac");
  }
  while (things.children.length > 8) things.firstElementChild.remove();
  count();
});

// Servers ask once more, as in the app
$$("#servers button").forEach(button => {
  let sure;
  button.addEventListener("click", () => {
    const item = button.closest("li");
    if (!sure) { button.textContent = "Sure?"; button.classList.add("sure"); sure = setTimeout(() => { sure = undefined; button.textContent = "Stop"; button.classList.remove("sure"); }, 3000); return; }
    clearTimeout(sure); button.disabled = true; button.textContent = "Stopped"; button.classList.remove("sure"); item.classList.add("gone");
    say(`Port ${item.querySelector("b").textContent}`, "Stopped", "#7fe6f3");
  });
});

// The latest version and its notes come from GitHub, so a release needs no change here.
fetch("https://api.github.com/repos/abh1nav9/freeglyph/releases/latest").then(reply => reply.ok ? reply.json() : Promise.reject(reply.status)).then(release => {
  const version = release.tag_name.replace(/^v/, ""), file = release.assets.find(asset => asset.name === "FreeGlyph.dmg");
  const facts = {
    version: `Version ${version}`,
    date: `, ${new Date(release.published_at).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" })}`,
    size: file && `${(file.size / 1e6).toFixed(1)} MB`,
    heading: ` in ${version}`,
  };
  for (const [name, text] of Object.entries(facts)) if (text) $$(`[data-release=${name}]`).forEach(place => { place.textContent = text; });
  const notes = (release.body ?? "").split("\n").filter(line => /^[-*] /.test(line)).map(line => {
    const item = document.createElement("li");
    item.textContent = line.slice(2).replace(/[*`]/g, "").trim();
    return item;
  });
  if (notes.length) $("#notes").replaceChildren(...notes);
}).catch(() => {}); // the page already links to GitHub for all of this

scrolled();
addEventListener("load", () => sky.forEach(picture => { picture.loading = "eager"; picture.decode().catch(() => {}); })); // ready before the day starts, so scrolling never waits
