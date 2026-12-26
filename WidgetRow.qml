import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Config.js" as Config

// One widget: its heading, and under it its media player, what its command
// prints or what its own QML draws. The heading opens its peek, if it has one:
// on a click, or on hover for a widget that asks for that or shows nothing.
Item {
  id: root

  required property string widgetId
  required property var service
  required property var window
  required property var strings
  property bool collapsed: false
  property color ink: Commons.Color.foreground

  // Gone from the config for the moment before the row itself goes.
  readonly property var widget: service.widgetsById[widgetId] || Config.parse('{"widgets":[{"id":"gone","command":"true"}]}').config.widgets[0]
  property var card: Config.card("")
  property bool loaded: false
  property string error: ""
  readonly property bool isOpen: service.openPeek === widgetId
  readonly property bool isRunning: service.running.indexOf(widgetId) !== -1
  readonly property bool isLaunching: service.launching.indexOf(widgetId) !== -1
  readonly property bool hasBody: widget.command !== "" || widget.player !== "" || widget.qml !== ""
  readonly property var player: service.playerOf(widget)
  readonly property bool playerStopped: !!player && player.playbackState === MprisPlaybackState.Stopped

  // Only there to show a player: gone while there is none.
  visible: !card.hidden && !(widget.player !== "" && !player && !widget.opens && widget.command === "" && widget.qml === "")
  implicitHeight: heading.height + (bodyInline.active ? bodyInline.height : 0)
  height: implicitHeight

  // ------------------------------------------------------------- command

  function refresh() {
    if (widget.command !== "" && !process.running) process.running = true
  }

  Process {
    id: process
    // Bounded in time and size: a stuck or endless command can't hold up or
    // fill the shell it runs from.
    command: ["timeout", "-k", "2", "30", "bash", "-c", "set -o pipefail; bash -c \"$1\" | head -c 65536", "sideboard", root.widget.command]
    workingDirectory: root.service.configDir
    environment: ({ PATH: root.service.commandPath, SIDEBOARD_WIDGET: root.widgetId })
    stdout: StdioCollector { id: output }
    stderr: StdioCollector { id: problems }
    onExited: function(code) {
      // head closing the pipe early is not the command's failure.
      if (code !== 0 && code !== 141) {
        var lines = problems.text.trim().split("\n")
        root.error = Config.card(lines[lines.length - 1]).rows.map(function(row) { return row.text })[0]
          || root.strings.t("card.exited").arg(code)
      } else {
        root.error = ""
        root.card = Config.card(output.text)
      }
      root.loaded = true
    }
  }
  Timer {
    interval: root.widget.interval * 1000
    running: root.widget.command !== "" && !root.service.locked
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }
  Connections {
    target: root.service
    function onRefreshRequested(id) {
      if (id === root.widgetId || id === "") root.refresh()
    }
  }

  // Another episode or track, so probably other rows too.
  readonly property string track: player && !playerStopped ? player.trackTitle : ""
  onTrackChanged: if (loaded) refresh()

  // ------------------------------------------------------------- opening

  // Collapsed, a widget shows its body beside the panel.
  readonly property bool usesPopup: collapsed && hasBody && !(widget.opens && widget.openOn === "hover")
  property bool popupOpen: false
  onUsesPopupChanged: popupOpen = false

  HoverHandler {
    id: hover
    onHoveredChanged: {
      if (hovered && (root.usesPopup || (root.widget.opens && root.widget.openOn === "hover"))) openTimer.restart()
      else openTimer.stop()
    }
  }
  Timer {
    id: openTimer
    interval: root.service.config ? root.service.config.openDelay : 180
    onTriggered: {
      if (root.usesPopup) root.popupOpen = true
      else root.service.peek(root.widgetId)
    }
  }
  Timer {
    interval: root.service.config ? root.service.config.closeDelay : 400
    running: root.popupOpen && !hover.hovered && !popupHover.hovered
    onTriggered: root.popupOpen = false
  }

  Rectangle {
    anchors.fill: parent
    radius: Math.min(Style.cornerRadius, Style.space(8))
    // A widget is a card; one that only opens something is a plain row.
    color: root.isOpen ? Util.alpha(root.ink, Style.selectedFillAlpha)
      : root.hasBody && !root.collapsed ? Util.alpha(root.ink, 0.05)
      : hover.hovered && root.widget.opens ? Util.alpha(root.ink, Style.hoverFillAlpha) : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }

  // ------------------------------------------------------------- heading

  Item {
    id: heading
    width: parent.width
    height: Style.space(34)

    Rectangle {
      visible: root.hasBody && !root.collapsed && !root.isOpen
      anchors.fill: parent
      radius: Math.min(Style.cornerRadius, Style.space(8))
      color: headingArea.containsMouse ? Util.alpha(root.ink, Style.hoverFillAlpha) : "transparent"
    }
    MouseArea {
      id: headingArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: root.widget.opens
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: {
        openTimer.stop()
        root.popupOpen = false
        root.service.togglePeek(root.widgetId)
      }
    }

    Text {
      id: icon
      width: root.collapsed ? parent.width : Style.space(34)
      height: parent.height
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: root.widget.icon || root.widget.title.charAt(0)
      color: root.card.alert ? Commons.Color.warning : root.ink
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }
    Text {
      visible: !root.collapsed
      anchors { left: icon.right; leftMargin: Style.spacing.sm; right: value.left; rightMargin: Style.spacing.lg; verticalCenter: parent.verticalCenter }
      textFormat: Text.PlainText
      text: root.widget.title
      elide: Text.ElideRight
      color: root.ink
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: root.hasBody
    }
    Text {
      id: value
      visible: !root.collapsed
      anchors { right: status.left; rightMargin: status.visible ? Style.spacing.md : 0; verticalCenter: parent.verticalCenter }
      textFormat: Text.PlainText
      text: headingArea.containsMouse && root.hasBody ? root.strings.t("widget.open") : root.card.value
      color: root.card.alert ? Commons.Color.warning : Util.alpha(root.ink, 0.6)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
    // Filled while its window is held open, a ring while it runs hidden, and
    // pulsing while it starts. Collapsed, it sits under the icon.
    Rectangle {
      id: status
      visible: root.isLaunching || root.isRunning
      width: Style.space(root.collapsed ? 5 : 6)
      height: width
      radius: width / 2
      x: root.collapsed ? (parent.width - width) / 2 : parent.width - width - Style.spacing.xl
      y: root.collapsed ? parent.height - height : (parent.height - height) / 2
      color: root.isOpen && root.service.held ? Commons.Color.accent : "transparent"
      border.width: 1
      border.color: root.isOpen ? Commons.Color.accent : Util.alpha(root.ink, 0.45)
      SequentialAnimation on opacity {
        running: root.isLaunching && status.visible && !Style.reduceMotion
        loops: Animation.Infinite
        onRunningChanged: if (!running) status.opacity = 1
        NumberAnimation { to: 0.2; duration: 500 }
        NumberAnimation { to: 1; duration: 500 }
      }
    }
  }

  // ------------------------------------------------------------- body

  Component {
    id: body
    WidgetBody {
      row: root
      ink: root.ink
      strings: root.strings
    }
  }
  Loader {
    id: bodyInline
    active: !root.collapsed && root.hasBody
    anchors { top: heading.bottom; left: parent.left; right: parent.right }
    sourceComponent: body
  }

  PopupWindow {
    id: popup
    visible: root.usesPopup && root.popupOpen
    anchor.window: root.window
    anchor.rect.x: root.window.left ? root.window.width + Style.gapsOut : -implicitWidth - Style.gapsOut
    anchor.rect.y: visible ? root.mapToItem(null, 0, 0).y : 0
    anchor.adjustment: PopupAdjustment.SlideY
    implicitWidth: Style.space(300)
    implicitHeight: Math.ceil(popupBody.height + popupTitle.height + Style.spacing.xl)
    color: "transparent"

    BorderSurface {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, 1)

      HoverHandler { id: popupHover }

      Text {
        id: popupTitle
        padding: Style.spacing.xl
        bottomPadding: Style.spacing.sm
        textFormat: Text.PlainText
        text: root.widget.title
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      Loader {
        id: popupBody
        active: popup.visible
        anchors { top: popupTitle.bottom; left: parent.left; right: parent.right }
        sourceComponent: body
      }
    }
  }
}
