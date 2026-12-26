import QtQuick
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Config.js" as Config

// What a widget's media player is on, and its controls. While the player isn't
// running, or has nothing loaded, it shows what the widget's command says to
// resume.
Item {
  id: root

  required property var row
  required property var strings
  property color ink: Commons.Color.foreground

  readonly property var service: row.service
  readonly property var resume: row.card.resume
  readonly property var player: row.playerStopped && resume ? null : row.player
  readonly property bool playing: !!player && player.isPlaying
  readonly property bool starting: service.starting === row.widgetId

  readonly property string title: player ? (player.trackTitle || player.identity) : resume ? resume.text : strings.t("player.nothing")
  readonly property string subtitle: player ? [player.trackArtist, player.trackAlbum].filter(function(part) { return !!part }).join(" · ")
    : resume ? resume.detail : ""
  readonly property real length: player ? (player.lengthSupported ? player.length : 0) : resume ? resume.length : 0
  readonly property real position: player ? (player.positionSupported ? player.position : 0) : resume ? resume.position : 0
  readonly property bool canSeek: !!player && player.canSeek && length > 0
  // Where the pointer has dragged the bar to, until it lets go.
  property real dragged: -1

  implicitHeight: column.height + Style.spacing.lg

  // Players don't announce their position, only jumps in it.
  Timer {
    interval: 1000
    running: root.playing && root.visible
    repeat: true
    onTriggered: if (root.player) root.player.positionChanged()
  }

  function skip(seconds) {
    if (canSeek) player.position = Util.clamp(player.position + seconds, 0, length - 1)
  }
  function toggle() {
    if (player) player.togglePlaying()
    else if (resume && resume.arg !== "" && row.widget.rowCommand !== "") service.runLine(row.widgetId, row.widget.rowCommand, resume.arg)
    else service.play(row.widgetId)
  }

  Column {
    id: column
    x: Style.space(12)
    width: parent.width - 2 * x
    spacing: Style.spacing.xs

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.title
      elide: Text.ElideRight
      wrapMode: Text.Wrap
      maximumLineCount: 2
      color: root.player || root.resume ? root.ink : Util.alpha(root.ink, 0.5)
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    Item {
      visible: root.subtitle !== "" || aside.visible
      width: parent.width
      height: Math.max(feed.height, aside.height)

      Text {
        id: feed
        anchors { left: parent.left; right: parent.right; rightMargin: aside.visible ? aside.width + Style.spacing.md : 0 }
        textFormat: Text.PlainText
        text: root.subtitle
        elide: Text.ElideRight
        color: Util.alpha(root.ink, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
      Text {
        id: aside
        visible: root.length > 0 && !controls.roomy
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: left.text
        color: Util.alpha(root.ink, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Item {
      id: bar
      visible: root.length > 0
      width: parent.width
      height: Style.space(16)
      readonly property real shown: root.dragged >= 0 ? root.dragged : Util.clamp(root.position / root.length, 0, 1)

      Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Style.space(4)
        radius: height / 2
        color: Util.alpha(root.ink, 0.15)
        Rectangle {
          width: Math.max(height, parent.width * bar.shown)
          height: parent.height
          radius: height / 2
          color: root.playing ? Commons.Color.accent : Util.alpha(root.ink, 0.45)
        }
      }
      MouseArea {
        anchors.fill: parent
        enabled: root.canSeek
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        preventStealing: true
        function at(mouse) { return Util.clamp(mouse.x / width, 0, 1) }
        onPressed: function(mouse) { root.dragged = at(mouse) }
        onPositionChanged: function(mouse) { root.dragged = at(mouse) }
        onCanceled: root.dragged = -1
        onReleased: {
          if (root.canSeek) root.player.position = root.dragged * root.length
          root.dragged = -1
        }
      }
    }

    Item {
      id: controls
      width: parent.width
      height: buttons.height
      // In a narrow panel only what is left is told, beside the feed.
      readonly property bool roomy: buttons.width + 2 * Math.max(elapsed.implicitWidth, left.implicitWidth) + Style.spacing.md <= width

      Text {
        id: elapsed
        visible: root.length > 0 && parent.roomy
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        textFormat: Text.PlainText
        text: Config.clock(root.dragged >= 0 ? root.dragged * root.length : root.position)
        color: Util.alpha(root.ink, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
      Row {
        id: buttons
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.spacing.sm

        PanelActionButton {
          visible: !!root.player && root.player.canGoPrevious
          iconText: "󰒮"
          foreground: root.ink
          size: Style.space(30)
          tooltipText: root.strings.t("player.previous")
          onClicked: root.player.previous()
        }
        PanelActionButton {
          iconText: "󱥆"
          foreground: root.ink
          size: Style.space(30)
          enabled: root.canSeek
          tooltipText: root.strings.t("player.back")
          onClicked: root.skip(-15)
        }
        PanelActionButton {
          iconText: root.starting ? "󰇘" : root.playing ? "󰏤" : "󰐊"
          foreground: root.ink
          size: Style.space(30)
          fontSize: Style.font.iconLarge
          enabled: !root.starting && (root.player ? root.player.canTogglePlaying : root.row.widget.opens || !!root.resume)
          tooltipText: root.strings.t(root.playing ? "player.pause" : "player.play")
          onClicked: root.toggle()
        }
        PanelActionButton {
          iconText: "󰴆"
          foreground: root.ink
          size: Style.space(30)
          enabled: root.canSeek
          tooltipText: root.strings.t("player.forward")
          onClicked: root.skip(30)
        }
        PanelActionButton {
          visible: !!root.player && root.player.canGoNext
          iconText: "󰒭"
          foreground: root.ink
          size: Style.space(30)
          tooltipText: root.strings.t("player.next")
          onClicked: root.player.next()
        }
      }
      Text {
        id: left
        visible: root.length > 0 && parent.roomy
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        textFormat: Text.PlainText
        text: "-" + Config.clock(root.length - (root.dragged >= 0 ? root.dragged * root.length : root.position))
        color: Util.alpha(root.ink, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
}
