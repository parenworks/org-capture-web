import { DEFAULTS, getSettings, serverUrl } from "./settings.js";

const $ = (id) => document.getElementById(id);
const status = (text) => ($("status").textContent = text);

async function loadTemplates(settings, selected) {
  const select = $("template");
  select.replaceChildren();
  try {
    const templates = await (await fetch(serverUrl(settings, "/api/templates"))).json();
    for (const t of templates) select.add(new Option(`${t.label} (${t.key})`, t.key));
    status(`Connected: ${templates.length} templates.`);
  } catch {
    select.add(new Option(selected, selected));
    status("Server not reachable.");
  }
  select.value = selected;
}

async function init() {
  const settings = await getSettings();
  $("server").value = settings.server;
  $("popup").checked = settings.popup;
  $("toolbarPage").checked = settings.toolbarPage;
  await loadTemplates(settings, settings.template);
}

$("save").addEventListener("click", async () => {
  await chrome.storage.sync.set({
    server: $("server").value.trim() || DEFAULTS.server,
    template: $("template").value || DEFAULTS.template,
    popup: $("popup").checked,
    toolbarPage: $("toolbarPage").checked,
  });
  status("Saved.");
});

$("test").addEventListener("click", async () => {
  const settings = { ...(await getSettings()), server: $("server").value.trim() };
  await loadTemplates(settings, $("template").value);
});

init();
