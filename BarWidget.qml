import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "standard-librarian.omasnap"

  // User-tunable settings from manifest.json barWidget.schema
  readonly property int defaultPadding: Number(setting("defaultPadding", 40))
  readonly property int cornerRadius: Number(setting("cornerRadius", 14))
  readonly property bool autoCopy: setting("autoCopy", true) !== false
  readonly property string saveDir: String(setting("saveDir", "~/Pictures/OmaSnap"))

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string recordScript: pluginDir + "/scripts/record.sh"
  readonly property string exportScript: pluginDir + "/scripts/export.sh"

  property bool popupOpen: false
  property bool isRecording: false
  property int recordingElapsed: 0
  property var recentItems: []
  property bool loadingRecent: false
  property string statusNotice: ""

  readonly property string formattedElapsed: {
    var total = Math.max(0, root.recordingElapsed)
    var mins = Math.floor(total / 60)
    var secs = total % 60
    var mm = mins < 10 ? ("0" + mins) : String(mins)
    var ss = secs < 10 ? ("0" + secs) : String(secs)
    return mm + ":" + ss
  }

  readonly property color fgColor: (bar && bar.barForeground) ? bar.barForeground : Commons.Color.foreground
  readonly property string fontFam: (bar && bar.fontFamily) ? bar.fontFamily : Style.font.family
  readonly property bool pulseAllowed: root.isRecording
    && !Style.reduceMotion
    && root.visible
    && !!root.bar
    && !root.bar.barHidden
    && !root.bar.sessionLocked

  function close() {
    root.popupOpen = false
  }

  function _overlayPayload(extra) {
    var payload = {
      defaultPadding: root.defaultPadding,
      cornerRadius: root.cornerRadius,
      autoCopy: root.autoCopy,
      saveDir: root.saveDir
    }
    if (extra) {
      for (var k in extra) payload[k] = extra[k]
    }
    return JSON.stringify(payload)
  }

  function summonOverlay(mode, filePath) {
    root.popupOpen = false
    if (!bar || !bar.shell) return
    var extra = { mode: mode || "region" }
    if (filePath) extra.path = String(filePath)
    if (typeof bar.shell.summon === "function") {
      bar.shell.summon("standard-librarian.omasnap", _overlayPayload(extra))
    } else if (typeof bar.shell.toggle === "function") {
      bar.shell.toggle("standard-librarian.omasnap", _overlayPayload(extra))
    }
  }

  function checkRecordingStatus() {
    if (recordStatusProc.running) return
    recordStatusProc.command = [root.recordScript, "status"]
    recordStatusProc.running = true
  }

  function refreshRecentCaptures() {
    if (recentProc.running) return
    root.loadingRecent = true
    recentProc.command = [root.exportScript, "--list-recent", root.saveDir, "--limit", "6"]
    recentProc.running = true
  }

  function toggleRecording(mode, format) {
    if (recordActionProc.running) return
    root.popupOpen = false
    if (root.isRecording) {
      recordActionProc.command = [root.recordScript, "stop"]
    } else {
      recordActionProc.command = [root.recordScript, "start", mode || "region", format || "mp4", root.saveDir]
    }
    recordActionProc.running = true
  }

  function copyRecentFile(filePath) {
    if (quickCopyProc.running || !filePath) return
    quickCopyProc.command = [root.exportScript, "--input", String(filePath), "--copy", "--notify"]
    quickCopyProc.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      root.statusNotice = ""
      root.checkRecordingStatus()
      root.refreshRecentCaptures()
    }
  }

  Component.onCompleted: {
    // One-shot check on load in case a recording was already running
    root.checkRecordingStatus()
  }

  // Adapts cleanly to both horizontal and vertical bars
  implicitWidth: vertical
    ? barSize
    : (root.isRecording ? Math.max(Style.bar.iconSlot, horizontalPill.implicitWidth + Style.space(10)) : Style.bar.iconSlot)
  implicitHeight: vertical
    ? (root.isRecording ? Math.max(Style.bar.iconSlot, verticalCol.implicitHeight + Style.space(8)) : Style.bar.iconSlot)
    : barSize

  // --- Horizontal Bar Layout ---
  BorderSurface {
    id: horizontalPill
    visible: !root.vertical
    anchors.centerIn: parent
    radius: Math.max(Style.cornerRadius, Style.space(6))
    color: root.isRecording
      ? Util.alpha(Commons.Color.urgent, 0.22)
      : (triggerArea.containsMouse || root.popupOpen ? Util.alpha(root.fgColor, 0.12) : "transparent")
    borderSpec: root.isRecording
      ? Border.flat(Commons.Color.urgent, 1)
      : Border.none()

    implicitWidth: hRow.implicitWidth + (root.isRecording ? Style.space(12) : Style.space(8))
    implicitHeight: Math.min(root.barSize - Style.space(4), hRow.implicitHeight + Style.space(6))

    Behavior on color {
      ColorAnimation { duration: Style.duration(140) }
    }

    Row {
      id: hRow
      anchors.centerIn: parent
      spacing: Style.spacing.xs

      // Pulsing red recording dot (active only while recording)
      Rectangle {
        id: hRecDot
        visible: root.isRecording
        width: Style.space(7)
        height: width
        radius: width / 2
        color: Commons.Color.urgent
        anchors.verticalCenter: parent.verticalCenter

        SequentialAnimation on opacity {
          running: root.pulseAllowed
          loops: Animation.Infinite
          onRunningChanged: if (!running) hRecDot.opacity = 1.0
          NumberAnimation {
            from: 1.0
            to: 0.25
            duration: Style.duration(650)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
          NumberAnimation {
            from: 0.25
            to: 1.0
            duration: Style.duration(650)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.isRecording
        text: "󰄀"
        color: root.popupOpen ? Commons.Color.accent : root.fgColor
        font.family: root.fontFam
        font.pixelSize: Style.bar.iconFont
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: root.isRecording
        text: root.formattedElapsed
        color: Commons.Color.urgent
        font.family: root.fontFam
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  // --- Vertical Bar Layout ---
  BorderSurface {
    id: verticalPill
    visible: root.vertical
    anchors.centerIn: parent
    radius: Math.max(Style.cornerRadius, Style.space(6))
    color: root.isRecording
      ? Util.alpha(Commons.Color.urgent, 0.22)
      : (triggerArea.containsMouse || root.popupOpen ? Util.alpha(root.fgColor, 0.12) : "transparent")
    borderSpec: root.isRecording
      ? Border.flat(Commons.Color.urgent, 1)
      : Border.none()

    width: Math.max(Style.space(22), root.barSize - Style.space(4))
    height: verticalCol.implicitHeight + Style.space(6)

    Column {
      id: verticalCol
      anchors.centerIn: parent
      spacing: Style.spacing.xxs

      Rectangle {
        id: vRecDot
        visible: root.isRecording
        width: Style.space(7)
        height: width
        radius: width / 2
        color: Commons.Color.urgent
        anchors.horizontalCenter: parent.horizontalCenter

        SequentialAnimation on opacity {
          running: root.pulseAllowed
          loops: Animation.Infinite
          onRunningChanged: if (!running) vRecDot.opacity = 1.0
          NumberAnimation {
            from: 1.0
            to: 0.25
            duration: Style.duration(650)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
          NumberAnimation {
            from: 0.25
            to: 1.0
            duration: Style.duration(650)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.isRecording
        text: "󰄀"
        color: root.popupOpen ? Commons.Color.accent : root.fgColor
        font.family: root.fontFam
        font.pixelSize: Style.bar.iconFont
        anchors.horizontalCenter: parent.horizontalCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: root.isRecording
        text: root.formattedElapsed
        color: Commons.Color.urgent
        font.family: root.fontFam
        font.pixelSize: Style.font.caption
        font.bold: true
        anchors.horizontalCenter: parent.horizontalCenter
      }
    }
  }

  // --- Mouse Interactions ---
  MouseArea {
    id: triggerArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) {
        root.summonOverlay("region", "")
      } else if (mouse.button === Qt.MiddleButton) {
        root.summonOverlay("ocr", "")
      } else {
        root.popupOpen = !root.popupOpen
      }
    }

    onEntered: {
      if (root.bar) {
        root.bar.showTooltip(
          root,
          root.isRecording
            ? ("OmaSnap Recording (" + root.formattedElapsed + ") — Click to manage")
            : "OmaSnap — Left: Menu · Right: Region · Middle: OCR"
        )
      }
    }

    onExited: {
      if (root.bar) root.bar.hideTooltip(root)
    }
  }

  // --- Recording Elapsed Timer (STRICTLY only runs while actively recording) ---
  Timer {
    id: recordingTimer
    interval: 1000
    repeat: true
    running: root.isRecording
    onTriggered: root.recordingElapsed += 1
  }

  // --- Quick Capture & Recent Captures Popup ---
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(panelContent.implicitHeight)

    Panel {
      id: panelContent
      width: parent.width
      isRecording: root.isRecording
      elapsedText: root.formattedElapsed
      recentItems: root.recentItems
      loadingRecent: root.loadingRecent
      statusNotice: root.statusNotice

      onCaptureRequested: function(mode) {
        root.summonOverlay(mode, "")
      }

      onRecordToggleRequested: function(mode, format) {
        root.toggleRecording(mode, format)
      }

      onRecentSelected: function(path) {
        root.summonOverlay("file", path)
      }

      onRecentCopyRequested: function(path) {
        root.copyRecentFile(path)
      }
    }
  }

  // --- On-Demand Subprocesses (zero idle polling) ---
  Process {
    id: recordStatusProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var res = JSON.parse(String(text || "").trim())
          if (res && res.ok) {
            root.isRecording = !!res.recording
            root.recordingElapsed = root.isRecording ? Math.max(0, Number(res.elapsed) || 0) : 0
          }
        } catch (e) {
          // Ignore malformed output
        }
      }
    }
  }

  Process {
    id: recordActionProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var res = JSON.parse(String(text || "").trim())
          if (res && res.ok) {
            root.isRecording = !!res.recording
            if (root.isRecording) {
              root.recordingElapsed = 0
            } else {
              root.recordingElapsed = 0
            }
          }
        } catch (e) {
          root.checkRecordingStatus()
        }
      }
    }
  }

  Process {
    id: recentProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.loadingRecent = false
        try {
          var res = JSON.parse(String(text || "").trim())
          if (res && res.ok && Array.isArray(res.items)) {
            root.recentItems = res.items
            return
          }
        } catch (e) {
          // Fall through to empty list
        }
        root.recentItems = []
      }
    }
  }

  Process {
    id: quickCopyProc
    running: false

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var res = JSON.parse(String(text || "").trim())
          if (res && res.ok) {
            root.statusNotice = "Copied recent capture to clipboard"
          } else {
            root.statusNotice = (res && res.error) ? String(res.error) : "Copy failed"
          }
        } catch (e) {
          root.statusNotice = "Copy failed"
        }
      }
    }
  }
}
