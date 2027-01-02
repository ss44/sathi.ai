import QtQuick
import qs.Common

Canvas {
    id: pie
    // A negative value is unavailable. Zero is an empty, fully colored outline.
    property real percent: -1
    readonly property color ink: percent < 0 ? Theme.onSurfaceVariant : Theme.primary
    opacity: percent < 0 ? 0.45 : 1
    implicitWidth: 18
    implicitHeight: implicitWidth
    antialiasing: true
    onPercentChanged: requestPaint()
    onInkChanged: requestPaint()

    onPaint: {
        var ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        var x = width / 2, y = height / 2;
        var r = Math.min(x, y) - 1;
        ctx.strokeStyle = ink;
        ctx.fillStyle = ink;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.arc(x, y, r, 0, Math.PI * 2);
        ctx.stroke();
        if (percent < 0) {
            ctx.globalAlpha = 0.35;
            ctx.fill();
            ctx.globalAlpha = 1;
        } else if (percent > 0) {
            ctx.beginPath();
            ctx.moveTo(x, y);
            ctx.arc(x, y, r, -Math.PI / 2, Math.PI * (percent / 50 - 0.5));
            ctx.closePath();
            ctx.fill();
        }
    }
}
