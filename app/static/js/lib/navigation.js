const root = document.documentElement;
const drawer = document.querySelector("[data-mobile-more-dialog]");
const searchDialog = document.querySelector("[data-search-dialog]");
const toggle = document.querySelector("[data-toggle-sidebar]");
const layouts = document.querySelectorAll("button[data-layout]");
const themes = document.querySelectorAll("[data-appearance]");

function remember(key, value) {
  try {
    localStorage.setItem(key, value);
  } catch {
    // Preferences can still be changed for the current page.
  }
}

function updateControls() {
  toggle?.setAttribute("aria-expanded", String(!root.classList.contains("is-rail")));
  for (const button of layouts) {
    button.setAttribute("aria-pressed", String(button.dataset.layout === (root.dataset.layout || "grid")));
  }
  for (const button of themes) {
    button.setAttribute("aria-pressed", String(button.dataset.appearance === (root.dataset.theme || "system")));
  }
}

function openSearch() {
  document.querySelectorAll("details[data-dropdown][open]").forEach((menu) => (menu.open = false));
  drawer?.close();
  const field = document.querySelector('form[action="/rezepte"] #recipe-query');
  if (field) {
    field.focus();
    field.select();
  } else {
    searchDialog?.showModal();
  }
}

toggle?.addEventListener("click", () => {
  const collapsed = root.classList.toggle("is-rail");
  remember("rezepte-sidebar", collapsed ? "rail" : "expanded");
  updateControls();
});

for (const button of layouts) {
  button.addEventListener("click", () => {
    root.dataset.layout = button.dataset.layout;
    remember("rezepte-layout", root.dataset.layout);
    updateControls();
  });
}
for (const button of themes) {
  button.addEventListener("click", () => {
    root.dataset.theme = button.dataset.appearance;
    remember("rezepte-theme", root.dataset.theme);
    updateControls();
  });
}
updateControls();

document.querySelector("[data-mobile-more]")?.addEventListener("click", () => drawer.showModal());
drawer?.addEventListener("close", () => {
  drawer.querySelectorAll("details[open]").forEach((menu) => (menu.open = false));
});
if (drawer) matchMedia("(min-width: 64rem)").addEventListener("change", () => drawer.close());

for (const button of document.querySelectorAll("[data-open-search]")) {
  if (/Mac|iPhone|iPad/.test(navigator.platform)) button.querySelector("kbd").textContent = "⌘K";
  button.addEventListener("click", openSearch);
}
document.addEventListener("keydown", (event) => {
  if (event.defaultPrevented || event.isComposing) return;
  if (event.key === "Escape") {
    const scope = document.querySelector("dialog[open]") || document;
    const menu = scope.querySelector("details[data-dropdown][open]");
    if (menu) {
      event.preventDefault();
      menu.open = false;
      menu.querySelector("summary").focus();
    }
  }
  if (searchDialog && (event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
    const modal = document.querySelector("dialog[open]");
    if (modal && modal !== drawer) return;
    event.preventDefault();
    openSearch();
  }
});
