import QtQuick
import Quickshell.Hyprland

// "Tuesday 14:05"; click opens the clock panel; a dot means a new notification. Always English day and month names.
BarItem {
  id: root

  required property var barWindow
  readonly property var english: Qt.locale("en_US")
  property date now: new Date()
  readonly property int count: Skein.notifications.filter(n => n.appName !== "Spotify").length

  padded: true
  text: {
    const time = Skein.clock24h ? (Skein.clockSeconds ? "HH:mm:ss" : "HH:mm") : (Skein.clockSeconds ? "h:mm:ss AP" : "h:mm AP");
    switch (Skein.clockStyle) {
    case "date":
      return english.toString(now, `ddd d MMM ${time}`);
    case "time":
      return english.toString(now, time);
    default:
      return english.toString(now, `dddd ${time}`);
    }
  }
  tooltip: Qt.locale().toString(now, "t:ttt") + (count > 0 ? `\n${count} notification${count === 1 ? "" : "s"}` : "")
  onLeftClicked: calendar.toggle()
  onRightClicked: Skein.run('skein-exec skein-launch-floating-terminal-with-presentation "skeinctl system timezone select"')

  Connections {
    target: Skein

    function onPanelRequested(name) {
      if (name === "calendar" && (calendar.open || root.barWindow.screen.name === Hyprland.focusedMonitor?.name)) {
        calendar.toggle();
      } else if (name === "reminder" && (calendar.open || root.barWindow.screen.name === Hyprland.focusedMonitor?.name)) {
        calendar.open = true;
        calendar.addReminder();
      }
    }
  }

  // In the padding beside the time, so nothing moves when it appears
  Rectangle {
    visible: Skein.unread
    anchors.verticalCenter: parent.verticalCenter
    x: parent.width - (Skein.modulePadding + width) / 2
    width: Skein.px(5)
    height: width
    radius: width / 2
    color: Skein.accent
  }

  CalendarPanel {
    id: calendar

    barWindow: root.barWindow
    now: root.now
    side: Skein.sectionOf("clock")
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: root.now = new Date()
  }
}
