import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BorderSurface {
  id: root

  property string activeTool: "arrow"
  property color strokeColor: Commons.Color.accent
  property bool frameEnabled: true
  property int framePadding: 40
  property string presetName: "Accent Glow"
  property bool canUndo: false
  property bool canRedo: false
  property bool busy: false

  signal toolSelected(string tool)
  signal colorSelected(color swatchColor)
  signal toggleFrameRequested()
  signal cyclePaddingRequested()
  signal cyclePresetRequested()
  signal ocrRequested()
  signal undoRequested()
  signal redoRequested()
  signal saveRequested()
  signal exportCopyRequested()
  signal closeRequested()

  readonly property var swatches: [
    { label: "Accent", value: Commons.Color.accent },
    { label: "Urgent", value: Commons.Color.urgent },
    { label: "Warning", value: Commons.Color.warning },
    { label: "Foreground", value: Commons.Color.foreground }
  ]

  function _sameColor(a, b) {
    if (!a || !b) return false
    var ca = typeof a === "string" ? Qt.color(a) : a
    var cb = typeof b === "string" ? Qt.color(b) : b
    if (ca.r === undefined || cb.r === undefined) return String(a) === String(b)
    return Math.round(ca.r * 255) === Math.round(cb.r * 255)
      && Math.round(ca.g * 255) === Math.round(cb.g * 255)
      && Math.round(ca.b * 255) === Math.round(cb.b * 255)
  }

  color: Commons.Color.popups.background
  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
  radius: Math.max(Style.cornerRadius, Style.space(10))
  padding: Style.spacing.md

  implicitWidth: railRow.implicitWidth + contentLeftInset + contentRightInset
  implicitHeight: railRow.implicitHeight + contentTopInset + contentBottomInset

  Row {
    id: railRow
    anchors.centerIn: parent
    spacing: Style.spacing.sm

    // --- Drawing tools ---
    Button {
      iconText: "󰁔"
      text: "A"
      selected: root.activeTool === "arrow"
      bordered: selected
      tooltipText: "Arrow (A)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.toolSelected("arrow")
    }

    Button {
      iconText: "󰹟"
      text: "R"
      selected: root.activeTool === "rect"
      bordered: selected
      tooltipText: "Highlight Rectangle (R)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.toolSelected("rect")
    }

    Button {
      iconText: "󰗹"
      text: "B"
      selected: root.activeTool === "blur"
      bordered: selected
      tooltipText: "Pixelate / Redact (B)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.toolSelected("blur")
    }

    Button {
      iconText: "󰎤"
      text: "N"
      selected: root.activeTool === "callout"
      bordered: selected
      tooltipText: "Numbered Step Callout (N)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.toolSelected("callout")
    }

    // Divider
    Rectangle {
      width: Style.spacing.hairline
      height: Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(Commons.Color.popups.text, 0.18)
    }

    // --- Theme Color Swatches ---
    Row {
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs

      Repeater {
        model: root.swatches

        Item {
          id: swatchSlot
          width: Style.space(22)
          height: Style.space(22)
          readonly property bool isCurrent: root._sameColor(root.strokeColor, modelData.value)

          BorderSurface {
            anchors.centerIn: parent
            width: isCurrent ? Style.space(20) : Style.space(16)
            height: width
            radius: width / 2
            color: modelData.value
            borderSpec: isCurrent
              ? Border.flat(Commons.Color.popups.text, 2)
              : Border.flat(Util.alpha(Commons.Color.popups.text, 0.25), 1)

            Behavior on width {
              NumberAnimation {
                duration: Style.duration(140)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
            }
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.colorSelected(modelData.value)
          }
        }
      }
    }

    // Divider
    Rectangle {
      width: Style.spacing.hairline
      height: Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(Commons.Color.popups.text, 0.18)
    }

    // --- Frame, Padding, Backdrop Preset & OCR ---
    Button {
      iconText: "󰋩"
      text: "F"
      selected: root.frameEnabled
      bordered: root.frameEnabled
      tooltipText: "Toggle Theme Frame & Shadow (F)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.toggleFrameRequested()
    }

    Button {
      iconText: "󰩨"
      text: root.frameEnabled ? (root.framePadding + "px") : "0px"
      tooltipText: "Cycle Padding 0 / 24 / 40 / 64 (P)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.cyclePaddingRequested()
    }

    Button {
      iconText: "󰏘"
      text: "G"
      visible: root.frameEnabled
      tooltipText: "Backdrop: " + root.presetName + " (G)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.cyclePresetRequested()
    }

    Button {
      iconText: "󰊄"
      text: "T"
      tooltipText: "Extract OCR Text to Clipboard (T)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      enabled: !root.busy
      opacity: enabled ? 1.0 : 0.45
      onClicked: root.ocrRequested()
    }

    // Divider
    Rectangle {
      width: Style.spacing.hairline
      height: Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(Commons.Color.popups.text, 0.18)
    }

    // --- Undo / Redo ---
    Button {
      iconText: "󰕌"
      tooltipText: "Undo (Ctrl+Z)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      enabled: root.canUndo
      opacity: enabled ? 1.0 : 0.35
      onClicked: root.undoRequested()
    }

    Button {
      iconText: "󰑎"
      tooltipText: "Redo (Ctrl+Shift+Z)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      enabled: root.canRedo
      opacity: enabled ? 1.0 : 0.35
      onClicked: root.redoRequested()
    }

    // Divider
    Rectangle {
      width: Style.spacing.hairline
      height: Style.space(20)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(Commons.Color.popups.text, 0.18)
    }

    // --- Save & Copy Actions ---
    Button {
      iconText: "󰆓"
      text: "Save"
      bordered: true
      tooltipText: "Save PNG to folder (Ctrl+S)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      enabled: !root.busy
      opacity: enabled ? 1.0 : 0.45
      onClicked: root.saveRequested()
    }

    Button {
      iconText: "󰆏"
      text: "Copy"
      selected: true
      bordered: true
      tooltipText: "Export & Copy to Clipboard (Enter)"
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      enabled: !root.busy
      opacity: enabled ? 1.0 : 0.45
      onClicked: root.exportCopyRequested()
    }
  }
}
