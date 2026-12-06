// Org Capture: toolbar button, Alt+Shift+O and a right-click menu that
// open org-capture-web's form pre-filled with the page title, URL and
// selected text.

import { getSettings, serverUrl, CATEGORY_LABELS } from "./settings.js";

const CONTEXTS = ["page", "selection", "link"];

async function selectionIn(tab) {
  try {
    const [result] = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      func: () => String(window.getSelection()),
    });
    return result?.result || "";
  } catch {
    return ""; // vivaldi://, the web store and other restricted pages
  }
}

async function capture({ title, url, selection, template, tab }) {
  const settings = await getSettings();
  const params = new URLSearchParams({
    title: title || "",
    url: url || "",
    selection: selection || "",
  });
  if (settings.popup) params.set("popup", "1");
  const target = serverUrl(
    settings,
    `/capture/${encodeURIComponent(template || settings.template)}?${params}`
  );
  if (settings.popup) {
    chrome.windows.create({ url: target, type: "popup", width: 980, height: 780 });
  } else {
    chrome.tabs.create({ url: target, index: tab ? tab.index + 1 : undefined });
  }
}

chrome.action.onClicked.addListener(async (tab) => {
  capture({ title: tab.title, url: tab.url, selection: await selectionIn(tab), tab });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  const id = String(info.menuItemId);
  const template = id.startsWith("tpl:") ? id.slice(4) : undefined;
  if (id === "refresh") return rebuildMenus();
  capture({
    title: info.linkUrl ? info.selectionText || tab?.title : tab?.title,
    url: info.linkUrl || info.pageUrl || tab?.url,
    selection: info.linkUrl ? "" : info.selectionText || "",
    template,
    tab,
  });
});

async function buildMenus() {
  await chrome.contextMenus.removeAll();
  const add = (props) => chrome.contextMenus.create({ contexts: CONTEXTS, ...props });
  add({ id: "capture", title: "Capture to Org" });
  add({ id: "default", parentId: "capture", title: "Default template" });
  const settings = await getSettings();
  try {
    const response = await fetch(serverUrl(settings, "/api/templates"));
    const templates = await response.json();
    const categories = [...new Set(templates.map((t) => t.category))].sort();
    add({ id: "sep", parentId: "capture", type: "separator" });
    for (const category of categories) {
      add({
        id: `cat:${category}`,
        parentId: "capture",
        title: CATEGORY_LABELS[category] || category,
      });
      for (const t of templates.filter((t) => t.category === category)) {
        add({ id: `tpl:${t.key}`, parentId: `cat:${category}`, title: t.label });
      }
    }
  } catch {
    add({ id: "refresh", parentId: "capture", title: "Server not reachable - retry" });
  }
}

// Menu rebuilds can overlap (startup, settings change); run them in turn.
let building = Promise.resolve();
function rebuildMenus() {
  building = building.then(buildMenus, buildMenus);
  return building;
}

chrome.runtime.onInstalled.addListener(rebuildMenus);
chrome.runtime.onStartup.addListener(rebuildMenus);
chrome.storage.onChanged.addListener(rebuildMenus);
