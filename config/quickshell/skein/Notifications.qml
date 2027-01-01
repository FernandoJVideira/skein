import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland

// Notification daemon and popups (replaces Mako).
Scope {
  id: root

  readonly property int popupWidth: 420
  readonly property int defaultTimeout: 8000

  property int shownCount: 0

  function items(): var {
    return Array.from({
      length: popups.count
    }, (_, i) => popups.itemAt(i)).filter(item => item);
  }

  function visibleItems(): var {
    return root.items().filter(item => item.shown);
  }

  // The newest card that is not already on its way out by a dismissal or its action
  function lastOpen(): var {
    return root.visibleItems().filter(item => !item.going).pop();
  }

  // The popup window is only mapped while something is shown, so layout can't drive this
  function recount(): void {
    root.shownCount = root.visibleItems().length;
  }

  // Mirror the open notifications into Skein for the notification center
  Connections {
    target: server.trackedNotifications

    function onValuesChanged(): void {
      Skein.notifications = [...server.trackedNotifications.values];
      if (!Skein.notifications.some(n => n.appName !== "Spotify")) {
        Skein.unread = false;
      }
    }
  }

  NotificationServer {
    id: server

    keepOnReload: false
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: false
    imageSupported: true
    persistenceSupported: true

    onNotification: notification => {
      notification.tracked = true;
      if (notification.appName !== "Spotify" && Skein.openList === null) {
        Skein.unread = true;
      }
      // Same rule as the popups: nothing for Spotify, and nothing while notifications are silenced
      const quiet = notification.appName === "Spotify" || (Skein.silenced && notification.appName !== "notify-send");
      if (!quiet) {
        Skein.playNotificationSound("");
      }
    }
  }

  IpcHandler {
    target: "notifications"

    function dismiss(): void {
      root.lastOpen()?.leave("dismiss");
    }

    function dismissAll(): void {
      for (const item of root.items()) {
        item.leave("dismiss");
      }
    }

    function dismissBySummary(summary: string): void {
      root.items().find(item => !item.going && item.notification.summary.includes(summary))?.leave("dismiss");
    }

    function invokeLast(): void {
      root.lastOpen()?.leave("invoke");
    }

    // Bring back the newest popup that timed out
    function restoreLast(): void {
      if (Skein.openList !== null) {
        return;
      }
      const item = root.items().filter(item => !item.suppressed && (!item.shown || item.leaving === "expire")).pop();
      item?.revive();
    }

    function toggleSilenced(): bool {
      Skein.silenced = !Skein.silenced;
      return Skein.silenced;
    }

    function isSilenced(): bool {
      return Skein.silenced;
    }
  }

  PanelWindow {
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    visible: root.shownCount > 0
    anchors {
      top: true
      right: true
    }
    margins {
      top: Skein.barHeight + Skein.barInset + Skein.spaceXs
      right: Skein.spaceS
    }
    implicitWidth: root.popupWidth
    // One height, so the window is not resized on every frame of a card leaving
    implicitHeight: 500
    mask: Region {
      item: stack
    }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "skein-notifications"
    WlrLayershell.layer: WlrLayer.Overlay

    Column {
      id: stack

      width: parent.width
      spacing: Skein.spaceS

      // Closes the gap a card leaves
      move: Transition {
        NumberAnimation {
          property: "y"
          duration: Skein.fast
          easing.type: Skein.easing
        }
      }

      // Newest on top
      Repeater {
        id: popups

        model: server.trackedNotifications

        delegate: Rectangle {
          id: popup

          required property var modelData
          required property int index
          readonly property var notification: modelData
          property bool expired: false
          readonly property bool suppressed: notification.appName === "Spotify" || (Skein.silenced && notification.appName !== "notify-send")
          readonly property bool critical: notification.urgency === NotificationUrgency.Critical
          readonly property string iconSource: notification.image !== "" ? notification.image : (notification.appIcon !== "" ? Quickshell.iconPath(notification.appIcon, true) ?? "" : "")

          property string leaving: "" // while it fades, what follows: "expire", "dismiss" or "invoke"
          readonly property bool going: leaving === "dismiss" || leaving === "invoke"

          // Every way out: a dismissal or action takes over from running out of time, not the other way round
          function leave(how: string): void {
            if (going) {
              return;
            }
            const fading = leaving !== "";
            leaving = how;
            if (!shown || Skein.fast === 0) {
              finish();
            } else if (!fading) {
              arriveFade.stop();
              fade.restart();
            }
          }

          function finish(): void {
            if (leaving === "invoke") {
              act();
            } else if (leaving === "dismiss") {
              notification.dismiss();
            } else {
              expired = true;
              leaving = "";
              opacity = 1;
            }
          }

          // New content, or asked back: it stays after all
          function revive(): void {
            fade.stop();
            leaving = "";
            opacity = 1;
            expired = Skein.openList !== null;
            // Restarting an interval of 0 would expire a critical one at once
            if (expiry.interval > 0) {
              expiry.restart();
            }
          }

          function act(): void {
            if (notification.summary.includes("Welcome to Skein")) {
              Skein.run("skein-exec skein-menu-keybindings");
            } else {
              const action = notification.actions.find(a => a.identifier === "default");
              if (action) {
                action.invoke();
              }
            }
            notification.dismiss();
          }

          readonly property bool shown: !expired && !suppressed

          onShownChanged: {
            root.recount();
            if (shown) {
              arriveAnimation.restart();
              arriveFade.restart();
            }
          }
          Component.onCompleted: {
            expired = Skein.openList !== null;
            root.recount();
          }
          Component.onDestruction: Qt.callLater(root.recount)

          NumberAnimation {
            id: fade

            target: popup
            property: "opacity"
            to: 0
            duration: Skein.fast
            easing.type: Skein.easing
            onFinished: popup.finish()
          }

          // Slides in from the right when a notification arrives
          transform: Translate {
            id: arrive

            x: 0
          }

          NumberAnimation {
            id: arriveAnimation

            target: arrive
            property: "x"
            from: 8
            to: 0
            duration: Skein.normal
            easing.type: Skein.easing
          }

          NumberAnimation on opacity {
            id: arriveFade

            running: false
            from: 0
            to: 1
            duration: Skein.normal
            easing.type: Skein.easing
          }

          visible: shown
          width: stack.width
          height: shown ? body.implicitHeight + 2 * Skein.spaceM : 0
          z: -index
          color: Qt.alpha(Skein.background, Skein.glass ? 0.4 : 1)
          radius: Skein.radius
          border.width: 1
          border.color: critical ? Skein.alert : Skein.line

          // An opening list takes over for good: the popup does not come back when it closes
          Connections {
            target: Skein

            function onOpenListChanged() {
              if (Skein.openList !== null) {
                popup.leave("expire");
              }
            }
          }

          // Show again when a notification is replaced in place (e.g. volume steps)
          Connections {
            target: popup.notification

            function onSummaryChanged() {
              popup.revive();
            }

            function onBodyChanged() {
              popup.revive();
            }
          }

          Timer {
            id: expiry

            readonly property real requested: popup.notification.expireTimeout // milliseconds

            interval: popup.critical ? 0 : (requested > 0 ? requested : root.defaultTimeout)
            running: interval > 0 && popup.shown
            onTriggered: popup.leave("expire")
          }

          Row {
            id: body

            x: Skein.spaceL
            y: Skein.spaceM
            width: parent.width - 2 * Skein.spaceL
            spacing: Skein.spaceS

            Image {
              visible: popup.iconSource !== ""
              width: visible ? 32 : 0
              height: 32
              source: popup.iconSource
              sourceSize: Qt.size(64, 64)
              fillMode: Image.PreserveAspectFit
              asynchronous: true
            }

            Column {
              width: parent.width - (popup.iconSource !== "" ? 32 + Skein.spaceS : 0)
              spacing: Skein.spaceXs

              Text {
                width: parent.width
                text: popup.notification.summary
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
                font.weight: Font.Medium
              }

              Text {
                visible: text !== ""
                width: parent.width
                text: popup.notification.body
                textFormat: Text.StyledText
                wrapMode: Text.Wrap
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
              }
            }
          }

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => popup.leave(mouse.button === Qt.RightButton ? "dismiss" : "invoke")
          }
        }
      }
    }
  }
}
