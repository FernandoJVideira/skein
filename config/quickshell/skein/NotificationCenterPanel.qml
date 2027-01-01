import QtQuick
import Quickshell

// Notification center: everything still open, newest first, with do-not-disturb and clear all.
Panel {
  id: root

  readonly property var notifications: Skein.notifications.filter(n => n.appName !== "Spotify").slice().reverse()

  function activate(notification: var): void {
    const action = notification.actions.find(a => a.identifier === "default");
    if (action) {
      action.invoke();
    }
    notification.dismiss();
  }

  function clearAll(): void {
    for (const notification of [...root.notifications]) {
      notification.dismiss();
    }
  }

  function iconOf(notification: var): string {
    if (notification.image !== "") {
      return notification.image;
    }
    return notification.appIcon !== "" ? Quickshell.iconPath(notification.appIcon, true) ?? "" : "";
  }

  // Wider only when large text would make the title and the buttons overlap
  panelWidth: Math.min(Math.max(Skein.px(400), title.implicitWidth + buttons.implicitWidth + 3 * Skein.spaceM), screen.width - 2 * Skein.spaceS)

  Item {
    width: parent.width
    height: Math.max(30, buttons.implicitHeight)

    Text {
      id: title

      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: "Notifications"
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textTitle
      font.weight: Font.Medium
    }

    Row {
      id: buttons

      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Skein.spaceS

      SmallButton {
        text: `${Skein.glyph(Skein.silenced ? 0xf009b : 0xf009a)}  Do Not Disturb`
        highlighted: Skein.silenced
        onClicked: Skein.silenced = !Skein.silenced
      }

      SmallButton {
        visible: root.notifications.length > 0
        text: "Clear all"
        onClicked: root.clearAll()
      }
    }
  }

  Text {
    visible: root.notifications.length === 0
    width: parent.width
    topPadding: 20
    bottomPadding: Skein.spaceXl
    horizontalAlignment: Text.AlignHCenter
    text: "No new notifications"
    color: Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
  }

  Flickable {
    visible: root.notifications.length > 0
    width: parent.width
    height: Math.min(list.implicitHeight, 460)
    contentHeight: list.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: list

      width: parent.width
      spacing: Skein.spaceS

      Repeater {
        model: root.notifications

        Rectangle {
          id: card

          required property var modelData

          width: list.width
          height: cardBody.implicitHeight + 2 * Skein.spaceM
          radius: Skein.radiusInner
          color: cardMouse.containsMouse ? Skein.hover : Skein.card
          border.width: 1
          border.color: modelData.urgency === 2 ? Skein.alert : Skein.line

          Behavior on color {
            ColorAnimation {
              duration: Skein.fast
              easing.type: Skein.easing
            }
          }

          MouseArea {
            id: cardMouse

            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.activate(card.modelData)
          }

          Row {
            id: cardBody

            x: Skein.spaceM
            y: Skein.spaceM
            width: parent.width - 2 * Skein.spaceM
            spacing: Skein.spaceS

            Image {
              visible: root.iconOf(card.modelData) !== ""
              width: visible ? 34 : 0
              height: 34
              source: root.iconOf(card.modelData)
              sourceSize: Qt.size(68, 68)
              fillMode: Image.PreserveAspectFit
              asynchronous: true
            }

            Column {
              width: parent.width - (root.iconOf(card.modelData) !== "" ? 34 + Skein.spaceS : 0) - 16 - Skein.spaceS
              spacing: 2

              Text {
                width: parent.width
                elide: Text.ElideRight
                visible: text !== ""
                text: card.modelData.appName
                textFormat: Text.PlainText
                color: Skein.muted
                font.family: Skein.fontFamily
                font.pointSize: Skein.textSmall
                font.letterSpacing: 0.5
              }

              Text {
                width: parent.width
                text: card.modelData.summary
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
                font.weight: Font.Medium
              }

              Text {
                visible: text !== ""
                width: parent.width
                text: card.modelData.body
                textFormat: Text.StyledText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
              }
            }

            Text {
              width: 16
              text: "✕"
              horizontalAlignment: Text.AlignHCenter
              color: Skein.muted
              font.pointSize: Skein.textSmall

              MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                onClicked: card.modelData.dismiss()
              }
            }
          }
        }
      }
    }
  }
}
