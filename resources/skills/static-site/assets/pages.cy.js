// Every page fits a laptop screen, and the fixed nav leads to pages, not to places on one.
// List every page of the site. `long` is for reference pages and articles, which may scroll.
const pages = [
  { path: "/index.html" },
  { path: "/install.html" },
  { path: "/configure.html" },
  { path: "/history.html" },
  // { path: "/commands/", long: true },
];

const laptops = [
  [1280, 720],
  [1440, 900],
];

const plain = (path) => path.replace(/index\.html$/, "").replace(/(.)\/$/, "$1");

describe("pages", () => {
  pages.filter((page) => !page.long).forEach(({ path }) => {
    laptops.forEach(([width, height]) => {
      it(`${path} fits ${width}x${height}`, () => {
        cy.viewport(width, height);
        cy.visit(path);
        cy.document().its("fonts.status").should("eq", "loaded");
        cy.window().then((page) => {
          const { documentElement: root, body } = page.document;
          expect(root.scrollHeight, "height of the page").to.be.at.most(height);
          expect(root.scrollWidth, "width of the page").to.be.at.most(width);
          [root, body, body.querySelector("main")].forEach((element) => {
            const { overflowX, overflowY } = page.getComputedStyle(element);
            expect([overflowX, overflowY], `overflow of <${element.localName}>`).to.deep.equal(["visible", "visible"]);
          });
        });
      });
    });
  });

  pages.forEach(({ path }) => {
    it(`${path} has a fixed nav that leads to every page`, () => {
      cy.visit(path);
      cy.get("header:has(nav)").should("have.css", "position", "fixed");
      cy.get("header a[href]").then((links) => {
        const site = new URL(Cypress.config("baseUrl")).origin;
        const targets = [...links].map((link) => new URL(link.href)).filter((url) => url.origin === site);
        expect(targets.filter((url) => url.hash).map(String), "links that scroll").to.be.empty;
        expect(targets.map((url) => plain(url.pathname)), "pages in the nav").to.include.members(pages.map((page) => plain(page.path)));
        [...new Set(targets.map(String))].forEach((url) => cy.request(url).its("status").should("eq", 200));
      });
    });
  });
});
