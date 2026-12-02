// Draws a checked chart spec (ChartSpec.parse().spec): bars, lines or a pie, in the Plasma colours.
// Hover a bar, point or slice for its numbers. The legend and the title are in ChartBlock.qml.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import "ChartSpec.js" as ChartSpec

Canvas {
    id: canvas
    objectName: "chartCanvas"

    property var spec: null
    // Text of what the mouse is over ("" for nothing).
    property string hoverText: ""
    readonly property real fontPx: Math.max(10, Math.round(Kirigami.Units.gridUnit * 0.7))
    readonly property color textColor: Kirigami.Theme.textColor
    readonly property color backColor: Kirigami.Theme.backgroundColor

    // The plot area, set by paint() and used for the hover.
    property rect plot: Qt.rect(0, 0, 1, 1)
    property var geometry: null

    renderTarget: Canvas.Image
    onSpecChanged: requestPaint()
    onTextColorChanged: requestPaint()
    onBackColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function withAlpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    // `text` cut with an ellipsis to fit `maxWidth`.
    function fit(ctx, text, maxWidth) {
        if (ctx.measureText(text).width <= maxWidth)
            return text;
        var cut = text;
        while (cut.length > 1 && ctx.measureText(cut + "…").width > maxWidth)
            cut = cut.substring(0, cut.length - 1);
        return cut + "…";
    }

    onPaint: {
        var ctx = getContext("2d");
        ctx.reset();
        if (!spec || width < 20 || height < 20)
            return;
        ctx.font = fontPx + "px sans-serif";
        if (spec.type === "pie")
            paintPie(ctx);
        else
            paintAxes(ctx);
    }

    function paintPie(ctx) {
        var slices = ChartSpec.slices(spec);
        var radius = Math.max(4, Math.min(width, height) / 2 - 4);
        var cx = width / 2, cy = height / 2;
        var start = -Math.PI / 2;
        var edges = [];
        for (var i = 0; i < slices.length; i++) {
            var end = start + slices[i].fraction * 2 * Math.PI;
            if (slices[i].fraction > 0) {
                ctx.beginPath();
                ctx.moveTo(cx, cy);
                ctx.arc(cx, cy, radius, start, end, false);
                ctx.closePath();
                ctx.fillStyle = ChartSpec.color(i);
                ctx.fill();
                if (slices.length > 1) {
                    ctx.lineWidth = 1.5;
                    ctx.strokeStyle = backColor;
                    ctx.stroke();
                }
            }
            edges.push({"start": start, "end": end});
            start = end;
        }
        geometry = {"cx": cx, "cy": cy, "radius": radius, "edges": edges, "slices": slices};
    }

    function paintAxes(ctx) {
        var line = spec.type === "line";
        var axis = ChartSpec.axis(spec, !line);
        var labelWidth = 0;
        for (var t = 0; t < axis.ticks.length; t++)
            labelWidth = Math.max(labelWidth, ctx.measureText(ChartSpec.short(axis.ticks[t])).width);
        var left = Math.ceil(labelWidth) + 8;
        var top = fontPx;
        var bottom = fontPx * 2;
        var w = width - left - 6;
        var h = height - top - bottom;
        if (w < 10 || h < 10)
            return;
        function yOf(v) { return top + h * (1 - (v - axis.min) / (axis.max - axis.min)); }
        plot = Qt.rect(left, top, w, h);
        // Grid and the value axis.
        ctx.textAlign = "right";
        ctx.textBaseline = "middle";
        ctx.lineWidth = 1;
        for (var k = 0; k < axis.ticks.length; k++) {
            var y = Math.round(yOf(axis.ticks[k])) + 0.5;
            ctx.strokeStyle = withAlpha(textColor, axis.ticks[k] === 0 ? 0.5 : 0.15);
            ctx.beginPath();
            ctx.moveTo(left, y);
            ctx.lineTo(left + w, y);
            ctx.stroke();
            ctx.fillStyle = withAlpha(textColor, 0.8);
            ctx.fillText(ChartSpec.short(axis.ticks[k]), left - 6, y);
        }
        // Category labels, every few when there is no room for all.
        var count = spec.labels.length;
        var slot = w / count;
        var widest = 0;
        for (var c = 0; c < count; c++)
            widest = Math.max(widest, ctx.measureText(spec.labels[c]).width);
        var every = Math.max(1, Math.ceil((widest + 8) / slot));
        ctx.textAlign = "center";
        ctx.textBaseline = "top";
        ctx.fillStyle = withAlpha(textColor, 0.8);
        for (var i = 0; i < count; i += every)
            ctx.fillText(fit(ctx, spec.labels[i], slot * every - 4), left + slot * (i + 0.5), top + h + 6);
        var zero = yOf(Math.max(axis.min, Math.min(0, axis.max)));
        var series = spec.series;
        if (!line) {
            var inner = slot * 0.8;
            var barWidth = Math.max(1, inner / series.length);
            for (var s = 0; s < series.length; s++) {
                ctx.fillStyle = ChartSpec.color(s);
                for (var j = 0; j < count; j++) {
                    var x = left + slot * j + (slot - inner) / 2 + barWidth * s;
                    var top2 = yOf(series[s].values[j]);
                    ctx.fillRect(x, Math.min(top2, zero), Math.max(1, barWidth - (barWidth > 4 ? 1 : 0)), Math.max(1, Math.abs(zero - top2)));
                }
            }
        } else {
            for (var m = 0; m < series.length; m++) {
                ctx.strokeStyle = ChartSpec.color(m);
                ctx.fillStyle = ChartSpec.color(m);
                ctx.lineWidth = 2;
                ctx.lineJoin = "round";
                ctx.beginPath();
                for (var p = 0; p < count; p++) {
                    var px = left + slot * (p + 0.5);
                    var py = yOf(series[m].values[p]);
                    if (p === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
                }
                ctx.stroke();
                if (slot >= 10) {
                    for (var q = 0; q < count; q++) {
                        ctx.beginPath();
                        ctx.arc(left + slot * (q + 0.5), yOf(series[m].values[q]), 3, 0, 2 * Math.PI);
                        ctx.fill();
                    }
                }
            }
        }
        geometry = {"left": left, "slot": slot, "count": count};
    }

    // The text for the point at (x, y), or "".
    function textAt(x, y) {
        if (!spec || !geometry)
            return "";
        if (spec.type === "pie") {
            var dx = x - geometry.cx, dy = y - geometry.cy;
            if (Math.sqrt(dx * dx + dy * dy) > geometry.radius)
                return "";
            var angle = Math.atan2(dy, dx);
            for (var i = 0; i < geometry.edges.length; i++) {
                var a = angle;
                while (a < geometry.edges[i].start) a += 2 * Math.PI;
                if (a >= geometry.edges[i].start && a < geometry.edges[i].end) {
                    var slice = geometry.slices[i];
                    return slice.label + ": " + ChartSpec.short(slice.value) + " (" + Math.round(slice.fraction * 100) + "%)";
                }
            }
            return "";
        }
        if (x < plot.x || x > plot.x + plot.width || y < plot.y || y > plot.y + plot.height)
            return "";
        var index = Math.min(geometry.count - 1, Math.max(0, Math.floor((x - geometry.left) / geometry.slot)));
        var lines = [spec.labels[index]];
        for (var s = 0; s < spec.series.length; s++)
            lines.push((spec.series[s].name ? spec.series[s].name + ": " : "") + ChartSpec.short(spec.series[s].values[index]));
        return lines.join("\n");
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onPositionChanged: (mouse) => canvas.hoverText = canvas.textAt(mouse.x, mouse.y)
        onExited: canvas.hoverText = ""

        QQC2.ToolTip {
            visible: canvas.hoverText !== ""
            text: canvas.hoverText
        }
    }
}
