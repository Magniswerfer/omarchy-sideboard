import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// What a widget shows under its heading: its media player, and then the rows
// its command printed or the user's own QML file.
Item {
  id: root

  required property var row
  required property var strings
  property color ink: Commons.Color.foreground

  readonly property var widget: row.widget
  implicitHeight: rest.y + (customItem ? customHost.height + Style.spacing.lg : list.height > 0 ? list.height + Style.spacing.md : 0)

  function toneColor(tone) {
    if (tone === "accent") return Commons.Color.accent
    if (tone === "warning") return Commons.Color.warning
    if (tone === "urgent") return Commons.Color.urgent
    return Util.alpha(ink, 0.45)
  }

  Loader {
    id: playerLoader
    active: root.widget.player !== ""
    width: parent.width
    sourceComponent: PlayerBody {
      row: root.row
      strings: root.strings
      ink: root.ink
    }
  }

  Item {
    id: rest
    y: playerLoader.active ? playerLoader.height : 0
    width: parent.width

    Column {
      id: list
      visible: !root.customItem
      width: parent.width

      Text {
        visible: text !== ""
        width: parent.width
        leftPadding: Style.space(12)
        rightPadding: Style.space(12)
        bottomPadding: Style.spacing.sm
        textFormat: Text.PlainText
        text: root.row.error !== "" ? root.strings.t("card.failed").arg(root.row.error)
          : root.row.loaded && root.widget.command !== "" && root.widget.player === "" && root.row.card.rows.length === 0 ? (root.row.card.empty || root.strings.t("card.empty")) : ""
        wrapMode: Text.Wrap
        maximumLineCount: 4
        elide: Text.ElideRight
        color: root.row.error !== "" ? Commons.Color.urgent : Util.alpha(root.ink, 0.5)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Repeater {
        model: root.widget.command !== "" ? root.row.card.rows : []

        Item {
          id: line
          required property var modelData
          readonly property bool clickable: root.widget.rowCommand !== "" && modelData.arg !== ""
          width: list.width
          height: texts.height + 2 * Style.spacing.sm

          Rectangle {
            anchors { fill: parent; leftMargin: Style.spacing.xs; rightMargin: Style.spacing.xs }
            radius: Math.min(Style.cornerRadius, Style.space(6))
            color: press.containsMouse && line.clickable ? Util.alpha(root.ink, Style.hoverFillAlpha) : "transparent"
          }
          Rectangle {
            visible: line.modelData.tone !== ""
            x: Style.space(14)
            y: Style.spacing.sm + (label.height - height) / 2
            width: Style.space(6)
            height: width
            radius: width / 2
            color: root.toneColor(line.modelData.tone)
          }
          Column {
            id: texts
            anchors { left: parent.left; leftMargin: Style.space(30); right: parent.right; rightMargin: Style.space(12); verticalCenter: parent.verticalCenter }
            Text {
              id: label
              width: parent.width
              textFormat: Text.PlainText
              text: line.modelData.text
              elide: Text.ElideRight
              color: root.ink
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            Text {
              visible: text !== ""
              width: parent.width
              textFormat: Text.PlainText
              text: line.modelData.detail
              elide: Text.ElideRight
              // Themes can have an accent close to their warning yellow, so what
              // wants attention also says so in color, not by its dot alone.
              color: line.modelData.tone === "warning" || line.modelData.tone === "urgent"
                ? root.toneColor(line.modelData.tone) : Util.alpha(root.ink, 0.55)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
          MouseArea {
            id: press
            anchors.fill: parent
            enabled: line.clickable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.row.service.runLine(root.widget.id, root.widget.rowCommand, line.modelData.arg)
          }
        }
      }
    }

    Item {
      id: customHost
      x: Style.space(12)
      width: parent.width - 2 * x
      height: root.customItem ? Math.max(root.customItem.height, root.customItem.implicitHeight) : 0
    }
  }

  // ------------------------------------------------------------- own QML

  readonly property string qmlPath: widget.qml === "" ? "" : widget.qml.charAt(0) === "/" ? widget.qml
    : widget.qml.indexOf("~/") === 0 ? row.service.home + widget.qml.slice(1) : row.service.configDir + "/" + widget.qml

  FileView {
    path: root.qmlPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.build(text())
    onLoadFailed: if (root.qmlPath !== "") root.row.error = root.widget.qml + " can't be read"
  }

  // Built from the text just read, not by URL: QML would hand back the first
  // version it ever loaded from there.
  property Item customItem: null
  function build(text) {
    if (customItem) customItem.destroy()
    customItem = null
    // Some editors empty a file before they fill it.
    if (text.trim() === "") return
    try {
      customItem = Qt.createQmlObject(text, customHost, Util.fileUrl(qmlPath))
    } catch (e) {
      var first = e.qmlErrors && e.qmlErrors.length > 0 ? e.qmlErrors[0] : null
      row.error = first ? "line " + first.lineNumber + ": " + first.message : String(e)
      return
    }
    row.error = ""
    customItem.width = Qt.binding(function() { return customHost.width })
    if ("widget" in customItem) customItem.widget = Qt.binding(function() { return root.widget })
    if ("sideboard" in customItem) customItem.sideboard = row.service
  }
}
