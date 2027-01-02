import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import "SearchRank.js" as Rank
import "SettingsIndex.js" as Index

// Settings window in the Skein Search style: a pill search field, your account and the pages in
// named groups (the selected one filled), and the page on the right.
// A transparent full-screen layer catches clicks outside the window, and Escape closes it.
//   qs -c skein ipc call settings toggle|open|close|page <name>|row <page> <section> <label>
Scope {
  id: root

  property bool active: false
  property bool barVisible: true
  property string page: "appearance"
  property string query: ""

  // A page with a parent is not in the sidebar: its parent's row is the highlighted one, and holds its search words
  // Labels and search words come from SettingsIndex.js, which the search window reads too
  readonly property var pages: [
    {
      key: "network",
      group: "Connections",
      glyph: Skein.glyph(0xf1eb)
    },
    {
      key: "bluetooth",
      group: "Connections",
      glyph: Skein.glyph(0xf00af)
    },
    {
      key: "appearance",
      group: "Desktop",
      glyph: Skein.glyph(0xf1fc)
    },
    {
      key: "wallpaper",
      label: "Wallpaper",
      group: "Desktop",
      glyph: Skein.glyph(0xf03e),
      parent: "appearance"
    },
    {
      key: "menubar",
      group: "Desktop",
      glyph: Skein.glyph(0xf035c)
    },
    {
      key: "dock",
      group: "Desktop",
      glyph: Skein.glyph(0xf035c),
      parent: "menubar"
    },
    {
      key: "windows",
      group: "Desktop",
      glyph: Skein.glyph(0xf2d0)
    },
    {
      key: "notifications",
      group: "Desktop",
      glyph: Skein.glyph(0xf0f3)
    },
    {
      key: "display",
      group: "Devices",
      glyph: Skein.glyph(0xf0379)
    },
    {
      key: "audio",
      group: "Devices",
      glyph: Skein.glyph(0xf028)
    },
    {
      key: "input",
      group: "Devices",
      glyph: Skein.glyph(0xf11c)
    },
    {
      key: "power",
      group: "Devices",
      glyph: Skein.glyph(0xf0e7)
    },
    {
      key: "apps",
      group: "Apps",
      glyph: Skein.glyph(0xf009)
    },
    {
      key: "agents",
      group: "Apps",
      glyph: Skein.glyph(0xf06a9)
    },
    {
      key: "users",
      group: "System",
      glyph: Skein.glyph(0xf0c0)
    },
    {
      key: "system",
      group: "System",
      glyph: Skein.glyph(0xf013)
    },
    {
      key: "advanced",
      group: "System",
      glyph: Skein.glyph(0xf0ad)
    }
  ].map(p => {
    const named = Index.pages.find(n => n.page === p.key);
    return named ? Object.assign(p, {
      label: named.label,
      keywords: named.words
    }) : p;
  })
  readonly property var oldNames: ({
      defaults: "apps",
      about: "system"
    })

  readonly property var visiblePages: pages.filter(p => !p.parent && Rank.matchClass(p.label, p.keywords, query) >= 0)
  // Single rows that match, listed under the pages, best first
  readonly property var rowHits: {
    if (query.trim() === "") {
      return [];
    }
    const shown = Rank.usable(Index.entries, Skein.ai, DockConfig.searchTools);
    // Class by class, not sort(): QML's does not keep the order of equals
    return [0, 1, 2].reduce((rows, best) => rows.concat(shown.filter(e => Rank.matchClass(e.label, e.words, query) === best)), []).slice(0, 12);
  }
  // The best page or row. A page wins a tie only by its name (classes 0 and 1), not by its keywords
  readonly property int bestChoice: {
    const classes = visiblePages.map(p => Rank.matchClass(p.label, p.keywords, query));
    const best = Math.min(...classes);
    if (rowHits.length === 0) {
      return Math.max(0, classes.indexOf(best));
    }
    const row = Rank.matchClass(rowHits[0].label, rowHits[0].words, query);
    return best < row || (best === row && best < 2) ? classes.indexOf(best) : visiblePages.length;
  }
  property int picked: -1 // chosen with the arrows; -1 until then
  onQueryChanged: picked = -1
  readonly property int selection: picked >= 0 ? picked : bestChoice // among visiblePages, then rowHits, while searching

  // What the keyboard chose in the search field; with nothing typed it walks the pages
  function step(direction: int): void {
    if (query.trim() === "") {
      const at = visiblePages.findIndex(p => p.key === sidebarKey);
      page = visiblePages[Math.max(0, Math.min(visiblePages.length - 1, at + direction))].key;
    } else {
      picked = Math.max(0, Math.min(visiblePages.length + rowHits.length - 1, selection + direction));
    }
  }

  function openChoice(): void {
    if (selection < visiblePages.length) {
      page = visiblePages[selection].key;
    } else {
      const hit = rowHits[selection - visiblePages.length];
      if (hit) {
        openRow(hit.page, hit.section, hit.label);
      }
    }
  }

  // The row asked for, until it shows up or two seconds pass
  property var wanted: null

  function openRow(name: string, section: string, label: string): void {
    const key = oldNames[name] ?? name;
    wanted = null;
    open(key);
    if (page === key) {
      wanted = {
        section: section,
        label: label,
        tries: 20
      };
    }
  }

  readonly property var failureNames: ({
      "skein-caps-key": "the Caps Lock key",
      "skein-toggle-touchpad": "the touchpad",
      "skein-toggle-touchscreen": "the touchscreen",
      "skein-default-browser": "the default browser",
      "skein-default-terminal": "the default terminal",
      "skein-default-editor": "the default editor",
      "skein-default-agent": "the coding agent",
      "skein-toggle-crash-capture": "crash capture",
      "agents/skein-agents-setup": "the Claude Code limits",
      "skein-toggle-update-check": "the update check",
      "skein-toggle-weather-check": "the weather check",
      "skein-ai": "the AI integration",
      "skein-menubar": "the menu bar",
      "skein-restart-hypridle": "idle locking",
      "skein-restart-hyprsunset": "Night light",
      "skein-restart-bar": "the menu bar",
      "skein-restart-xcompose": "the Compose key",
      "skein-user-admin": "the administrator right",
      "skein-user-fullname": "the full name",
      "skein-user-delete": "the account",
      "skein-theme-bg-set": "the wallpaper",
      "skein-wallpaper-fit": "the wallpaper fill",
      "skein-display-text-size": "the text size",
      "skein-font-set": "the terminal font",
      "skein-motion": "the animation speed",
      "skein-glass": "Liquid Glass",
      "skein-monitors-set": "the displays",
      "skein-hyprland-monitor-scaling": "the scale",
      "skein-share-picker": "the screen sharing picker",
      "skein-network-dns": "the DNS servers",
      "skein-restart-pipewire": "sound",
      "skein-restart-bluetooth": "Bluetooth",
      "skein-restart-wifi": "Wi-Fi"
    })
  property string failure: ""

  function finished(script: string, code: int): void {
    if (code === 0) {
      failure = "";
      return;
    }
    // 126: the password window was dismissed; 130: cancelled in a terminal
    failure = code === 126 || code === 130 ? "Not changed" : `Could not change ${failureNames[script] ?? "that setting"}`;
    failureTimer.restart();
  }

  Timer {
    id: failureTimer

    interval: 8000
    onTriggered: root.failure = ""
  }

  readonly property var currentPage: pages.find(p => p.key === page)
  readonly property string pageTitle: currentPage?.label ?? ""
  readonly property string sidebarKey: currentPage?.parent ?? page
  readonly property bool tabbed: page === "menubar" || page === "dock"

  // Switch and default states from skein-settings-state, re-read after every change
  property var sysState: ({})
  // The signed-in account, for the sidebar card
  property var me: ({
      name: "",
      fullName: "",
      admin: false
    })
  property int avatarRevision: 0
  readonly property string avatarPath: `${Quickshell.env("HOME")}/.face`

  function refresh(): void {
    avatarRevision++;
    if (!stateProc.running) {
      stateProc.running = true;
    }
    if (!meProc.running) {
      meProc.running = true;
    }
  }

  function reloadAvatar(): void {
    avatarRevision++;
  }

  function refreshState(): void {
    if (!stateProc.running) {
      stateProc.running = true;
    }
  }

  // Run a skein command and re-read the state as soon as it has finished
  function run(script: string, args: var): void {
    const process = runner.createObject(root, {
      script: script,
      command: [`${Skein.skeinPath}/libexec/${script}`, ...(args ?? [])]
    });
    process.running = true;
  }

  // Show a new switch or choice at once, then run the command that makes it so.
  // The state read after the command ends puts things right if it failed.
  function set(key: string, value: var, script: string, args: var): void {
    const next = Object.assign({}, sysState);
    next[key] = value;
    sysState = next;
    run(script, args);
  }

  signal setBarVisible(bool visible)

  Component {
    id: runner

    Process {
      property string script: ""

      onExited: code => {
        root.finished(script, code);
        root.refreshState();
        destroy();
      }
    }
  }

  // The window floats above every other window, so anything that opens a window of its own
  // (a file chooser, a file manager, a terminal) closes it first. With reopen the window comes
  // back on the same page once the command ends, for choosers that block until you are done.
  property bool reopenAfter: false
  property string reopenPage: ""

  function external(command: var, reopen: bool): void {
    reopenPage = page;
    reopenAfter = reopen;
    close();
    if (reopen) {
      externalProc.command = command;
      externalProc.running = true;
    } else {
      Quickshell.execDetached(command);
    }
  }

  Process {
    id: externalProc

    onExited: if (root.reopenAfter) {
      root.reopenAfter = false;
      root.open(root.reopenPage);
    }
  }

  function terminal(command: string): void {
    external([`${Skein.skeinPath}/libexec/skein-launch-floating-terminal-with-presentation`, command], false);
  }

  function edit(path: string): void {
    external([`${Skein.skeinPath}/libexec/skein-launch-editor`, path], false);
  }

  // An unknown name keeps the page that was open last
  function open(name: string): void {
    const key = oldNames[name] ?? name;
    if (pages.some(p => p.key === key)) {
      page = key;
    }
    query = "";
    active = true;
  }

  function close(): void {
    active = false;
  }

  onActiveChanged: if (active) {
    Skein.refreshTools();
    refresh();
  } else {
    wanted = null;
    failure = "";
  }

  Process {
    id: stateProc

    command: [`${Skein.skeinPath}/libexec/skein-settings-state`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.sysState = JSON.parse(text.trim());
        } catch (e) {
          // keep the last state
        }
      }
    }
  }

  Process {
    id: meProc

    command: [`${Skein.skeinPath}/libexec/skein-users-list`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.me = JSON.parse(text.trim()).find(u => u.current) ?? root.me;
        } catch (e) {
          // keep the last account
        }
      }
    }
  }

  IpcHandler {
    target: "settings"

    function toggle(): void {
      root.active ? root.close() : root.open("");
    }

    function open(): void {
      root.open("");
    }

    function close(): void {
      root.close();
    }

    // Open on a page: network, bluetooth, appearance, wallpaper, menubar, dock, windows, notifications, display, audio, input, power, apps, agents, users, system or advanced
    function page(name: string): void {
      root.open(name);
    }

    // Open on one row, as SettingsIndex.js names it; a row that is not there leaves the page open
    function row(page: string, section: string, label: string): void {
      root.openRow(page, section, label);
    }
  }

  PanelWindow {
    // Follow the focused monitor, like the bar panels
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    visible: root.active
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }
    color: Qt.alpha("black", 0.35)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "skein-settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: root.close()
    }

    Rectangle {
      id: window

      anchors.centerIn: parent
      width: Math.min(Math.round(900 * Skein.textScale), parent.width - 40)
      height: Math.min(Math.round(780 * Skein.textScale), parent.height - 40)
      radius: Skein.radius
      color: Skein.glass ? Qt.alpha(Skein.background, 0.74) : Skein.background
      focus: true


      readonly property Item focused: Window.activeFocusItem

      onFocusedChanged: {
        // A row that is rebuilt takes the keyboard with it, and Esc would no longer arrive
        if (root.active && (focused === null || focused === window.parent)) {
          window.forceActiveFocus();
        } else if (focused && pageLoader.item && inside(focused, pageLoader.item)) {
          reveal(focused);
        }
      }

      function inside(item: Item, ancestor: Item): bool {
        for (let at = item; at; at = at.parent) {
          if (at === ancestor) {
            return true;
          }
        }
        return false;
      }

      // Scrolls the page until the item is visible
      function reveal(item: Item): void {
        const page = pageLoader.item;
        const top = item.mapToItem(page.contentItem, 0, 0).y;
        const bottom = top + item.height + Skein.spaceM;
        const max = Math.max(0, page.contentHeight - page.height);
        page.contentY = Math.max(0, Math.min(max, top - Skein.spaceM, Math.max(page.contentY, bottom - page.height)));
      }

      function findRow(item: Item, section: string): Item {
        const title = item.title !== undefined && item.rows !== undefined ? item.title : section;
        if (item.visible && item.label === root.wanted.label && (root.wanted.section === "" || title === root.wanted.section)) {
          return item;
        }
        for (const child of item.children) {
          const found = findRow(child, title);
          if (found) {
            return found;
          }
        }
        return null;
      }

      function firstStop(item: Item): Item {
        if (item.activeFocusOnTab && item.visible && item.enabled) {
          return item;
        }
        for (const child of item.children) {
          const found = firstStop(child);
          if (found) {
            return found;
          }
        }
        return null;
      }

      Timer {
        interval: 100
        repeat: true
        running: root.wanted !== null
        onTriggered: {
          const page = pageLoader.item;
          let row = page ? window.findRow(page.contentItem, "") : null;
          // The row may be folded away
          if (!row && page?.unfold) {
            page.unfold();
          }
          if (!row || row.height <= 0) {
            if (--root.wanted.tries <= 0) {
              root.wanted = null;
            }
            return;
          }
          // A ComboRow holds the row that shows its label, and a column takes no overlay
          row = Array.from(row.children).find(child => child.label === root.wanted.label) ?? row;
          root.wanted = null;
          window.firstStop(row)?.forceActiveFocus(Qt.TabFocusReason);
          window.reveal(row);
          mark.createObject(row);
        }
      }

      Component {
        id: mark

        Rectangle {
          id: flash

          anchors.fill: parent
          color: Skein.selected

          Timer {
            interval: 1500
            running: true
            onTriggered: flash.destroy()
          }
        }
      }

      Keys.onEscapePressed: dropdown.owner ? dropdown.close() : root.close()
      Keys.onPressed: event => {
        if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
          searchInput.forceActiveFocus();
          searchInput.selectAll();
        } else if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && focused && !(focused instanceof TextInput) && (focused === window || focused.activeFocusOnTab)) {
          focused.nextItemInFocusChain(event.key === Qt.Key_Down)?.forceActiveFocus(Qt.TabFocusReason);
        } else {
          return;
        }
        event.accepted = true;
      }

      MouseArea {
        anchors.fill: parent
      }

      // Fade and grow in when the window opens
      transform: Scale {
        id: grow

        origin.x: window.width / 2
        origin.y: window.height / 2
      }

      ParallelAnimation {
        id: openAnimation

        NumberAnimation {
          target: window
          property: "opacity"
          from: 0
          to: 1
          duration: Skein.normal
          easing.type: Skein.easing
        }

        NumberAnimation {
          target: grow
          properties: "xScale,yScale"
          from: 0.97
          to: 1
          duration: Skein.normal
          easing.type: Skein.easing
        }
      }

      Connections {
        target: root

        function onActiveChanged(): void {
          if (root.active) {
            openAnimation.restart();
            Qt.callLater(searchInput.forceActiveFocus);
          }
        }
      }

      // Sidebar: rounded on the window's left corners, square against the page
      Rectangle {
        id: sidebar

        readonly property color fill: Skein.mix(Skein.foreground, Skein.background, Skein.card.a)

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: Math.round(230 * Skein.textScale)
        radius: window.radius
        color: fill

        Rectangle {
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: parent.right
          width: window.radius
          color: sidebar.fill
        }

        Rectangle {
          id: search

          anchors.top: parent.top
          anchors.topMargin: Skein.spaceL
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Skein.spaceM
          anchors.rightMargin: Skein.spaceM
          height: Math.round(36 * Skein.textScale)
          radius: Skein.radiusInner
          color: Skein.card
          border.width: 1
          border.color: searchInput.activeFocus ? Skein.accent : Skein.lineStrong

          Text {
            id: lens

            anchors.left: parent.left
            anchors.leftMargin: Skein.spaceL
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf002"
            color: Skein.muted
            font.family: "JetBrainsMono Nerd Font"
            font.pointSize: Skein.textBody
          }

          TextInput {
            id: searchInput

            anchors.left: lens.right
            anchors.leftMargin: Skein.spaceS
            anchors.right: parent.right
            anchors.rightMargin: Skein.spaceM
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            color: Skein.foreground
            selectionColor: Skein.accent
            selectedTextColor: Skein.accentText
            font.family: Skein.fontFamily
            font.pointSize: Skein.textBody
            text: root.query
            activeFocusOnTab: true
            onTextChanged: root.query = text
            onAccepted: root.openChoice()
            Keys.onUpPressed: root.step(-1)
            Keys.onDownPressed: root.step(1)
            Keys.onEscapePressed: event => {
              if (text !== "") {
                text = "";
              } else {
                root.close();
              }
            }

            Text {
              visible: searchInput.text === ""
              anchors.verticalCenter: parent.verticalCenter
              text: "Search settings"
              color: Skein.muted
              font: searchInput.font
            }
          }
        }

        // Your account
        Rectangle {
          id: account

          visible: root.query === ""
          anchors.top: search.bottom
          anchors.topMargin: Skein.spaceS
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.leftMargin: Skein.spaceM
          anchors.rightMargin: Skein.spaceM
          height: visible ? Math.round(56 * Skein.textScale) : 0
          radius: Skein.radiusInner
          color: root.page === "users" ? Skein.selected : (accountMouse.containsMouse ? Skein.hover : "transparent")

          Avatar {
            id: accountAvatar

            anchors.left: parent.left
            anchors.leftMargin: Skein.spaceS
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(40 * Skein.textScale)
            height: width
            name: root.me.name
            source: root.avatarPath
            revision: root.avatarRevision
          }

          Column {
            anchors.left: accountAvatar.right
            anchors.leftMargin: Skein.spaceS
            anchors.right: parent.right
            anchors.rightMargin: Skein.spaceS
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            Text {
              width: parent.width
              elide: Text.ElideRight
              text: root.me.fullName || root.me.name
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
              font.weight: Font.Medium
            }

            Text {
              width: parent.width
              elide: Text.ElideRight
              text: root.me.admin ? "Administrator" : "Standard"
              color: Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textSmall
            }
          }

          MouseArea {
            id: accountMouse

            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.page = "users"
          }

          FocusRing {
            onTriggered: root.page = "users"
          }
        }

        Flickable {
          id: pageScroll

          anchors.top: account.visible ? account.bottom : search.bottom
          anchors.topMargin: Skein.spaceS
          anchors.bottom: parent.bottom
          anchors.left: parent.left
          anchors.right: parent.right
          contentHeight: pageList.implicitHeight + Skein.spaceM
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          function reveal(): void {
            const pages = root.visiblePages.length;
            const row = root.query.trim() === "" ? pageRepeater.itemAt(root.visiblePages.findIndex(p => p.key === root.sidebarKey)) : (root.selection < pages ? pageRepeater.itemAt(root.selection) : hitRepeater.itemAt(root.selection - pages));
            if (row && height > 0) {
              contentY = Math.max(0, Math.min(row.y, Math.max(contentY, row.y + row.height - height)));
            }
          }

          // Later, so that the rows are laid out first
          onHeightChanged: Qt.callLater(reveal)

          Connections {
            target: root

            function onPageChanged(): void {
              Qt.callLater(pageScroll.reveal);
            }

            function onSelectionChanged(): void {
              Qt.callLater(pageScroll.reveal);
            }

            function onActiveChanged(): void {
              Qt.callLater(pageScroll.reveal);
            }
          }

          Column {
            id: pageList

            x: Skein.spaceM
            width: parent.width - 2 * Skein.spaceM
            onImplicitHeightChanged: Qt.callLater(pageScroll.reveal)

            Repeater {
              id: pageRepeater

              model: root.visiblePages

              Column {
                id: entry

                required property var modelData
                required property int index

                readonly property bool newGroup: root.query === "" && (index === 0 || root.visiblePages[index - 1].group !== modelData.group)

                width: pageList.width

                // Group heading; the ones after the first have more room above
                Text {
                  visible: entry.newGroup
                  width: parent.width
                  height: Math.round((entry.index === 0 ? 20 : 26) * Skein.textScale)
                  verticalAlignment: Text.AlignBottom
                  leftPadding: 14
                  bottomPadding: 3
                  text: entry.modelData.group
                  color: Skein.muted
                  font.family: Skein.fontFamily
                  font.pointSize: Skein.textSmall
                }

                Rectangle {
                  width: parent.width
                  height: Math.round(32 * Skein.textScale)
                  radius: Skein.radiusInner
                  color: (root.query.trim() === "" ? root.sidebarKey === entry.modelData.key : root.selection === entry.index) ? Skein.selected : (rowMouse.containsMouse ? Skein.hover : "transparent")

                  // Plain glyph in the same Nerd Font the launcher categories use, no badge behind it
                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: Skein.px(24)
                    horizontalAlignment: Text.AlignHCenter
                    text: entry.modelData.glyph
                    color: Skein.foreground
                    font.family: "JetBrainsMono Nerd Font"
                    font.pointSize: Skein.textTitle
                  }

                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14 + Skein.px(34)
                    anchors.right: parent.right
                    anchors.rightMargin: Skein.spaceM
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: entry.modelData.label
                    color: Skein.foreground
                    font.family: Skein.fontFamily
                    font.pointSize: Skein.textBody
                    font.weight: root.sidebarKey === entry.modelData.key ? Font.Medium : Font.Normal
                  }

                  MouseArea {
                    id: rowMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.page = entry.modelData.key
                  }
                }
              }
            }

            Repeater {
              id: hitRepeater

              model: root.rowHits

              Rectangle {
                id: hit

                required property var modelData
                required property int index

                width: pageList.width
                height: Math.round(40 * Skein.textScale)
                radius: Skein.radiusInner
                color: root.selection === root.visiblePages.length + index ? Skein.selected : (hitMouse.containsMouse ? Skein.hover : "transparent")

                Column {
                  anchors.left: parent.left
                  anchors.leftMargin: 14
                  anchors.right: parent.right
                  anchors.rightMargin: Skein.spaceS
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: hit.modelData.label
                    color: Skein.foreground
                    font.family: Skein.fontFamily
                    font.pointSize: Skein.textBody
                  }

                  Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: [root.pages.find(p => p.key === hit.modelData.page)?.label, hit.modelData.section].filter(part => part).join(" · ")
                    color: Skein.muted
                    font.family: Skein.fontFamily
                    font.pointSize: Skein.textSmall
                  }
                }

                MouseArea {
                  id: hitMouse

                  anchors.fill: parent
                  hoverEnabled: true
                  onClicked: root.openRow(hit.modelData.page, hit.modelData.section, hit.modelData.label)
                }
              }
            }

            Text {
              visible: root.visiblePages.length === 0 && root.rowHits.length === 0
              topPadding: Skein.spaceS
              leftPadding: Skein.spaceS
              text: "No results"
              color: Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }
          }
        }
      }

      Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: sidebar.right
        width: 1
        color: Skein.line
      }

      // Page title, then the page
      Text {
        id: title

        anchors.top: parent.top
        anchors.topMargin: 28
        anchors.left: sidebar.right
        anchors.leftMargin: Skein.spaceXl
        text: root.pageTitle
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textLarge
        font.weight: Font.Medium
      }

      // Menu Bar and Dock are two tabs of one entry
      Row {
        id: tabs

        visible: root.tabbed
        anchors.top: title.bottom
        anchors.topMargin: Skein.spaceM
        anchors.left: title.left
        spacing: Skein.spaceXs

        Repeater {
          model: [
            {
              key: "menubar",
              label: "Menu bar"
            },
            {
              key: "dock",
              label: "Dock"
            }
          ]

          SmallButton {
            required property var modelData

            text: modelData.label
            highlighted: root.page === modelData.key
            onClicked: root.page = modelData.key
          }
        }
      }

      // Dropdown list, drawn above the whole window so no card can clip or cover it
      Item {
        id: dropdown

        property var owner: null
        property var options: []
        property string current: ""
        property real anchorX: 0
        property real anchorY: 0
        property real anchorWidth: 0
        property int index: 0 // the option under the keyboard
        property Item previous: null // had the keyboard when the list opened

        anchors.fill: parent
        visible: owner !== null
        z: 20

        function close(): void {
          if (owner) {
            owner.open = false;
            previous?.forceActiveFocus(Qt.TabFocusReason);
          }
          owner = null;
          previous = null;
        }

        function choose(value: string): void {
          const chosenBy = owner;
          close();
          chosenBy.chosen(value);
        }

        Item {
          id: keyList

          Keys.onPressed: event => {
            const count = dropdown.options.length;
            const letter = event.text.trim().toLowerCase();
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
              dropdown.index = Math.max(0, Math.min(count - 1, dropdown.index + (event.key === Qt.Key_Up ? -1 : 1)));
            } else if (event.key === Qt.Key_Home) {
              dropdown.index = 0;
            } else if (event.key === Qt.Key_End) {
              dropdown.index = count - 1;
            } else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) {
              if (!event.isAutoRepeat && count > 0) {
                dropdown.choose(dropdown.options[dropdown.index].value);
              }
            } else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
              dropdown.close();
            } else if (letter !== "") {
              // The next option that starts with the letter
              for (let i = 1; i <= count; i++) {
                const at = (dropdown.index + i) % count;
                if (dropdown.options[at].label.toLowerCase().startsWith(letter)) {
                  dropdown.index = at;
                  break;
                }
              }
            } else {
              return;
            }
            event.accepted = true;
          }
        }

        Connections {
          target: Skein

          function onDropdownRequested(owner, anchor, options, current): void {
            if (dropdown.owner && dropdown.owner !== owner) {
              dropdown.owner.open = false;
            }
            const point = anchor.mapToItem(dropdown, 0, anchor.height + Skein.spaceXs);
            dropdown.anchorX = point.x;
            dropdown.anchorY = point.y;
            dropdown.anchorWidth = anchor.width;
            dropdown.options = options;
            dropdown.current = current;
            dropdown.index = Math.max(0, options.findIndex(o => o.value === current));
            dropdown.previous = window.focused;
            dropdown.owner = owner;
            keyList.forceActiveFocus();
          }
        }

        // A list left open is closed when the window closes or the page changes
        Connections {
          target: root

          function onActiveChanged(): void {
            dropdown.close();
          }

          function onPageChanged(): void {
            dropdown.close();
          }
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onClicked: dropdown.close()
        }

        Rectangle {
          width: Math.max(dropdown.anchorWidth, Math.round(170 * Skein.textScale))
          height: Math.min(choices.implicitHeight + 2 * Skein.spaceXs, dropdown.height - 20)
          x: Math.min(dropdown.anchorX + dropdown.anchorWidth - width, dropdown.width - width - 10)
          y: Math.min(dropdown.anchorY, dropdown.height - height - 10)
          radius: Skein.radius
          color: Skein.glass ? Qt.alpha(Skein.background, 0.7) : Skein.background
          border.width: 1
          border.color: Skein.line

          Flickable {
            id: choiceView

            anchors.fill: parent
            anchors.margins: Skein.spaceXs
            contentHeight: choices.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Connections {
              target: dropdown

              function onIndexChanged(): void {
                const height = Math.round(34 * Skein.textScale);
                choiceView.contentY = Math.max(0, Math.min(dropdown.index * height, Math.max(choiceView.contentY, (dropdown.index + 1) * height - choiceView.height)));
              }
            }

            Column {
              id: choices

              width: parent.width

              Repeater {
                model: dropdown.options

                Rectangle {
                  id: choice

                  required property var modelData
                  required property int index

                  width: choices.width
                  height: Math.round(34 * Skein.textScale)
                  radius: Skein.radiusInner
                  color: dropdown.index === choice.index ? Skein.hover : "transparent"

                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Skein.spaceS
                    anchors.verticalCenter: parent.verticalCenter
                    text: choice.modelData.label
                    color: choice.modelData.value === dropdown.current ? Skein.accent : Skein.foreground
                    font.family: Skein.fontFamily
                    font.pointSize: Skein.textBody
                  }

                  Text {
                    visible: choice.modelData.value === dropdown.current
                    anchors.right: parent.right
                    anchors.rightMargin: Skein.spaceS
                    anchors.verticalCenter: parent.verticalCenter
                    text: "✓"
                    color: Skein.accent
                    font.pointSize: Skein.textSmall
                  }

                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onPositionChanged: dropdown.index = choice.index
                    onClicked: dropdown.choose(choice.modelData.value)
                  }
                }
              }
            }
          }
        }
      }

      Rectangle {
        anchors.fill: parent
        radius: window.radius
        color: "transparent"
        border.width: 1
        border.color: Skein.line
        z: 10
      }

      Rectangle {
        visible: root.failure !== ""
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Skein.spaceM
        height: failureText.implicitHeight + 2 * Skein.spaceS
        radius: Skein.radiusInner
        color: Skein.background
        border.width: 1
        border.color: Skein.alert
        z: 11

        Text {
          id: failureText

          anchors.left: parent.left
          anchors.right: parent.right
          anchors.margins: Skein.spaceM
          anchors.verticalCenter: parent.verticalCenter
          wrapMode: Text.WordWrap
          text: root.failure
          color: Skein.alert
          font.family: Skein.fontFamily
          font.pointSize: Skein.textBody
        }
      }

      Loader {
        id: pageLoader

        anchors.top: root.tabbed ? tabs.bottom : title.bottom
        anchors.topMargin: 20
        anchors.bottom: parent.bottom
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.leftMargin: Skein.spaceXl
        anchors.rightMargin: Skein.spaceM
        anchors.bottomMargin: Skein.spaceL
        active: root.active
        source: root.pages.some(p => p.key === root.page) ? `${root.page.charAt(0).toUpperCase()}${root.page.slice(1)}Page.qml` : ""
        onLoaded: {
          item.backend = root;
          item.opacity = 0;
          pageFade.target = item;
          pageFade.restart();
        }

        NumberAnimation {
          id: pageFade

          property: "opacity"
          from: 0
          to: 1
          duration: Skein.normal
          easing.type: Skein.easing
        }
      }
    }
  }
}
