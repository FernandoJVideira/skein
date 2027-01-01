import QtQuick
import Quickshell.Services.Pipewire

// Output and input devices with volume, mute, default-device selection and an input level meter.
Panel {
  id: root

  readonly property var nodes: Pipewire.nodes.values
  readonly property var sinks: nodes.filter(n => !n.isStream && (n.type & PwNodeType.AudioSink) === PwNodeType.AudioSink)
  readonly property var sources: nodes.filter(n => !n.isStream && (n.type & PwNodeType.AudioSource) === PwNodeType.AudioSource)
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property string mono: Skein.monoFamily

  panelWidth: Math.min(Skein.px(340), screen.width - 2 * Skein.spaceS)

  function label(node: var): string {
    return node.description || node.nickname || node.name;
  }

  PwObjectTracker {
    objects: root.nodes
  }

  PwNodePeakMonitor {
    node: root.source
    enabled: root.open && root.source !== null
    id: inputPeak
  }

  component Divider: Rectangle {
    width: parent.width
    height: 1
    color: Skein.line
  }

  component Caption: PanelHeading {}

  component DeviceRow: Rectangle {
    id: row

    required property var node
    required property var current
    required property string glyph

    signal chosen

    readonly property bool selected: node === current

    width: parent.width
    height: Skein.px(30)
    color: selected ? Skein.selected : (mouse.containsMouse ? Skein.hover : "transparent")

    Behavior on color {
      ColorAnimation {
        duration: Skein.fast
        easing.type: Skein.easing
      }
    }
    radius: Skein.radiusInner

    Row {
      anchors.fill: parent
      anchors.leftMargin: 8
      anchors.rightMargin: 8
      spacing: 12

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: row.glyph
        color: Skein.foreground
        opacity: row.selected ? 1 : 0.8
        font.family: Skein.fontFamily
        font.pointSize: Skein.textBody
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - Skein.px(28) - 12
        elide: Text.ElideRight
        text: root.label(row.node)
        textFormat: Text.PlainText
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textBody
        font.weight: row.selected ? Font.Medium : Font.Normal
      }
    }

    MouseArea {
      id: mouse

      anchors.fill: parent
      hoverEnabled: true
      onClicked: row.chosen()
    }

    FocusRing {
      onTriggered: row.chosen()
    }
  }

  component Section: Column {
    id: section

    required property string title
    required property var devices
    required property var current
    required property string glyph
    property bool meter: false
    property real level: 0

    signal chosen(var node)

    width: parent.width
    spacing: 8

    Item {
      width: parent.width
      height: caption.implicitHeight

      Caption {
        id: caption

        text: section.title
      }

      Caption {
        anchors.right: parent.right
        text: `${Math.round((section.current?.audio?.volume ?? 0) * 100)}%`
      }
    }

    PanelSlider {
      width: parent.width
      value: section.current?.audio?.volume ?? 0
      onMoved: value => {
        if (section.current?.audio) {
          section.current.audio.volume = value;
        }
      }
    }

    Rectangle {
      visible: section.meter
      width: parent.width
      height: 4
      radius: height / 2
      color: Skein.track

      Rectangle {
        width: parent.width * Math.min(1, Math.sqrt(section.level))
        radius: height / 2
        height: parent.height
        color: Skein.muted
      }
    }

    Flickable {
      width: parent.width
      height: Math.min(list.implicitHeight, Skein.px(150))
      contentHeight: list.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: list

        width: parent.width

        Repeater {
          model: section.devices

          DeviceRow {
            required property var modelData

            node: modelData
            current: section.current
            glyph: section.glyph
            onChosen: section.chosen(modelData)
          }
        }
      }
    }
  }

  Item {
    width: parent.width
    height: Math.max(40, headText.implicitHeight)

    Text {
      id: headIcon

      anchors.verticalCenter: parent.verticalCenter
      text: root.sink?.audio?.muted ? Skein.glyph(0xeee8) : Skein.glyph(0xf028)
      color: Skein.muted
      font.family: Skein.fontFamily
      font.pointSize: Skein.textLarge
    }

    Column {
      id: headText

      anchors.verticalCenter: parent.verticalCenter
      x: headIcon.width + 14
      width: parent.width - x - 60
      spacing: 2

      Text {
        text: "Audio"
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textTitle
        font.weight: Font.Medium
      }

      Caption {
        width: parent.width
        elide: Text.ElideRight
        text: root.sink ? root.label(root.sink) : "No output"
      }
    }

    // Master switch: on while the default output is not muted
    Rectangle {
      id: toggle

      readonly property bool on: root.sink?.audio ? !root.sink.audio.muted : false

      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: 44
      height: 22
      radius: height / 2
      color: on ? Skein.accent : Skein.track

      Behavior on color {
        ColorAnimation {
          duration: Skein.fast
          easing.type: Skein.easing
        }
      }

      Rectangle {
        x: toggle.on ? parent.width - width - 3 : 3
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: parent.height - 6
        height: width
        color: toggle.on ? Skein.accentText : Skein.foreground

        Behavior on x {
          NumberAnimation {
            duration: Skein.normal
            easing.type: Skein.easing
          }
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: {
          if (root.sink?.audio) {
            root.sink.audio.muted = !root.sink.audio.muted;
          }
        }
      }

      FocusRing {
        anchors.margins: -3
        onTriggered: {
          if (root.sink?.audio) {
            root.sink.audio.muted = !root.sink.audio.muted;
          }
        }
      }
    }
  }

  Divider {}

  Section {
    title: "Output"
    devices: root.sinks
    current: root.sink
    glyph: Skein.glyph(0xf04c3)
    onChosen: node => Pipewire.preferredDefaultAudioSink = node
  }

  Divider {}

  Section {
    title: "Input"
    devices: root.sources
    current: root.source
    glyph: Skein.glyph(0xf036c)
    meter: true
    level: inputPeak.peak
    onChosen: node => Pipewire.preferredDefaultAudioSource = node
  }
}
