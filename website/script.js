const $ = query => document.querySelector(query), $$ = query => [...document.querySelectorAll(query)];
const notch = $("#notch"), root = document.documentElement.style, still = matchMedia("(prefers-reduced-motion: reduce)");
const time = seconds => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;

// The notch says something for a moment, or keeps showing what is running.
const live = new Map(); // call, timer or music, in the order of importance below
let quiet;
function write([label, detail, color = "#fff"]) {
  $(".line b").textContent = label;
  $(".line span").textContent = detail;
  notch.style.setProperty("--say", color);
}
function rest() {
  quiet = undefined;
  const now = ["call", "timer", "music"].map(name => live.get(name)).find(Boolean);
  if (now) write(now);
  set(now ? "live" : "idle");
}
function set(state) {
  notch.dataset.state = state;
  $(".camera").setAttribute("aria-expanded", state === "open");
}
function say(label, detail, color, seconds = 2.8) {
  clearTimeout(quiet);
  write([label, detail, color]);
  set("line");
  quiet = setTimeout(rest, seconds * 1000);
}
function keep(name, line) {
  line ? live.set(name, line) : live.delete(name);
  if (!quiet && notch.dataset.state !== "open") rest();
}
const open = () => { clearTimeout(quiet); quiet = undefined; set("open"); };
notch.addEventListener("pointerenter", event => event.pointerType === "mouse" && open());
notch.addEventListener("pointerleave", event => event.pointerType === "mouse" && rest());
$(".camera").addEventListener("click", event => {
  if (event.detail && matchMedia("(hover: hover)").matches) return; // the pointer already opened it
  notch.dataset.state === "open" ? rest() : open();
});
$$("#menu a").forEach(link => link.addEventListener("click", rest));
addEventListener("keydown", event => { if (event.key === "Escape") rest(); });
new IntersectionObserver(([entry]) => notch.classList.toggle("away", entry.isIntersecting)).observe($("#panel")); // one notch at a time

// The open notch in the hero has today's date, and the belt repeats so it can loop
const today = new Date();
for (const [name, options] of Object.entries({ day: { day: "numeric" }, weekday: { weekday: "long" }, month: { month: "long" } })) $(`[data-today=${name}]`).textContent = today.toLocaleDateString("en-GB", options);
for (const item of $$("#also li")) { const twin = item.cloneNode(true); twin.setAttribute("aria-hidden", "true"); $("#also").append(twin); }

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
  notch.dataset.face = button.dataset.face;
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
  for (const place of [$("#panel"), $("#music")]) place.classList.toggle("playing", on);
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
const minutes = $("#minutes"), face = $("#clock");
let ends, left = 25 * 60, ticking;
const stopTimer = () => { clearInterval(ticking); ticking = undefined; keep("timer"); $("#start").textContent = "Start"; };
const tick = () => {
  left = Math.max(0, (ends - Date.now()) / 1000);
  face.textContent = time(Math.ceil(left));
  if (left > 0) return keep("timer", ["Timer", time(Math.ceil(left)), "#c4abff"]);
  stopTimer(); left = minutes.value * 60; say("Time's up", `${minutes.value} min`, "#c4abff", 6);
};
minutes.addEventListener("input", () => { stopTimer(); left = minutes.value * 60; face.textContent = time(left); });
$("#start").addEventListener("click", () => {
  if (ticking) return stopTimer();
  ends = Date.now() + left * 1000; ticking = setInterval(tick, 500); $("#start").textContent = "Pause"; tick();
});
$("#reset").addEventListener("click", () => { stopTimer(); left = minutes.value * 60; face.textContent = time(left); });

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
const ring = () => { // the bell on the page, and its sound
  sound();
  for (const [offset, volume] of [[24, .22], [31, .1], [43, .05]]) note(offset, audio.currentTime + .02, 1.8, volume, "sine");
  if (!still.matches) $("#agents > img").animate({ rotate: ["0deg", "1.6deg", "-1.4deg", "1deg", "-.6deg", "0deg"] }, 700);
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
