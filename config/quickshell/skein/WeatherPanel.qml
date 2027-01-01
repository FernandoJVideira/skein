import QtQuick
import Quickshell
import Quickshell.Io

// Current conditions and the next three days, from the weather check's state file.
Panel {
  id: root

  property var weather: null
  property bool editing: false // searching for another city
  property var results: []
  property int selected: 0
  property string pendingPlace: "" // shown until the weather for a newly chosen city arrives
  property bool weatherOn: true // false while the weather check is turned off

  readonly property string mono: Skein.monoFamily
  readonly property string stateFile: `${Skein.home}/.local/state/skein/weather/state.json`
  readonly property int staleMinutes: weather ? Math.max(0, Math.round((Date.now() / 1000 - weather.timestamp) / 60)) : 0

  function parse(text: string): void {
    try {
      const state = JSON.parse(text);
      const current = state.weather.current;
      const units = state.weather.current_units ?? {};
      const daily = state.weather.daily;
      const derived = state.weather.derived ?? {};
      const today = Qt.formatDate(new Date(), "yyyy-MM-dd"); // local date, to match the forecast days
      const days = [];
      for (let i = 0; i < daily.time.length && days.length < 3; i++) {
        if (daily.time[i] <= today) {
          continue;
        }
        const date = new Date(`${daily.time[i]}T12:00:00`);
        days.push({
          name: date.toLocaleDateString(Qt.locale("en_US"), "dddd"),
          icon: (derived.daily_icons ?? [])[i] ?? "",
          high: Math.round(daily.temperature_2m_max[i]),
          low: Math.round(daily.temperature_2m_min[i])
        });
      }
      if (root.pendingPlace !== "" && (state.location.label ?? "").startsWith(root.pendingPlace)) {
        root.pendingPlace = "";
      }
      root.weather = {
        timestamp: state.meta.current_timestamp,
        place: state.location.city || state.location.label || "",
        temperature: Math.round(current.temperature_2m),
        feels: current.apparent_temperature === undefined ? null : Math.round(current.apparent_temperature),
        wind: Math.round(current.wind_speed_10m),
        humidity: Math.round(current.relative_humidity_2m),
        unit: units.temperature_2m ?? "°C",
        windUnit: units.wind_speed_10m ?? "km/h",
        icon: derived.icon ?? "",
        condition: derived.condition_name ?? "",
        days: days
      };
    } catch (e) {
      root.weather = null;
    }
  }

  function search(): void {
    const query = cityInput.text.trim();
    if (query === "") {
      results = [];
      return;
    }
    searchProc.query = query;
    searchProc.running = false;
    searchProc.running = true;
  }

  function choose(index: int): void {
    const place = results[index];
    if (!place) {
      return;
    }
    const label = [place.name, place.region.split(", ")[0]].filter(part => part).join(", ");
    Quickshell.execDetached([`${Skein.skeinPath}/libexec/skein-weather-location`, "set", `${place.latitude}`, `${place.longitude}`, label]);
    pendingPlace = place.name;
    stopEditing();
  }

  function stopEditing(): void {
    editing = false;
    results = [];
    cityInput.text = "";
  }

  // Ask the weather check for fresh data when what we have is old
  function refresh(): void {
    toggleView.reload();
    stateView.reload();
    // Not staleMinutes, which is only worked out when new data arrives
    if (weatherOn && (!weather || Date.now() / 1000 - weather.timestamp > 20 * 60)) {
      Quickshell.execDetached(["systemctl", "--user", "start", "--no-block", "skein-weather-check.service"]);
    }
  }

  panelWidth: Math.min(Math.max(Skein.px(520), conditions.implicitWidth + details.implicitWidth + Skein.spaceL + 2 * Skein.spaceM), screen.width - 2 * Skein.spaceS)
  side: Skein.sectionOf("weather")
  onOpenChanged: {
    if (open) {
      refresh();
    }
  }
  // Once the panel is gone, so it does not shrink while it fades
  onVisibleChanged: if (!visible) {
    stopEditing();
  }

  Timer {
    id: debounce

    interval: 300
    onTriggered: root.search()
  }

  Process {
    id: searchProc

    property string query: ""

    command: [`${Skein.skeinPath}/libexec/skein-weather-search`, query]
    stdout: StdioCollector {
      onStreamFinished: {
        // Ignore answers to a query that has since changed
        if (searchProc.query !== cityInput.text.trim()) {
          return;
        }
        try {
          root.results = JSON.parse(text.trim());
        } catch (e) {
          root.results = [];
        }
        root.selected = 0;
      }
    }
  }

  FileView {
    id: toggleView

    path: `${Skein.home}/.local/state/skein/toggles/weather-check-off`
    printErrors: false
    onLoaded: root.weatherOn = false
    onLoadFailed: root.weatherOn = true
  }

  FileView {
    id: stateView

    path: root.stateFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parse(text())
  }

  component Caption: PanelHeading {}

  component Stat: Column {
    property string label
    property string value

    spacing: 4

    Caption {
      text: parent.label
    }

    Text {
      text: parent.value
      color: Skein.foreground
      font.family: root.mono
      font.pointSize: Skein.textTitle
    }
  }

  Caption {
    visible: root.weather === null
    text: "Weather data unavailable"
  }

  Item {
    visible: root.weather !== null
    width: parent.width
    height: visible ? Math.max(100, conditions.implicitHeight, details.implicitHeight) : 0

    Row {
      id: conditions

      anchors.verticalCenter: parent.verticalCenter
      spacing: 18

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: root.weather?.icon ?? ""
        color: Skein.foreground
        font.family: root.mono
        font.pointSize: Skein.textDisplay
      }

      Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Text {
          text: `${root.weather?.temperature ?? "--"}`
          color: Skein.accent
          font.family: root.mono
          font.pointSize: Skein.textDisplay
        }

        Text {
          y: 10
          text: root.weather?.unit ?? ""
          color: Skein.accent
          font.family: root.mono
          font.pointSize: Skein.textTitle
        }
      }
    }

    Column {
      id: details

      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: 14

      // City: click to search for another one
      Item {
        anchors.right: parent.right
        width: root.editing ? Skein.px(300) : cityRow.implicitWidth
        height: root.editing ? Skein.px(40) : cityRow.implicitHeight

        Row {
          id: cityRow

          visible: !root.editing
          spacing: 6

          Text {
            text: Skein.glyph(0xf041)
            color: cityMouse.containsMouse ? Skein.foreground : Skein.muted
            font.family: root.mono
            font.pointSize: Skein.textSmall
          }

          Caption {
            text: (root.pendingPlace !== "" ? root.pendingPlace : (root.weather?.place ?? ""))
            color: cityMouse.containsMouse ? Skein.foreground : Skein.muted
          }
        }

        MouseArea {
          id: cityMouse

          anchors.fill: cityRow
          anchors.margins: -4
          visible: !root.editing
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            root.editing = true;
            cityInput.forceActiveFocus();
          }
        }

        FocusRing {
          visible: !root.editing
          onTriggered: {
            root.editing = true;
            cityInput.forceActiveFocus();
          }
        }

        Row {
          visible: root.editing
          spacing: 12

          Rectangle {
            width: Skein.px(260)
            height: Skein.px(40)
            color: Skein.card
            border.width: 1
            border.color: Skein.lineStrong
            radius: Skein.radiusInner

            TextInput {
              id: cityInput

              activeFocusOnTab: true
              anchors.fill: parent
              anchors.leftMargin: 12
              anchors.rightMargin: 12
              verticalAlignment: TextInput.AlignVCenter
              color: Skein.foreground
              selectionColor: Skein.accent
              font.family: root.mono
              font.pointSize: Skein.textTitle
              clip: true
              onTextChanged: debounce.restart()
              onAccepted: root.choose(root.selected)

              Keys.onDownPressed: root.selected = Math.min(root.selected + 1, root.results.length - 1)
              Keys.onUpPressed: root.selected = Math.max(root.selected - 1, 0)
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "×"
            color: closeMouse.containsMouse ? Skein.foreground : Skein.muted
            font.family: root.mono
            font.pointSize: Skein.textTitle

            MouseArea {
              id: closeMouse

              anchors.fill: parent
              anchors.margins: -6
              hoverEnabled: true
              onClicked: root.stopEditing()
            }

            FocusRing {
              anchors.margins: -6
              onTriggered: root.stopEditing()
            }
          }
        }
      }

      Row {
        spacing: 28

        Stat {
          label: "Feels like"
          value: root.weather?.feels !== null && root.weather?.feels !== undefined ? `${root.weather.feels}${root.weather.unit}` : "—"
        }
        Stat {
          label: "Wind"
          value: `${root.weather?.wind ?? "--"} ${root.weather?.windUnit ?? ""}`
        }
        Stat {
          label: "Humidity"
          value: `${root.weather?.humidity ?? "--"}%`
        }
      }
    }
  }

  // City search results
  Column {
    visible: root.editing && root.results.length > 0
    width: parent.width

    Repeater {
      model: root.results

      Rectangle {
        id: place

        required property var modelData
        required property int index

        width: parent.width
        height: Skein.px(36)
        color: index === root.selected ? Skein.selected : (placeMouse.containsMouse ? Skein.hover : "transparent")

        Behavior on color {
          ColorAnimation {
            duration: Skein.fast
            easing.type: Skein.easing
          }
        }
        radius: Skein.radiusInner

        Row {
          anchors.verticalCenter: parent.verticalCenter
          x: 12
          spacing: 10

          Text {
            text: place.modelData.name
            color: Skein.foreground
            font.family: root.mono
            font.pointSize: Skein.textBody
            font.weight: Font.Medium
          }

          Text {
            text: place.modelData.region
            color: Skein.muted
            font.family: root.mono
            font.pointSize: Skein.textSmall
            anchors.baseline: undefined
          }
        }

        MouseArea {
          id: placeMouse

          anchors.fill: parent
          hoverEnabled: true
          onClicked: root.choose(place.index)
        }
      }
    }
  }

  Rectangle {
    visible: root.weather !== null
    width: parent.width
    height: 1
    color: Skein.line
  }

  Row {
    visible: root.weather !== null
    width: parent.width

    Repeater {
      model: root.weather?.days ?? []

      Item {
        id: day

        required property var modelData

        width: parent.width / 3
        height: Math.max(44, forecast.implicitHeight)

        Row {
          anchors.centerIn: parent
          spacing: 12

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: day.modelData.icon
            color: Skein.foreground
            font.family: root.mono
            font.pointSize: Skein.textLarge
          }

          Column {
            id: forecast

            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Caption {
              text: day.modelData.name
            }

            Text {
              text: `${day.modelData.high}°  ${day.modelData.low}°`
              color: Skein.foreground
              font.family: root.mono
              font.pointSize: Skein.textBody
            }
          }
        }
      }
    }
  }

  Caption {
    visible: root.weather !== null && root.staleMinutes > 30
    text: `Updated ${root.staleMinutes} min ago`
  }
}
