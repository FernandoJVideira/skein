import QtQuick
import Quickshell.Io
import "AgentUsage.js" as Usage

// Usage of the coding agents found on this machine: rate limits and tokens by day and by model.
// Data comes from skein-core usage.
Panel {
  id: root

  property var providers: []
  property bool usageFailed: false
  property int selected: 0

  readonly property string mono: Skein.monoFamily
  readonly property bool hasLimits: (provider?.limits ?? []).length > 0 || Usage.limitsNote(provider) !== ""
  readonly property var provider: providers[Math.min(selected, providers.length - 1)] ?? null
  readonly property real maxDay: Math.max(1, ...(provider?.days ?? []).map(day => day.tokens))
  readonly property real maxModel: Math.max(1, ...(provider?.models ?? []).map(model => model.tokens))
  readonly property string summary: {
    const first = providers[0];
    if (!first) {
      return "";
    }
    const limits = first.limits.map(limit => `${Usage.limitLabel(limit.window_minutes)} ${Math.round(limit.used_percent)}%`).join(" · ");
    return limits ? `${first.name}\n${limits}` : first.name;
  }

  function refresh(): void {
    if (Skein.ai && !load.running) {
      load.running = true;
    }
  }

  function formatTokens(tokens: real): string {
    if (tokens >= 1e9) {
      return `${(tokens / 1e9).toFixed(1)}B`;
    }
    if (tokens >= 1e6) {
      return `${(tokens / 1e6).toFixed(1)}M`;
    }
    if (tokens >= 1e3) {
      return `${(tokens / 1e3).toFixed(1)}K`;
    }
    return `${tokens}`;
  }

  function formatReset(epoch: real): string {
    const minutes = Math.max(0, Math.round((epoch * 1000 - Date.now()) / 60000));
    const days = Math.floor(minutes / 1440);
    const hours = Math.floor((minutes % 1440) / 60);
    if (days > 0) {
      return `Resets in ${days}d ${hours}h`;
    }
    return hours > 0 ? `Resets in ${hours}h ${minutes % 60}m` : `Resets in ${minutes}m`;
  }

  function glyphFor(id: string): string {
    const glyphs = {
      "claude": 0xf069,
      "codex": 0xf121,
      "opencode": 0xf120,
      "gemini": 0xf005
    };
    return Skein.glyph(glyphs[id] ?? 0xf06a9);
  }

  panelWidth: Math.min(Skein.px(440), screen.width - 2 * Skein.spaceS)
  onOpenChanged: if (open) {
    refresh()
  }
  Component.onCompleted: refresh()

  Connections {
    target: Skein

    function onAiChanged(): void {
      root.open = false;
      root.providers = [];
      root.usageFailed = false;
      root.refresh();
    }
  }

  Process {
    id: load

    command: [`${Skein.skeinPath}/libexec/skein-agent-core`, "usage", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.providers = JSON.parse(text.trim());
          root.usageFailed = false;
        } catch (e) {
          root.usageFailed = true;
        }
      }
    }
  }

  Timer {
    interval: root.open ? 60000 : 300000
    running: Skein.ai
    repeat: true
    onTriggered: root.refresh()
  }

  component Divider: Rectangle {
    width: parent.width
    height: 1
    color: Skein.line
  }

  component Caption: PanelHeading {}

  component Track: Rectangle {
    property real fraction: 0
    property color fill: Skein.foreground

    height: 4
    radius: height / 2
    color: Skein.track

    Rectangle {
      width: parent.width * Math.max(0, Math.min(1, parent.fraction))
      radius: height / 2
      height: parent.height
      color: parent.fill
    }
  }

  // Provider tabs
  Row {
    visible: root.providers.length > 0
    width: parent.width
    spacing: 8

    Repeater {
      model: root.providers

      Rectangle {
        id: tab

        required property var modelData
        required property int index

        readonly property bool active: index === root.selected

        width: (parent.width - (root.providers.length - 1) * 8) / root.providers.length
        height: Skein.px(32)
        color: active ? Skein.selected : (tabMouse.containsMouse ? Skein.hover : "transparent")
        radius: Skein.radiusInner
        border.width: 1
        border.color: active ? Skein.lineStrong : Skein.line

        Behavior on color {
          ColorAnimation {
            duration: Skein.fast
            easing.type: Skein.easing
          }
        }

        Text {
          anchors.centerIn: parent
          width: parent.width - 12
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: tab.modelData.name
          color: Skein.foreground
          font.family: root.mono
          font.pointSize: Skein.textSmall
          font.weight: tab.active ? Font.Medium : Font.Normal
        }

        MouseArea {
          id: tabMouse

          anchors.fill: parent
          hoverEnabled: true
          onClicked: root.selected = tab.index
        }

        FocusRing {
          onTriggered: root.selected = tab.index
        }
      }
    }
  }

  Caption {
    visible: root.usageFailed || root.providers.length === 0
    text: root.usageFailed ? "Usage is not available" : "No agents found"
  }

  // Header
  Item {
    visible: root.provider !== null
    width: parent.width
    height: visible ? Math.max(40, headText.implicitHeight) : 0

    Text {
      id: headIcon

      anchors.verticalCenter: parent.verticalCenter
      text: root.provider ? root.glyphFor(root.provider.id) : ""
      color: Skein.accent
      font.family: Skein.fontFamily
      font.pointSize: Skein.textLarge
    }

    Column {
      id: headText

      anchors.verticalCenter: parent.verticalCenter
      x: headIcon.width + 14
      spacing: 2

      Text {
        text: root.provider?.name ?? ""
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textTitle
        font.weight: Font.Medium
      }

      Caption {
        visible: text !== ""
        text: root.provider?.plan ?? ""
      }
    }
  }

  Flickable {
    visible: root.provider !== null
    width: parent.width
    height: Math.min(content.implicitHeight, 620)
    contentHeight: content.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: content

      width: parent.width
      spacing: 12

      Divider {
        visible: root.hasLimits
      }

      Caption {
        visible: root.hasLimits
        text: "Limits"
      }

      Repeater {
        model: root.provider?.limits ?? []

        Column {
          id: limit

          required property var modelData

          width: content.width
          spacing: 6

          Item {
            width: parent.width
            height: label.implicitHeight

            Text {
              id: label

              text: Usage.limitLabel(limit.modelData.window_minutes)
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }

            Text {
              anchors.right: parent.right
              text: `${Math.round(limit.modelData.used_percent)}%`
              color: Skein.foreground
              font.family: root.mono
              font.pointSize: Skein.textSmall
            }
          }

          Track {
            width: parent.width
            fraction: limit.modelData.used_percent / 100
          }

          Caption {
            text: root.formatReset(limit.modelData.resets_at)
          }
        }
      }

      Text {
        visible: (root.provider?.limits ?? []).length === 0
        width: parent.width
        text: Usage.limitsNote(root.provider)
        wrapMode: Text.Wrap
        color: Skein.muted
        font.family: Skein.fontFamily
        font.pointSize: Skein.textSmall
      }

      Divider {}

      Caption {
        text: "Tokens by day"
      }

      Caption {
        visible: text !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: Usage.usageNote(root.provider)
      }

      Column {
        width: parent.width
        spacing: 8

        Repeater {
          model: root.provider?.days ?? []

          Item {
            id: day

            required property var modelData

            readonly property bool today: Usage.isToday(modelData.date)

            width: content.width
            height: Skein.px(18)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: Usage.dayLabel(day.modelData.date)
              color: day.today ? Skein.foreground : Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textSmall
              font.weight: day.today ? Font.Medium : Font.Normal
            }

            Track {
              anchors.verticalCenter: parent.verticalCenter
              x: Skein.px(70)
              width: parent.width - Skein.px(70) - Skein.px(80)
              fraction: day.modelData.tokens / root.maxDay
              fill: day.today ? Skein.foreground : Skein.muted
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.right: parent.right
              text: root.formatTokens(day.modelData.tokens)
              color: Skein.foreground
              font.family: root.mono
              font.pointSize: Skein.textSmall
              font.weight: day.today ? Font.Medium : Font.Normal
            }
          }
        }
      }

      Divider {
        visible: (root.provider?.models ?? null) !== null
      }

      Caption {
        visible: (root.provider?.models ?? null) !== null
        text: "Tokens by model"
      }

      Column {
        width: parent.width
        spacing: 6

        Repeater {
          model: root.provider?.models ?? []

          Rectangle {
            id: model

            required property var modelData

            width: content.width
            radius: Skein.radiusInner
            height: Skein.px(32)
            color: Skein.card

            Rectangle {
              width: parent.width * model.modelData.tokens / root.maxModel
              radius: Skein.radiusInner
              height: parent.height
              color: Skein.selected
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              x: 10
              text: Usage.modelName(model.modelData.name)
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.right: parent.right
              anchors.rightMargin: 10
              text: root.formatTokens(model.modelData.tokens)
              color: Skein.foreground
              font.family: root.mono
              font.pointSize: Skein.textSmall
            }
          }
        }
      }

      Caption {
        visible: root.provider?.models?.length === 0
        text: "No usage in the last 7 days"
      }
    }
  }
}
