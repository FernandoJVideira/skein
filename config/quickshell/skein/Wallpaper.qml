import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// The wallpaper: the picture ~/.config/skein/current/background points to, on every screen.
// qs -c skein ipc call background refresh|status
Scope {
  id: root

  property url source: ""
  property string fit: "cover"
  // Another refresh is owed: the running query's answer is old
  property bool again: false

  function refresh(): void {
    if (query.running || root.again) {
      root.again = true;
    } else {
      query.running = true;
    }
  }

  function rerun(): void {
    root.again = false;
    query.running = true;
  }

  // The output of the query: the fit, the picture's stamp and its path, a line each (nothing without a picture).
  // The stamp goes into the URL, so a file replaced under the same path is read again.
  function show(output: string): void {
    const lines = output.replace(/\n$/, "").split("\n");
    const path = lines.slice(2).join("\n");
    if (path === "") {
      root.source = "";
      return;
    }
    root.fit = lines[0];
    root.source = "file://" + path.split("/").map(encodeURIComponent).join("/") + "?" + encodeURIComponent(lines[1]);
  }

  Component.onCompleted: refresh()

  Process {
    id: query

    command: ["bash", "-c", 'bg="$HOME/.config/skein/current/background"; [[ -f $bg ]] || exit 0; "$1" || echo cover; stat -Lc "%i %Y" -- "$bg"; readlink -f -- "$bg"', "bash", `${Skein.skeinPath}/libexec/skein-wallpaper-fit`]
    stdout: StdioCollector {
      id: output
    }
    onExited: {
      if (root.again) {
        Qt.callLater(root.rerun);
      } else {
        root.show(output.text);
      }
    }
  }

  IpcHandler {
    target: "background"

    function refresh(): void {
      root.refresh();
    }

    // The fit, once every screen shows the picture and no refresh is outstanding
    function status(): string {
      const windows = screens.instances;
      return !query.running && !root.again && windows.length > 0 && windows.every(w => w.pictureStatus === Image.Ready) ? root.fit : "unloaded";
    }
  }

  Variants {
    id: screens

    model: Quickshell.screens

    PanelWindow {
      id: window

      required property var modelData
      readonly property int pictureStatus: picture.status

      screen: modelData
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      color: Skein.background
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.namespace: "skein-wallpaper"
      WlrLayershell.layer: WlrLayer.Background

      Image {
        id: picture

        anchors.fill: parent
        source: window.width > 0 && window.height > 0 ? root.source : ""
        asynchronous: true
        cache: false
        retainWhileLoading: true
        fillMode: root.fit === "contain" ? Image.PreserveAspectFit : root.fit === "fill" ? Image.Stretch : root.fit === "tile" ? Image.Tile : Image.PreserveAspectCrop
        // Some pictures are far larger than the screen. A tiled one keeps its own size.
        sourceSize: root.fit === "tile" ? undefined : Qt.size(window.width * window.modelData.devicePixelRatio, window.height * window.modelData.devicePixelRatio)
      }
    }
  }
}
