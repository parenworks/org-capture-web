import { getSettings, serverUrl, CATEGORY_LABELS } from "./settings.js";

const $ = (id) => document.getElementById(id);

async function loadTemplates() {
  const settings = await getSettings();
  const select = $("template");
  try {
    const templates = await (await fetch(serverUrl(settings, "/api/templates"))).json();
    const categories = [...new Set(templates.map((t) => t.category))].sort();
    for (const category of categories) {
      const group = document.createElement("optgroup");
      group.label = CATEGORY_LABELS[category] || category;
      for (const t of templates.filter((t) => t.category === category)) {
        group.append(new Option(t.label, t.key));
      }
      select.append(group);
    }
  } catch {
    select.append(new Option(settings.template, settings.template));
    $("status").textContent = `org-capture-web not reachable at ${settings.server}`;
  }
  select.value = settings.template;
}

async function send(message) {
  await chrome.runtime.sendMessage(message);
  window.close();
}

$("page").addEventListener("click", () => send({ type: "page" }));
$("selection").addEventListener("click", () =>
  send({ type: "selection", template: $("template").value })
);
$("history").addEventListener("click", async (event) => {
  event.preventDefault();
  await chrome.tabs.create({ url: serverUrl(await getSettings(), "/submissions") });
  window.close();
});
$("options").addEventListener("click", (event) => {
  event.preventDefault();
  chrome.runtime.openOptionsPage();
});

loadTemplates();
