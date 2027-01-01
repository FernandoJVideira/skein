pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Shared paths, theme colors, sizing and helpers for the bar.
Singleton {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string skeinPath: Quickshell.env("SKEIN_PATH") || `${home}/.local/share/skein`

  // Theme colors come from the same file Waybar uses, so every theme works unchanged.
  readonly property string themeFile: `${home}/.config/skein/current/theme/waybar.css`
  property color foreground: "#e0def4"
  property color background: "#191724"
  property color accent: "#c4a7e7"

  // Colour roles; the shades are the theme's text colour at a strength
  readonly property color muted: Qt.alpha(foreground, mutedStrength)
  readonly property color line: Qt.alpha(foreground, 0.14)
  readonly property color lineStrong: Qt.alpha(foreground, 0.28)
  readonly property color card: Qt.alpha(foreground, 0.04)
  readonly property color hover: Qt.alpha(foreground, 0.08)
  readonly property color selected: Qt.alpha(foreground, 0.14)
  readonly property color track: Qt.alpha(foreground, 0.2)
  // Text on accent; QML reads a name like onAccent as a signal handler
  readonly property color accentText: contrast(background, accent) >= contrast(foreground, accent) ? background : foreground
  readonly property bool darkTheme: luminance(background) < darkBelow
  readonly property color alert: darkTheme ? "#ff8f8f" : "#a8202a"
  readonly property color warning: darkTheme ? "#e8b866" : "#845000"

  // tests/check.sh reads these four
  readonly property real darkBelow: 0.18
  readonly property real textContrast: 4.5
  readonly property real mutedBase: 0.66
  readonly property real mutedStep: 0.02
  // Stronger than mutedBase in themes where that is too faint to read
  readonly property real mutedStrength: {
    let a = mutedBase;
    while (a < 1 && contrast(mix(foreground, background, a), background) < textContrast) {
      a += mutedStep;
    }
    return Math.min(1, a);
  }

  function luminance(c: color): real {
    const linear = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
  }

  function contrast(first: color, second: color): real {
    const a = luminance(first);
    const b = luminance(second);
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
  }

  function mix(over: color, under: color, a: real): color {
    return Qt.rgba(over.r * a + under.r * (1 - a), over.g * a + under.g * (1 - a), over.b * a + under.b * (1 - a), 1);
  }

  // For sizes that hold text: grows with large text, never shrinks below the default
  function px(value: real): int {
    return Math.round(value * Math.max(1, root.textScale));
  }

  // Fonts
  readonly property string fontFamily: [geistRegular, geistMedium, geistSemiBold].every(font => font.status === FontLoader.Ready) ? "Geist" : "Adwaita Sans"
  readonly property string monoFamily: "JetBrainsMono Nerd Font"

  // Text size in px (12 is the default); set with skein-display-text-size or from the display panel
  property int textSize: 12
  readonly property real textScale: textSize / 12

  // Text sizes in pt
  readonly property real textSmall: 9 * textScale
  readonly property real textBody: 10.5 * textScale
  readonly property real textTitle: 12 * textScale
  readonly property real textLarge: 17 * textScale
  readonly property real textDisplay: 40 * textScale
  readonly property int barHeight: Math.round(barSize * textScale)
  // Gap around a floating bar
  readonly property int barInset: barFloating ? Math.round(6 * textScale) : 0
  readonly property int sectionPadding: Math.round(5 * textScale) // 0.35rem
  readonly property int modulePadding: Math.round(8 * textScale * densityFactor) // 0.55rem
  readonly property int minModuleWidth: Math.round(28 * textScale * densityFactor) // 2em

  // Do not disturb: only notify-send gets through (see Notifications.qml)
  property bool silenced: false

  // Corners: radius for surfaces (matches the windows), radiusInner for everything inside them
  readonly property int radius: 6
  readonly property int radiusInner: 4

  // Space
  readonly property int spaceXs: 4
  readonly property int spaceS: 8
  readonly property int spaceM: 12
  readonly property int spaceL: 16
  readonly property int spaceXl: 24

  // Speed
  property string motion: "normal" // off, fast, normal or slow (skein-motion)
  readonly property int fast: ({ off: 0, fast: 72, slow: 180 })[motion] ?? 120
  readonly property int normal: ({ off: 0, fast: 120, slow: 300 })[motion] ?? 200
  readonly property int easing: Easing.OutCubic

  // Programs that not every system has; what needs a missing one is hidden. Empty until the first look
  readonly property var tools: foundTools
  property var foundTools: []

  function refreshTools(): void {
    toolsProc.running = true;
  }

  // Skein's AI integration (Settings > Agents): on when the file skein-ai makes exists
  property bool ai: false

  // Menu bar settings (Settings > Menu Bar), read from shell.json
  // Sound for a new notification: "default", "off", the name of a theme sound or the path of a file
  property string notificationSound: "default"
  property bool showModes: true // the mode indicators (recording, night light, ...) left of the clock
  property int barSize: 26 // bar height in px at the default text size
  property real barOpacity: 1
  property bool barFloating: false // a rounded bar with a gap around it
  property bool barBorder: false
  property string barStyle: "classic" // classic (one bar) or pills (a rounded group for each side)
  property bool barEditing: false // drag items on the bar to rearrange them (not saved)
  property string barDensity: "default" // compact, default or comfortable

  // Everything the bar can show
  readonly property var builtinBarItems: [
    {
      id: "menu",
      label: "Skein menu"
    },
    {
      id: "workspaces",
      label: "Workspaces"
    },
    {
      id: "clock",
      label: "Clock"
    },
    {
      id: "weather",
      label: "Weather"
    },
    {
      id: "tray",
      label: "System tray"
    },
    {
      id: "agents",
      label: "Agents"
    },
    {
      id: "notifications",
      label: "Notification bell"
    },
    {
      id: "controlcenter",
      label: "Control Center"
    },
    {
      id: "bluetooth",
      label: "Bluetooth"
    },
    {
      id: "network",
      label: "Network"
    },
    {
      id: "audio",
      label: "Audio"
    },
    {
      id: "display",
      label: "Display"
    },
    {
      id: "cpu",
      label: "Processor"
    },
    {
      id: "battery",
      label: "Battery"
    },
    {
      id: "update",
      label: "Updates"
    }
  ]
  // Items the user added in ~/.config/skein/bar-items.json (Settings > Menu Bar > Custom items)
  // Liquid Glass (Settings > Appearance), read from glass.conf: translucent shell surfaces and the blur level
  property bool glass: false
  property real glassBlur: 1.0
  property var customItems: []
  readonly property var barItems: builtinBarItems.concat(customItems.map(item => ({
        id: `custom-${item.id}`,
        label: item.label || item.id
      })))
  readonly property var defaultBarLayout: ({
      left: ["menu", "workspaces"],
      center: [],
      right: ["tray", "update", "battery", "network", "controlcenter", "clock"]
    })
  // Where each item sits: {left: [ids], center: [ids], right: [ids]}; ids left out are hidden
  property var barLayout: defaultBarLayout

  readonly property real densityFactor: barDensity === "compact" ? 0.75 : (barDensity === "comfortable" ? 1.3 : 1)

  function normalizeLayout(layout: var): var {
    const known = barItems.map(i => i.id);
    const seen = {};
    const result = {};
    for (const section of ["left", "center", "right"]) {
      result[section] = Array.from(layout?.[section] ?? []).filter(id => (known.includes(id) || String(id).startsWith("custom-")) && !seen[id] && (seen[id] = true));
    }
    return result;
  }

  function sectionOf(id: string): string {
    for (const section of ["left", "center", "right"]) {
      if (barLayout[section].includes(id)) {
        return section;
      }
    }
    return "";
  }

  function saveLayout(layout: var): void {
    setBar("barLayout", normalizeLayout(layout));
  }

  // Put an item at the end of a section ("" hides it)
  function placeBarItem(id: string, section: string): void {
    const next = normalizeLayout(barLayout);
    for (const s of ["left", "center", "right"]) {
      next[s] = next[s].filter(i => i !== id);
    }
    if (section !== "") {
      next[section].push(id);
    }
    saveLayout(next);
  }

  // Move an item one place within its section
  function moveBarItem(id: string, delta: int): void {
    const next = normalizeLayout(barLayout);
    const section = sectionOf(id);
    if (section === "") {
      return;
    }
    const list = next[section];
    const i = list.indexOf(id);
    const j = i + delta;
    if (j < 0 || j >= list.length) {
      return;
    }
    [list[i], list[j]] = [list[j], list[i]];
    saveLayout(next);
  }
  property string clockStyle: "date" // day ("Tuesday 14:05"), date ("Tue 14 Oct 14:05") or time
  property bool clock24h: true
  property bool clockSeconds: false

  // The notifications still open, newest last, for the notification center (kept by Notifications.qml)
  property var notifications: []
  // A notification arrived since the notifications were last looked at
  property bool unread: false
  // The notification list of the open panel, if any. No popups show meanwhile
  property Item openList: null

  readonly property string updateCommand: 'skein-exec skein-launch-floating-terminal-with-presentation "skeinctl update all"'

  // Change a menu bar setting now and save it
  function playNotificationSound(choice: string): void {
    const which = choice !== "" ? choice : notificationSound;
    if (which !== "off") {
      Quickshell.execDetached([`${skeinPath}/libexec/skein-notification-sound`, "play", which]);
    }
  }

  function setBar(key: string, value: var): void {
    root[key] = value;
    Quickshell.execDetached([`${skeinPath}/libexec/skein-menubar`, "set", key, JSON.stringify(value)]);
  }

  // Add or remove one of the user's own bar items (~/.config/skein/bar-items.json)
  function customItemCommand(args: var): void {
    Quickshell.execDetached([`${skeinPath}/libexec/skein-bar-item`].concat(args));
  }

  // What shell.json holds; every setting it does not hold is at its default
  function applySettings(config: var): void {
    root.textSize = config.textSize >= 9 && config.textSize <= 20 ? config.textSize : 12;
    root.notificationSound = typeof config.notificationSound === "string" && config.notificationSound !== "" ? config.notificationSound : "default";
    root.showModes = config.showModes !== false;
    root.barSize = Math.max(20, Math.min(48, config.barSize ?? 26));
    root.barOpacity = Math.max(0.3, Math.min(1, config.barOpacity ?? 1));
    root.barFloating = config.barFloating === true;
    root.barBorder = config.barBorder === true;
    root.barStyle = config.barStyle === "pills" ? "pills" : "classic";
    root.barDensity = ["compact", "default", "comfortable"].includes(config.barDensity) ? config.barDensity : "default";
    root.barLayout = config.barLayout ? root.normalizeLayout(config.barLayout) : root.defaultBarLayout;
    root.clockStyle = ["day", "date", "time"].includes(config.clockStyle) ? config.clockStyle : "date";
    root.clock24h = config.clock24h !== false;
    root.clockSeconds = config.clockSeconds === true;
    root.motion = ["off", "fast", "normal", "slow"].includes(config.motion) ? config.motion : config.reduceMotion === true ? "off" : "normal";
  }

  signal refreshRequested(string module)
  signal panelRequested(string name)
  // The logo menu asks the question of this action (Actions.js) when it opens next
  property string menuQuestion: ""

  function askMenu(id: string): void {
    menuQuestion = id;
    questionExpiry.restart();
    panelRequested("menu");
  }

  // A bar panel just opened: every other one closes
  signal panelOpening(var panel)
  // A dropdown wants its list shown above everything (Settings window): owner gets chosen(value)
  signal dropdownRequested(var owner, var anchor, var options, string current)

  function glyph(codepoint: int): string {
    return String.fromCodePoint(codepoint);
  }

  // Run a shell command detached, with Skein's bin dir on PATH (like Waybar's on-click).
  function run(command: string): void {
    Quickshell.execDetached(["bash", "-c", `export SKEIN_PATH="${skeinPath}"; export PATH="$SKEIN_PATH/bin:$PATH"; ${command}`]);
  }

  function reloadTheme(): void {
    themeView.reload();
  }

  function parseColor(value: string): var {
    const rgb = value.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$/);
    if (rgb) {
      return Qt.rgba(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, rgb[4] === undefined ? 1 : Number(rgb[4]));
    }
    return value;
  }

  function parseTheme(css: string): void {
    const re = /@define-color\s+([\w-]+)\s+([^;]+);/g;
    let match;
    while ((match = re.exec(css)) !== null) {
      if (match[1] === "foreground") {
        root.foreground = parseColor(match[2].trim());
      } else if (match[1] === "background") {
        root.background = parseColor(match[2].trim());
      } else if (match[1] === "accent") {
        root.accent = parseColor(match[2].trim());
      }
    }
  }

  Timer {
    id: questionExpiry

    interval: 2000
    onTriggered: root.menuQuestion = ""
  }

  FontLoader {
    id: geistRegular
    source: `file://${root.skeinPath}/default/fonts/Geist-Regular.ttf`
  }

  FontLoader {
    id: geistMedium
    source: `file://${root.skeinPath}/default/fonts/Geist-Medium.ttf`
  }

  FontLoader {
    id: geistSemiBold
    source: `file://${root.skeinPath}/default/fonts/Geist-SemiBold.ttf`
  }

  // Shell settings: {"textSize": 12}
  FileView {
    path: `${root.home}/.config/skein/shell.json`
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        root.applySettings(JSON.parse(text() || "{}"));
      } catch (e) {
        root.textSize = 12;
        root.motion = "normal";
      }
    }
    onLoadFailed: root.applySettings({})
  }

  // Custom bar items: [{"id": "vpn", "label": "VPN", "icon": "󰖂", "script": "~/bin/vpn-status", "interval": 10, "onClick": "...", "onRightClick": "..."}]
  FileView {
    path: `${root.home}/.config/skein/bar-items.json`
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const list = JSON.parse(text());
        root.customItems = Array.isArray(list) ? list.filter(i => i && typeof i.id === "string" && /^[A-Za-z0-9_-]+$/.test(i.id)) : [];
      } catch (e) {
        root.customItems = [];
      }
    }
    onLoadFailed: root.customItems = []
  }

  Process {
    id: toolsProc

    running: true
    command: ["bash", "-c", `
      for tool in flatpak tesseract tmux fd; do command -v $tool >/dev/null && echo $tool; done
      command -v ffmpeg >/dev/null && command -v magick >/dev/null && echo ffmpeg
      { command -v localsend || command -v localsend_app; } >/dev/null && echo localsend
      { command -v gpu-screen-recorder || flatpak info com.dec05eba.gpu_screen_recorder; } >/dev/null 2>&1 && echo recorder
    `]
    stdout: StdioCollector {
      onStreamFinished: root.foundTools = text.split("\n").filter(line => line !== "")
    }
  }

  // Liquid Glass settings: enabled=1 / blur=1.0 (written by skein-glass)
  FileView {
    path: `${root.home}/.config/skein/glass.conf`
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      for (const line of text().split("\n")) {
        const match = line.match(/^(\w+)=(.+)$/);
        if (match && match[1] === "enabled") {
          root.glass = match[2] !== "0";
        } else if (match && match[1] === "blur") {
          root.glassBlur = Math.max(0.1, Math.min(4, parseFloat(match[2]) || 1));
        }
      }
    }
    onLoadFailed: {
      // No file: glass is off, as shipped
      root.glass = false;
      root.glassBlur = 1.0;
    }
  }

  // The file comes and goes, which cannot be watched, so skein-ai asks for this
  function refreshAi(): void {
    aiView.reload();
  }

  FileView {
    id: aiView

    path: `${root.home}/.local/state/skein/toggles/ai`
    printErrors: false
    onLoaded: root.ai = true
    onLoadFailed: root.ai = false
  }

  FileView {
    id: themeView

    path: root.themeFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseTheme(text())
  }
}
