// What the search decides without a window: order, groups, history and the action list.
import QtQml
import "../config/quickshell/skein/Actions.js" as Actions
import "../config/quickshell/skein/SearchRank.js" as Rank
import "../config/quickshell/skein/SettingsIndex.js" as Index

QtObject {
  property int failures: 0

  function check(what, got, wanted) {
    if (JSON.stringify(got) !== JSON.stringify(wanted)) {
      failures++;
      console.log(`  ${what}: got ${JSON.stringify(got)}, not ${JSON.stringify(wanted)}`);
    }
  }

  function row(label, words) {
    return {
      type: "app",
      kind: "app",
      id: label.toLowerCase(),
      label: label,
      words: words || ""
    };
  }

  function labels(rows) {
    return rows.map(r => r.label);
  }

  Component.onCompleted: {
    const rows = [row("Brave", "web"), row("Calculator"), row("Files", "folders"), row("Firefox"), row("Libre Calc"), row("Wi-Fi", "network")];
    check("empty query", Rank.rank(rows, "", []), rows);
    check("name before inside a name before words", labels(Rank.rank(rows.concat(row("Profile")), "fi", [])), ["Files", "Firefox", "Wi-Fi", "Profile"]);
    check("ignores case", labels(Rank.rank(rows, "FIRE", [])), ["Firefox"]);
    check("search words", labels(Rank.rank(rows, "netw", [])), ["Wi-Fi"]);
    check("every word", labels(Rank.rank(rows, "libre calc", [])), ["Libre Calc"]);
    check("a word that is missing", labels(Rank.rank(rows, "libre fox", [])), []);

    let history = [];
    history = Rank.record(history, "app", "firefox", 10);
    history = Rank.record(history, "app", "firefox", 20);
    history = Rank.record(history, "app", "files", 30);
    check("often before recent", labels(Rank.rank(rows, "fi", history)).slice(0, 2), ["Firefox", "Files"]);
    history = Rank.record(history, "app", "files", 40);
    check("recent when as often", labels(Rank.rank(rows, "fi", history)).slice(0, 2), ["Files", "Firefox"]);
    for (const time of [50, 60, 70]) {
      history = Rank.record(history, "app", "profile", time);
    }
    check("a better match before often", labels(Rank.rank(rows.concat(row("Profile")), "fi", history))[3], "Profile");

    for (const kind of ["file", "clip", "sum", "ask", "menu"]) {
      history = Rank.record(history, kind, "secret text", 80);
    }
    const saved = Rank.dump(history);
    check("no text, file or clipboard entry", saved.includes("secret"), false);
    check("only kind, id, count and time", Object.keys(JSON.parse(saved).entries[0]).sort(), ["count", "id", "kind", "last"]);
    check("saved and loaded", Rank.load(saved), history);
    for (const broken of ["", "{", "null", "[]", "{\"entries\": 3}", "{\"entries\": [null, 1, {}]}"]) {
      check(`damaged history ${broken}`, Rank.load(broken), []);
    }

    for (let i = 0; i < 250; i++) {
      history = Rank.record(history, "action", `a${i}`, 1000 + i);
    }
    check("limit", history.length, 200);
    check("oldest dropped", history.some(e => e.id === "files" || e.id === "a0"), false);
    check("newest kept", history.some(e => e.id === "a249"), true);

    const groups = [
      {
        title: "Applications",
        rows: Rank.rank(rows, "fi", []),
        max: 4
      },
      {
        title: "Files",
        rows: [],
        max: 5
      }
    ];
    const all = Rank.sections(groups, "fi", [], "Searching…", false);
    check("best match, then groups, no row twice, no note beside results", labels(all), ["Best match", "Files", "Applications", "Firefox", "Wi-Fi"]);
    check("headers are not selectable", all.filter(Rank.selectable).length, 3);
    check("new text selects the first row", Rank.keep(all, ""), 1);
    check("a kept row", Rank.keep(all, Rank.keyOf(all[4])), 4);
    check("a row that went away", Rank.keep(all, "app\ngone"), 1);
    check("nothing to select", Rank.keep([all[0]], ""), -1);

    const none = [
      {
        title: "Files",
        rows: [],
        max: 5
      }
    ];
    check("note when there is nothing else", labels(Rank.sections(none, "x", [], "No files found", false)), ["Files", "No files found"]);
    check("no note under a sum", Rank.sections(none, "12*7", [], "No files found", true), []);
    check("one file and no note", labels(Rank.sections([
      {
        title: "Files",
        rows: [row("quarterly")],
        max: 5
      }
    ], "quarterly", [], "No files found", false)), ["Best match", "quarterly"]);

    const equals = [];
    for (let i = 0; i < 40; i++) {
      equals.push(Object.assign(row("Night light"), {
        id: `n${i}`
      }));
    }
    const ordered = Rank.rank(equals, "night", []);
    check("equal rows keep their order", ordered.map(r => r.id), equals.map(r => r.id));
    const grouped = Rank.sections([
      {
        title: "Settings",
        rows: ordered,
        max: 3
      }
    ], "night", [], "", false);
    check("in groups too", grouped.filter(Rank.selectable).map(r => r.id), ["n0", "n1", "n2", "n3"]);

    const actions = Actions.list("update");
    check("action ids differ", new Set(actions.map(e => e.id)).size, actions.length);
    check("session actions ask first", actions.filter(e => ["logout", "restart", "shutdown"].includes(e.id)).map(e => e.ask !== undefined && e.menu === "session"), [true, true, true]);
    const bare = Rank.usable(actions.concat(Actions.own("Backup\tbackup.sh")), false, []);
    const found = bare.map(e => ({
          kind: "action",
          id: e.id,
          label: e.text,
          words: e.words
        }));
    check("log out is found without any tool", Rank.rank(found, "log out", [])[0]?.id, "logout");
    check("your own entry is usable", bare.some(e => e.id === "own:Backup"), true);
    check("a missing tool hides its action", bare.some(e => e.id === "tmux-keys"), false);
    check("and shows it once there", Rank.usable(actions, false, ["tmux"]).some(e => e.id === "tmux-keys"), true);

    const own = Actions.own("# comment\n\nBackup\tbackup.sh --now\n");
    check("own menu entries", own.map(e => [e.text, e.command]), [["Backup", "backup.sh --now"]]);

    const settings = Rank.settingRows([
      {
        page: "menubar",
        section: "Look",
        label: "Position",
        words: "top bottom"
      }
    ], [
      {
        page: "dock",
        label: "Menu bar",
        words: "dock"
      },
      {
        page: "menubar",
        label: "Menu bar",
        words: "bar"
      }
    ]);
    check("pages once, then rows", settings.map(r => [r.id, r.label, r.sub, r.isPage]), [["menubar", "Menu bar", "", true], ["menubar/Look/Position", "Position", "Menu bar › Look", false]]);

    const dock = tools => Rank.usable(Index.entries, false, tools).filter(e => e.page === "dock").map(e => e.label);
    check("with the Dock off only its switch is found", dock([]), ["Show dock"]);
    check("with it on also a row under More", dock(["dock"]).includes("Magnified size"), true);

    Qt.exit(failures === 0 ? 0 : 1);
  }
}
