import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

SpinBox {
    id: control
    implicitHeight: theme.controlHeight
    height: theme.controlHeight
    font.pixelSize: theme.fontSizeBody

    background: Rectangle {
        radius: 0
        border.width: 0
        color: theme.surface
        opacity: control.enabled ? 1.0 : 0.45
    }
}
