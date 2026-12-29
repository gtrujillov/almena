const root = document.documentElement, $ = id => document.getElementById(id);

const language = $("lang");
function show(code) {
  root.lang = code;
  language.textContent = code === "es" ? "English" : "Español";
  language.lang = code === "es" ? "en" : "es";
  document.title = code === "es" ? "Almena · Tus agentes trabajan. Tú decides." : "Almena · Your agents work. You decide.";
  draw();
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

language.onclick = () => show(root.lang === "es" ? "en" : "es");
show(new URLSearchParams(location.search).get("lang") || (navigator.language.startsWith("es") ? "es" : "en"));

setTimeout(() => document.querySelector(".hero .beacon").classList.add("on"), 700);
const watcher = new IntersectionObserver(entries => entries.forEach(entry => {
  if (!entry.isIntersecting) return;
  entry.target.classList.add(entry.target.classList.contains("beacon") ? "on" : "seen");
  watcher.unobserve(entry.target);
}), { threshold: 0.15 });
document.querySelectorAll(".reveal, .beacon.still").forEach(item => watcher.observe(item));
