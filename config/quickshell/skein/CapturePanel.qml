import QtQuick
import Quickshell
import Quickshell.Io

// Screenshot, screen recording, text and color capture. It closes before it captures.
Panel {
  id: root

  readonly property bool hasRecorder: Skein.tools.includes("recorder")
  readonly property var actions: [
    {
      name: "screenshot",
      text: "Screenshot",
      glyph: 0xf0e51,
      shown: true
    },
    {
      name: "record",
      text: recording ? "Stop" : "Record",
      glyph: recording ? 0xf04db : 0xf0ec2,
      shown: recording || hasRecorder
    },
    {
      name: "text",
      text: "Copy text",
      glyph: 0xf0d11,
      shown: Skein.tools.includes("tesseract")
    },
    {
      name: "color",
      text: "Pick color",
      glyph: 0xf00c9,
      shown: true
    }
  ].filter(action => action.shown)

  property bool sound: false
  property bool microphone: false
  property bool webcam: false
  property string camera: "" // the chosen device
  property var cameras: []
  property bool recording: false

  readonly property bool webcamOn: webcam && cameras.length > 0
  readonly property string device: cameras.some(c => c.device === camera) ? camera : (cameras[0]?.device ?? "")

  // Keyboard position: row 0 the actions, 1 the switches, 2 the cameras
  property int row: 0
  property int column: 0
  property string pending: ""

  // The lists can change while the panel is open
  onActionsChanged: if (row === 0) {
    column = Math.min(column, actions.length - 1);
  }
  onHasRecorderChanged: if (!hasRecorder) {
    row = 0;
    column = 0;
  }

  function activate(action: string): void {
    pending = action;
    root.open = false;
  }

  function exec(args: var): void {
    Quickshell.execDetached(["bash", "-c", 'export SKEIN_PATH="$1"; export PATH="$1/bin:$PATH"; shift; exec "$@"', "bash", Skein.skeinPath, "skein-exec"].concat(args));
  }

  function capture(action: string): void {
    switch (action) {
    case "screenshot":
      exec(["skein-capture-screenshot"]);
      break;
    case "record":
      {
        const args = ["skein-capture-screenrecording"];
        if (recording) {
          args.push("--stop-recording");
        } else {
          if (sound) {
            args.push("--with-desktop-audio");
          }
          if (microphone) {
            args.push("--with-microphone-audio");
          }
          if (webcamOn) {
            args.push("--with-webcam", `--webcam-device=${device}`);
          }
        }
        exec(args);
        break;
      }
    case "text":
      exec(["skein-capture-text-extraction"]);
      break;
    case "color":
      Skein.run("pkill hyprpicker || hyprpicker -a");
      break;
    }
  }

  function flip(index: int): void {
    if (index === 0) {
      sound = !sound;
    } else if (index === 1) {
      microphone = !microphone;
    } else if (cameras.length > 0) {
      webcam = !webcam;
    }
  }

  function press(event: var): void {
    const enter = [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key);
    const cameraRows = hasRecorder && webcamOn && cameras.length > 1 ? cameras.length : 0;
    // The row under the keyboard can disappear while the panel is open
    const lastRow = cameraRows > 0 ? 2 : (hasRecorder ? 1 : 0);
    if (row > lastRow) {
      row = lastRow;
      column = 0;
    }
    const count = row === 0 ? actions.length : (row === 1 ? 3 : cameraRows);
    const back = event.key === Qt.Key_Left || event.key === Qt.Key_Backtab;
    if (enter && event.isAutoRepeat) {
      event.accepted = true;
      return;
    }
    if (back || event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
      column = (column + (back ? count - 1 : 1)) % count;
    } else if (event.key === Qt.Key_Down) {
      if (row === 2) {
        column = Math.min(column + 1, count - 1);
      } else if (row === 0 ? hasRecorder : cameraRows > 0) {
        row++;
        column = 0;
      }
    } else if (event.key === Qt.Key_Up) {
      if (row === 2 && column > 0) {
        column--;
      } else if (row > 0) {
        row--;
        column = 0;
      }
    } else if (enter) {
      if (row === 0) {
        activate(actions[column].name);
      } else if (row === 1) {
        flip(column);
      } else {
        camera = cameras[column].device;
      }
    } else {
      return;
    }
    event.accepted = true;
  }

  side: "center"
  panelWidth: Math.min(Skein.px(320), screen.width - 2 * Skein.spaceS)
  onVisibleChanged: if (!visible && pending !== "") {
    delay.restart();
  }
  onOpenChanged: if (open) {
    pending = "";
    delay.stop();
    row = 0;
    column = 0;
    Skein.refreshTools();
    recordingProc.running = true;
    camerasProc.running = true;
    Qt.callLater(keys.forceActiveFocus);
  }

  // Lets the compositor drop the panel first
  Timer {
    id: delay

    interval: 100
    onTriggered: {
      root.capture(root.pending);
      root.pending = "";
    }
  }

  Process {
    id: recordingProc

    command: [`${Skein.skeinPath}/libexec/skein-capture-screenrecording`, "--active"]
    onExited: exitCode => root.recording = exitCode === 0
  }

  Process {
    id: camerasProc

    command: [`${Skein.skeinPath}/libexec/skein-capture-screenrecording`, "--list-webcams"]
    stdout: StdioCollector {
      onStreamFinished: root.cameras = text.split("\n").filter(line => line.includes("\t")).map(line => {
        const [device, name] = line.split("\t");
        return {
          device: device,
          name: name
        };
      })
    }
  }

  Column {
    id: keys

    width: parent.width
    spacing: Skein.spaceS
    Keys.onPressed: event => root.press(event)

    Row {
      width: parent.width

      Repeater {
        model: root.actions

        Rectangle {
          id: tile

          required property var modelData
          required property int index

          readonly property bool current: root.row === 0 && root.column === index

          width: parent.width / root.actions.length
          height: Skein.px(56)
          radius: Skein.radiusInner
          color: current ? Skein.selected : (mouse.containsMouse ? Skein.hover : "transparent")

          Behavior on color {
            ColorAnimation {
              duration: Skein.fast
              easing.type: Skein.easing
            }
          }

          Column {
            anchors.centerIn: parent
            width: parent.width
            spacing: Skein.spaceXs

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: Skein.glyph(tile.modelData.glyph)
              color: tile.current ? Skein.accent : Skein.foreground
              font.family: Skein.monoFamily
              font.pointSize: Skein.textLarge
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: tile.modelData.text
              color: tile.current ? Skein.accent : Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textSmall
            }
          }

          MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.activate(tile.modelData.name)
          }
        }
      }
    }

    Rectangle {
      visible: root.hasRecorder
      width: parent.width
      height: 1
      color: Skein.line
    }

    PanelHeading {
      visible: root.hasRecorder
      text: "When recording, add"
    }

    Flow {
      visible: root.hasRecorder
      width: parent.width
      spacing: Skein.spaceXs

      Repeater {
        model: ["Sound", "Microphone", "Webcam"]

        SmallButton {
          required property string modelData
          required property int index

          readonly property bool current: root.row === 1 && root.column === index

          text: modelData
          enabled: index < 2 || root.cameras.length > 0
          highlighted: [root.sound, root.microphone, root.webcamOn][index]
          border.width: current ? 2 : 1
          border.color: current ? Skein.foreground : (highlighted ? Skein.accent : Skein.line)
          onClicked: root.flip(index)
        }
      }
    }

    Column {
      visible: root.hasRecorder && root.webcamOn && root.cameras.length > 1
      width: parent.width

      Repeater {
        model: root.cameras

        PanelRow {
          required property var modelData
          required property int index

          glyph: root.device === modelData.device ? Skein.glyph(0xf012c) : ""
          text: modelData.name
          highlighted: root.row === 2 && root.column === index
          onClicked: root.camera = modelData.device
        }
      }
    }
  }
}
