"use strict";

// Breadth-first search over an adjacency map: { stop: [neighbour, ...] }.
function shortestRoute(map, from, to) {
  const previous = new Map([[from, null]]);
  const queue = [from];
  while (queue.length > 0) {
    const stop = queue.shift();
    if (stop === to) break;
    for (const next of map[stop] ?? []) {
      if (!previous.has(next)) {
        previous.set(next, stop);
        queue.push(next);
      }
    }
  }
  if (!previous.has(to)) return null;
  const route = [];
  for (let stop = to; stop !== null; stop = previous.get(stop)) route.unshift(stop);
  return route;
}

module.exports = { shortestRoute };
