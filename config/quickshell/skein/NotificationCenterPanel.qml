import QtQuick

// Notification center, opened by the bell.
Panel {
  id: root

  // Wider only when large text would make the title and the buttons overlap
  panelWidth: Math.min(Math.max(Skein.px(400), list.headingWidth + 3 * Skein.spaceM), screen.width - 2 * Skein.spaceS)

  NotificationList {
    id: list

    open: root.open
  }
}
