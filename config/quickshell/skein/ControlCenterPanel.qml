import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import "AgentUsage.js" as Usage

// Control Center: the quick switches and sliders from the bar's indicators, one row each.
Panel {
  id: root

  readonly property string scripts: `${Skein.skeinPath}/libexec`
  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var wifiDevice: Networking.devices.values.find(device => device.type === DeviceType.Wifi) ?? null

  property var net: null // no answer from skein-network-info yet
  property bool nightLight: false
  property bool stayAwake: false
  property var monitors: ({
      focused: "",
      brightness: null
    })
  property int brightnessLive: -1
  readonly property bool hasBrightness: monitors.brightness !== null && monitors.brightness !== undefined
  // Apps that are playing sound, each with its own volume
  readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.audio && (n.type & PwNodeType.AudioOutStream) === PwNodeType.AudioOutStream)
  property bool appsOpen: false
  onStreamsChanged: if (streams.length === 0) {
    appsOpen = false;
  }

  // Coding agent usage, from the same data as the Agents page
  property var providers: []
  property string defaultAgent: ""
  property real now: Date.now()
  property string askedAgent: ""
  property real askedAt: 0
  // Only the default agent is shown (skein-default-agent); nothing if it reports no usage data
  readonly property var shownProviders: Skein.ai ? providers.filter(p => p.id === defaultAgent) : []

  function formatReset(epoch: real): string {
    const minutes = Math.max(0, Math.round((epoch * 1000 - now) / 60000));
    const days = Math.floor(minutes / 1440);
    const hours = Math.floor((minutes % 1440) / 60);
    if (days > 0) {
      return `${days}d ${hours}h`;
    }
    return hours > 0 ? `${hours}h ${minutes % 60}m` : `${minutes}m`;
  }

  function limitColor(percent: real): color {
    return percent >= 95 ? Skein.alert : (percent >= 80 ? Skein.warning : Skein.accent);
  }

  function appName(node: var): string {
    const props = node.properties ?? {};
    return props["application.name"] || node.description || node.name;
  }

  function appIcon(node: var): string {
    const props = node.properties ?? {};
    const name = props["application.icon-name"] || (props["application.name"] ?? "").toLowerCase();
    return name ? Quickshell.iconPath(name, true) ?? "" : "";
  }

  // The most the rows may take before they scroll
  readonly property real room: screen.height - (Skein.barHeight + Skein.barInset + Skein.spaceXs) - Skein.spaceS - 2 * Skein.spaceM
  property bool sliding: false // a slider is held, so nothing scrolls under the pointer

  readonly property string connectedDevice: adapter ? (adapter.devices.values.find(device => device.connected)?.name ?? "") : ""

  function openSettings(page: string): void {
    root.open = false;
    Quickshell.execDetached(["qs", "-c", "skein", "ipc", "call", "settings", ...(page ? ["page", page] : ["open"])]);
  }

  // probe() runs again after each toggle, so the same agent is asked at most once a minute
  function askUsage(): void {
    // skein-core knows only some agents' usage, and refuses the name of another
    if (!Skein.ai || agentsProc.running || !Usage.agents.includes(defaultAgent)) {
      return;
    }
    if (defaultAgent === askedAgent && Date.now() - askedAt < 60000) {
      now = Date.now();
      return;
    }
    askedAgent = defaultAgent;
    askedAt = Date.now();
    agentsProc.command = [`${scripts}/skein-agent-core`, "usage", "--json", defaultAgent];
    agentsProc.running = true;
  }

  function probe(): void {
    if (!stateProc.running) {
      stateProc.running = true;
    }
    if (!netProc.running) {
      netProc.running = true;
    }
    if (!monitorProc.running) {
      monitorProc.running = true;
    }
    // Asks for the default agent's usage once it has its answer
    if (Skein.ai && !defaultAgentProc.running) {
      defaultAgentProc.running = true;
    }
  }

  function toggleScript(script: string): void {
    Quickshell.execDetached([`${scripts}/${script}`]);
    recheck.restart();
  }

  panelWidth: Math.min(Skein.px(372), screen.width - 2 * Skein.spaceS)
  onOpenChanged: if (open) {
    flick.contentY = 0;
    brightnessLive = -1;
    probe();
  }

  Process {
    id: stateProc

    command: ["bash", "-c", `
      systemctl --user is-active --quiet hypridle.service && echo awake=0 || echo awake=1
      echo night=$(hyprctl hyprsunset temperature 2>/dev/null | grep -oE '[0-9]+' | head -1)
    `]
    stdout: StdioCollector {
      onStreamFinished: {
        const values = {};
        for (const line of text.split("\n")) {
          const [key, value] = line.split("=");
          values[key] = value;
        }
        root.stayAwake = values.awake === "1";
        root.nightLight = !!values.night && values.night !== "6000";
      }
    }
  }

  Process {
    id: netProc

    command: [`${root.scripts}/bar/skein-network-info`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.net = JSON.parse(text.trim());
        } catch (e) {
          root.net = {};
        }
      }
    }
  }

  Process {
    id: monitorProc

    command: [`${root.scripts}/skein-monitor-state`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.monitors = JSON.parse(text.trim());
        } catch (e) {
          // keep the last reading
        }
      }
    }
  }

  Process {
    id: brightnessProc
  }

  Process {
    id: defaultAgentProc

    command: [`${root.scripts}/skein-default-agent`]
    stdout: StdioCollector {
      onStreamFinished: {
        root.defaultAgent = text.trim();
        root.askUsage();
      }
    }
  }

  Process {
    id: agentsProc
    // The default agent may have changed while another was being asked
    onExited: if (root.defaultAgent !== root.askedAgent) {
      root.askUsage();
    }
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.providers = JSON.parse(text.trim());
          root.now = Date.now();
        } catch (e) {
          root.providers = [];
        }
      }
    }
  }

  Timer {
    id: recheck

    interval: 1300
    onTriggered: root.probe()
  }

  // Lies on a slider and sees the press without taking it. Under its MouseArea it would see nothing
  component Hold: Item {
    anchors.fill: parent

    PointHandler {
      onActiveChanged: root.sliding = active
    }
  }

  component Line: Rectangle {
    x: Skein.spaceS
    width: (parent?.width ?? 0) - 2 * Skein.spaceS
    height: 1
    color: Skein.line
  }

  // An icon centred by what is drawn: the font's icons are wider than their advance, each by another amount
  component Glyph: Item {
    id: icon

    property string glyph: ""
    property bool small: false // for a glyph drawn wider than the others

    width: Skein.px(20)
    height: drawn.implicitHeight

    Text {
      id: drawn

      x: (icon.width - ink.tightBoundingRect.width) / 2 - ink.tightBoundingRect.x
      text: icon.glyph
      color: Skein.foreground
      font.family: Skein.monoFamily
      font.pointSize: icon.small ? Skein.textBody : Skein.textTitle
    }

    TextMetrics {
      id: ink

      font: drawn.font
      text: drawn.text
    }
  }

  // A row that can be clicked: glyph, name, optional second line, and a note or a switch at the right
  component Entry: Rectangle {
    id: entry

    property string glyph: ""
    property bool smallGlyph: false
    property string title: ""
    property string subtitle: ""
    property bool twoLine: false // keeps the height while the second line is still empty
    property string note: ""
    property bool switchable: false
    property bool checked: false
    property bool usable: true

    signal clicked
    signal toggled(bool value)

    width: parent?.width ?? 0
    height: Skein.px(twoLine ? 46 : 30)
    radius: Skein.radiusInner
    color: entryMouse.containsMouse ? Skein.hover : "transparent"

    Behavior on color {
      ColorAnimation {
        duration: Skein.fast
        easing.type: Skein.easing
      }
    }

    MouseArea {
      id: entryMouse

      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: entry.clicked()
    }

    // Space switches, Enter opens
    FocusRing {
      onTriggered: enter => {
        if (enter || !entry.switchable) {
          entry.clicked();
        } else if (entry.usable) {
          entry.toggled(!entry.checked);
        }
      }
    }

    Glyph {
      id: entryGlyph

      x: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      width: entry.glyph ? Skein.px(20) : 0
      glyph: entry.glyph
      small: entry.smallGlyph
    }

    Column {
      anchors.left: entryGlyph.right
      anchors.leftMargin: entry.glyph ? Skein.spaceM : 0
      anchors.right: noteText.left
      anchors.rightMargin: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1

      Text {
        width: parent.width
        elide: Text.ElideRight
        text: entry.title
        textFormat: Text.PlainText
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textBody
      }

      Text {
        visible: entry.twoLine
        width: parent.width
        elide: Text.ElideRight
        text: entry.subtitle
        textFormat: Text.PlainText
        color: Skein.muted
        font.family: Skein.fontFamily
        font.pointSize: Skein.textSmall
      }
    }

    Text {
      id: noteText

      anchors.right: entry.switchable ? entrySwitch.left : parent.right
      anchors.rightMargin: entry.switchable ? 0 : Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      text: entry.note
      color: Skein.muted
      font.family: Skein.monoFamily
      font.pointSize: Skein.textSmall
    }

    Toggle {
      id: entrySwitch

      visible: entry.switchable
      anchors.right: parent.right
      anchors.rightMargin: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      checked: entry.checked
      usable: entry.usable
      focusable: false
      opacity: usable ? 1 : 0.4
      onToggled: value => entry.toggled(value)
    }
  }

  // Glyph, thin slider and value; the value has a fixed width so that all sliders are as long
  component SliderLine: Item {
    id: line

    property string glyph: ""
    property real value: 0
    property string valueText: ""
    property bool clickable: false // the glyph does something

    signal moved(real value)
    signal glyphClicked

    width: parent.width
    height: Skein.px(28)

    Glyph {
      id: lineGlyph

      x: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      glyph: line.glyph

      MouseArea {
        anchors.fill: parent
        anchors.margins: -Skein.spaceS
        cursorShape: line.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: line.glyphClicked()
      }

      FocusRing {
        anchors.margins: -Skein.spaceXs
        visible: line.clickable
        onTriggered: line.glyphClicked()
      }
    }

    PanelSlider {
      anchors.left: lineGlyph.right
      anchors.leftMargin: Skein.spaceM
      anchors.right: lineValue.left
      anchors.rightMargin: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      value: line.value
      onMoved: v => line.moved(v)

      Hold {}
    }

    Text {
      id: lineValue

      anchors.right: parent.right
      anchors.rightMargin: Skein.spaceS
      anchors.verticalCenter: parent.verticalCenter
      width: Skein.px(44)
      horizontalAlignment: Text.AlignRight
      text: line.valueText
      color: Skein.muted
      font.family: Skein.monoFamily
      font.pointSize: Skein.textSmall
    }
  }

  Flickable {
    id: flick

    width: parent.width
    height: Math.min(list.implicitHeight, root.room)
    contentHeight: list.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: !root.sliding

    Column {
      id: list

      width: parent.width
      spacing: Skein.spaceS

      Entry {
        glyph: root.wifiDevice ? Skein.glyph(0xf1eb) : Skein.glyph(0xf0002)
        smallGlyph: root.wifiDevice !== null
        title: root.wifiDevice ? "Wi-Fi" : "Network"
        twoLine: true
        subtitle: {
          if (root.wifiDevice && !Networking.wifiEnabled) {
            return "Off";
          }
          return root.net ? root.net.connection || (root.net.iface ? "Connected" : "Not connected") : "";
        }
        switchable: root.wifiDevice !== null
        checked: Networking.wifiEnabled
        usable: Networking.wifiHardwareEnabled
        onToggled: value => Networking.wifiEnabled = value
        onClicked: root.openSettings("network")
      }

      Line {
        visible: root.adapter !== null
      }

      Entry {
        visible: root.adapter !== null
        glyph: root.adapter?.enabled ? Skein.glyph(0xf00af) : Skein.glyph(0xf00b2)
        title: "Bluetooth"
        twoLine: true
        subtitle: !root.adapter?.enabled ? "Off" : (root.connectedDevice || "On")
        switchable: true
        checked: root.adapter?.enabled ?? false
        onToggled: value => root.adapter.enabled = value
        onClicked: root.openSettings("bluetooth")
      }

      Line {}

      Entry {
        glyph: Skein.silenced ? Skein.glyph(0xf0a91) : Skein.glyph(0xf009c)
        title: "Do not disturb"
        switchable: true
        checked: Skein.silenced
        onToggled: value => Skein.silenced = value
        onClicked: root.openSettings("notifications")
      }

      Line {}

      Entry {
        glyph: Skein.glyph(0xf0594)
        title: "Night light"
        switchable: true
        checked: root.nightLight
        onToggled: value => {
          root.nightLight = value;
          root.toggleScript("skein-toggle-nightlight");
        }
        onClicked: root.openSettings("display")
      }

      Line {}

      Entry {
        glyph: Skein.glyph(0xf06ca)
        title: "Stay awake"
        switchable: true
        checked: root.stayAwake
        onToggled: value => {
          root.stayAwake = value;
          root.toggleScript("skein-toggle-idle");
        }
        onClicked: root.openSettings("power")
      }

      Line {
        visible: root.sink !== null || root.hasBrightness
      }

      Column {
        visible: root.sink !== null || root.hasBrightness
        width: parent.width
        spacing: Skein.spaceXs

        SliderLine {
          visible: root.sink !== null
          glyph: root.sink?.audio?.muted ? Skein.glyph(0xf0581) : Skein.glyph(0xf057e)
          clickable: true
          value: root.sink?.audio?.volume ?? 0
          valueText: root.sink?.audio?.muted ? "Muted" : `${Math.round((root.sink?.audio?.volume ?? 0) * 100)}%`
          onMoved: v => {
            if (root.sink?.audio) {
              root.sink.audio.volume = v;
            }
          }
          onGlyphClicked: {
            if (root.sink?.audio) {
              root.sink.audio.muted = !root.sink.audio.muted;
            }
          }
        }

        SliderLine {
          visible: root.hasBrightness
          glyph: Skein.glyph(0xf0599)
          value: (root.brightnessLive >= 0 ? root.brightnessLive : (root.monitors.brightness ?? 0)) / 100
          valueText: `${root.brightnessLive >= 0 ? root.brightnessLive : (root.monitors.brightness ?? 0)}%`
          onMoved: v => {
            root.brightnessLive = Math.max(1, Math.min(100, Math.round(v * 100)));
            if (!brightnessProc.running) {
              brightnessProc.command = [`${root.scripts}/skein-brightness-display`, "--no-osd", "--monitor", root.monitors.focused, `${root.brightnessLive}%`];
              brightnessProc.running = true;
            }
          }
        }
      }

      Line {
        visible: root.streams.length > 0
      }

      Entry {
        visible: root.streams.length > 0
        glyph: Skein.glyph(0xf0f74)
        title: "Apps playing sound"
        note: `${root.streams.length}  ${root.appsOpen ? "▴" : "▾"}`
        onClicked: root.appsOpen = !root.appsOpen
      }

      // Volume per app: one slider for each program that is playing sound
      Flickable {
        visible: root.appsOpen
        x: Skein.spaceS
        width: parent.width - 2 * Skein.spaceS
        height: Math.min(appList.implicitHeight, Skein.px(250))
        contentHeight: appList.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !root.sliding

        Column {
          id: appList

          width: parent.width
          spacing: 6

          Repeater {
            model: root.streams

            Item {
              id: appRow

              required property var modelData

              width: appList.width
              height: Skein.px(40)

              Image {
                id: appIcon

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Skein.px(28)
                height: Skein.px(28)
                source: root.appIcon(appRow.modelData)
                sourceSize: Qt.size(56, 56)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                visible: status === Image.Ready
              }

              Rectangle {
                anchors.fill: appIcon
                visible: !appIcon.visible
                radius: Skein.radiusInner
                color: Skein.accent

                Text {
                  anchors.centerIn: parent
                  text: root.appName(appRow.modelData).charAt(0).toUpperCase()
                  color: Skein.accentText
                  font.family: Skein.fontFamily
                  font.pointSize: Skein.textSmall
                  font.weight: Font.Medium
                }
              }

              Text {
                id: appLabel

                anchors.left: appIcon.right
                anchors.leftMargin: 10
                anchors.right: appPercent.left
                anchors.rightMargin: 8
                y: 2
                elide: Text.ElideRight
                text: root.appName(appRow.modelData)
                textFormat: Text.PlainText
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
                font.weight: Font.Medium
              }

              Text {
                id: appPercent

                anchors.right: appMute.left
                anchors.rightMargin: 8
                y: 2
                text: appRow.modelData.audio.muted ? "Muted" : `${Math.round(appRow.modelData.audio.volume * 100)}%`
                color: Skein.muted
                font.family: Skein.fontFamily
                font.pointSize: Skein.textSmall
              }

              Text {
                id: appMute

                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: 3
                width: Skein.px(24)
                height: Skein.px(20)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: appRow.modelData.audio.muted ? Skein.glyph(0xeee8) : Skein.glyph(0xf028)
                color: Skein.foreground
                font.family: Skein.monoFamily
                font.pointSize: Skein.textBody

                MouseArea {
                  anchors.fill: parent
                  anchors.margins: -4
                  cursorShape: Qt.PointingHandCursor
                  onClicked: appRow.modelData.audio.muted = !appRow.modelData.audio.muted
                }

                FocusRing {
                  onTriggered: appRow.modelData.audio.muted = !appRow.modelData.audio.muted
                }
              }

              PanelSlider {
                anchors.left: appIcon.right
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                value: appRow.modelData.audio.volume
                onMoved: v => appRow.modelData.audio.volume = v

                Hold {}
              }
            }
          }
        }
      }

      // Agent usage: session and weekly limits for each agent that reports them
      Repeater {
        model: root.shownProviders

        Column {
          id: provider

          required property var modelData

          width: list.width
          spacing: Skein.spaceS

          Line {}

          Entry {
            glyph: Skein.glyph(0xf167a)
            title: "Agents"
            twoLine: true
            subtitle: provider.modelData.plan ? `${provider.modelData.name} · ${provider.modelData.plan}` : provider.modelData.name
            onClicked: root.openSettings("agents")
          }

          Repeater {
            model: provider.modelData.limits

            Item {
              id: limitRow

              required property var modelData

              width: provider.width - 2 * Skein.spaceS
              x: Skein.spaceS
              height: Skein.px(18)

              Text {
                id: limitLabel

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Skein.px(56)
                text: Usage.limitLabel(limitRow.modelData.window_minutes)
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textSmall
              }

              Rectangle {
                anchors.left: limitLabel.right
                anchors.right: limitPercent.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                height: 5
                radius: height / 2
                color: Skein.track

                Rectangle {
                  width: parent.width * Math.max(0, Math.min(1, limitRow.modelData.used_percent / 100))
                  height: parent.height
                  radius: height / 2
                  color: root.limitColor(limitRow.modelData.used_percent)
                }
              }

              Text {
                id: limitPercent

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Skein.px(78)
                horizontalAlignment: Text.AlignRight
                text: `${Math.round(limitRow.modelData.used_percent)}% · ${root.formatReset(limitRow.modelData.resets_at)}`
                color: Skein.muted
                font.family: Skein.fontFamily
                font.pointSize: Skein.textSmall
              }
            }
          }

          Text {
            visible: provider.modelData.limits.length === 0
            x: Skein.spaceS
            width: parent.width - 2 * Skein.spaceS
            wrapMode: Text.WordWrap
            text: Usage.limitsNote(provider.modelData) || "No limits reported"
            color: Skein.muted
            font.family: Skein.fontFamily
            font.pointSize: Skein.textSmall
          }
        }
      }

      Line {}

      Entry {
        title: "Settings…"
        note: "Super ,"
        onClicked: root.openSettings("")
      }
    }
  }

  PwObjectTracker {
    objects: [root.sink, ...root.streams]
  }
}
