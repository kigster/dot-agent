// The menus open without this. It closes them on Escape, on a click elsewhere, and when the page is
// left: Back would otherwise bring the page back with the menu still open.
const openMenus = () => document.querySelectorAll(".nav details[open]");

const closeMenus = (except) => {
  openMenus().forEach((menu) => {
    if (!except || !menu.contains(except)) menu.open = false;
  });
};

document.addEventListener("click", (event) => closeMenus(event.target));
window.addEventListener("pagehide", () => closeMenus());

document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape") return;

  const [menu] = openMenus();
  closeMenus();
  menu?.querySelector("summary").focus();
});
