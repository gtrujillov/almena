const root = document.documentElement, $ = id => document.getElementById(id);

const texts = JSON.parse($("texts").textContent), say = (key, value) => texts[key].replace("{0}", value);

// Each language has its own page. The first visit goes to yours, and your choice stays.
const language = $("lang"), known = [...language.options].map(option => option.value);
const remembered = { get() { try { return localStorage.getItem("language"); } catch { return null; } }, set(code) { try { localStorage.setItem("language", code); } catch {} } };
function go(code, replace) {
  const address = new URL((root.lang === "en" ? "" : "../") + (code === "en" ? "" : `${code}/`), location.href);
  address.search = "";
  if (address.protocol === "file:") address.pathname += "index.html";
  location[replace ? "replace" : "assign"](address);
}
language.onchange = () => { remembered.set(language.value); go(language.value); };
const asked = new URLSearchParams(location.search).get("lang");
const mine = asked || remembered.get() || navigator.language.slice(0, 2);
if (root.lang === "en" && mine !== "en" && known.includes(mine)) go(mine, true);

// A small version of what ⌘J does in the app.
const towers = [...document.querySelectorAll(".tower")], live = $("live");
const asks = ["May I run the tests?", "May I run the payment tests?", "Remove the old client?", "Which color for links?"];
const order = [1, 3, 0, 2];
let turn = 0, here = -1, busy = false;

function draw() {
  const lit = busy ? -1 : order[turn % order.length];
  towers.forEach((tower, index) => {
    tower.classList.toggle("on", index === lit);
    tower.classList.toggle("here", index === here);
    tower.querySelector("p").textContent = index === lit ? say(asks[index]) : say("Working");
  });
  if (here >= 0 && !busy) live.textContent = say("You answered “{0}”. The next light is on.", towers[here].querySelector("b").textContent);
}
function jump() {
  if (busy) return;
  here = order[turn % order.length];
  busy = true;
  draw();
  setTimeout(() => { turn++; busy = false; draw(); }, 700);
}
$("jump").onclick = jump;
addEventListener("keydown", event => {
  if (event.key.toLowerCase() !== "j" || event.metaKey || event.ctrlKey || event.altKey || event.repeat) return;
  const area = document.querySelector(".try").getBoundingClientRect();
  if (area.bottom < 0 || area.top > innerHeight) return;
  $("jump").classList.add("down");
  setTimeout(() => $("jump").classList.remove("down"), 130);
  jump();
});

// The cycle of the app in small: done, checked, fixed, proven and outdated.
const log = $("log"), checks = $("checks"), act = $("act"), score = $("score"), told = $("told");
const said = log.children.length;
const actions = ["Check it", "Send the failure to the agent", "Now change one line", "Check it again"];
const news = ["", "It wasn’t done. Almena ran it and one check failed.", "Fixed, and Almena checked it again by itself.", "One line changed, so the proof no longer counts."];
const marks = { none: ["○", ""], run: ["…", ""], pass: ["✓", "ok"], fail: ["✗", "bad"] };
let step = 0, results = ["none", "none", "none"], checking = false;

function element(tag, content, name = "") {
  const node = document.createElement(tag);
  node.textContent = content;
  if (name) node.className = name;
  return node;
}
function row(...parts) {
  const line = element("p", "");
  parts.forEach((part, index) => line.append(index ? " " : "", part));
  return line;
}
function prove() {
  const extra = [];
  if (step >= 2) extra.push(row(element("i", "✓", "ok"), element("span", say("edit"), "edit"), "Cart.swift", element("i", "+1", "ok"), element("i", "−1", "bad")), row(say("Shortened the line.")));
  if (step === 3) extra.push(row(say("You add a line to"), "Cart.swift", element("i", "+1", "ok")));
  extra.forEach((line, index) => { if (said + index >= log.children.length) line.className = "new"; });
  while (log.children.length > said) log.lastChild.remove();
  log.append(...extra);
  checks.replaceChildren(...["npm test", "npm run lint", say("The total never goes below zero")].map((name, index) => {
    const [mark, tone] = marks[results[index]], item = element("li", "");
    item.append(element("i", mark, tone), " " + name);
    const note = step === 3 && !checking ? say("The code has changed") : results[index] === "fail" ? say("Cart.swift:7: line too long") : index === 2 && results[2] === "pass" ? say("You checked it") : "";
    if (note) item.append(element("small", note));
    return item;
  }));
  score.textContent = say("{0} of 3", results.filter(result => result === "pass").length);
  act.textContent = say(actions[step]);
  act.disabled = checking;
  told.textContent = checking || !step ? "" : say(news[step]);
}
const pause = time => new Promise(done => setTimeout(done, time));
async function run(outcome) {
  checking = true;
  results = ["none", "none", "none"];
  for (let index = 0; index < 3; index++) {
    results[index] = "run";
    prove();
    await pause(index === 2 ? 250 : 550);
    results[index] = outcome[index];
  }
  checking = false;
}
act.onclick = async () => {
  if (checking) return;
  if (step === 0) { await run(["pass", "fail", "pass"]); step = 1; }
  else if (step === 2) { step = 3; results = ["none", "none", "none"]; }
  else { step = 2; await run(["pass", "pass", "pass"]); }
  prove();
  act.focus({ preventScroll: true });
};

draw();
prove();
almenaScene($("sky"), "mark", { lit: 1 });
almenaScene($("dawn"), "wall", { dawn: 1, wait: 500 });

const watcher = new IntersectionObserver(entries => entries.forEach(entry => {
  if (!entry.isIntersecting) return;
  entry.target.classList.add("seen");
  watcher.unobserve(entry.target);
}), { threshold: 0.15 });
document.querySelectorAll(".reveal").forEach(item => watcher.observe(item));
