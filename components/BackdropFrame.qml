import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property url imageSource: ""
  property bool frameEnabled: true
  property int framePadding: 40
  property int imageCornerRadius: 14
  property int presetIndex: 0

  // Maximum bounding box inside the studio stage
  property real maxStageWidth: 960
  property real maxStageHeight: 620

  readonly property alias screenshotImage: img
  readonly property bool imageReady: img.status === Image.Ready && img.sourceSize.width > 0 && img.sourceSize.height > 0
  readonly property int effectivePadding: frameEnabled ? Math.max(0, framePadding) : 0
  readonly property int effectiveRadius: frameEnabled ? Math.max(0, imageCornerRadius) : 0

  // Compute aspect-preserving display dimensions so grabToImage() captures
  // only the exact framed composition with zero dead margins.
  readonly property real _availImgW: Math.max(120, maxStageWidth - effectivePadding * 2)
  readonly property real _availImgH: Math.max(90, maxStageHeight - effectivePadding * 2)
  readonly property real _naturalW: imageReady ? img.sourceSize.width : 640
  readonly property real _naturalH: imageReady ? img.sourceSize.height : 400
  readonly property real _fitScale: Math.min(1.0, _availImgW / Math.max(1, _naturalW), _availImgH / Math.max(1, _naturalH))

  readonly property real displayImageWidth: Math.max(120, Math.round(_naturalW * _fitScale))
  readonly property real displayImageHeight: Math.max(90, Math.round(_naturalH * _fitScale))

  // Backdrop theme presets derived live from Omarchy's active palette
  readonly property var presetNames: ["Accent Glow", "Deep Slate", "Warm Amber", "Crimson Dusk"]
  readonly property string activePresetName: presetNames[Math.abs(presetIndex) % presetNames.length]

  readonly property color gradientTop: {
    var idx = Math.abs(presetIndex) % 4
    if (idx === 1) return Util.mix(Commons.Color.background, Commons.Color.accent, 0.34)
    if (idx === 2) return Util.mix(Commons.Color.warning, Commons.Color.background, 0.25)
    if (idx === 3) return Util.mix(Commons.Color.urgent, Commons.Color.background, 0.22)
    return Util.mix(Commons.Color.accent, Commons.Color.background, 0.14)
  }

  readonly property color gradientMid: {
    var idx = Math.abs(presetIndex) % 4
    if (idx === 1) return Util.mix(Commons.Color.background, Commons.Color.foreground, 0.10)
    if (idx === 2) return Util.mix(Commons.Color.accent, Commons.Color.background, 0.52)
    if (idx === 3) return Util.mix(Commons.Color.urgent, Commons.Color.background, 0.62)
    return Util.mix(Commons.Color.accent, Commons.Color.background, 0.56)
  }

  readonly property color gradientBottom: {
    var idx = Math.abs(presetIndex) % 4
    if (idx === 1) return Commons.Color.background
    if (idx === 2) return Util.mix(Commons.Color.background, Commons.Color.warning, 0.14)
    if (idx === 3) return Util.mix(Commons.Color.background, Commons.Color.urgent, 0.12)
    return Commons.Color.background
  }

  default property alias overlayContent: overlayLayer.data

  width: displayImageWidth + effectivePadding * 2
  height: displayImageHeight + effectivePadding * 2

  Behavior on width {
    NumberAnimation {
      duration: Style.duration(180)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }
  Behavior on height {
    NumberAnimation {
      duration: Style.duration(180)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  // Theme-matched gradient backdrop surface
  Rectangle {
    id: backdrop
    anchors.fill: parent
    visible: root.frameEnabled
    radius: root.frameEnabled ? Math.max(Style.cornerRadius, Style.space(12)) : 0
    clip: true

    gradient: Gradient {
      orientation: Gradient.Vertical
      GradientStop { position: 0.0; color: root.gradientTop }
      GradientStop { position: 0.52; color: root.gradientMid }
      GradientStop { position: 1.0; color: root.gradientBottom }
    }

    // Subtle radial-feel ambient sheen along top-left corner
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: Util.alpha(Commons.Color.foreground, 0.10) }
        GradientStop { position: 0.45; color: "transparent" }
        GradientStop { position: 1.0; color: Util.alpha(Commons.Color.background, 0.24) }
      }
    }

    // Subtle outer hairline border on framed export
    BorderSurface {
      anchors.fill: parent
      color: "transparent"
      radius: parent.radius
      borderSpec: Border.flat(Util.alpha(Commons.Color.foreground, 0.18), 1)
    }
  }

  // Layered soft drop shadow behind the screenshot card (pure QtQuick, zero shader risk)
  Item {
    id: shadowStack
    visible: root.frameEnabled && root.effectivePadding > 0
    anchors.centerIn: screenshotFrame
    width: screenshotFrame.width
    height: screenshotFrame.height

    Rectangle {
      x: -Style.space(4)
      y: Style.space(14)
      width: parent.width + Style.space(8)
      height: parent.height + Style.space(6)
      radius: root.effectiveRadius + Style.space(6)
      color: Qt.rgba(0, 0, 0, 0.16)
    }

    Rectangle {
      x: -Style.space(2)
      y: Style.space(8)
      width: parent.width + Style.space(4)
      height: parent.height + Style.space(2)
      radius: root.effectiveRadius + Style.space(3)
      color: Qt.rgba(0, 0, 0, 0.22)
    }

    Rectangle {
      x: 0
      y: Style.space(3)
      width: parent.width
      height: parent.height
      radius: root.effectiveRadius + Style.space(1)
      color: Qt.rgba(0, 0, 0, 0.26)
    }
  }

  // Rounded screenshot chrome + pixel-aligned annotation overlay container
  Rectangle {
    id: screenshotFrame
    anchors.centerIn: parent
    width: root.displayImageWidth
    height: root.displayImageHeight
    radius: root.effectiveRadius
    color: Commons.Color.background
    clip: true

    Behavior on radius {
      NumberAnimation {
        duration: Style.duration(160)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Image {
      id: img
      anchors.fill: parent
      source: root.imageSource
      asynchronous: false
      cache: false
      smooth: true
      mipmap: true
      fillMode: Image.PreserveAspectFit
    }

    // Annotation canvas mounts directly inside the exact image bounds
    Item {
      id: overlayLayer
      anchors.fill: parent
    }

    // Crisp rim highlight over the rounded screenshot card
    BorderSurface {
      anchors.fill: parent
      visible: root.frameEnabled
      color: "transparent"
      radius: screenshotFrame.radius
      borderSpec: Border.flat(Util.alpha(Commons.Color.foreground, 0.22), 1)
    }
  }
}
