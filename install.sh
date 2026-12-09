#!/usr/bin/env bash
#
# Install omarchy-vpn-picker:
#   * the picker command, omarchy-vpn-picker, into ~/.local/bin
#   * an app-launcher entry ("VPN Picker") into ~/.local/share/applications
#   * a starter config and a sample profile into ~/.config/vpn-picker
#     (existing files are never overwritten)
#   * openvpn, if it is missing (pacman only; asks for sudo)
#
#   ./install.sh              install or update
#   ./install.sh --plugin     plugin setup, run by the bar widget on load
#   ./install.sh --uninstall  remove the command and launcher entry (keeps config)

set -euo pipefail

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN_DIR=${VPN_PICKER_BIN_DIR:-$HOME/.local/bin}
APP_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/applications
CONFIG_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/vpn-picker
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/vpn-picker
TARGET="$BIN_DIR/omarchy-vpn-picker"
DESKTOP="$APP_DIR/omarchy-vpn-picker.desktop"
OPENVPN_INSTALL=(sudo pacman -S --needed openvpn)

uninstall() {
  rm -f "$TARGET" "$DESKTOP"
  echo "Removed $TARGET and $DESKTOP"
  echo "Your profiles and VPN configs were left in place ($CONFIG_DIR)."
}

notify() {
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "VPN Picker" "$*" >/dev/null 2>&1 || true
  fi
}

# Run a command in a new terminal window, so sudo can ask for a password.
in_terminal() {
  if command -v omarchy-launch-floating-terminal-with-presentation >/dev/null 2>&1; then
    omarchy-launch-floating-terminal-with-presentation "$1" >/dev/null 2>&1 &
  elif command -v xdg-terminal-exec >/dev/null 2>&1; then
    xdg-terminal-exec bash -c "$1; read -rp 'Press Enter to close.'" >/dev/null 2>&1 &
  else
    return 1
  fi
}

# Install openvpn when it is missing. Only pacman is handled; elsewhere this
# says what to install. In a terminal it runs sudo in place. As the plugin
# (no terminal) it opens a terminal for sudo, once, and otherwise notifies.
ensure_openvpn() {
  local mode=$1
  command -v openvpn >/dev/null 2>&1 && return 0
  if [[ $mode == plugin ]]; then
    # Ask once (one widget per screen may run this at the same time, so the
    # marker is created with noclobber); doctor keeps reporting it after that.
    mkdir -p "$STATE_DIR"
    (set -C && : >"$STATE_DIR/openvpn-install-offered") 2>/dev/null || return 0
  fi
  if ! command -v pacman >/dev/null 2>&1; then
    echo "openvpn is not installed. Install it with your package manager to connect .ovpn configs."
    [[ $mode == plugin ]] && notify "openvpn is not installed. Install it with your package manager to connect .ovpn configs."
    return 0
  fi
  if [[ $mode != plugin && -t 0 && -t 1 ]]; then
    echo "Installing openvpn: ${OPENVPN_INSTALL[*]}"
    "${OPENVPN_INSTALL[@]}" || echo "openvpn was not installed. Install it later with: ${OPENVPN_INSTALL[*]}"
  elif [[ $mode == plugin ]]; then
    in_terminal "echo 'VPN Picker needs openvpn to connect .ovpn configs.'; ${OPENVPN_INSTALL[*]}" ||
      notify "openvpn is not installed. Install it with: ${OPENVPN_INSTALL[*]}"
  else
    echo "openvpn is not installed. Install it with: ${OPENVPN_INSTALL[*]}"
  fi
}

# The plugin links the command to its own copy, so plugin updates apply. A
# file put there by a plain install is left alone.
install_command() {
  local mode=$1
  mkdir -p "$BIN_DIR"
  if [[ $mode == plugin ]]; then
    if [[ -L $TARGET || ! -e $TARGET ]]; then
      ln -sfn "$SRC/bin/omarchy-vpn-picker" "$TARGET"
    fi
  else
    rm -f "$TARGET"
    install -m 755 "$SRC/bin/omarchy-vpn-picker" "$TARGET"
  fi
}

install_desktop_entry() {
  local exec_path=$TARGET content
  [[ $exec_path == *[[:space:]]* ]] && exec_path="\"$exec_path\""
  content="[Desktop Entry]
Name=VPN Picker
Comment=Connect or disconnect a VPN
Exec=$exec_path menu
Icon=network-vpn
Terminal=false
Type=Application
Categories=Network;Security;
Keywords=VPN;OpenVPN;Network;"
  mkdir -p "$APP_DIR"
  [[ -f $DESKTOP && $(<"$DESKTOP") == "$content" ]] || printf '%s\n' "$content" >"$DESKTOP"
}

install_config() {
  mkdir -p "$CONFIG_DIR/profiles"
  chmod 700 "$CONFIG_DIR" "$CONFIG_DIR/profiles"
  [[ -e $CONFIG_DIR/config ]] || install -m 600 "$SRC/examples/config" "$CONFIG_DIR/config"
  [[ -e $CONFIG_DIR/profiles/example.conf.sample ]] ||
    install -m 600 "$SRC/examples/profiles/example.conf" "$CONFIG_DIR/profiles/example.conf.sample"
}

install_files() {
  local mode=$1
  install_command "$mode"
  install_desktop_entry
  install_config

  echo "Installed $TARGET"
  echo "Launcher entry: $DESKTOP"
  echo "Config: $CONFIG_DIR (sample profile: profiles/example.conf.sample)"
  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "Note: $BIN_DIR is not on your PATH." ;;
  esac
  ensure_openvpn "$mode"
  echo "Next: put .ovpn files in ~/vpn, or run: omarchy-vpn-picker add <file.ovpn> --name \"My VPN\""
}

case ${1:-} in
  "") install_files standalone ;;
  --plugin) install_files plugin ;;
  --uninstall) uninstall ;;
  -h | --help) sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)
    echo "unknown option: $1" >&2
    exit 2
    ;;
esac
