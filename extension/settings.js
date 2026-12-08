// Shared by background.js and options.js.
export const DEFAULTS = {
  server: "http://127.0.0.1:3001",
  template: "web-link",
  popup: true,
};

export async function getSettings() {
  return { ...DEFAULTS, ...(await chrome.storage.sync.get(DEFAULTS)) };
}

export function serverUrl(settings, path) {
  return settings.server.replace(/\/+$/, "") + path;
}

const CATEGORY_LABELS = {
  gtd: "GTD",
  general: "General",
};

// The server sends each template's category_label, which covers categories
// from the private templates file.
export function categoryLabel(templates, category) {
  const t = templates.find((t) => t.category === category);
  return (t && t.category_label) || CATEGORY_LABELS[category] || category;
}
