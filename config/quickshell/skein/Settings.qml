import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

// Settings window in the Skein Search style: a pill search field, your account and the pages in
// named groups (the selected one filled), and the page on the right.
// A transparent full-screen layer catches clicks outside the window, and Escape closes it.
//   qs -c skein ipc call settings toggle|open|close|page <name>
Scope {
  id: root

  property bool active: false
  property bool barVisible: true
  property string page: "appearance"
  property string query: ""

  // A page with a parent is not in the sidebar: its parent's row is the highlighted one, and holds its search words
  readonly property var pages: [
    {
      key: "network",
      label: "Network",
      group: "Connections",
      glyph: Skein.glyph(0xf1eb),
      keywords: "wifi internet ethernet dns speed test ping repair restart turn on again"
    },
    {
      key: "bluetooth",
      label: "Bluetooth",
      group: "Connections",
      glyph: Skein.glyph(0xf00af),
      keywords: "devices pair headphones repair restart turn on again"
    },
    {
      key: "appearance",
      label: "Appearance",
      group: "Desktop",
      glyph: Skein.glyph(0xf1fc),
      keywords: "theme style wallpaper background picture image folder fill fit text size font terminal colors reduce motion animation liquid glass install update remove"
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
      label: "Menu Bar & Dock",
      group: "Desktop",
      glyph: Skein.glyph(0xf035c),
      keywords: "top bar control center notification center clock tray cpu battery indicators weather menu entries custom items dock launcher pinned apps magnification auto hide taskbar running icon pack"
    },
    {
      key: "dock",
      label: "Menu Bar & Dock",
      group: "Desktop",
      glyph: Skein.glyph(0xf035c),
      parent: "menubar"
    },
    {
      key: "windows",
      label: "Windows",
      group: "Desktop",
      glyph: Skein.glyph(0xf2d0),
      keywords: "tiling layout gaps square dwindle scrolling hyprland"
    },
    {
      key: "notifications",
      label: "Notifications",
      group: "Desktop",
      glyph: Skein.glyph(0xf0f3),
      keywords: "silence sound do not disturb alerts"
    },
    {
      key: "display",
      label: "Display",
      group: "Devices",
      glyph: Skein.glyph(0xf0379),
      keywords: "brightness scale resolution refresh rate arrangement monitor nightlight night light laptop screen mirror same picture screen sharing share picker"
    },
    {
      key: "audio",
      label: "Sound",
      group: "Devices",
      glyph: Skein.glyph(0xf028),
      keywords: "audio volume output input microphone speaker mute repair restart pipewire"
    },
    {
      key: "input",
      label: "Input",
      group: "Devices",
      glyph: Skein.glyph(0xf11c),
      keywords: "keyboard layout touchpad touchscreen mouse caps lock super compose"
    },
    {
      key: "power",
      label: "Power & Lock",
      group: "Devices",
      glyph: Skein.glyph(0xf0e7),
      keywords: "battery profile lock screensaver sleep idle away logo text picture"
    },
    {
      key: "apps",
      label: "Apps",
      group: "Apps",
      glyph: Skein.glyph(0xf009),
      keywords: "default browser terminal editor install remove flathub flatpak system packages web apps webapp tui shell zsh bash vim"
    },
    {
      key: "agents",
      label: "Agents",
      group: "Apps",
      glyph: Skein.glyph(0xf06a9),
      keywords: "claude codex opencode ai limits usage tokens default agent crash"
    },
    {
      key: "users",
      label: "Users & Security",
      group: "System",
      glyph: Skein.glyph(0xf0c0),
      keywords: "accounts avatar password administrator fingerprint fido2 security key disk drive encryption"
    },
    {
      key: "system",
      label: "System",
      group: "System",
      glyph: Skein.glyph(0xf013),
      keywords: "software updates time zone timezone about computer os version hardware name memory storage help learn skein hyprland zsh bash neovim tmux"
    },
    {
      key: "advanced",
      label: "Advanced",
      group: "System",
      glyph: Skein.glyph(0xf0ad),
      keywords: "config files edit restore restart hyprland keybindings keyboard shortcuts hypridle hyprsunset night light menu bar quickshell xcompose compose key tmux plymouth start-up screen menu entries"
    }
  ]
  readonly property var oldNames: ({
      defaults: "apps",
      about: "system"
    })

  readonly property var visiblePages: {
    const q = query.trim().toLowerCase();
    return pages.filter(p => !p.parent && (q === "" || p.label.toLowerCase().includes(q) || p.keywords.includes(q)));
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
      onExited: {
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


      Keys.onEscapePressed: dropdown.owner ? dropdown.close() : root.close()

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
            onTextChanged: root.query = text
            onAccepted: if (root.visiblePages.length > 0) {
              root.page = root.visiblePages[0].key;
            }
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
            const row = pageRepeater.itemAt(root.visiblePages.findIndex(p => p.key === root.sidebarKey));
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
                  color: root.sidebarKey === entry.modelData.key ? Skein.selected : (rowMouse.containsMouse ? Skein.hover : "transparent")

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

            Text {
              visible: root.visiblePages.length === 0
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

        anchors.fill: parent
        visible: owner !== null
        z: 20

        function close(): void {
          if (owner) {
            owner.open = false;
          }
          owner = null;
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
            dropdown.owner = owner;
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
          height: choices.implicitHeight + 2 * Skein.spaceXs
          x: Math.min(dropdown.anchorX + dropdown.anchorWidth - width, dropdown.width - width - 10)
          y: Math.min(dropdown.anchorY, dropdown.height - height - 10)
          radius: Skein.radius
          color: Skein.glass ? Qt.alpha(Skein.background, 0.7) : Skein.background
          border.width: 1
          border.color: Skein.line


          Column {
            id: choices

            x: Skein.spaceXs
            y: Skein.spaceXs
            width: parent.width - 2 * Skein.spaceXs

            Repeater {
              model: dropdown.options

              Rectangle {
                id: choice

                required property var modelData

                width: choices.width
                height: Math.round(34 * Skein.textScale)
                radius: Skein.radiusInner
                color: choiceMouse.containsMouse ? Skein.hover : "transparent"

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
                  id: choiceMouse

                  anchors.fill: parent
                  hoverEnabled: true
                  onClicked: {
                    const owner = dropdown.owner;
                    const value = choice.modelData.value;
                    dropdown.close();
                    owner.chosen(value);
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
