// Org Capture: a toolbar menu, Alt+Shift+O (selection) and Alt+Shift+K
// (whole page), and a right-click menu. Each opens org-capture-web's form
// pre-filled with the page title, URL and selected text or the page
// converted to org.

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

async function openForm(path, tab) {
  const settings = await getSettings();
  const target = new URL(serverUrl(settings, path));
  if (settings.popup) {
    target.searchParams.set("popup", "1");
    chrome.windows.create({ url: target.href, type: "popup", width: 980, height: 780 });
  } else {
    chrome.tabs.create({ url: target.href, index: tab ? tab.index + 1 : undefined });
  }
}

async function capture({ title, url, selection, template, tab }) {
  const settings = await getSettings();
  const params = new URLSearchParams({
    title: title || "",
    url: url || "",
    selection: selection || "",
  });
  openForm(`/capture/${encodeURIComponent(template || settings.template)}?${params}`, tab);
}

async function pageHtml(tab) {
  const [result] = await chrome.scripting.executeScript({
    target: { tabId: tab.id },
    func: () => ({
      html: document.documentElement.outerHTML,
      title: document.title,
      url: location.href,
    }),
  });
  return result.result;
}

// Send the page as it is now rendered; the server picks out the main
// content and converts it to org. If the page can't be read (browser
// pages, the web store), the server fetches the URL itself.
async function capturePage(tab, linkUrl) {
  const settings = await getSettings();
  let page = null;
  if (!linkUrl) {
    try {
      page = await pageHtml(tab);
    } catch {
      page = null;
    }
  }
  if (page) {
    const response = await fetch(serverUrl(settings, "/api/page"), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(page),
    });
    const { capture_url } = await response.json();
    openForm(capture_url, tab);
  } else {
    const params = new URLSearchParams({ fetch: "1", url: linkUrl || tab.url || "" });
    if (!linkUrl && tab.title) params.set("title", tab.title);
    openForm(`/capture/web-page?${params}`, tab);
  }
}

async function captureSelection(tab, template) {
  capture({ title: tab.title, url: tab.url, selection: await selectionIn(tab), template, tab });
}

async function activeTab() {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  return tab;
}

chrome.commands.onCommand.addListener(async (command, tab) => {
  tab = tab || (await activeTab());
  if (!tab) return;
  if (command === "capture-page") capturePage(tab);
  else if (command === "capture-selection") captureSelection(tab);
});

// Messages from the toolbar popup (popup.html).
chrome.runtime.onMessage.addListener((message, _sender, reply) => {
  (async () => {
    const tab = await activeTab();
    if (tab && message.type === "page") await capturePage(tab);
    else if (tab && message.type === "selection") await captureSelection(tab, message.template);
    reply({ ok: Boolean(tab) });
  })();
  return true;
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  const id = String(info.menuItemId);
  const template = id.startsWith("tpl:") ? id.slice(4) : undefined;
  if (id === "refresh") return rebuildMenus();
  if (id === "page") return capturePage(tab, info.linkUrl);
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
  add({ id: "page", parentId: "capture", title: "Whole page as Org" });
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

// Firefox does not let a page close a window the extension opened, so the
// app's Cancel and Close buttons fall back to /close; close that tab here.
chrome.tabs.onUpdated.addListener(async (tabId, change) => {
  if (!change.url) return;
  const settings = await getSettings();
  if (change.url.startsWith(serverUrl(settings, "/close"))) chrome.tabs.remove(tabId);
});
