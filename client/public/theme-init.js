// Resolve the theme before first paint to prevent a light/dark flash.
// Loaded as a blocking, same-origin script (not inline) so the
// Content-Security-Policy can stay at script-src 'self'.
(function () {
  var saved = localStorage.getItem("theme");
  var prefersDark =
    saved === "dark" ||
    (!saved && window.matchMedia("(prefers-color-scheme: dark)").matches);
  if (prefersDark) document.documentElement.classList.add("dark");
})();
