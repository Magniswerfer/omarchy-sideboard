import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

PanelWindow {
  id: panel

  required property var service
  readonly property var config: service.config
  readonly property bool left: config.side === "left"
  readonly property bool collapsed: config.collapsed
  readonly property int collapsedWidth: Style.space(44)
  // While the edge is dragged, before the width is saved.
  property int dragWidth: 0
  readonly property int panelWidth: collapsed ? collapsedWidth : (dragWidth > 0 ? dragWidth : config.width)
  readonly property color surface: Commons.Color.bar.background
  readonly property color ink: Commons.Color.bar.text

  WlrLayershell.namespace: "sideboard"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  anchors { top: true; bottom: true; left: panel.left; right: !panel.left }
  // One under the bar. At a fractional scale the bar can end halfway through a
  // pixel, and with nothing behind it that line flickers as things redraw.
  margins { top: -1; bottom: -1 }
  implicitWidth: panelWidth
  exclusiveZone: config.reserve ? panelWidth : 0
  color: "transparent"

  // Where a widget's row is, for the engine to put its peek level with.
  function rowOf(id) {
    for (var i = 0; i < repeater.count; i++) {
      var item = repeater.itemAt(i)
      if (item && item.widgetId === id) {
        var top = item.mapToItem(null, 0, 0).y
        return { top: Math.round(top), bottom: Math.round(top + item.height) }
      }
    }
    return { top: 0, bottom: 0 }
  }
  function report() {
    var out = []
    for (var i = 0; i < repeater.count; i++) {
      var item = repeater.itemAt(i)
      if (item) out.push({ id: item.widgetId, value: item.card.value, rows: item.card.rows.length, error: item.error })
    }
    return out
  }

  Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(panel.surface, panel.surface.a * panel.config.opacity)

    Rectangle {
      anchors { top: parent.top; bottom: parent.bottom }
      x: panel.left ? parent.width - width : 0
      width: 1
      color: Util.alpha(panel.ink, 0.1)
    }
  }

  Flickable {
    id: flick
    anchors { fill: parent; bottomMargin: footer.height }
    contentHeight: column.height + 2 * column.y
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    WheelScroll { flickable: flick }

    Column {
      id: column
      x: Style.spacing.lg
      y: Style.spacing.lg
      width: flick.width - 2 * x
      spacing: Style.spacing.md

      Repeater {
        id: repeater
        // Keyed by id, so a changed setting updates a widget in place.
        model: ScriptModel { values: panel.config.widgets.map(function(widget) { return widget.id }) }

        WidgetRow {
          required property string modelData
          widgetId: modelData
          service: panel.service
          window: panel
          strings: catalog
          collapsed: panel.collapsed
          ink: panel.ink
          width: column.width
        }
      }

      Text {
        visible: panel.config.widgets.length === 0 && !panel.collapsed
        width: parent.width
        padding: Style.spacing.lg
        textFormat: Text.PlainText
        text: catalog.t("panel.noWidgets")
        wrapMode: Text.WordWrap
        color: Util.alpha(panel.ink, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  Column {
    id: footer
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }

    Repeater {
      model: panel.collapsed ? [] : panel.service.errors.slice(0, 4)
      Text {
        required property string modelData
        width: footer.width
        leftPadding: Style.spacing.xxxl
        rightPadding: Style.spacing.xxxl
        bottomPadding: Style.spacing.sm
        textFormat: Text.PlainText
        text: modelData
        wrapMode: Text.Wrap
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Flow {
      width: parent.width
      padding: Style.spacing.md
      spacing: Style.spacing.xs
      layoutDirection: panel.left ? Qt.LeftToRight : Qt.RightToLeft

      PanelActionButton {
        iconText: panel.collapsed === panel.left ? "󰅂" : "󰅁"
        foreground: panel.ink
        size: Style.space(30)
        tooltipText: catalog.t(panel.collapsed ? "panel.expand" : "panel.collapse")
        onClicked: panel.service.saveSettings({ collapsed: !panel.collapsed })
      }
      PanelActionButton {
        iconText: "󰐕"
        foreground: panel.ink
        size: Style.space(30)
        tooltipText: catalog.t("panel.change")
        onClicked: panel.service.changeWithAgent()
      }
    }
  }

  // Drag the inner edge to resize.
  MouseArea {
    id: grip
    visible: !panel.collapsed
    anchors { top: parent.top; bottom: parent.bottom }
    x: panel.left ? parent.width - width : 0
    width: Style.space(5)
    hoverEnabled: true
    cursorShape: Qt.SizeHorCursor
    preventStealing: true
    onPositionChanged: function(mouse) {
      if (!pressed) return
      var x = mapToItem(null, mouse.x, 0).x
      // In fours, which end on a whole pixel at 1.25, 1.5, 1.75 and 2 as well.
      panel.dragWidth = 4 * Math.round(Util.clamp(panel.left ? x : panel.width - x, 200, 900) / 4)
    }
    onReleased: {
      if (panel.dragWidth > 0) panel.service.saveSettings({ width: panel.dragWidth })
      panel.dragWidth = 0
    }

    Rectangle {
      anchors { top: parent.top; bottom: parent.bottom }
      x: panel.left ? parent.width - width : 0
      width: 2
      color: Commons.Color.accent
      opacity: grip.pressed ? 1 : grip.containsMouse ? 0.6 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }
  }
}
