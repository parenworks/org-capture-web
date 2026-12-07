// Shared by background.js and options.js.
export const DEFAULTS = {
  server: "http://127.0.0.1:3001",
  template: "web-link",
  popup: true,
  toolbarPage: false,
};

export async function getSettings() {
  return { ...DEFAULTS, ...(await chrome.storage.sync.get(DEFAULTS)) };
}

export function serverUrl(settings, path) {
  return settings.server.replace(/\/+$/, "") + path;
}

export const CATEGORY_LABELS = {
  gtd: "GTD",
  general: "General",
};
