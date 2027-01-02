import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "Actions.js" as Actions
import "SearchRank.js" as Rank
import "SettingsIndex.js" as SettingsIndex

// Launcher and dmenu-style picker (replaces Wofi).
// Opened over IPC by skein-launch-picker, which waits for the choice on a FIFO.
Scope {
  id: root

  property bool active: false
  property string mode: "dmenu" // dmenu | drun
  property string prompt: ""
  property int panelWidth: 600
  property int panelHeight: 400
  property bool markup: false
  property string outFile: ""
  property var items: []
  property string query: ""

  readonly property string mono: Skein.monoFamily

  // Grows with large text only
  readonly property int rowHeight: Skein.px(40)
  readonly property int iconSize: Skein.px(30)

  // Every picker shares one Spotlight-style look. The app launcher (drun) adds the
  // Applications / Files / Actions / Clipboard search; menus (dmenu) just list their choices.
  readonly property bool apps: mode === "drun"
  property int pendingSelect: -1
  property string scope: "all" // all | apps | files | actions | clipboard
  property var fileResults: []
  property string fileState: "" // "" | searching | done | missing
  property var fileSearch: null
  property var sumSearch: null
  property var sum: ({
      query: "",
      result: ""
    })
  property var clipItems: []
  property var ownActions: []
  property var history: []
  property string agent: ""
  // The selected row stays selected when late results change the list, once you have moved to it
  property bool moved: false
  property string selectedKey: ""
  property var pointer: null

  readonly property string historyFile: `${Quickshell.env("XDG_STATE_HOME") || `${Skein.home}/.local/state`}/skein/search-history.json`

  readonly property var scopes: [
    {
      id: "apps",
      label: "Applications",
      glyph: "\uf009"
    },
    {
      id: "files",
      label: "Files",
      glyph: "\uf07b"
    },
    {
      id: "actions",
      label: "Actions",
      glyph: "\uf0e7"
    },
    {
      id: "clipboard",
      label: "Clipboard",
      glyph: "\uf0ea"
    }
  ]

  readonly property var spotRows: root.spotBuild()

  readonly property var filtered: {
    const q = root.query.toLowerCase();
    if (q === "") {
      return root.items;
    }
    return root.items.filter(item => item.plain.toLowerCase().includes(q));
  }

  function appRows(): var {
    return root.items.map(item => ({
          type: "app",
          kind: "app",
          label: item.label,
          glyph: "",
          icon: item.icon,
          sub: "",
          id: item.id
        }));
  }

  function settingRows(): var {
    return Rank.settingRows(Rank.usable(SettingsIndex.entries, Skein.ai, DockConfig.searchTools), SettingsIndex.pages);
  }

  function actionRows(): var {
    return Rank.usable(Actions.list(Skein.updateCommand).concat(root.ownActions), Skein.ai, Skein.tools).map(entry => ({
          type: "action",
          kind: "action",
          id: entry.id,
          label: entry.text,
          words: entry.words ?? "",
          glyph: entry.glyph ?? "\uf0e7",
          icon: "",
          sub: "",
          command: entry.command,
          ask: entry.ask ?? ""
        }));
  }

  // A file name can hold a line break, and a row has one line. The path keeps it.
  function oneLine(text: var): string {
    return String(text ?? "").replace(/[\r\n\u2028\u2029]+/g, " ");
  }

  function note(label: string): var {
    return {
      type: "empty",
      label: label
    };
  }

  function fileNote(q: string): string {
    if (root.fileState === "searching") {
      return "Searching…";
    }
    if (root.fileState === "missing") {
      return "File search needs fd, which is not installed";
    }
    return q.length < 2 ? "" : "No files found";
  }

  function spotBuild(): var {
    const q = root.query.trim();
    const lower = q.toLowerCase();

    if (!root.apps) {
      const menu = root.filtered.map((item, i) => ({
            type: "menu",
            label: item.label,
            rich: root.markup ? root.richText(item.text) : "",
            glyph: item.glyph,
            icon: item.icon,
            sub: item.trailing,
            fi: i
          }));
      return menu.length > 0 ? menu : [root.note("No results")];
    }

    if (root.scope === "all" && q === "") {
      return root.scopes.map((entry, i) => ({
            type: "category",
            scope: entry.id,
            label: entry.label,
            glyph: entry.glyph,
            icon: "",
            sub: `Ctrl+${i + 1}`
          }));
    }

    const apps = () => Rank.rank(root.appRows(), q, root.history);
    const actions = () => Rank.rank(root.actionRows(), q, root.history);
    const clips = () => root.clipItems.filter(item => lower.split(/\s+/).every(term => item.text.toLowerCase().includes(term))).map(item => ({
          type: "clip",
          label: item.text,
          glyph: "\uf0ea",
          icon: "",
          sub: "",
          id: item.id
        }));

    const sum = root.sum.query === q ? root.sum.result : "";
    let rows = [];
    switch (root.scope) {
    case "apps":
      rows = apps();
      break;
    case "files":
      rows = root.fileResults;
      break;
    case "actions":
      rows = actions();
      break;
    case "clipboard":
      rows = clips();
      break;
    default:
      rows = Rank.sections([
        {
          title: "Applications",
          rows: apps(),
          max: 4
        },
        {
          title: "Settings",
          rows: Rank.rank(root.settingRows(), q, root.history),
          max: 4
        },
        {
          title: "Actions",
          rows: actions(),
          max: 2
        },
        {
          title: "Files",
          rows: root.fileResults,
          max: 5
        },
        {
          title: "Clipboard",
          rows: clips(),
          max: 3
        }
      ], q, root.history, root.fileNote(q), sum !== "");
      if (sum !== "") {
        rows.unshift({
          type: "sum",
          label: sum,
          glyph: "\uf1ec",
          icon: "",
          sub: "Copy"
        });
      }
      if (Skein.ai) {
        const name = root.agent === "" ? "an agent" : root.agent.charAt(0).toUpperCase() + root.agent.slice(1);
        rows.push({
          type: "ask",
          label: `Ask ${name}: ${q}`,
          glyph: "\uf0e5",
          icon: "",
          sub: ""
        });
      }
    }

    if (rows.length === 0) {
      let hint = "No results";
      if (root.scope === "files") {
        hint = q.length < 2 ? "Type to search your files" : root.fileNote(q);
      }
      return [root.note(hint)];
    }
    return rows;
  }

  function selectable(row: var): bool {
    return Rank.selectable(row);
  }

  // Move to a row by hand: it stays selected while the list changes
  function select(index: int): void {
    spotList.currentIndex = index;
    root.moved = true;
    root.selectedKey = Rank.keyOf(root.spotRows[index]);
  }

  function step(dir: int): void {
    root.select(root.stepSelection(spotList.currentIndex, dir));
  }

  // Next selectable row from `from` in direction `dir` (+1/-1), staying put at the ends
  function stepSelection(from: int, dir: int): int {
    let i = from + dir;
    while (i >= 0 && i < root.spotRows.length) {
      if (root.selectable(root.spotRows[i])) {
        return i;
      }
      i += dir;
    }
    return from;
  }

  function spotActivate(row: var): void {
    if (!root.selectable(row)) {
      return;
    }
    switch (row.type) {
    case "menu":
      root.choose(row.fi);
      return;
    case "category":
      root.scope = row.scope;
      spotInput.text = "";
      return;
    case "app":
      root.remember(row);
      Quickshell.execDetached(["uwsm-app", "--", `${row.id}.desktop`]);
      break;
    case "setting":
      root.remember(row);
      Quickshell.execDetached(["qs", "-c", "skein", "ipc", "call", "settings"].concat(row.isPage ? ["page", row.page] : ["row", row.page, row.section, row.label]));
      break;
    case "file":
      Quickshell.execDetached(["xdg-open", row.path]);
      break;
    case "clip":
      Quickshell.execDetached([`${Skein.skeinPath}/libexec/skein-clipboard`, "copy", row.id]);
      break;
    case "sum":
      Quickshell.execDetached(["bash", "-c", 'printf %s "$1" | wl-copy && notify-send -u low "Copied to the clipboard"', "_", row.label]);
      break;
    case "ask":
      Quickshell.execDetached([`${Skein.skeinPath}/libexec/skein-agent`, "--pick", "--prompt", root.query.trim()]);
      break;
    case "action":
      if (row.id === "forget") {
        root.history = [];
        root.saveHistory();
        break;
      }
      root.remember(row);
      if (row.ask !== "") {
        Skein.askMenu(row.id);
      } else {
        Skein.run(row.command);
      }
      break;
    }
    root.active = false;
  }

  function remember(row: var): void {
    root.history = Rank.record(root.history, row.kind, row.id, Date.now());
    root.saveHistory();
  }

  // mktemp makes the file for you alone, and the rename replaces the old one in one step
  function saveHistory(): void {
    Quickshell.execDetached(["bash", "-c", 'mkdir -p "${1%/*}" && new=$(mktemp "$1.XXXXXX") && printf %s "$2" >"$new" && mv -f "$new" "$1"', "_", root.historyFile, Rank.dump(root.history)]);
  }

  function setScope(name: string): void {
    root.scope = name;
    spotInput.text = "";
    root.startLookups();
    root.searchFiles();
  }

  function filesWanted(): bool {
    return root.apps && root.query.trim().length >= 2 && (root.scope === "all" || root.scope === "files");
  }

  // Results of the old text go at once, and the search that looks for them stops
  function startLookups(): void {
    for (const old of [root.fileSearch, root.sumSearch]) {
      if (old) {
        old.running = false;
        old.destroy();
      }
    }
    root.fileSearch = null;
    root.sumSearch = null;
    root.fileResults = [];
    root.fileState = root.filesWanted() ? "searching" : "";
  }

  function lookUp(script: string, done: var): var {
    const q = root.query.trim();
    const proc = lookup.createObject(root, {
      command: [`${Skein.skeinPath}/libexec/${script}`, q],
      query: q,
      done: done
    });
    proc.running = true;
    return proc;
  }

  function searchFiles(): void {
    if (!root.filesWanted() || root.fileSearch) {
      return;
    }
    root.fileState = "searching";
    root.fileSearch = root.lookUp("skein-search-files", (query, output, code) => {
      root.fileSearch = null;
      if (query === root.query.trim()) {
        root.fileResults = root.parseFiles(output);
        root.fileState = code === 127 ? "missing" : "done";
      }
    });
  }

  function calculate(): void {
    // The script decides what is a sum; without a digit there is none
    if (!root.apps || root.scope !== "all" || root.sumSearch || !/[0-9]/.test(root.query)) {
      return;
    }
    root.sumSearch = root.lookUp("skein-calculate", (query, output, code) => {
      root.sumSearch = null;
      root.sum = {
        query: query,
        result: output.trim()
      };
    });
  }

  function parseFiles(text: string): var {
    return text.split("\0").filter(line => line !== "").map(line => {
      const isFolder = line.endsWith("/");
      const path = isFolder ? line.slice(0, -1) : line;
      const cut = path.lastIndexOf("/");
      return {
        type: "file",
        label: path.slice(cut + 1),
        glyph: isFolder ? "\uf07b" : "\uf15b",
        icon: "",
        sub: path.slice(0, cut).replace(Skein.home, "~"),
        path: path
      };
    });
  }

  function parseClips(text: string): var {
    return text.split("\n").filter(line => line !== "").map(line => {
      const tab = line.indexOf("\t");
      return {
        id: line.slice(0, tab),
        text: line.slice(tab + 1)
      };
    });
  }

  function plainText(text: string): string {
    return root.markup ? text.replace(/<[^>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&") : text;
  }

  function richText(text: string): string {
    return text.replace(/<tt>/g, '<span style="font-family:monospace">').replace(/<\/tt>/g, "</span>");
  }

  // Hand the choice (or nothing, when cancelled) to whoever is waiting on the FIFO
  function reply(text: string): void {
    if (root.outFile !== "") {
      Quickshell.execDetached(["bash", "-c", 'printf %s "$1" > "$2"', "_", text, root.outFile]);
      root.outFile = "";
    }
  }

  function close(): void {
    root.reply("");
    root.active = false;
  }

  function choose(index: int): void {
    const item = root.filtered[index];
    if (!item) {
      return;
    }
    if (root.mode === "drun") {
      Quickshell.execDetached(["uwsm-app", "--", `${item.id}.desktop`]);
      root.active = false;
    } else {
      root.reply(item.text);
      root.active = false;
    }
  }

  // The installed apps. Quickshell scans the desktop entries in the background, so this is empty
  // until that is done; the Connections below fills the list in when it arrives.
  function appItems(): var {
    return DesktopEntries.applications.values.filter(entry => !entry.noDisplay).sort((a, b) => a.name.localeCompare(b.name)).map(entry => ({
          text: entry.name,
          label: entry.name,
          plain: entry.name,
          glyph: "",
          trailing: "",
          id: entry.id,
          icon: Quickshell.iconPath(entry.icon, true) ?? ""
        }));
  }

  function loadItems(itemsFile: string): void {
    if (root.mode === "drun") {
      root.items = root.appItems();
    } else {
      itemsView.path = "";
      itemsView.path = itemsFile;
      root.items = itemsView.text().split("\n").filter(line => line !== "").map(line => {
        // "<glyph>  Label<TAB>trailing": the glyph gets its own column, the trailing text sits on the right
        const [left, trailing = ""] = line.split("\t");
        const glyph = left.match(/^([\uE000-\uF8FF]|[\uD800-\uDBFF][\uDC00-\uDFFF])\s+/);
        const label = glyph ? left.slice(glyph[0].length) : left;
        return {
          text: line,
          label: label,
          plain: root.plainText(label),
          glyph: glyph ? glyph[1] : "",
          trailing: trailing,
          id: "",
          icon: ""
        };
      });
    }
  }

  Connections {
    target: DesktopEntries.applications

    function onValuesChanged(): void {
      if (root.active && root.mode === "drun") {
        root.items = root.appItems();
      }
    }
  }

  Component {
    id: lookup

    Process {
      id: proc

      property string query
      property var done

      stdout: StdioCollector {
        id: collected
      }
      onExited: code => {
        proc.done(proc.query, collected.text, code);
        proc.destroy();
      }
    }
  }

  FileView {
    id: historyView

    path: root.historyFile
    printErrors: false
    onLoaded: root.history = Rank.load(text())
    onLoadFailed: root.history = []
  }

  FileView {
    id: ownFile

    path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Skein.home}/.config`}/skein/menu-items`
    printErrors: false
    onLoaded: root.ownActions = Actions.own(text())
    onLoadFailed: root.ownActions = []
  }

  Process {
    id: agentProc

    command: [`${Skein.skeinPath}/libexec/skein-default-agent`]
    stdout: StdioCollector {
      onStreamFinished: root.agent = text.trim()
    }
  }

  Process {
    id: clipProc

    command: [`${Skein.skeinPath}/libexec/skein-clipboard`, "list"]
    stdout: StdioCollector {
      onStreamFinished: root.clipItems = root.parseClips(text)
    }
  }

  Timer {
    id: fileTimer

    interval: 140
    onTriggered: {
      root.searchFiles();
      root.calculate();
    }
  }

  IpcHandler {
    target: "picker"

    function open(mode: string, prompt: string, width: int, height: int, markup: bool, preselect: int, itemsFile: string, outFile: string, search: string): void {
      if (root.active) {
        root.reply("");
      }
      root.mode = mode;
      root.prompt = prompt;
      root.panelWidth = width;
      root.panelHeight = height;
      root.markup = markup;
      root.outFile = outFile;
      root.query = search;
      root.loadItems(itemsFile);
      root.pendingSelect = preselect > 0 && preselect <= root.items.length ? preselect - 1 : -1;
      root.scope = "all";
      root.startLookups();
      root.moved = false;
      root.pointer = null;
      if (root.apps) {
        clipProc.running = false;
        clipProc.running = true;
        historyView.reload();
        ownFile.reload();
        if (Skein.ai) {
          agentProc.running = true;
        }
      }
      Skein.refreshTools();
      root.active = true;
      if (root.pendingSelect >= 0) {
        spotList.currentIndex = root.pendingSelect;
        root.pendingSelect = -1;
      }
    }

    function close(): void {
      if (root.active) {
        root.close();
      }
    }

    function isOpen(): bool {
      return root.active;
    }
  }

  FileView {
    id: itemsView

    blockLoading: true
    printErrors: false
  }

  PanelWindow {
    id: window

    visible: root.active
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "skein-picker"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    onVisibleChanged: {
      if (visible) {
        spotInput.text = root.query;
        spotInput.forceActiveFocus();
        if (root.pendingSelect >= 0) {
          spotList.currentIndex = root.pendingSelect;
          root.pendingSelect = -1;
        }
        spotFade.restart();
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    Item {
      id: spotRoot

      // The height of the launcher with its four categories
      readonly property int startHeight: bar.height + 10 + 4 * root.rowHeight + 16
      // The most the result list can take without leaving the screen
      readonly property int listRoom: window.screen.height - (root.apps ? Math.round((window.screen.height - startHeight) / 2) : Skein.spaceXl) - bar.height - 10 - 16 - Skein.spaceXl

      width: Math.min(Skein.px(root.apps ? 560 : Math.max(root.panelWidth, 360)), window.screen.width - 2 * Skein.spaceXl)
      x: Math.round((parent.width - width) / 2)
      // The launcher is centred as it opens (the bar and its four categories), so the bar stays put as
      // results appear below it; menus are centred on their own height
      y: root.apps ? Math.round((parent.height - startHeight) / 2) : Math.round((parent.height - height) / 2)
      height: bar.height + 10 + card.height

      NumberAnimation on opacity {
        id: spotFade

        running: false
        from: 0
        to: 1
        duration: Skein.normal
        easing.type: Skein.easing
      }

      // Search field
      Rectangle {
        id: bar

        width: parent.width
        height: Skein.px(50)
        radius: Skein.radius
        // Frosted glass with Liquid Glass: a veil over the blurred screen (see default/hypr/apps/picker.lua)
        color: Qt.alpha(Skein.background, Skein.glass ? 0.55 : 1)
        border.width: 1
        border.color: Skein.lineStrong

        MouseArea {
          anchors.fill: parent
        }

        Text {
          id: magnifier

          anchors.verticalCenter: parent.verticalCenter
          x: 22
          text: ""
          color: Skein.muted
          font.family: root.mono
          font.pointSize: Skein.textTitle
        }

        // The chosen category, shown in front of the text like Spotlight's token
        Rectangle {
          id: scopeChip

          readonly property var info: root.scopes.find(entry => entry.id === root.scope)

          visible: root.scope !== "all"
          anchors.verticalCenter: parent.verticalCenter
          x: magnifier.x + magnifier.width + 14
          width: chipText.implicitWidth + 24
          height: Math.max(30, chipText.implicitHeight)
          radius: Skein.radiusInner
          color: Skein.accent

          Text {
            id: chipText

            anchors.centerIn: parent
            text: scopeChip.info ? scopeChip.info.label : ""
            color: Skein.accentText
            font.family: Skein.fontFamily
            font.pointSize: Skein.textTitle
            font.weight: Font.Medium
          }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          x: spotInput.x
          visible: spotInput.text === ""
          text: root.apps ? "Search" : root.prompt
          color: Skein.muted
          font.family: Skein.fontFamily
          font.pointSize: Skein.textTitle
        }

        TextInput {
          id: spotInput

          x: scopeChip.visible ? scopeChip.x + scopeChip.width + 12 : magnifier.x + magnifier.width + 14
          width: parent.width - x - 24
          height: parent.height
          verticalAlignment: TextInput.AlignVCenter
          color: Skein.foreground
          selectionColor: Skein.accent
          selectedTextColor: Skein.accentText
          font.family: Skein.fontFamily
          font.pointSize: Skein.textTitle
          clip: true
          onTextChanged: {
            root.moved = false;
            root.query = text;
            root.startLookups();
            fileTimer.restart();
            spotList.currentIndex = root.stepSelection(-1, 1);
          }
          onAccepted: root.spotActivate(root.spotRows[spotList.currentIndex])

          Keys.onEscapePressed: root.close()
          Keys.onDownPressed: root.step(1)
          Keys.onUpPressed: root.step(-1)
          Keys.onTabPressed: root.step(1)
          Keys.onBacktabPressed: root.step(-1)
          Keys.onPressed: event => {
            if (event.modifiers & Qt.ControlModifier) {
              const number = event.key - Qt.Key_0;
              if (root.apps && number >= 1 && number <= root.scopes.length) {
                root.setScope(root.scopes[number - 1].id);
                event.accepted = true;
              } else if (event.key === Qt.Key_N || event.key === Qt.Key_J) {
                root.step(1);
                event.accepted = true;
              } else if (event.key === Qt.Key_P || event.key === Qt.Key_K) {
                root.step(-1);
                event.accepted = true;
              }
            } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
              const dir = event.key === Qt.Key_PageDown ? 1 : -1;
              for (let n = 0; n < 8; n++) {
                root.step(dir);
              }
              event.accepted = true;
            } else if (event.key === Qt.Key_Backspace && text === "" && root.scope !== "all") {
              // Backspace on an empty field drops the category token
              root.setScope("all");
              event.accepted = true;
            }
          }
        }
      }

      // Results
      Rectangle {
        id: card

        y: bar.height + 10
        width: parent.width
        height: Math.min(spotList.contentHeight, spotRoot.listRoom, root.apps ? 8 * root.rowHeight : Math.max(Skein.px(root.panelHeight - 80), 8 * root.rowHeight)) + 16
        radius: Skein.radius
        color: Qt.alpha(Skein.background, Skein.glass ? 0.55 : 1)
        border.width: 1
        border.color: Skein.line
        clip: true

        Behavior on height {
          NumberAnimation {
            duration: Skein.normal
            easing.type: Skein.easing
          }
        }

        MouseArea {
          anchors.fill: parent
        }

        ListView {
          id: spotList

          x: 10
          y: 8
          width: parent.width - 20
          // The card is the content plus 16, so the list fits its content exactly. Shorter than that, the
          // list scrolls a few pixels whenever the first or last row is hovered or selected.
          height: parent.height - 16
          clip: true
          model: root.spotRows
          currentIndex: 0
          // A new list starts at its first row, unless you had moved to a row that is still there
          onModelChanged: {
            if (root.pendingSelect < 0) {
              currentIndex = Rank.keep(root.spotRows, root.moved ? root.selectedKey : "");
            }
          }
          highlightMoveDuration: 0
          highlightRangeMode: ListView.NoHighlightRange
          boundsBehavior: Flickable.StopAtBounds

          delegate: Item {
            id: srow

            required property var modelData
            required property int index

            readonly property bool current: ListView.isCurrentItem && root.selectable(srow.modelData)
            readonly property bool plain: srow.modelData.type === "header" || srow.modelData.type === "empty"

            width: spotList.width
            height: srow.modelData.type === "header" ? Skein.px(28) : root.rowHeight

            Text {
              visible: srow.modelData.type === "header"
              anchors.verticalCenter: parent.verticalCenter
              anchors.verticalCenterOffset: 4
              x: 14
              text: srow.modelData.label
              color: Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
              font.weight: Font.Medium
            }

            Text {
              visible: srow.modelData.type === "empty"
              anchors.centerIn: parent
              text: srow.modelData.label
              color: Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textTitle
            }

            Rectangle {
              visible: !srow.plain
              anchors.fill: parent
              radius: Skein.radiusInner
              color: srow.current ? Skein.selected : "transparent"

              Text {
                visible: (srow.modelData.icon ?? "") === "" && (srow.modelData.glyph ?? "") !== ""
                anchors.verticalCenter: parent.verticalCenter
                x: 12
                width: root.iconSize
                horizontalAlignment: Text.AlignHCenter
                text: srow.modelData.glyph ?? ""
                color: srow.current ? Skein.foreground : Skein.muted
                font.family: root.mono
                font.pointSize: Skein.textTitle
              }

              Image {
                visible: (srow.modelData.icon ?? "") !== ""
                anchors.verticalCenter: parent.verticalCenter
                x: 12
                width: root.iconSize
                height: root.iconSize
                source: srow.modelData.icon ?? ""
                sourceSize: Qt.size(2 * root.iconSize, 2 * root.iconSize)
                asynchronous: true
              }

              Text {
                id: rowLabel

                anchors.verticalCenter: parent.verticalCenter
                x: 24 + root.iconSize
                width: parent.width - x - (rowSub.visible ? Math.min(rowSub.implicitWidth, parent.width * 0.4) + 30 : 14)
                elide: Text.ElideRight
                textFormat: (srow.modelData.rich ?? "") !== "" ? Text.RichText : Text.PlainText
                text: (srow.modelData.rich ?? "") !== "" ? srow.modelData.rich : root.oneLine(srow.modelData.label)
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textTitle
                font.weight: srow.current ? Font.Medium : Font.Normal
              }

              Text {
                id: rowSub

                visible: (srow.modelData.sub ?? "") !== ""
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 16
                width: Math.min(implicitWidth, parent.width * 0.4)
                elide: Text.ElideLeft
                horizontalAlignment: Text.AlignRight
                text: root.oneLine(srow.modelData.sub)
                color: Skein.muted
                font.family: Skein.fontFamily
                font.pointSize: Skein.textTitle
              }
            }

            MouseArea {
              anchors.fill: parent
              enabled: !srow.plain
              hoverEnabled: true
              onEntered: {
                if (!root.apps) {
                  root.select(srow.index);
                }
              }
              // In search, only a pointer that really moved selects: rows also appear under a still one
              onPositionChanged: mouse => {
                const at = mapToItem(null, mouse.x, mouse.y);
                if (root.pointer !== null && (at.x !== root.pointer.x || at.y !== root.pointer.y)) {
                  root.select(srow.index);
                }
                root.pointer = at;
              }
              onClicked: root.spotActivate(srow.modelData)
            }
          }
        }
      }
    }
  }
}
