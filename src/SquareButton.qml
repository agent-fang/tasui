import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

Button {
    id: control

    implicitHeight: theme.controlHeight
    topInset: 0
    bottomInset: 0
    horizontalPadding: 12
    topPadding: 0
    bottomPadding: 0
    font.pixelSize: theme.fontSizeBody

    background: Rectangle {
        radius: 0
        border.width: 0
        color: control.highlighted
               ? theme.accent
               : (control.down ? theme.selection : theme.surface)
        opacity: control.enabled ? 1.0 : 0.85
    }

    contentItem: Text {
        text: control.text
        font: control.font
        color: control.highlighted ? theme.background : Material.foreground
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        opacity: control.enabled ? 1.0 : 0.8
    }
}
