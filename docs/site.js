const root = document.documentElement, $ = id => document.getElementById(id);

const language = $("lang");
function show(code) {
  root.lang = code;
  language.textContent = code === "es" ? "English" : "Español";
  language.lang = code === "es" ? "en" : "es";
  document.title = code === "es" ? "Almena · La terminal para Mac que comprueba a tus agentes" : "Almena · The Mac terminal that checks your agents";
  draw();
  prove();
}

// A small version of what ⌘J does in the app.
const towers = [...document.querySelectorAll(".tower")], live = $("live");
const asks = {
  en: ["May I run the tests?", "May I run the payment tests?", "Remove the old client?", "Which color for links?"],
  es: ["¿Ejecuto las pruebas?", "¿Ejecuto las pruebas de pago?", "¿Quito el cliente antiguo?", "¿Qué color para los enlaces?"]
};
const words = {
  en: { working: "Working", answered: name => `You answered “${name}”. The next light is on.` },
  es: { working: "Trabajando", answered: name => `Has respondido a «${name}». Ya hay otra luz encendida.` }
};
const order = [1, 3, 0, 2];
let turn = 0, here = -1, busy = false;

function draw() {
  const lit = busy ? -1 : order[turn % order.length];
  towers.forEach((tower, index) => {
    tower.classList.toggle("on", index === lit);
    tower.classList.toggle("here", index === here);
    tower.querySelector("p").textContent = index === lit ? asks[root.lang][index] : words[root.lang].working;
  });
  if (here >= 0 && !busy) live.textContent = words[root.lang].answered(towers[here].querySelector(`b .${root.lang}`).textContent);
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
const text = {
  en: {
    person: "The total never goes below zero", count: n => `${n} of 3`, changed: "The code has changed", you: "You checked it", lint: "Cart.swift:7: line too long",
    fix: "Shortened the line.", edit: "edit", yours: "You add a line to",
    act: ["Check it", "Send the failure to the agent", "Now change one line", "Check it again"],
    told: ["", "It wasn’t done. Almena ran it and one check failed.", "Fixed, and Almena checked it again by itself.", "One line changed, so the proof no longer counts."]
  },
  es: {
    person: "El total nunca baja de cero", count: n => `${n} de 3`, changed: "El código ha cambiado", you: "Lo has comprobado tú", lint: "Cart.swift:7: línea demasiado larga",
    fix: "He acortado la línea.", edit: "editar", yours: "Añades una línea a",
    act: ["Compruébalo", "Enviar el fallo al agente", "Ahora cambia una línea", "Compruébalo otra vez"],
    told: ["", "No había terminado. Almena lo ha ejecutado y una comprobación falla.", "Arreglado, y Almena lo ha vuelto a comprobar sola.", "Ha cambiado una línea, así que la prueba ya no vale."]
  }
};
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
  const say = text[root.lang], extra = [];
  if (step >= 2) extra.push(row(element("i", "✓", "ok"), element("span", say.edit, "edit"), "Cart.swift", element("i", "+1", "ok"), element("i", "−1", "bad")), row(say.fix));
  if (step === 3) extra.push(row(say.yours, "Cart.swift", element("i", "+1", "ok")));
  extra.forEach((line, index) => { if (said + index >= log.children.length) line.className = "new"; });
  while (log.children.length > said) log.lastChild.remove();
  log.append(...extra);
  checks.replaceChildren(...["npm test", "npm run lint", say.person].map((name, index) => {
    const [mark, tone] = marks[results[index]], item = element("li", "");
    item.append(element("i", mark, tone), " " + name);
    const note = step === 3 && !checking ? say.changed : results[index] === "fail" ? say.lint : index === 2 && results[2] === "pass" ? say.you : "";
    if (note) item.append(element("small", note));
    return item;
  }));
  score.textContent = say.count(results.filter(result => result === "pass").length);
  act.textContent = say.act[step];
  act.disabled = checking;
  told.textContent = checking ? "" : say.told[step];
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

language.onclick = () => show(root.lang === "es" ? "en" : "es");
show(new URLSearchParams(location.search).get("lang") || (navigator.language.startsWith("es") ? "es" : "en"));

const watcher = new IntersectionObserver(entries => entries.forEach(entry => {
  if (!entry.isIntersecting) return;
  entry.target.classList.add(entry.target.classList.contains("beacon") ? "on" : "seen");
  watcher.unobserve(entry.target);
}), { threshold: 0.15 });
document.querySelectorAll(".reveal, .beacon.still").forEach(item => watcher.observe(item));
