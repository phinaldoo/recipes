// Run before CSS to avoid flashing the expanded sidebar or the system theme.
const root = document.documentElement;
try {
  const theme = localStorage.getItem("rezepte-theme");
  if (theme === "light" || theme === "dark") root.dataset.theme = theme;
  if (localStorage.getItem("rezepte-layout") === "list") root.dataset.layout = "list";
  root.classList.toggle("is-rail", localStorage.getItem("rezepte-sidebar") === "rail");
} catch {
  // System appearance and the full sidebar also work without storage.
}

const systemDark = matchMedia("(prefers-color-scheme: dark)");
const themeColor = document.querySelector('meta[name="theme-color"]');
function syncThemeColor() {
  const mode = root.dataset.theme;
  const dark = mode === "dark" || (mode !== "light" && systemDark.matches);
  themeColor.content = dark ? "#111113" : "#ffffff";
}
syncThemeColor();
systemDark.addEventListener("change", syncThemeColor);
new MutationObserver(syncThemeColor).observe(root, { attributeFilter: ["data-theme"] });
