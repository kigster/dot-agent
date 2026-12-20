"use strict";

const { test } = require("node:test");
const assert = require("node:assert");
const { shortestRoute } = require("../lib");

test("finds the shortest route", () => {
  const map = { A: ["B", "C"], B: ["D"], C: ["D"], D: [] };
  assert.deepStrictEqual(shortestRoute(map, "A", "D"), ["A", "B", "D"]);
});
