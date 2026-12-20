#!/usr/bin/env node
"use strict";

const { shortestRoute } = require("../lib");

const map = { Harbour: ["Market"], Market: ["Harbour", "Station"], Station: ["Market"] };
const [from = "Harbour", to = "Station"] = process.argv.slice(2);
const route = shortestRoute(map, from, to);
if (route === null) {
  console.error(`no route from ${from} to ${to}`);
  process.exit(1);
}
console.log(route.join(" -> "));
