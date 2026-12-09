import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Bar widget for omarchy-vpn-picker. Polls `bin/omarchy-vpn-picker status
// --json` from this plugin folder and shows a VPN glyph, dimmed while nothing
// is connected. Left-click opens the picker menu, right-click shows the
// status as a notification, middle-click refreshes. The picker touches
// $XDG_RUNTIME_DIR/omarchy-vpn-picker.changed when a connect or disconnect
// finishes (or an OpenVPN tunnel comes up), and the widget refreshes then.
// On load it runs `install.sh --plugin` once, which puts the
// omarchy-vpn-picker command on PATH, creates ~/.config/vpn-picker, and
// offers to install openvpn if it is missing.
BarWidget {
  id: root
  moduleName: "io.github.danwize.vpn-picker"

  readonly property string script: decodeURIComponent(
    Qt.resolvedUrl("bin/omarchy-vpn-picker").toString().replace(/^file:\/\//, ""))
  readonly property string installer: decodeURIComponent(
    Qt.resolvedUrl("install.sh").toString().replace(/^file:\/\//, ""))
  readonly property int refreshSec: Math.max(2, Number(setting("refreshIntervalSec", 10)) || 10)
  readonly property bool hideWhenDisconnected: setting("hideWhenDisconnected", false) === true

  property bool connected: false
  property string tooltip: "VPN: not connected"

  // A refresh asked for while a check is running runs right after it.
  property bool refreshQueued: false

  // Set after the first status check, which creates the state file, so the
  // FileView starts on a file that exists.
  property bool watchReady: false

  function refresh() {
    if (statusProc.running) root.refreshQueued = true
    else statusProc.running = true
  }

  function applyStatus(text) {
    try {
      var s = JSON.parse(String(text || "").trim())
      root.connected = s.connected === true
      root.tooltip = String(s.tooltip || "")
    } catch (e) {
      root.connected = false
      root.tooltip = "VPN: status unavailable"
    }
  }

  visible: root.connected || !root.hideWhenDisconnected
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Process {
    id: statusProc
    command: [root.script, "status", "--json"]
    onExited: {
      root.watchReady = true
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
  }

  // First-run setup; idempotent, so it is safe on every shell start.
  Process {
    id: setupProc
    command: [root.installer, "--plugin"]
    running: true
  }

  Timer {
    interval: root.refreshSec * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // Refresh as soon as a connect or disconnect finishes instead of waiting
  // for the next interval. The menu itself runs detached, so an OpenVPN
  // session survives a shell reload.
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  FileView {
    path: root.watchReady && root.runtimeDir ? root.runtimeDir + "/omarchy-vpn-picker.changed" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: String.fromCodePoint(root.connected ? 0xF0582 : 0xF099E)
    opacity: root.connected ? 1.0 : 0.55
    slotSize: Style.bar.statusSlot
    tooltipText: root.tooltip

    onPressed: function(b) {
      if (b === Qt.MiddleButton) {
        root.refresh()
      } else if (b === Qt.RightButton) {
        Util.execArgv(["notify-send", "VPN Picker", root.tooltip])
      } else {
        Util.execArgv([root.script, "menu"])
      }
    }
  }
}
