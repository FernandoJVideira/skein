.pragma library

// Matching, order, selection and history of the search window.

const kinds = ["app", "setting", "action"];
const limit = 200;

// 0: the name or its words start with the text, 1: the name contains it, 2: only with the search words, -1: no match
function matchClass(label, words, query) {
  const q = query.trim().toLowerCase();
  if (q === "") {
    return 0;
  }
  const terms = q.split(/\s+/);
  const name = String(label).toLowerCase();
  const parts = name.split(/[\s\-_.,:\/()…]+/);
  if (name.startsWith(q) || terms.every(t => parts.some(p => p.startsWith(t)))) {
    return 0;
  }
  if (terms.every(t => name.includes(t))) {
    return 1;
  }
  const more = String(words ?? "").toLowerCase();
  return terms.every(t => name.includes(t) || more.includes(t)) ? 2 : -1;
}

function used(history) {
  const map = new Map();
  for (const entry of history) {
    map.set(entry.kind + "\n" + entry.id, entry);
  }
  return map;
}

// Match class, then how often, then how recently
function score(row, query, map) {
  const cls = matchClass(row.label, row.words, query);
  const entry = map.get(row.kind + "\n" + row.id);
  return [cls < 0 ? 3 : cls, -(entry?.count ?? 0), -(entry?.last ?? 0)];
}

function compare(a, b) {
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) {
      return a[i] - b[i];
    }
  }
  return 0;
}

// The rows that match, best first; an empty query leaves the list as it is
function rank(rows, query, history) {
  if (query.trim() === "") {
    return rows;
  }
  const map = used(history);
  return rows.filter(row => matchClass(row.label, row.words, query) >= 0)
    .map((row, index) => ({ row: row, index: index, score: score(row, query, map) }))
    // QML's sort() does not keep the order of equals by itself
    .sort((a, b) => compare(a.score, b.score) || String(a.row.label).toLowerCase().localeCompare(String(b.row.label).toLowerCase()) || a.index - b.index)
    .map(item => item.row);
}

// The best row of all groups on top, then each group without it. A tie goes to the earlier group.
// groups: [{ title, rows, max }], with each group's rows already in order. With no result at all, and no answer
// above them, the note says what the file search is doing.
function sections(groups, query, history, note, answered) {
  const map = used(history);
  let best = null;
  let bestScore = null;
  for (const group of groups) {
    for (const row of group.rows) {
      const s = score(row, query, map);
      if (best === null || compare(s, bestScore) < 0) {
        best = row;
        bestScore = s;
      }
    }
  }
  let result = best === null ? [] : [{ type: "header", label: "Best match" }, best];
  for (const group of groups) {
    const rows = group.rows.filter(row => row !== best).slice(0, group.max);
    if (rows.length > 0) {
      result = result.concat({ type: "header", label: group.title }, rows);
    }
  }
  if (result.length === 0 && note && !answered) {
    return [{ type: "header", label: "Files" }, { type: "empty", label: note }];
  }
  return result;
}

// The pages of Settings, then their rows. "dock" shares its label with "menubar", which is listed.
function settingRows(entries, pages) {
  const names = {};
  for (const page of pages) {
    names[page.page] = page.label;
  }
  const row = (id, label, words, sub, page, section, isPage) => ({
    type: "setting",
    kind: "setting",
    id: id,
    label: label,
    words: String(words),
    glyph: "\uf013",
    icon: "",
    sub: sub,
    page: page,
    section: section,
    isPage: isPage
  });
  return pages.filter(p => p.page !== "dock").map(p => row(p.page, p.label, p.words, "", p.page, "", true)).concat(entries.map(e => row(`${e.page}/${e.section}/${e.label}`, e.label, e.words, [names[e.page] ?? e.page, e.section].filter(part => part !== "").join(" › "), e.page, e.section, false)));
}

// Settings and actions whose "needs" is met. No parameter for one of them: QML would make "undefined" of a
// missing "needs".
function usable(entries, ai, tools) {
  return entries.filter(e => !e.needs || (e.needs === "ai" ? ai : tools.includes(e.needs)));
}

function selectable(row) {
  return row !== undefined && row.type !== "header" && row.type !== "empty";
}

function keyOf(row) {
  return row ? row.type + "\n" + (row.id ?? row.path ?? row.fi ?? row.scope ?? "") : "";
}

// Where the row with this key is now, or else the first row that can be selected (-1: none)
function keep(rows, key) {
  const index = rows.findIndex(row => selectable(row) && keyOf(row) === key);
  return index >= 0 ? index : rows.findIndex(row => selectable(row));
}

// History is [{ kind, id, count, last }]; a damaged file counts as empty
function load(text) {
  try {
    return JSON.parse(text).entries.filter(e => e && kinds.includes(e.kind) && typeof e.id === "string"
      && Number.isFinite(e.count) && Number.isFinite(e.last)).slice(0, limit);
  } catch (error) {
    return [];
  }
}

function record(history, kind, id, now) {
  if (!kinds.includes(kind)) {
    return history;
  }
  const old = history.find(e => e.kind === kind && e.id === id);
  return [{ kind: kind, id: id, count: (old?.count ?? 0) + 1, last: now }]
    .concat(history.filter(e => e !== old))
    .sort((a, b) => b.last - a.last)
    .slice(0, limit);
}

function dump(history) {
  return JSON.stringify({ entries: history });
}
