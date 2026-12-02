import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "components" as Components

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property bool opened: false

  readonly property string pluginId: (manifest && manifest.id) ? String(manifest.id) : "standard-librarian.omasnap"
  readonly property string pluginDir: (manifest && manifest.__sourceDir)
    ? String(manifest.__sourceDir).replace(/\/$/, "")
    : Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

  readonly property string captureScript: pluginDir + "/scripts/capture.sh"
  readonly property string ocrScript: pluginDir + "/scripts/ocr.sh"
  readonly property string exportScript: pluginDir + "/scripts/export.sh"

  // User settings (populated from manifest defaults, overridable via open() payload)
  property int defaultPadding: 40
  property int cornerRadius: 14
  property bool autoCopy: true
  property string saveDir: "~/Pictures/OmaSnap"

  // Active studio state
  property string capturePath: ""
  property url imageSource: ""
  property int imageVersion: 0
  property string activeTool: "arrow"
  property color strokeColor: Commons.Color.accent
  property bool frameEnabled: true
  property int framePadding: 40
  property int presetIndex: 0
  property bool busy: false
  property string pendingExportTemp: ""
  property bool pendingCloseAfterExport: false

  // Toast feedback state
  property string toastMessage: ""
  property bool toastIsError: false
  property bool toastVisible: false

  readonly property var paddingSteps: [0, 24, 40, 64]

  Component.onCompleted: {
    var defaults = (manifest && manifest.barWidget && manifest.barWidget.defaults)
      ? manifest.barWidget.defaults : null
    if (defaults) {
      if (defaults.defaultPadding !== undefined) {
        root.defaultPadding = Number(defaults.defaultPadding)
        root.framePadding = root.defaultPadding
      }
      if (defaults.cornerRadius !== undefined) root.cornerRadius = Number(defaults.cornerRadius)
      if (defaults.autoCopy !== undefined) root.autoCopy = Boolean(defaults.autoCopy)
      if (defaults.saveDir) root.saveDir = String(defaults.saveDir)
    }
  }

  function _applyPayloadSettings(payload) {
    if (!payload || typeof payload !== "object") return
    if (payload.defaultPadding !== undefined && isFinite(Number(payload.defaultPadding))) {
      root.defaultPadding = Number(payload.defaultPadding)
      root.framePadding = root.defaultPadding
    }
    if (payload.cornerRadius !== undefined && isFinite(Number(payload.cornerRadius))) {
      root.cornerRadius = Number(payload.cornerRadius)
    }
    if (payload.autoCopy !== undefined) {
      root.autoCopy = Boolean(payload.autoCopy)
    }
    if (payload.saveDir && String(payload.saveDir).trim() !== "") {
      root.saveDir = String(payload.saveDir)
    }
  }

  function showToast(message, isError) {
    root.toastMessage = String(message || "")
    root.toastIsError = !!isError
    root.toastVisible = root.toastMessage.length > 0
    if (root.toastVisible) {
      toastTimer.restart()
    }
  }

  function loadImageFile(filePath) {
    var cleanPath = String(filePath || "").trim()
    if (!cleanPath) return
    root.capturePath = cleanPath
    root.imageVersion += 1
    // Cache-busting query is safe because Image uses local file URL; use fresh URL
    root.imageSource = Util.fileUrl(cleanPath)
    annotationCanvas.clear()
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function triggerCapture(mode) {
    var m = String(mode || "region")
    if (captureProc.running) return
    // Close overlay briefly so slurp/grim never captures the studio itself
    root.opened = false
    root.busy = true
    captureProc.command = [root.captureScript, m]
    captureProc.running = true
  }

  function triggerOcr(targetPath) {
    if (ocrProc.running) return
    root.busy = true
    var pathArg = String(targetPath || "").trim()
    if (pathArg) {
      ocrProc.command = [root.ocrScript, pathArg]
    } else {
      root.opened = false
      ocrProc.command = [root.ocrScript]
    }
    ocrProc.running = true
  }

  function cyclePadding() {
    if (!root.frameEnabled) {
      root.frameEnabled = true
      root.framePadding = root.paddingSteps[1]
      showToast("Frame enabled · " + root.framePadding + "px padding", false)
      return
    }
    var idx = root.paddingSteps.indexOf(root.framePadding)
    var nextIdx = (idx < 0) ? 0 : ((idx + 1) % root.paddingSteps.length)
    root.framePadding = root.paddingSteps[nextIdx]
    showToast("Padding: " + root.framePadding + "px", false)
  }

  function cyclePreset() {
    root.presetIndex = (root.presetIndex + 1) % 4
    showToast("Backdrop: " + stageFrame.activePresetName, false)
  }

  function exportComposition(doCopy, doSave, closeAfter) {
    if (root.busy || !stageFrame.imageReady) return
    root.busy = true
    root.pendingCloseAfterExport = !!closeAfter

    stageFrame.grabToImage(function(result) {
      if (!result) {
        root.busy = false
        root.showToast("Failed to render composition", true)
        return
      }
      var tempOut = root.runtimeDir + "/omasnap-export-" + Date.now() + ".png"
      if (!result.saveToFile(tempOut)) {
        root.busy = false
        root.showToast("Failed to write temporary export PNG", true)
        return
      }
      root.pendingExportTemp = tempOut

      var args = [root.exportScript, "--input", tempOut, "--save-dir", root.saveDir, "--notify"]
      if (doCopy) args.push("--copy")
      if (doSave) args.push("--save")

      exportProc.command = args
      exportProc.running = true
    })
  }

  function open(payloadJson) {
    var payload = ({})
    try {
      payload = JSON.parse(payloadJson || "{}")
    } catch (e) {
      payload = ({})
    }

    root._applyPayloadSettings(payload)

    var mode = payload.mode ? String(payload.mode) : ""
    var path = payload.path ? String(payload.path) : ""

    if (mode === "ocr") {
      root.triggerOcr(path)
      return
    }

    if (path !== "" && (mode === "" || mode === "file")) {
      root.loadImageFile(path)
      return
    }

    if (mode === "region" || mode === "window" || mode === "screen") {
      root.triggerCapture(mode)
      return
    }

    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    toastTimer.stop()
    root.toastVisible = false
    root.opened = false
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide(root.pluginId)
    }
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // --- Shell IPC endpoint ---
  ShellIpc {
    target: "standard-librarian.omasnap"

    function open(payloadJson: string): string {
      root.open(payloadJson)
      return "ok"
    }

    function close(): string {
      root.dismiss()
      return "ok"
    }

    function toggle(): string {
      root.toggle()
      return "ok"
    }

    function capture(mode: string): string {
      root.open(JSON.stringify({ mode: mode || "region" }))
      return "ok"
    }

    function ocr(): string {
      root.open(JSON.stringify({ mode: "ocr" }))
      return "ok"
    }

    function state(): string {
      return root.opened ? "open" : "closed"
    }
  }

  // --- Subprocess runners (zero idle CPU — only invoked on user action) ---
  Process {
    id: captureProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.busy = false
        var res = null
        try {
          res = JSON.parse(String(text || "").trim())
        } catch (e) {
          res = null
        }

        if (res && res.ok && res.path) {
          root.loadImageFile(res.path)
          return
        }

        if (res && res.cancelled) {
          root.dismiss()
          return
        }

        var msg = (res && res.error) ? String(res.error) : "Capture failed"
        root.opened = true
        root.showToast(msg, true)
        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
      }
    }

    onExited: function(exitCode) {
      if (exitCode !== 0 && root.busy) {
        root.busy = false
      }
    }
  }

  Process {
    id: ocrProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.busy = false
        var res = null
        try {
          res = JSON.parse(String(text || "").trim())
        } catch (e) {
          res = null
        }

        if (res && res.ok) {
          if (res.empty || Number(res.chars) === 0) {
            if (root.opened) root.showToast("OCR found no text in capture", false)
            else root.dismiss()
          } else {
            if (root.opened) root.showToast("OCR copied " + res.chars + " chars", false)
            else root.dismiss()
          }
          return
        }

        if (res && res.cancelled) {
          if (!root.opened) root.dismiss()
          return
        }

        var err = (res && res.error) ? String(res.error) : "OCR failed"
        if (root.opened) root.showToast(err, true)
        else root.dismiss()
      }
    }

    onExited: function(exitCode) {
      if (exitCode !== 0 && root.busy) {
        root.busy = false
      }
    }
  }

  Process {
    id: exportProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.busy = false
        var tempFile = root.pendingExportTemp
        root.pendingExportTemp = ""
        if (tempFile) {
          Quickshell.execDetached(["rm", "-f", "--", tempFile])
        }

        var res = null
        try {
          res = JSON.parse(String(text || "").trim())
        } catch (e) {
          res = null
        }

        if (res && res.ok) {
          var label = ""
          if (res.saved && res.copied) {
            label = "Copied & saved to " + (res.displayPath || res.path)
          } else if (res.saved) {
            label = "Saved to " + (res.displayPath || res.path)
          } else {
            label = "Copied to clipboard"
          }
          root.showToast(label, false)

          if (root.pendingCloseAfterExport) {
            root.pendingCloseAfterExport = false
            closeAfterExportTimer.restart()
          }
          return
        }

        root.pendingCloseAfterExport = false
        root.showToast((res && res.error) ? String(res.error) : "Export failed", true)
      }
    }

    onExited: function(exitCode) {
      if (exitCode !== 0 && root.busy) {
        root.busy = false
      }
    }
  }

  Timer {
    id: toastTimer
    interval: 2600
    repeat: false
    onTriggered: root.toastVisible = false
  }

  Timer {
    id: closeAfterExportTimer
    interval: 480
    repeat: false
    onTriggered: root.dismiss()
  }

  // --- Fullscreen Annotation & Beautifier Studio Overlay ---
  OverlayWindow {
    id: window
    shown: root.opened
    WlrLayershell.namespace: "omasnap-studio"

    // Scrim backdrop
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    // Clicking outside stage/toolbars closes the studio cleanly
    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    // Keyboard-first shortcut controller
    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0

        if (event.key === Qt.Key_Escape) {
          root.dismiss()
          event.accepted = true
          return
        }

        if (ctrl && event.key === Qt.Key_Z) {
          if (shift) annotationCanvas.redo()
          else annotationCanvas.undo()
          event.accepted = true
          return
        }

        if (ctrl && event.key === Qt.Key_Y) {
          annotationCanvas.redo()
          event.accepted = true
          return
        }

        if (ctrl && event.key === Qt.Key_S) {
          root.exportComposition(root.autoCopy, true, false)
          event.accepted = true
          return
        }

        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (stageFrame.imageReady) {
            root.exportComposition(true, false, true)
            event.accepted = true
          }
          return
        }

        if (ctrl) return

        switch (event.key) {
          case Qt.Key_A:
            root.activeTool = "arrow"
            event.accepted = true
            break
          case Qt.Key_R:
            root.activeTool = "rect"
            event.accepted = true
            break
          case Qt.Key_B:
            root.activeTool = "blur"
            event.accepted = true
            break
          case Qt.Key_N:
            root.activeTool = "callout"
            event.accepted = true
            break
          case Qt.Key_F:
            root.frameEnabled = !root.frameEnabled
            root.showToast(root.frameEnabled ? "Theme frame enabled" : "Raw frameless capture", false)
            event.accepted = true
            break
          case Qt.Key_P:
            root.cyclePadding()
            event.accepted = true
            break
          case Qt.Key_G:
            if (root.frameEnabled) root.cyclePreset()
            event.accepted = true
            break
          case Qt.Key_T:
            if (root.capturePath !== "") root.triggerOcr(root.capturePath)
            else root.triggerOcr("")
            event.accepted = true
            break
        }
      }
    }

    // --- Top Studio Header HUD ---
    BorderSurface {
      id: topBar
      anchors.top: parent.top
      anchors.topMargin: Style.gapsOut + Style.space(8)
      anchors.horizontalCenter: parent.horizontalCenter
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Math.max(Style.cornerRadius, Style.space(8))
      padding: Style.spacing.md

      width: Math.min(parent.width - Style.space(48), headerRow.implicitWidth + contentLeftInset + contentRightInset)
      height: headerRow.implicitHeight + contentTopInset + contentBottomInset

      MouseArea { anchors.fill: parent; onClicked: {} }

      Row {
        id: headerRow
        anchors.centerIn: parent
        spacing: Style.spacing.lg

        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.sm

          Text {
            textFormat: Text.PlainText
            text: "󰄀"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.icon
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            textFormat: Text.PlainText
            text: "OmaSnap Studio"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: stageFrame.imageReady
          text: stageFrame.screenshotImage.sourceSize.width + "×" + stageFrame.screenshotImage.sourceSize.height
            + (annotationCanvas.count > 0 ? "  ·  " + annotationCanvas.count + (annotationCanvas.count === 1 ? " mark" : " marks") : "")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }

        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xs

          Button {
            iconText: "󰒉"
            text: "Region"
            tooltipText: "Capture a new region"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.triggerCapture("region")
          }

          Button {
            iconText: "󰖯"
            text: "Window"
            tooltipText: "Capture active window"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.triggerCapture("window")
          }

          Button {
            iconText: "󰅖"
            tooltipText: "Close Studio (Esc)"
            foreground: Commons.Color.popups.text
            accent: Commons.Color.urgent
            onClicked: root.dismiss()
          }
        }
      }
    }

    // --- Center Interactive Stage ---
    Item {
      id: stageHost
      anchors.top: topBar.bottom
      anchors.bottom: toolRail.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Style.space(20)

      // Empty-state quick launcher when opened via toggle() without an active image
      BorderSurface {
        id: emptyCard
        visible: !stageFrame.imageReady
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(32), Style.space(420))
        height: emptyCol.implicitHeight + contentTopInset + contentBottomInset
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
        radius: Math.max(Style.cornerRadius, Style.space(10))
        padding: Style.spacing.panelPadding

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
          id: emptyCol
          anchors.fill: parent
          anchors.topMargin: emptyCard.contentTopInset
          anchors.rightMargin: emptyCard.contentRightInset
          anchors.bottomMargin: emptyCard.contentBottomInset
          anchors.leftMargin: emptyCard.contentLeftInset
          spacing: Style.spacing.lg

          Column {
            width: parent.width
            spacing: Style.spacing.xs

            Text {
              textFormat: Text.PlainText
              text: "󰄀  Capture & Annotate"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              text: "Pick a capture target to launch the OmaSnap studio."
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              width: parent.width
              wrapMode: Text.WordWrap
            }
          }

          Grid {
            width: parent.width
            columns: 2
            spacing: Style.spacing.md

            Button {
              width: (parent.width - parent.spacing) / 2
              iconText: "󰒉"
              text: "Region"
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.triggerCapture("region")
            }

            Button {
              width: (parent.width - parent.spacing) / 2
              iconText: "󰖯"
              text: "Active Window"
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.triggerCapture("window")
            }

            Button {
              width: (parent.width - parent.spacing) / 2
              iconText: "󰹑"
              text: "Full Screen"
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.triggerCapture("screen")
            }

            Button {
              width: (parent.width - parent.spacing) / 2
              iconText: "󰊄"
              text: "OCR Text"
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.triggerOcr("")
            }
          }
        }
      }

      // Active screenshot + theme backdrop + annotation canvas
      Item {
        id: framedWrapper
        visible: stageFrame.imageReady
        anchors.centerIn: parent
        width: stageFrame.width
        height: stageFrame.height

        // Swallow clicks inside the stage so outside-click scrim doesn't close studio
        MouseArea {
          anchors.fill: parent
          onClicked: {}
        }

        Components.BackdropFrame {
          id: stageFrame
          anchors.centerIn: parent
          imageSource: root.imageSource
          frameEnabled: root.frameEnabled
          framePadding: root.framePadding
          imageCornerRadius: root.cornerRadius
          presetIndex: root.presetIndex
          maxStageWidth: Math.max(240, stageHost.width - Style.space(24))
          maxStageHeight: Math.max(180, stageHost.height - Style.space(16))

          Components.AnnotationCanvas {
            id: annotationCanvas
            anchors.fill: parent
            activeTool: root.activeTool
            strokeColor: root.strokeColor
          }
        }
      }
    }

    // --- Live Status Toast ---
    BorderSurface {
      id: toastCard
      anchors.bottom: toolRail.top
      anchors.bottomMargin: Style.space(14)
      anchors.horizontalCenter: parent.horizontalCenter
      visible: opacity > 0.01
      opacity: root.toastVisible ? 1.0 : 0.0
      color: Commons.Color.popups.background
      borderSpec: Border.flat(root.toastIsError ? Commons.Color.urgent : Commons.Color.accent, Math.max(1, Style.space(2)))
      radius: Math.max(Style.cornerRadius, Style.space(8))
      padding: Style.spacing.md

      width: toastRow.implicitWidth + contentLeftInset + contentRightInset + Style.space(8)
      height: toastRow.implicitHeight + contentTopInset + contentBottomInset

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(180)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Row {
        id: toastRow
        anchors.centerIn: parent
        spacing: Style.spacing.sm

        Text {
          textFormat: Text.PlainText
          text: root.toastIsError ? "󰀨" : "󰄬"
          color: root.toastIsError ? Commons.Color.urgent : Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.icon
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: root.toastMessage
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    // --- Floating Bottom Tool Rail ---
    Components.ToolRail {
      id: toolRail
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.gapsOut + Style.space(12)
      anchors.horizontalCenter: parent.horizontalCenter

      visible: stageFrame.imageReady
      activeTool: root.activeTool
      strokeColor: root.strokeColor
      frameEnabled: root.frameEnabled
      framePadding: root.framePadding
      presetName: stageFrame.activePresetName
      canUndo: annotationCanvas.canUndo
      canRedo: annotationCanvas.canRedo
      busy: root.busy

      MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: {}
      }

      onToolSelected: function(tool) {
        root.activeTool = tool
        keyCatcher.forceActiveFocus()
      }
      onColorSelected: function(swatchColor) {
        root.strokeColor = swatchColor
        keyCatcher.forceActiveFocus()
      }
      onToggleFrameRequested: {
        root.frameEnabled = !root.frameEnabled
        root.showToast(root.frameEnabled ? "Theme frame enabled" : "Raw frameless capture", false)
        keyCatcher.forceActiveFocus()
      }
      onCyclePaddingRequested: {
        root.cyclePadding()
        keyCatcher.forceActiveFocus()
      }
      onCyclePresetRequested: {
        root.cyclePreset()
        keyCatcher.forceActiveFocus()
      }
      onOcrRequested: {
        root.triggerOcr(root.capturePath)
        keyCatcher.forceActiveFocus()
      }
      onUndoRequested: {
        annotationCanvas.undo()
        keyCatcher.forceActiveFocus()
      }
      onRedoRequested: {
        annotationCanvas.redo()
        keyCatcher.forceActiveFocus()
      }
      onSaveRequested: {
        root.exportComposition(root.autoCopy, true, false)
        keyCatcher.forceActiveFocus()
      }
      onExportCopyRequested: {
        root.exportComposition(true, false, true)
      }
      onCloseRequested: root.dismiss()
    }
  }
}
