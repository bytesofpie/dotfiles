import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import QtQuick

ShellRoot {
  id: root

  readonly property color background: "#24283b"
  readonly property color surface: "#1f2335"
  readonly property color border: "#414868"
  readonly property color foreground: "#c0caf5"
  readonly property color muted: "#565f89"
  readonly property color blue: "#7aa2f7"
  readonly property color cyan: "#7dcfff"
  readonly property color magenta: "#bb9af7"
  readonly property string fontFamily: "Iosevka Nerd Font Mono"
  readonly property var audioOutputs: Pipewire.nodes.values.filter(node => node.audio && node.isSink && !node.isStream)
  readonly property bool bluetoothEnabled: Bluetooth.adapters.values.some(adapter => adapter.enabled)
  readonly property var connectedBluetoothDevices: Bluetooth.devices.values.filter(device => device.connected)
  readonly property string bluetoothDetails: {
    if (!Bluetooth.adapters.values.length)
      return "No Bluetooth adapter";
    if (!bluetoothEnabled)
      return "Bluetooth off";
    if (!connectedBluetoothDevices.length)
      return "Bluetooth on — no devices connected";
    return connectedBluetoothDevices.map(device =>
      (device.name || device.address)
      + (device.batteryAvailable ? " — " + Math.round(device.battery * 100) + "%" : "")
    ).join("\n");
  }

  property real downloadRate: 0
  property real uploadRate: 0
  property double previousRx: -1
  property double previousTx: -1
  property double previousSampleTime: 0

  function sampleNetwork(contents: string): void {
    let rx = 0;
    let tx = 0;

    for (const line of contents.split("\n").slice(2)) {
      const parts = line.trim().split(/[:\s]+/);
      if (parts.length < 10 || parts[0] === "lo")
        continue;

      rx += Number(parts[1]);
      tx += Number(parts[9]);
    }

    const now = Date.now();
    const elapsed = (now - previousSampleTime) / 1000;
    if (previousRx >= 0 && elapsed > 0) {
      downloadRate = Math.max(0, (rx - previousRx) / elapsed);
      uploadRate = Math.max(0, (tx - previousTx) / elapsed);
    }

    previousRx = rx;
    previousTx = tx;
    previousSampleTime = now;
  }

  function formatRate(bytes: real): string {
    if (bytes >= 1073741824)
      return (bytes / 1073741824).toFixed(1) + " GiB/s";
    if (bytes >= 1048576)
      return (bytes / 1048576).toFixed(1) + " MiB/s";
    if (bytes >= 1024)
      return (bytes / 1024).toFixed(1) + " KiB/s";
    return Math.round(bytes) + " B/s";
  }

  SystemClock {
    id: clock
    precision: SystemClock.Seconds
  }

  PwObjectTracker {
    objects: root.audioOutputs
  }

  Process {
    id: bluetoothMenu
    command: ["ghostty", "--class=com.dotfiles.Bluetooth", "-e", "bluetui"]
  }

  FileView {
    id: networkStats
    path: "/proc/net/dev"
    printErrors: true
    onLoaded: root.sampleNetwork(this.text())
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: networkStats.reload()
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: bar
        required property var modelData

        screen: modelData
        color: root.background
        implicitHeight: 32
        exclusiveZone: 32

        anchors {
          top: true
          left: true
          right: true
        }

        Rectangle {
          anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
          }
          height: 1
          color: root.border
        }

        Row {
          id: workspaces
          anchors {
            left: parent.left
            leftMargin: 12
            verticalCenter: parent.verticalCenter
          }
          spacing: 6

          Repeater {
            model: Hyprland.workspaces

            delegate: Rectangle {
              id: workspace
              required property var modelData

              readonly property bool onThisMonitor: modelData.lastIpcObject
                && modelData.lastIpcObject.monitor === bar.screen.name

              visible: onThisMonitor && !modelData.name.startsWith("special:")
              width: visible ? 24 : 0
              height: 22
              radius: 6
              color: modelData.focused ? root.blue : modelData.active ? root.magenta : root.surface
              border.width: modelData.focused || modelData.active ? 0 : 1
              border.color: modelData.urgent ? root.magenta : root.border

              Text {
                anchors.centerIn: parent
                text: workspace.modelData.name
                color: workspace.modelData.focused || workspace.modelData.active ? root.surface : root.foreground
                font.family: root.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: workspace.modelData.activate()
              }

              Behavior on color {
                ColorAnimation { duration: 140 }
              }
            }
          }
        }

        Rectangle {
          anchors.centerIn: parent
          width: timeText.implicitWidth + 28
          height: 22
          radius: 7
          color: root.surface
          border.width: 1
          border.color: root.border

          Text {
            id: timeText
            anchors.centerIn: parent
            text: Qt.formatDateTime(clock.date, "ddd d MMM  h:mm:ss AP")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
          }
        }

        Row {
          anchors {
            right: parent.right
            rightMargin: 12
            verticalCenter: parent.verticalCenter
          }
          spacing: 6

          Rectangle {
            visible: trayRow.implicitWidth > 0
            width: visible ? trayRow.implicitWidth + 12 : 0
            height: 22
            radius: 7
            color: root.surface
            border.width: 1
            border.color: root.border

            Row {
              id: trayRow
              anchors.centerIn: parent
              spacing: 6

              Repeater {
                model: SystemTray.items

                delegate: Item {
                  id: trayItem
                  required property var modelData
                  width: 18
                  height: 18

                  function showMenu(): void {
                    if (modelData.hasMenu) {
                      const position = mapToItem(bar.contentItem, 0, height);
                      modelData.display(bar, position.x, position.y);
                    }
                  }

                  Image {
                    anchors.fill: parent
                    source: trayItem.modelData.icon
                    sourceSize.width: 18
                    sourceSize.height: 18
                    fillMode: Image.PreserveAspectFit
                  }

                  MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                      if (mouse.button === Qt.RightButton || trayItem.modelData.onlyMenu)
                        trayItem.showMenu();
                      else if (mouse.button === Qt.MiddleButton)
                        trayItem.modelData.secondaryActivate();
                      else
                        trayItem.modelData.activate();
                    }
                    onWheel: wheel => {
                      const horizontal = wheel.angleDelta.y === 0;
                      trayItem.modelData.scroll(horizontal ? wheel.angleDelta.x : wheel.angleDelta.y, horizontal);
                    }
                  }
                }
              }
            }
          }

          Rectangle {
            width: networkRow.implicitWidth + 22
            height: 22
            radius: 7
            color: root.surface
            border.width: 1
            border.color: root.border

            Row {
              id: networkRow
              anchors.centerIn: parent
              spacing: 12

              Text {
                text: "󰇚  " + root.formatRate(root.downloadRate)
                color: root.cyan
                font.family: root.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
              }

              Text {
                text: "󰕒  " + root.formatRate(root.uploadRate)
                color: root.magenta
                font.family: root.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
              }
            }
          }

          Rectangle {
            id: bluetoothButton
            width: 26
            height: 22
            radius: 7
            color: root.surface
            border.width: 1
            border.color: root.border

            Text {
              anchors.centerIn: parent
              text: !root.bluetoothEnabled ? "󰂲"
                : root.connectedBluetoothDevices.length > 0 ? "󰂱" : ""
              color: !root.bluetoothEnabled ? root.muted
                : root.connectedBluetoothDevices.length > 0 ? root.cyan : root.blue
              font.family: root.fontFamily
              font.pixelSize: 13
            }

            MouseArea {
              id: bluetoothHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onExited: bluetoothTooltip.visible = false
              onClicked: {
                bluetoothTooltip.visible = false;
                bluetoothMenu.running = true;
              }
            }

            Timer {
              interval: 400
              running: bluetoothHover.containsMouse
              onTriggered: bluetoothTooltip.visible = true
            }
          }

          Rectangle {
            id: audioButton
            width: 26
            height: 22
            radius: 7
            color: audioPopup.visible ? root.blue : root.surface
            border.width: audioPopup.visible ? 0 : 1
            border.color: root.border

            Text {
              anchors.centerIn: parent
              text: "󰋋"
              color: audioPopup.visible ? root.surface
                : Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.audio.muted ? root.muted
                : root.blue
              font.family: root.fontFamily
              font.pixelSize: 13
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: audioPopup.visible = !audioPopup.visible
            }

            Behavior on color {
              ColorAnimation { duration: 120 }
            }
          }
        }

        PopupWindow {
          id: bluetoothTooltip
          anchor.window: bar
          anchor.rect.x: Math.max(12, Math.min(
            bar.width - width - 12,
            bluetoothButton.mapToItem(bar.contentItem, 0, 0).x + bluetoothButton.width / 2 - width / 2
          ))
          anchor.rect.y: bar.height + 4
          implicitWidth: bluetoothTooltipText.implicitWidth + 24
          implicitHeight: bluetoothTooltipText.implicitHeight + 20
          color: "transparent"

          Rectangle {
            anchors.fill: parent
            radius: 7
            color: root.background
            border.width: 1
            border.color: root.border

            Text {
              id: bluetoothTooltipText
              anchors.centerIn: parent
              text: root.bluetoothDetails
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: 12
              textFormat: Text.PlainText
            }
          }
        }

        PopupWindow {
          id: audioPopup
          anchor.window: bar
          anchor.rect.x: bar.width - width - 12
          anchor.rect.y: bar.height - 4
          implicitWidth: 360
          implicitHeight: Math.min(audioOutputsColumn.implicitHeight + 28, bar.screen.height - bar.height - 24)
          color: "transparent"
          grabFocus: true

          Rectangle {
            id: audioSurface
            anchors.fill: parent
            radius: 12
            color: root.background
            border.width: 1
            border.color: root.border
            transformOrigin: Item.TopRight
            scale: audioPopup.visible ? 1 : 0.88
            opacity: audioPopup.visible ? 1 : 0

            Behavior on scale {
              NumberAnimation { duration: 220; easing.type: Easing.OutBack }
            }

            Behavior on opacity {
              NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
            }

            Flickable {
              anchors.fill: parent
              anchors.margins: 14
              contentHeight: audioOutputsColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds

              Column {
                id: audioOutputsColumn
                width: parent.width
                spacing: 10

                Text {
                  text: "OUTPUTS · click a name to select"
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: 10
                  font.weight: Font.DemiBold
                }

                Text {
                  visible: root.audioOutputs.length === 0
                  text: "No audio outputs available"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: 12
                }

                Repeater {
                  model: root.audioOutputs

                  delegate: Rectangle {
                    id: output
                    required property var modelData
                    readonly property bool isDefault: modelData === Pipewire.defaultAudioSink
                    width: audioOutputsColumn.width
                    height: 84
                    radius: 8
                    color: root.surface
                    border.width: 1
                    border.color: isDefault ? root.blue : root.border

                    Text {
                      anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                      height: 22
                      text: (output.isDefault ? "● " : "○ ")
                        + (output.modelData.description || output.modelData.name)
                      elide: Text.ElideRight
                      verticalAlignment: Text.AlignVCenter
                      color: output.isDefault ? root.blue : root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: 12

                      MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Pipewire.preferredDefaultAudioSink = output.modelData
                      }
                    }

                    Row {
                      anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
                      spacing: 10

                      Rectangle {
                        id: muteButton
                        width: 30
                        height: 30
                        radius: 8
                        color: output.modelData.audio.muted ? root.magenta : root.background

                        Text {
                          anchors.centerIn: parent
                          text: output.modelData.audio.muted ? "󰝟" : "󰕾"
                          color: output.modelData.audio.muted ? root.surface : root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: 14
                        }

                        MouseArea {
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          onClicked: output.modelData.audio.muted = !output.modelData.audio.muted
                        }
                      }

                      Item {
                        id: volumeSlider
                        width: parent.width - muteButton.width - volumeText.width - 2 * parent.spacing
                        height: 30
                        property real dragValue: 0
                        readonly property real value: volumeMouse.pressed ? dragValue
                          : Math.max(0, Math.min(1, output.modelData.audio.volume))

                        Rectangle {
                          anchors.verticalCenter: parent.verticalCenter
                          width: parent.width
                          height: 5
                          radius: 3
                          color: root.background

                          Rectangle {
                            width: parent.width * volumeSlider.value
                            height: parent.height
                            radius: parent.radius
                            color: output.isDefault ? root.blue : root.cyan
                          }
                        }

                        Rectangle {
                          x: Math.max(0, Math.min(parent.width - width, parent.width * volumeSlider.value - width / 2))
                          anchors.verticalCenter: parent.verticalCenter
                          width: 12
                          height: 12
                          radius: 6
                          color: root.foreground
                        }

                        MouseArea {
                          id: volumeMouse
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          preventStealing: true

                          function previewVolume(mouseX: real): void {
                            volumeSlider.dragValue = Math.max(0, Math.min(1, mouseX / width));
                          }

                          onPressed: mouse => previewVolume(mouse.x)
                          onPositionChanged: mouse => {
                            if (pressed)
                              previewVolume(mouse.x);
                          }
                          onReleased: output.modelData.audio.volume = volumeSlider.dragValue
                        }
                      }

                      Text {
                        id: volumeText
                        width: 42
                        height: 30
                        text: Math.round((volumeMouse.pressed ? volumeSlider.dragValue : output.modelData.audio.volume) * 100) + "%"
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignRight
                        color: root.cyan
                        font.family: root.fontFamily
                        font.pixelSize: 12
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
