import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

Button {
    id: control

    implicitHeight: theme.controlHeight
    horizontalPadding: 12
    verticalPadding: 6
    font.pixelSize: theme.fontSizeBody

    background: Rectangle {
        radius: 0
        color: control.highlighted
               ? theme.accent
               : (control.down ? theme.selection : theme.surface)
        border.width: 1
        border.color: control.highlighted ? theme.accent : theme.border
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
