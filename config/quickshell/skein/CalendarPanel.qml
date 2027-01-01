import QtQuick

// The clock panel: the date, a line of weather, the month, the reminders and the notifications.
Panel {
  id: root

  required property date now

  property int monthOffset: 0 // months away from the current one

  readonly property var english: Qt.locale("en_US")
  readonly property var weekdays: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
  readonly property date viewMonth: new Date(now.getFullYear(), now.getMonth() + monthOffset, 1)

  // Six weeks starting on Monday, with days of the neighbouring months filling the gaps
  readonly property var days: {
    const lead = (viewMonth.getDay() + 6) % 7;
    const result = [];
    for (let i = 0; i < 42; i++) {
      const date = new Date(viewMonth.getFullYear(), viewMonth.getMonth(), 1 - lead + i);
      result.push({
        day: date.getDate(),
        inMonth: date.getMonth() === viewMonth.getMonth(),
        today: date.toDateString() === now.toDateString()
      });
    }
    return result;
  }

  // What the screen leaves for the reminders and the notification cards, under everything else
  readonly property real listRoom: screen.height - (Skein.barHeight + Skein.barInset + Skein.spaceXs) - Skein.spaceS - 2 * Skein.spaceM - above.height - list.headingHeight - 3 * Skein.spaceS

  panelWidth: Math.min(Skein.px(320), screen.width - 2 * Skein.spaceS)
  onOpenChanged: if (open) {
    monthOffset = 0;
    weatherPanel.refresh();
  }

  function addReminder(): void {
    reminders.add();
  }

  component Line: Rectangle {
    width: parent.width
    height: 1
    color: Skein.line
  }

  component Arrow: Text {
    id: arrow

    signal clicked

    width: Skein.px(28)
    horizontalAlignment: Text.AlignHCenter
    color: arrowMouse.containsMouse ? Skein.foreground : Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textLarge

    MouseArea {
      id: arrowMouse

      anchors.fill: parent
      hoverEnabled: true
      onClicked: arrow.clicked()
    }

    FocusRing {
      onTriggered: arrow.clicked()
    }
  }

  WeatherPanel {
    id: weatherPanel

    barWindow: root.barWindow
    side: root.side
  }

  Column {
    id: above

    width: parent.width
    spacing: Skein.spaceS

    Text {
      width: parent.width
      text: root.english.toString(root.now, "dddd, d MMMM")
      elide: Text.ElideRight
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textLarge
      font.weight: Font.Medium
    }

    // Click for the weather panel, where the city is chosen
    Rectangle {
      visible: weatherPanel.weatherOn && weatherPanel.weather !== null
      width: parent.width
      height: Skein.px(28)
      radius: Skein.radiusInner
      color: weatherMouse.containsMouse ? Skein.hover : "transparent"

      Behavior on color {
        ColorAnimation {
          duration: Skein.fast
          easing.type: Skein.easing
        }
      }

      Row {
        anchors.fill: parent
        spacing: Skein.spaceS

        Text {
          id: weatherIcon

          anchors.verticalCenter: parent.verticalCenter
          text: weatherPanel.weather?.icon ?? ""
          color: Skein.foreground
          font.family: Skein.monoFamily
          font.pointSize: Skein.textBody
        }

        Text {
          id: temperature

          anchors.verticalCenter: parent.verticalCenter
          text: `${weatherPanel.weather?.temperature ?? ""}${weatherPanel.weather?.unit ?? ""}`
          color: Skein.foreground
          font.family: Skein.fontFamily
          font.pointSize: Skein.textBody
          font.weight: Font.Medium
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - weatherIcon.width - temperature.width - 2 * parent.spacing
          text: [weatherPanel.weather?.condition, weatherPanel.weather?.place].filter(part => part).join(" · ")
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Skein.muted
          font.family: Skein.fontFamily
          font.pointSize: Skein.textBody
        }
      }

      MouseArea {
        id: weatherMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: weatherPanel.toggle()
      }

      FocusRing {
        onTriggered: weatherPanel.toggle()
      }
    }

    Line {}

    Column {
      width: parent.width

      // Scroll to change month
      WheelHandler {
        onWheel: event => {
          if (event.angleDelta.y !== 0) {
            root.monthOffset += event.angleDelta.y > 0 ? -1 : 1;
          }
        }
      }

      Item {
        width: parent.width
        height: Skein.px(28)

        Arrow {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "‹"
          onClicked: root.monthOffset--
        }

        // Click the month to come back to today
        Text {
          anchors.centerIn: parent
          text: root.english.toString(root.viewMonth, "MMMM yyyy")
          color: Skein.foreground
          font.family: Skein.fontFamily
          font.pointSize: Skein.textBody
          font.weight: Font.Medium

          MouseArea {
            anchors.fill: parent
            anchors.margins: -Skein.spaceXs
            onClicked: root.monthOffset = 0
          }

          FocusRing {
            anchors.margins: -Skein.spaceXs
            onTriggered: root.monthOffset = 0
          }
        }

        Arrow {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: "›"
          onClicked: root.monthOffset++
        }
      }

      Row {
        width: parent.width

        Repeater {
          model: root.weekdays

          PanelHeading {
            required property string modelData

            width: parent.width / 7
            horizontalAlignment: Text.AlignHCenter
            text: modelData
          }
        }
      }

      Grid {
        id: month

        width: parent.width
        columns: 7

        Repeater {
          model: root.days

          Item {
            id: cell

            required property var modelData

            width: month.width / 7
            height: Skein.px(28)

            Rectangle {
              anchors.centerIn: parent
              width: Skein.px(32)
              height: Skein.px(26)
              visible: cell.modelData.today
              color: Skein.selected
              border.width: 1
              border.color: Skein.lineStrong
              radius: Skein.radiusInner
            }

            Text {
              anchors.centerIn: parent
              text: `${cell.modelData.day}`
              color: Skein.foreground
              opacity: cell.modelData.inMonth ? 1 : 0.25
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
              font.weight: cell.modelData.today ? Font.Medium : Font.Normal
            }
          }
        }
      }
    }

    Line {}
  }

  ReminderList {
    id: reminders

    // Not open: the add form would close, and the panel shrink, while it fades
    open: root.visible
    // Leaves room for one notification card
    listRoom: root.listRoom - reminders.fixedHeight - Skein.px(110)
  }

  NotificationList {
    id: list

    open: root.open
    compact: true
    listRoom: Math.min(460, root.listRoom - reminders.height)
  }
}
