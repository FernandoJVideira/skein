import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland

// Session lock screen (replaces Hyprlock). Password only, checked with PAM.
Scope {
  id: root

  property string buffer: ""
  property string message: ""
  property bool failed: false
  property bool busy: false

  function lock(): void {
    if (!sessionLock.locked) {
      root.buffer = "";
      root.message = "";
      root.failed = false;
      sessionLock.locked = true;
    }
  }

  function submit(): void {
    if (root.busy || root.buffer === "") {
      return;
    }
    root.busy = true;
    root.failed = false;
    pam.start();
  }

  IpcHandler {
    target: "lock"

    function lock(): void {
      root.lock();
    }

    function isLocked(): bool {
      return sessionLock.locked;
    }
  }

  PamContext {
    id: pam

    configDirectory: `${Skein.home}/.config/quickshell/skein/pam`
    config: "skein-lock"

    onPamMessage: {
      if (responseRequired) {
        respond(root.buffer);
      }
    }

    onCompleted: result => {
      root.busy = false;
      root.buffer = "";
      if (result === PamResult.Success) {
        sessionLock.locked = false;
      } else {
        root.failed = true;
        root.message = "Wrong password";
      }
    }

    onError: {
      root.busy = false;
      root.failed = true;
      root.message = "Authentication error";
    }
  }

  WlSessionLock {
    id: sessionLock

    WlSessionLockSurface {
      id: surface

      color: Skein.background

      SystemClock {
        id: clock

        precision: SystemClock.Minutes
      }

      Item {
        id: keys

        anchors.fill: parent
        focus: true

        // Qt does not restore focus when the keyboard disappears and returns, as after a suspend
        onActiveFocusChanged: {
          if (!activeFocus) {
            Qt.callLater(forceActiveFocus);
          }
        }

        Keys.onPressed: event => {
          if (root.busy) {
            return;
          }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.submit();
          } else if (event.key === Qt.Key_Backspace) {
            root.buffer = (event.modifiers & Qt.ControlModifier) ? "" : root.buffer.slice(0, -1);
          } else if (event.key === Qt.Key_Escape) {
            root.buffer = "";
          } else if (event.text !== "" && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            root.buffer += event.text;
          } else {
            return;
          }
          root.failed = false;
          root.message = "";
        }

        Column {
          anchors.centerIn: parent
          spacing: Skein.spaceXl

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(clock.date, "hh:mm")
            color: Skein.foreground
            font.family: Skein.fontFamily
            font.pointSize: Skein.textDisplay
          }

          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 300
            height: 50
            radius: Skein.radiusInner
            color: Skein.background
            border.width: 1
            border.color: root.failed ? Skein.alert : (root.busy || keys.activeFocus ? Skein.accent : Skein.lineStrong)

            Text {
              anchors.centerIn: parent
              text: root.busy ? "Checking…" : (root.buffer === "" ? "Enter Password" : "●".repeat(root.buffer.length))
              elide: Text.ElideLeft
              width: parent.width - 20
              horizontalAlignment: Text.AlignHCenter
              color: root.buffer === "" ? Skein.muted : Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textTitle
            }
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.message
            color: Skein.alert
            font.family: Skein.fontFamily
            font.pointSize: Skein.textTitle
          }
        }
      }
    }
  }
}
