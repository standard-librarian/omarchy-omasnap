import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property bool isRecording: false
  property string elapsedText: "00:00"
  property string recordMode: "region"
  property string recordFormat: "mp4"
  property var recentItems: []
  property bool loadingRecent: false
  property string statusNotice: ""

  signal captureRequested(string mode)
  signal recordToggleRequested(string mode, string format)
  signal recentSelected(string path)
  signal recentCopyRequested(string path)

  implicitWidth: Style.space(312)
  implicitHeight: contentColumn.implicitHeight

  Column {
    id: contentColumn
    width: parent.width
    spacing: Style.spacing.md

    // --- Header ---
    Item {
      width: parent.width
      height: Math.max(titleRow.implicitHeight, badgeSurface.implicitHeight)

      Row {
        id: titleRow
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.sm

        Text {
          textFormat: Text.PlainText
          text: "󰄀"
          color: root.isRecording ? Commons.Color.urgent : Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.icon
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: "OmaSnap"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.title
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      BorderSurface {
        id: badgeSurface
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        color: root.isRecording
          ? Util.alpha(Commons.Color.urgent, 0.20)
          : Util.alpha(Commons.Color.accent, 0.14)
        borderSpec: Border.flat(root.isRecording ? Commons.Color.urgent : Util.alpha(Commons.Color.accent, 0.45), 1)
        radius: Math.max(Style.cornerRadius, Style.space(6))
        padding: Style.spacing.xs

        implicitWidth: badgeText.implicitWidth + Style.space(12)
        implicitHeight: badgeText.implicitHeight + Style.space(6)

        Text {
          id: badgeText
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.isRecording ? ("REC " + root.elapsedText) : "Studio"
          color: root.isRecording ? Commons.Color.urgent : Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    // --- Quick Capture Tiles (2x2) ---
    Grid {
      id: captureGrid
      width: parent.width
      columns: 2
      spacing: Style.spacing.sm

      readonly property real tileWidth: Math.floor((width - spacing) / 2)

      Button {
        width: captureGrid.tileWidth
        iconText: "󰒉"
        text: "Region"
        bordered: true
        leftAlign: true
        foreground: Commons.Color.popups.text
        accent: Commons.Color.accent
        tooltipText: "Select region and open annotation studio"
        onClicked: root.captureRequested("region")
      }

      Button {
        width: captureGrid.tileWidth
        iconText: "󰖯"
        text: "Active Window"
        bordered: true
        leftAlign: true
        foreground: Commons.Color.popups.text
        accent: Commons.Color.accent
        tooltipText: "Capture focused Hyprland window"
        onClicked: root.captureRequested("window")
      }

      Button {
        width: captureGrid.tileWidth
        iconText: "󰹑"
        text: "Full Screen"
        bordered: true
        leftAlign: true
        foreground: Commons.Color.popups.text
        accent: Commons.Color.accent
        tooltipText: "Capture focused monitor"
        onClicked: root.captureRequested("screen")
      }

      Button {
        width: captureGrid.tileWidth
        iconText: "󰊄"
        text: "OCR Text"
        bordered: true
        leftAlign: true
        foreground: Commons.Color.popups.text
        accent: Commons.Color.accent
        tooltipText: "Extract text from region to clipboard"
        onClicked: root.captureRequested("ocr")
      }
    }

    // --- Screen / Clip Recorder Control ---
    BorderSurface {
      id: recorderBox
      width: parent.width
      color: Util.alpha(Commons.Color.popups.text, 0.04)
      borderSpec: Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
      radius: Math.max(Style.cornerRadius, Style.space(6))
      padding: Style.spacing.sm

      implicitHeight: recorderCol.implicitHeight + contentTopInset + contentBottomInset

      Column {
        id: recorderCol
        anchors.fill: parent
        anchors.topMargin: recorderBox.contentTopInset
        anchors.rightMargin: recorderBox.contentRightInset
        anchors.bottomMargin: recorderBox.contentBottomInset
        anchors.leftMargin: recorderBox.contentLeftInset
        spacing: Style.spacing.sm

        Row {
          visible: !root.isRecording
          width: parent.width
          spacing: Style.spacing.xs

          Button {
            width: Math.floor((parent.width - parent.spacing * 3) / 4)
            text: "Region"
            fontSize: Style.font.bodySmall
            selected: root.recordMode === "region"
            bordered: selected
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.recordMode = "region"
          }

          Button {
            width: Math.floor((parent.width - parent.spacing * 3) / 4)
            text: "Screen"
            fontSize: Style.font.bodySmall
            selected: root.recordMode === "screen"
            bordered: selected
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.recordMode = "screen"
          }

          Button {
            width: Math.floor((parent.width - parent.spacing * 3) / 4)
            text: "MP4"
            fontSize: Style.font.bodySmall
            selected: root.recordFormat === "mp4"
            bordered: selected
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.recordFormat = "mp4"
          }

          Button {
            width: Math.floor((parent.width - parent.spacing * 3) / 4)
            text: "GIF"
            fontSize: Style.font.bodySmall
            selected: root.recordFormat === "gif"
            bordered: selected
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.recordFormat = "gif"
          }
        }

        Button {
          width: parent.width
          iconText: root.isRecording ? "󰓛" : "󰑋"
          text: root.isRecording
            ? ("Stop Recording (" + root.elapsedText + ")")
            : ("Record " + (root.recordMode === "region" ? "Region" : "Screen") + " · " + root.recordFormat.toUpperCase())
          selected: root.isRecording
          bordered: true
          foreground: root.isRecording ? Commons.Color.urgent : Commons.Color.popups.text
          accent: root.isRecording ? Commons.Color.urgent : Commons.Color.accent
          onClicked: root.recordToggleRequested(root.recordMode, root.recordFormat)
        }
      }
    }

    // --- Hairline Divider ---
    Rectangle {
      width: parent.width
      height: Style.spacing.hairline
      color: Util.alpha(Commons.Color.popups.text, 0.14)
    }

    // --- Recent Captures Strip ---
    Column {
      width: parent.width
      spacing: Style.spacing.sm

      Item {
        width: parent.width
        height: recentTitle.implicitHeight

        Text {
          id: recentTitle
          textFormat: Text.PlainText
          anchors.left: parent.left
          text: "Recent Captures"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Text {
          textFormat: Text.PlainText
          anchors.right: parent.right
          text: root.recentItems.length > 0 ? "Click: Edit · Right-click: Copy" : ""
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        visible: root.recentItems.length === 0
        textFormat: Text.PlainText
        text: root.loadingRecent ? "Loading recent captures..." : "No saved captures yet."
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Grid {
        id: thumbGrid
        visible: root.recentItems.length > 0
        width: parent.width
        columns: 3
        spacing: Style.spacing.sm

        readonly property real thumbW: Math.floor((width - spacing * 2) / 3)
        readonly property real thumbH: Style.space(58)

        Repeater {
          model: root.recentItems

          BorderSurface {
            id: thumbCard
            width: thumbGrid.thumbW
            height: thumbGrid.thumbH
            radius: Math.max(Style.cornerRadius, Style.space(4))
            color: Util.alpha(Commons.Color.popups.text, 0.06)
            borderSpec: thumbMouse.containsMouse
              ? Border.flat(Commons.Color.accent, Math.max(1, Style.space(2)))
              : Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
            clip: true

            Image {
              anchors.fill: parent
              anchors.margins: Style.spacing.hairline
              source: Util.fileUrl(modelData.path)
              asynchronous: true
              cache: false
              fillMode: Image.PreserveAspectCrop
              sourceSize.width: 180
              sourceSize.height: 120
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: Style.space(16)
              color: Util.alpha(Commons.Color.background, 0.78)
              visible: thumbMouse.containsMouse

              Text {
                textFormat: Text.PlainText
                anchors.fill: parent
                anchors.leftMargin: Style.spacing.xs
                anchors.rightMargin: Style.spacing.xs
                verticalAlignment: Text.AlignVCenter
                text: modelData.name || ""
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideMiddle
              }
            }

            MouseArea {
              id: thumbMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton | Qt.RightButton

              onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                  root.recentCopyRequested(modelData.path)
                } else {
                  root.recentSelected(modelData.path)
                }
              }
            }
          }
        }
      }
    }

    // --- Status Notice / Shortcut Footer ---
    Text {
      textFormat: Text.PlainText
      width: parent.width
      text: root.statusNotice !== "" ? root.statusNotice : "Left: Menu · Right: Region · Middle: OCR"
      color: root.statusNotice !== "" ? Commons.Color.accent : Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }
}
