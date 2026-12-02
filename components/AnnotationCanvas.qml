import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  // Active annotation tool: "arrow" | "rect" | "blur" | "callout"
  property string activeTool: "arrow"
  property color strokeColor: Commons.Color.accent
  property real strokeWidth: 3.5

  // Each annotation stores normalized 0..1 coordinates so resizing or toggling
  // backdrop padding preserves exact alignment over the screenshot.
  property var annotations: []
  property var redoStack: []
  property int nextCalloutNumber: 1

  // Live in-progress drag preview
  property var draftAnnotation: null
  property bool isDrawing: false

  readonly property bool canUndo: annotations.length > 0
  readonly property bool canRedo: redoStack.length > 0
  readonly property int count: annotations.length

  signal annotationChanged()

  function _recomputeCalloutCounter(list) {
    var maxNum = 0
    for (var i = 0; i < list.length; i++) {
      if (list[i].type === "callout" && Number(list[i].number) > maxNum) {
        maxNum = Number(list[i].number)
      }
    }
    root.nextCalloutNumber = maxNum + 1
  }

  function pushAnnotation(item) {
    var next = root.annotations.slice()
    next.push(item)
    root.annotations = next
    root.redoStack = []
    root._recomputeCalloutCounter(next)
    canvas.requestPaint()
    root.annotationChanged()
  }

  function undo() {
    if (root.annotations.length === 0) return false
    var next = root.annotations.slice()
    var popped = next.pop()
    var nextRedo = root.redoStack.slice()
    nextRedo.push(popped)
    root.annotations = next
    root.redoStack = nextRedo
    root._recomputeCalloutCounter(next)
    canvas.requestPaint()
    root.annotationChanged()
    return true
  }

  function redo() {
    if (root.redoStack.length === 0) return false
    var nextRedo = root.redoStack.slice()
    var restored = nextRedo.pop()
    var next = root.annotations.slice()
    next.push(restored)
    root.annotations = next
    root.redoStack = nextRedo
    root._recomputeCalloutCounter(next)
    canvas.requestPaint()
    root.annotationChanged()
    return true
  }

  function clear() {
    root.annotations = []
    root.redoStack = []
    root.draftAnnotation = null
    root.isDrawing = false
    root.nextCalloutNumber = 1
    canvas.requestPaint()
    root.annotationChanged()
  }

  function requestRepaint() {
    canvas.requestPaint()
  }

  function _clamp01(v) {
    return Math.max(0, Math.min(1, v))
  }

  function _toCss(c, alphaOverride) {
    var col = typeof c === "string" ? Qt.color(c) : c
    if (!col || col.r === undefined) col = Commons.Color.accent
    var r = Math.round(col.r * 255)
    var g = Math.round(col.g * 255)
    var b = Math.round(col.b * 255)
    var a = alphaOverride !== undefined ? alphaOverride : (col.a !== undefined ? col.a : 1)
    return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")"
  }

  function _roundedRectPath(ctx, x, y, w, h, r) {
    var radius = Math.max(0, Math.min(r, Math.min(w, h) / 2))
    ctx.beginPath()
    ctx.moveTo(x + radius, y)
    ctx.lineTo(x + w - radius, y)
    ctx.quadraticCurveTo(x + w, y, x + w, y + radius)
    ctx.lineTo(x + w, y + h - radius)
    ctx.quadraticCurveTo(x + w, y + h, x + w - radius, y + h)
    ctx.lineTo(x + radius, y + h)
    ctx.quadraticCurveTo(x, y + h, x, y + h - radius)
    ctx.lineTo(x, y + radius)
    ctx.quadraticCurveTo(x, y, x + radius, y)
    ctx.closePath()
  }

  function _drawArrow(ctx, item, w, h) {
    var x1 = item.x1 * w
    var y1 = item.y1 * h
    var x2 = item.x2 * w
    var y2 = item.y2 * h
    var dx = x2 - x1
    var dy = y2 - y1
    var len = Math.sqrt(dx * dx + dy * dy)
    if (len < 4) return

    var lw = Math.max(2, Number(item.strokeWidth) || 3.5)
    var headLen = Math.max(14, Math.min(28, lw * 4.8, len * 0.45))
    var angle = Math.atan2(dy, dx)
    var shaftEndX = x2 - Math.cos(angle) * (headLen * 0.65)
    var shaftEndY = y2 - Math.sin(angle) * (headLen * 0.65)

    // Subtle dark contrast halo so arrows stay legible on both bright & dark captures
    ctx.save()
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.strokeStyle = "rgba(0,0,0,0.42)"
    ctx.lineWidth = lw + 3
    ctx.beginPath()
    ctx.moveTo(x1, y1)
    ctx.lineTo(shaftEndX, shaftEndY)
    ctx.stroke()

    // Main vector shaft
    ctx.strokeStyle = root._toCss(item.color, 1.0)
    ctx.lineWidth = lw
    ctx.beginPath()
    ctx.moveTo(x1, y1)
    ctx.lineTo(shaftEndX, shaftEndY)
    ctx.stroke()

    // Crisp filled arrowhead
    var spread = Math.PI / 6.2
    var p1x = x2 - headLen * Math.cos(angle - spread)
    var p1y = y2 - headLen * Math.sin(angle - spread)
    var p2x = x2 - headLen * Math.cos(angle + spread)
    var p2y = y2 - headLen * Math.sin(angle + spread)

    ctx.beginPath()
    ctx.moveTo(x2, y2)
    ctx.lineTo(p1x, p1y)
    ctx.lineTo(p2x, p2y)
    ctx.closePath()
    ctx.fillStyle = root._toCss(item.color, 1.0)
    ctx.fill()
    ctx.lineWidth = 1.5
    ctx.strokeStyle = "rgba(0,0,0,0.35)"
    ctx.stroke()
    ctx.restore()
  }

  function _drawRect(ctx, item, w, h) {
    var rx = Math.min(item.x1, item.x2) * w
    var ry = Math.min(item.y1, item.y2) * h
    var rw = Math.abs(item.x2 - item.x1) * w
    var rh = Math.abs(item.y2 - item.y1) * h
    if (rw < 3 || rh < 3) return

    var lw = Math.max(2, Number(item.strokeWidth) || 3.5)
    var rad = Math.min(8, rw * 0.2, rh * 0.2)

    ctx.save()
    // Soft highlight tint fill
    root._roundedRectPath(ctx, rx, ry, rw, rh, rad)
    ctx.fillStyle = root._toCss(item.color, 0.14)
    ctx.fill()

    // Contrast outer halo
    root._roundedRectPath(ctx, rx, ry, rw, rh, rad)
    ctx.lineWidth = lw + 2.5
    ctx.strokeStyle = "rgba(0,0,0,0.38)"
    ctx.stroke()

    // Crisp foreground stroke
    root._roundedRectPath(ctx, rx, ry, rw, rh, rad)
    ctx.lineWidth = lw
    ctx.strokeStyle = root._toCss(item.color, 1.0)
    ctx.stroke()
    ctx.restore()
  }

  function _drawBlurRedact(ctx, item, w, h) {
    var rx = Math.min(item.x1, item.x2) * w
    var ry = Math.min(item.y1, item.y2) * h
    var rw = Math.abs(item.x2 - item.x1) * w
    var rh = Math.abs(item.y2 - item.y1) * h
    if (rw < 4 || rh < 4) return

    var bg = Commons.Color.background
    var fg = Commons.Color.foreground
    var ac = Commons.Color.accent
    var rad = Math.min(6, rw * 0.2, rh * 0.2)

    ctx.save()
    root._roundedRectPath(ctx, rx, ry, rw, rh, rad)
    ctx.clip()

    // Solid base prevents any sensitive pixels from bleeding through
    ctx.fillStyle = root._toCss(bg, 0.98)
    ctx.fillRect(rx, ry, rw, rh)

    // Deterministic privacy mosaic grid (pixelation blocks)
    var cell = Math.max(8, Math.min(14, Math.round(Math.min(rw, rh) / 3)))
    var cols = Math.ceil(rw / cell)
    var rows = Math.ceil(rh / cell)
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        var hash = ((row * 31 + col * 17 + (row ^ col) * 7) % 11)
        var mixRatio = 0.08 + (hash / 11.0) * 0.22
        var tileColor = (hash % 5 === 0)
          ? Util.mix(bg, ac, mixRatio * 0.85)
          : Util.mix(bg, fg, mixRatio)
        ctx.fillStyle = root._toCss(tileColor, 0.96)
        ctx.fillRect(rx + col * cell, ry + row * cell, cell + 0.5, cell + 0.5)
      }
    }

    // Subtle diagonal privacy redaction hatch
    ctx.strokeStyle = root._toCss(fg, 0.14)
    ctx.lineWidth = 1
    var step = 12
    ctx.beginPath()
    for (var d = -rh; d < rw + rh; d += step) {
      ctx.moveTo(rx + d, ry)
      ctx.lineTo(rx + d - rh, ry + rh)
    }
    ctx.stroke()

    ctx.restore()

    // Crisp outer privacy frame
    ctx.save()
    root._roundedRectPath(ctx, rx, ry, rw, rh, rad)
    ctx.lineWidth = 1.5
    ctx.strokeStyle = root._toCss(fg, 0.35)
    ctx.stroke()
    ctx.restore()
  }

  function _drawCallout(ctx, item, w, h) {
    var cx = item.x1 * w
    var cy = item.y1 * h
    var radius = Math.max(13, Math.min(18, Math.round(Math.min(w, h) * 0.024)))
    var fillCol = typeof item.color === "string" ? Qt.color(item.color) : item.color
    if (!fillCol || fillCol.r === undefined) fillCol = Commons.Color.accent
    var textCol = Util.luminance(fillCol) > 0.42 ? "#111318" : "#f7f8fa"

    ctx.save()
    // Soft drop shadow
    ctx.beginPath()
    ctx.arc(cx, cy + 2, radius + 1.5, 0, Math.PI * 2)
    ctx.fillStyle = "rgba(0,0,0,0.36)"
    ctx.fill()

    // Badge fill
    ctx.beginPath()
    ctx.arc(cx, cy, radius, 0, Math.PI * 2)
    ctx.fillStyle = root._toCss(fillCol, 1.0)
    ctx.fill()

    // Crisp contrast ring
    ctx.lineWidth = 2
    ctx.strokeStyle = "rgba(255,255,255,0.88)"
    ctx.stroke()

    // Bold step numeral
    ctx.fillStyle = textCol
    ctx.font = "bold " + Math.round(radius * 1.05) + "px " + Style.font.family
    ctx.textAlign = "center"
    ctx.textBaseline = "middle"
    ctx.fillText(String(item.number || 1), cx, cy + 0.5)
    ctx.restore()
  }

  function _drawItem(ctx, item, w, h) {
    if (!item) return
    if (item.type === "arrow") _drawArrow(ctx, item, w, h)
    else if (item.type === "rect") _drawRect(ctx, item, w, h)
    else if (item.type === "blur") _drawBlurRedact(ctx, item, w, h)
    else if (item.type === "callout") _drawCallout(ctx, item, w, h)
  }

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      ctx.clearRect(0, 0, width, height)

      var list = root.annotations || []
      for (var i = 0; i < list.length; i++) {
        root._drawItem(ctx, list[i], width, height)
      }
      if (root.draftAnnotation) {
        root._drawItem(ctx, root.draftAnnotation, width, height)
      }
    }
  }

  MouseArea {
    id: drawArea
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    cursorShape: root.activeTool === "callout" ? Qt.PointingHandCursor : Qt.CrossCursor

    onPressed: function(mouse) {
      if (width <= 1 || height <= 1) return
      var nx = root._clamp01(mouse.x / width)
      var ny = root._clamp01(mouse.y / height)

      if (root.activeTool === "callout") {
        root.pushAnnotation({
          type: "callout",
          x1: nx,
          y1: ny,
          x2: nx,
          y2: ny,
          color: String(root.strokeColor),
          strokeWidth: root.strokeWidth,
          number: root.nextCalloutNumber
        })
        return
      }

      root.isDrawing = true
      root.draftAnnotation = {
        type: root.activeTool,
        x1: nx,
        y1: ny,
        x2: nx,
        y2: ny,
        color: String(root.strokeColor),
        strokeWidth: root.strokeWidth
      }
      canvas.requestPaint()
    }

    onPositionChanged: function(mouse) {
      if (!root.isDrawing || !root.draftAnnotation || width <= 1 || height <= 1) return
      var nx = root._clamp01(mouse.x / width)
      var ny = root._clamp01(mouse.y / height)
      root.draftAnnotation = {
        type: root.draftAnnotation.type,
        x1: root.draftAnnotation.x1,
        y1: root.draftAnnotation.y1,
        x2: nx,
        y2: ny,
        color: root.draftAnnotation.color,
        strokeWidth: root.draftAnnotation.strokeWidth
      }
      canvas.requestPaint()
    }

    onReleased: function(mouse) {
      if (!root.isDrawing || !root.draftAnnotation) return
      root.isDrawing = false
      var draft = root.draftAnnotation
      root.draftAnnotation = null

      var dxPx = Math.abs(draft.x2 - draft.x1) * width
      var dyPx = Math.abs(draft.y2 - draft.y1) * height
      if (Math.sqrt(dxPx * dxPx + dyPx * dyPx) >= 6) {
        root.pushAnnotation(draft)
      } else {
        canvas.requestPaint()
      }
    }

    onCanceled: {
      root.isDrawing = false
      root.draftAnnotation = null
      canvas.requestPaint()
    }
  }
}
