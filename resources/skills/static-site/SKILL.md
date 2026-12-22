---
name: static-site
description: "Build or restructure a static website as separate pages that each fit the screen, reached from a fixed nav with dropdowns, the new page fading in over 200ms as the old one fades out. Use when building, redesigning or extending a landing page, a product, project or documentation site, or any static site (Astro, plain HTML, Eleventy, Hugo), when adding a section or a nav item to one, and when a site is one long page whose nav links scroll."
---

# Static site

A click on the nav opens a page. It never scrolls the reader down a long one: a reader who is thrown a mile down a page loses their place, cannot tell how much there is, and cannot send anyone a link to what they found.

The house style, unless the user or the project says otherwise:

- The **nav is fixed** to the top of the screen, with **dropdowns** and small pills.
- Each topic is a **page of its own that fits the screen**.
- The new page **fades in over 200ms** while the previous one **fades out over 200ms**.

This skill decides structure, navigation and motion. Colour, type and copy come from the project's own rules first, then from a design skill such as `/frontend-design` when there is one. Load it before drawing anything.

## 1. List the pages

Write the list before any markup, and show it to the user:

| Page      | Address       | The one question it answers     | Nav          |
| :-------- | :------------ | :------------------------------ | :----------- |
| Overview  | `/`           | What is this, and is it for me? | the wordmark |
| Install   | `/install/`   | How do I get it running?        | Start        |
| Configure | `/configure/` | How do I make it mine?          | Start        |

- One question to a page. A page that needs "and" is two pages.
- A page has a real address, so it can be linked, reloaded and opened in a new tab. Panels that JavaScript swaps under one address are the long page again, folded.
- An existing long page is split along its sections. Every section goes to a page or is dropped by name; none disappears without a word.

Done when every piece of content has a page, and every page has a place in the nav. Two kinds may be reached another way: articles, from the page that lists them, and the 404 page.

## 2. Build the nav

The same nav is on every page, fixed to the top. It is short: one row, at most five **pills**, small enough to read as a tool and not as content (about 0.8rem type, 1.75rem high).

- A group of two or more pages is a dropdown. A page that stands alone is a plain link, so most sites have a couple of dropdowns and one or two links.
- A dropdown opens on click, not on hover, which touch and keyboards do not have. One is open at a time, and Escape or a click elsewhere closes it.
- The current page carries `aria-current="page"`, and the pill of its group is marked too.
- On a phone the whole row still fits, since nobody can scroll a fixed bar to reach the last pill. Five pills are often too many for 390px: group them.
- The nav is one `<nav>`, in a `<header>` when there is a wordmark beside it.
- A fixed bar covers what is under it, so the page starts below it: one `--bar-height` sets both the bar and the padding of the body.
- No `href="#..."` in the nav, and no `scroll-behavior: smooth`. The skip link to `#main` is the one anchor every page has.

`assets/starter/` holds a working site with this nav, in `<details name="nav">`, which opens without JavaScript. A short script closes it on Escape, on a click elsewhere, and when the page is left, so that Back does not return to an open menu. Its links start at the root (`/install/`), so a page works at any depth. A site that lives below a path, such as a GitHub Pages project, needs that path in front.

## 3. Fit each page to the screen

A page fits when nothing scrolls at **1280×720**, a small laptop. Check 1440×900 as well.

When one does not fit, cut in this order:

1. **Words.** Most copy that does not fit was not needed.
1. **Layout.** Two columns beside each other instead of two blocks under each other.
1. **Split** it into two pages of the same dropdown.

Never make it fit by hiding: no `overflow: hidden` on the page, no fixed `height`, no scrolling box inside the page, no body text under 16px. Use `min-height: 100dvh`, so that a reader who zooms in or enlarges the type gets a page that grows, not one that is cut off.

Two exceptions:

- **Phones.** A page may scroll there, about two screens at most. Splitting further would cost more taps than it saves.
- **Reference and articles.** A command list or a blog post is as long as it is. Give it its own page, and keep it out of the pages that explain and sell. If it needs a table of contents, it is several pages.

## 4. Fade between pages

The browser does this between two real pages, with no router and no library:

```css
@media (prefers-reduced-motion: no-preference) {
  @view-transition { navigation: auto; }
}

.site-header { view-transition-name: site-header; }

::view-transition-group(*),
::view-transition-old(*),
::view-transition-new(*) { animation-duration: 200ms; }
```

- Both fades run at the same time, so a click costs 200ms and not 400. The named header stays still, and only the page under it changes.
- Put it in a stylesheet every page loads: the fade needs both pages to ask for it.
- A browser that lacks it changes pages without a fade, and someone who asked for less motion gets none. Both are fine. Do not add a client-side router to make up for it.
- Do not also fade or slide sections in as they appear. With nothing to scroll, there is nothing to reveal.

In Astro the same CSS goes in the global stylesheet; leave `<ClientRouter />` out.

## 5. Finish every page

- Its own `<title>`, description and canonical address, and an entry in the sitemap. The site has a 404 page with the same nav. The starter has no canonical address and no sitemap, because both need the site's real domain: add them.
- One `<h1>`. Focus is visible, and text passes WCAG AA.
- It reads with JavaScript off.
- Fonts and scripts ship with the site; nothing loads from a CDN.
- When a long page was split, its old anchors still lead somewhere. A server never sees `#install`, so the home page needs the redirect: `const moved = { "#install": "/install/" }; if (moved[location.hash]) location.replace(moved[location.hash]);`

## 6. Prove it

Serve the site, and never open it as a file: from `file://` there is no fade and `/install/` leads nowhere. `python3 -m http.server 8000 --directory <site>` is enough.

Copy `assets/pages.cy.js` into the Cypress suite, set `baseUrl` to the served address, and list the pages in it. A project without Cypress gets it as a development dependency. The check fails when:

- a page scrolls at either laptop size, or hides or scrolls something inside itself to fit;
- the nav is not fixed, or part of it, an open menu included, is off a phone's screen;
- a nav link is an anchor or leads nowhere, a page is missing from the nav, or the nav has a page the list lacks;
- a page does not ask for the fade.

Then look at it yourself, in a browser: click through the whole nav and watch the fade, open each dropdown with the keyboard, press Back, and take a screenshot of every page at 1280×720 and at 390×844. A page can pass the check and still be crammed.

Done when the check passes and you have looked at every page at both sizes. Report the page list, and say which pages are exceptions and why.
