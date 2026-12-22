// Every page fits a laptop screen, and the fixed nav leads to pages, not to places on one.
//
// Needs `baseUrl` in the Cypress configuration, and the site served there: http://localhost:8000,
// or http://localhost:8000/app for a site that lives below a path.
//
// The dropdowns are <details>, as in the starter. A nav that opens them with a <button> needs the
// phone test changed to click it.
//
// List every page of the site, by its address below `baseUrl`:
//   long: true   a reference page or an article, which may scroll
//   nav: false   reached from another page and not from the nav: an article, the 404 page
const pages = [
  { path: "/" },
  { path: "/install/" },
  { path: "/configure/" },
  { path: "/history/" },
  { path: "/404.html", nav: false },
  // { path: "/commands/", long: true },
  // { path: "/blog/first-post/", long: true, nav: false },
];

const laptops = [
  [1280, 720],
  [1440, 900],
];
const phone = [390, 844];

const site = Cypress.config("baseUrl")?.replace(/\/$/, "");
const place = (address) => new URL(address).pathname.replace(/index\.html$/, "").replace(/(.)\/$/, "$1");
const listed = (some) => some.map(({ path }) => place(site + path));

// The bar is the header around the nav, or the nav itself. The skip link is no part of the navigation.
const bar = (page) => page.document.querySelector("header:has(nav)") ?? page.document.querySelector("nav");
const linksIn = (page) => [...bar(page).querySelectorAll("a[href]")].filter((link) => link.getAttribute("href") !== "#main");

// What a page hides, or scrolls inside itself, to look as if it fits. Code may scroll sideways, and
// text for screen readers only is clipped to a pixel on purpose.
const hiding = (page) =>
  [...page.document.querySelectorAll("html, body, main, main *")].filter((element) => {
    if (element.clientWidth <= 1 && element.clientHeight <= 1) return false;

    const { overflowY, position } = page.getComputedStyle(element);
    if (position === "fixed" && element.getBoundingClientRect().bottom > page.innerHeight + 1) return true;
    if (overflowY === "visible") return false;
    return !element.closest("main") || element.localName === "main" || element.scrollHeight > element.clientHeight + 1;
  });

const isFixed = (page, element) =>
  element !== null && (page.getComputedStyle(element).position === "fixed" || isFixed(page, element.parentElement));

const fades = (rules) =>
  [...rules].some((rule) => {
    const inner = rule.cssRules ?? rule.styleSheet?.cssRules;
    return rule.constructor.name === "CSSViewTransitionRule" || (inner !== undefined && fades(inner));
  });

describe("pages", () => {
  before(() => {
    expect(site, "baseUrl in the Cypress configuration").to.be.a("string");
  });

  pages.filter((page) => !page.long).forEach(({ path }) => {
    laptops.forEach(([width, height]) => {
      it(`${path} fits ${width}x${height}`, () => {
        cy.viewport(width, height);
        cy.visit(path);
        cy.document().its("fonts.status").should("eq", "loaded");
        cy.window().then((page) => {
          const root = page.document.documentElement;
          expect(root.scrollHeight, "height of the page").to.be.at.most(height);
          expect(root.scrollWidth, "width of the page").to.be.at.most(width);
          expect(hiding(page).map((element) => element.outerHTML.slice(0, 80)), "elements that hide or scroll their content").to.be.empty;
        });
      });
    });
  });

  pages.forEach(({ path }) => {
    it(`${path} has the fixed nav, which leads to every page`, () => {
      cy.visit(path);
      cy.window().then((page) => {
        expect(isFixed(page, page.document.querySelector("nav")), "the nav is fixed").to.equal(true);

        const links = linksIn(page);
        const dead = links.map((link) => link.getAttribute("href")).filter((href) => /#|^javascript:/i.test(href));
        expect(dead, "links that lead to no page").to.be.empty;

        const own = [...new Set(links.map((link) => link.href).filter((href) => new URL(href).origin === new URL(site).origin))];
        expect(own.map(place), "pages in the nav").to.include.members(listed(pages.filter((page) => page.nav !== false)));
        expect(listed(pages), "pages listed in this file").to.include.members(own.map(place));
        own.forEach((href) => cy.request(href).its("status").should("eq", 200));
      });
    });

    it(`${path} has the whole nav on a phone`, () => {
      cy.viewport(...phone);
      cy.visit(path);
      cy.window().then((page) => {
        const menus = [...bar(page).querySelectorAll("details")];
        const items = [...bar(page).querySelectorAll("nav a, nav summary, nav button")];
        const seen = new Set();

        [null, ...menus].forEach((open) => {
          menus.forEach((menu) => (menu.open = menu === open));
          const shown = items.filter((item) => item.checkVisibility({ visibilityProperty: true }));
          shown.forEach((item) => seen.add(item));
          const outside = shown.filter((item) => {
            const { left, right, top, bottom } = item.getBoundingClientRect();
            return left < 0 || right > phone[0] || top < 0 || bottom > phone[1];
          });
          expect(outside.map((item) => item.textContent.trim()), "nav items off the screen").to.be.empty;
        });
        expect(items.filter((item) => !seen.has(item)).map((item) => item.textContent.trim()), "nav items nobody can open").to.be.empty;
      });
    });

    it(`${path} asks for the fade`, () => {
      cy.visit(path);
      cy.document().then(({ styleSheets }) => {
        const own = [...styleSheets].filter(({ href }) => !href || new URL(href).origin === new URL(site).origin);
        expect(own.some((sheet) => fades(sheet.cssRules)), "@view-transition in a stylesheet").to.equal(true);
      });
    });
  });
});
