import QtQuick

// Month calendar with ISO week numbers, today marked and the year's progress.
Panel {
  id: root

  required property date now

  property int monthOffset: 0 // months away from the current one

  readonly property string mono: Skein.monoFamily
  readonly property var english: Qt.locale("en_US")
  readonly property var weekdays: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  readonly property date viewMonth: new Date(now.getFullYear(), now.getMonth() + monthOffset, 1)
  readonly property int yearPercent: {
    const start = new Date(now.getFullYear(), 0, 1);
    const end = new Date(now.getFullYear() + 1, 0, 1);
    const day = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - start) / 86400000) + 1;
    return Math.round(100 * day / Math.round((end - start) / 86400000));
  }

  // Six weeks starting on Sunday, with days of the neighbouring months filling the gaps
  readonly property var weeks: {
    const first = new Date(viewMonth.getFullYear(), viewMonth.getMonth(), 1 - viewMonth.getDay());
    const rows = [];
    for (let row = 0; row < 6; row++) {
      const days = [];
      for (let column = 0; column < 7; column++) {
        const date = new Date(first.getFullYear(), first.getMonth(), first.getDate() + row * 7 + column);
        days.push({
          day: date.getDate(),
          inMonth: date.getMonth() === viewMonth.getMonth(),
          today: date.getFullYear() === now.getFullYear() && date.getMonth() === now.getMonth() && date.getDate() === now.getDate(),
          weekend: column === 0 || column === 6
        });
      }
      const monday = new Date(first.getFullYear(), first.getMonth(), first.getDate() + row * 7 + 1);
      rows.push({
        week: isoWeek(monday),
        days: days
      });
    }
    return rows;
  }

  function isoWeek(date: date): int {
    const day = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
    day.setUTCDate(day.getUTCDate() + 4 - (day.getUTCDay() || 7));
    const yearStart = new Date(Date.UTC(day.getUTCFullYear(), 0, 1));
    return Math.ceil(((day - yearStart) / 86400000 + 1) / 7);
  }

  panelWidth: Math.min(Math.max(Skein.px(600), today.implicitWidth + 2 * Skein.spaceM), screen.width - 2 * Skein.spaceS)
  centered: true
  onOpenChanged: if (open) {
    monthOffset = 0
  }

  component Caption: PanelHeading {}

  // Scroll to change month
  WheelHandler {
    onWheel: event => root.monthOffset += event.angleDelta.y > 0 ? -1 : 1
  }

  Row {
    id: today

    anchors.horizontalCenter: parent.horizontalCenter
    spacing: 18

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: Skein.glyph(0xf00ed)
      color: Skein.accent
      font.family: root.mono
      font.pointSize: Skein.textDisplay
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: root.english.toString(root.now, "MMMM d")
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textDisplay
      font.weight: Font.Medium
    }
  }

  Item {
    width: parent.width
    height: Math.max(16, yearLabel.implicitHeight)

    Caption {
      id: yearLabel

      anchors.verticalCenter: parent.verticalCenter
      text: `${root.now.getFullYear()}`
    }

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      x: yearLabel.width + 16
      width: parent.width - x - percent.width - 16
      height: 6
      radius: height / 2
      color: Skein.track

      Rectangle {
        width: parent.width * root.yearPercent / 100
        radius: height / 2
        height: parent.height
        color: Skein.accent
      }
    }

    Caption {
      id: percent

      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: `${root.yearPercent}%`
    }
  }

  // Weekday headers
  Row {
    width: parent.width

    Caption {
      width: Skein.px(40)
      horizontalAlignment: Text.AlignHCenter
      text: "W"
      opacity: 0.6
    }

    Repeater {
      model: root.weekdays

      Caption {
        required property string modelData

        width: (parent.width - Skein.px(40)) / 7
        horizontalAlignment: Text.AlignHCenter
        text: modelData
      }
    }
  }

  Column {
    width: parent.width

    Repeater {
      model: root.weeks

      Row {
        id: week

        required property var modelData

        width: parent.width
        height: Skein.px(44)

        Item {
          width: Skein.px(40)
          height: parent.height

          Text {
            anchors.centerIn: parent
            text: `${week.modelData.week}`
            color: Skein.muted
            font.family: root.mono
            font.pointSize: Skein.textSmall
          }

          Rectangle {
            anchors.right: parent.right
            height: parent.height
            width: 1
            color: Skein.line
          }
        }

        Repeater {
          model: week.modelData.days

          Item {
            id: cell

            required property var modelData

            width: (week.width - Skein.px(40)) / 7
            height: week.height

            Rectangle {
              anchors.centerIn: parent
              width: Skein.px(42)
              height: Skein.px(36)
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
              opacity: !cell.modelData.inMonth ? 0.25 : (cell.modelData.today ? 1 : (cell.modelData.weekend ? 0.5 : 0.9))
              font.family: Skein.fontFamily
              font.pointSize: Skein.textTitle
              font.weight: cell.modelData.today ? Font.Medium : Font.Normal
            }
          }
        }
      }
    }
  }

  Item {
    width: parent.width
    height: Math.max(28, previous.implicitHeight)

    Text {
      id: previous

      anchors.verticalCenter: parent.verticalCenter
      x: 10
      text: "‹"
      color: previousMouse.containsMouse ? Skein.foreground : Skein.muted
      font.family: root.mono
      font.pointSize: Skein.textLarge

      MouseArea {
        id: previousMouse

        anchors.fill: parent
        anchors.margins: -8
        hoverEnabled: true
        onClicked: root.monthOffset--
      }
    }

    // Click the month to come back to today
    Caption {
      anchors.centerIn: parent
      text: `${root.english.monthName(root.viewMonth.getMonth(), Locale.LongFormat)} ${root.viewMonth.getFullYear()}`

      MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        onClicked: root.monthOffset = 0
      }
    }

    Text {
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      text: "›"
      color: nextMouse.containsMouse ? Skein.foreground : Skein.muted
      font.family: root.mono
      font.pointSize: Skein.textLarge

      MouseArea {
        id: nextMouse

        anchors.fill: parent
        anchors.margins: -8
        hoverEnabled: true
        onClicked: root.monthOffset++
      }
    }
  }
}
