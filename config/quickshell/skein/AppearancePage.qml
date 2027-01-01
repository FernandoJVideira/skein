import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Appearance: theme, wallpaper, text, motion and Liquid Glass.
SettingsPage {
  id: root

  readonly property string scripts: `${Skein.skeinPath}/libexec`
  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
  readonly property int textStopIndex: {
    let best = 0;
    for (let i = 1; i < textSizeStops.length; i++) {
      if (Math.abs(textSizeStops[i] - Skein.textSize) < Math.abs(textSizeStops[best] - Skein.textSize)) {
        best = i;
      }
    }
    return best;
  }

  property string themeName: ""
  property string fontName: ""
  property var fonts: []
  property var walls: [] // up to three, the current one first
  property string fit: "cover"

  Component.onCompleted: {
    themeProc.running = true;
    fontProc.running = true;
    wallProc.running = true;
    fitProc.running = true;
  }

  function chooseWallpaper(key: string): void {
    walls = walls.map(w => Object.assign({}, w, {
        current: w.key === key
      }));
    root.backend.run("skein-theme-bg-set", [key]);
  }

  // The theme commands of a terminal, on a theme picked from your own
  function pickTheme(script: string, header: string): void {
    backend.terminal(`'${scripts}/${script}' "$('${scripts}/skein-theme-list-user' | gum choose --header="${header}")"`);
  }

  Process {
    id: wallProc

    command: [`${root.scripts}/skein-backgrounds-data`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.walls = JSON.parse(text.trim()).sort((a, b) => b.current - a.current).slice(0, 3);
        } catch (e) {
          // no pictures to show
        }
      }
    }
  }

  Process {
    id: fitProc

    command: [`${root.scripts}/skein-wallpaper-fit`]
    stdout: StdioCollector {
      onStreamFinished: root.fit = text.trim() || "cover"
    }
  }

  Process {
    id: themeProc

    command: [`${root.scripts}/skein-theme-current`]
    stdout: StdioCollector {
      onStreamFinished: root.themeName = text.trim()
    }
  }

  Process {
    id: fontProc

    command: [`${root.scripts}/skein-font-current`]
    stdout: StdioCollector {
      onStreamFinished: root.fontName = text.trim()
    }
  }

  Process {
    id: fontListProc

    command: [`${root.scripts}/skein-font-list`]
    stdout: StdioCollector {
      onStreamFinished: root.fonts = text.trim().split("\n").filter(line => line !== "").map(name => ({
            label: name,
            value: name
          }))
    }
  }

  SettingsSection {
    title: "Theme"

    ButtonRow {
      label: "Theme"
      description: root.themeName
      buttonText: "Change…"
      onClicked: Quickshell.execDetached(["qs", "-c", "skein", "ipc", "call", "themes", "open"])
    }

    ActionRow {
      label: "Your own themes"
      description: "Themes from a link"
      actions: [
        {
          text: "Add…",
          run: () => root.backend.terminal(`'${root.scripts}/skein-theme-install' "$(gum input --placeholder="https://github.com/..." --header="Install user theme from repo URL:")"`)
        },
        {
          text: "Update…",
          run: () => root.pickTheme("skein-theme-update", "Update user theme:")
        },
        {
          text: "Remove…",
          run: () => root.pickTheme("skein-theme-remove", "Remove user theme:")
        }
      ]
    }
  }

  SettingsSection {
    title: "Wallpaper"

    SettingsRow {
      label: "Wallpaper"
      description: root.walls.find(w => w.current)?.label ?? ""

      Row {
        spacing: Skein.spaceS

        Repeater {
          model: root.walls

          Rectangle {
            id: wall

            required property var modelData

            width: Skein.px(46)
            height: Skein.px(30)
            radius: Skein.radiusInner
            color: Skein.card
            border.width: modelData.current ? 2 : 1
            border.color: modelData.current ? Skein.accent : Skein.line

            Image {
              anchors.fill: parent
              anchors.margins: 2
              source: `file://${wall.modelData.preview}`
              sourceSize: Qt.size(160, 100)
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.chooseWallpaper(wall.modelData.key)
            }

            FocusRing {
              anchors.margins: -3
              onTriggered: root.chooseWallpaper(wall.modelData.key)
            }
          }
        }

        SmallButton {
          anchors.verticalCenter: parent.verticalCenter
          text: "All…"
          onClicked: root.backend.page = "wallpaper"
        }
      }
    }

    ComboRow {
      label: "Fill"
      options: [
        {
          label: "Fill screen",
          value: "cover"
        },
        {
          label: "Fit to screen",
          value: "contain"
        },
        {
          label: "Stretch to fill",
          value: "fill"
        },
        {
          label: "Tile",
          value: "tile"
        }
      ]
      current: root.fit
      onChosen: value => {
        root.fit = value;
        root.backend.run("skein-wallpaper-fit", [value]);
      }
    }
  }

  SettingsSection {
    title: "Text and motion"

    SettingsRow {
      label: "Text size"
      description: `${Skein.textSize} px`
      height: Math.round(56 * Skein.textScale)

      StepSlider {
        width: Math.round(260 * Skein.textScale)
        stops: root.textSizeStops.length
        index: root.textStopIndex
        onReleased: i => root.backend.run("skein-display-text-size", [`${root.textSizeStops[i]}`])
      }
    }

    ComboRow {
      label: "Terminal font"
      options: root.fonts
      current: root.fontName
      onOpenChanged: if (open && root.fonts.length === 0) {
        fontListProc.running = true;
      }
      onChosen: value => {
        root.fontName = value;
        root.backend.run("skein-font-set", [value]);
      }
    }

    SettingsRow {
      id: speed

      readonly property var words: ["off", "fast", "normal", "slow"]

      label: "Animation speed"
      description: ["Off", "Fast", "Normal", "Slow"][words.indexOf(Skein.motion)]
      height: Math.round(56 * Skein.textScale)

      StepSlider {
        width: Math.round(260 * Skein.textScale)
        stops: speed.words.length
        index: speed.words.indexOf(Skein.motion)
        onReleased: i => root.backend.run("skein-motion", [speed.words[i]])
      }
    }
  }

  // The blur slider fires while dragging: apply once it settles
  Timer {
    id: blurTimer

    interval: 250
    onTriggered: root.backend.run("skein-glass", ["set", "blur", Skein.glassBlur.toFixed(1)])
  }

  SettingsSection {
    title: "Liquid Glass"

    SwitchRow {
      label: "Liquid Glass"
      description: "Translucent glass bar, panels, windows and dock with refraction. Needs the HyprGlass plugin; without it the surfaces are only blurred. Off gives solid surfaces."
      checked: Skein.glass
      onToggled: value => {
        Skein.glass = value;
        root.backend.run("skein-glass", ["set", "enabled", value ? "1" : "0"]);
      }
    }

    SliderRow {
      label: "Blur"
      // The plugin's blur only changes between about 0.1 and 1.5, so the track is squared: fine steps at the low end
      valueText: `${Math.round(Math.sqrt((Skein.glassBlur - 0.1) / 3.9) * 100)}%`
      value: Math.sqrt(Math.max(0, (Skein.glassBlur - 0.1) / 3.9))
      maximum: 1
      opacity: Skein.glass ? 1 : 0.4
      onMoved: v => {
        Skein.glassBlur = 0.1 + Math.max(0, Math.min(1, v)) * Math.max(0, Math.min(1, v)) * 3.9;
        blurTimer.restart();
      }
    }
  }
}
