#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────
#  Kursal installer
#  Usage: curl -fsSL https://kursal.chat/install.sh | bash
# ──────────────────────────────────────────────────────────

if [[ ${OS:-} = Windows_NT ]]; then
  if [[ $platform != MINGW64* ]]; then
    powershell -c "irm https://kursal.chat | iex"
    exit $?
  fi
fi

KURSAL_BASE_URL="https://app.kursal.chat"
KURSAL_BIN_DIR="$HOME/.local/bin"
KURSAL_REPO="KursalChat/Kursal"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    return 1
  fi
}

fetch_expected_sha256() {
  curl -fsSL "https://api.github.com/repos/$KURSAL_REPO/releases/latest" 2>/dev/null \
    | awk -v want="$1" '
        /"name":/ { v=$0; sub(/.*"name": *"/, "", v); sub(/".*/, "", v); cur=v }
        /"digest": *"sha256:/ {
          v=$0; sub(/.*"digest": *"sha256:/, "", v); sub(/".*/, "", v)
          if (cur == want) { print v; exit }
        }'
}

printf "\x1b[2J\x1b[H" # clear screen

r="\033[0m"
bold="\033[1m"
dim="\033[2m"
italic="\033[3m"
blue="\033[34m"
green="\033[32m"
cyan="\033[36m"
yellow="\033[33m"
red="\033[31m"

print_ok()   { printf "  ${green}✓${r}  %s\n" "$1"; }
print_warn() { printf "  ${yellow}⚠${r}  %s\n" "$1"; }
print_err()  { printf "\n  ${red}✗  %s${r}\n" "$1" >&2; }
print_dim()  { printf "  ${dim}%s${r}\n" "$1"; }

printf "\n"
printf "  ${bold} _  __                               _ ${r}\n"
printf "  ${bold}| |/ /  _   _   _ __   ___    __ _  | |${r}\n"
printf "  ${bold}| ' /  | | | | | '__| / __|  / _  | | |${r}\n"
printf "  ${bold}| . \\  | |_| | | |    \\__ \\ | (_| | | |${r}\n"
printf "  ${bold}|_|\\_\\  \\__,_| |_|    |___/  \\__,_| |_|${r}\n"
printf "\n"
printf "  ${italic}     Big Brother ${blue}was${r}${italic} watching you.     ${r}\n"
printf "\n"



OS="$(uname -s)"
ARCH="$(uname -m)"

case "$OS" in
  Darwin) PLATFORM="macos" ;;
  Linux)  PLATFORM="linux" ;;
  *)
    print_err "Unsupported OS: $OS"
    print_dim "On Windows, see https://app.kursal.chat"
    exit 1
    ;;
esac

case "$ARCH" in
  x86_64|amd64)  ARCH_TAG="x64" ;;
  aarch64|arm64) ARCH_TAG="arm" ;;
  *)
    print_err "Unsupported architecture: $ARCH"
    exit 1
    ;;
esac

print_dim "▸ Detected $OS / $ARCH"


if [ "$PLATFORM" = "macos" ]; then
  [ "$ARCH_TAG" = "arm" ] && FILENAME="Kursal.dmg" || FILENAME="Kursal_x64.dmg"
  INSTALL_METHOD="dmg"
else
  . /etc/os-release
  if [[ ${ID:-} = arch || ${ID_LIKE:-} =~ (^|[[:space:]])arch($|[[:space:]]) ]]; then
    FILENAME="Kursal_arch_x86_64.pkg.tar.zst"
    INSTALL_METHOD="arch"
  elif command -v dpkg >/dev/null 2>&1; then FILENAME="Kursal_${ARCH_TAG}.deb"; INSTALL_METHOD="deb"
  elif command -v rpm  >/dev/null 2>&1; then FILENAME="Kursal_${ARCH_TAG}.rpm"; INSTALL_METHOD="rpm"
  else                                  FILENAME="Kursal_${ARCH_TAG}.AppImage"; INSTALL_METHOD="appimage"
  fi
fi

DOWNLOAD_URL="$KURSAL_BASE_URL/$FILENAME"


TMP_DIR="$(mktemp -d)"
TMP_FILE="$TMP_DIR/$FILENAME"
MOUNT_POINT=""

cleanup() {
  if [ -n "$MOUNT_POINT" ]; then
    hdiutil detach -quiet "$MOUNT_POINT" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR" ${MOUNT_POINT:+"$MOUNT_POINT"}
}
trap cleanup EXIT
trap 'code=$?; print_err "Installation failed (line $LINENO): $BASH_COMMAND"; exit $code' ERR

print_dim "▸ Downloading $FILENAME"

curl -fSL --progress-bar "$DOWNLOAD_URL" -o "$TMP_FILE" || {
  print_err "Download failed. Check your connection or visit https://kursal.chat/download"
  exit 1
}

print_ok "Download complete"

print_dim "▸ Verifying integrity"
EXPECTED_SHA="$(fetch_expected_sha256 "$FILENAME" || true)"
ACTUAL_SHA="$(sha256_of "$TMP_FILE" || true)"

if [ -z "$ACTUAL_SHA" ]; then
  print_warn "No SHA-256 tool available, skipping integrity check"
elif [ -z "$EXPECTED_SHA" ]; then
  print_warn "Could not fetch the expected checksum from GitHub"
  print_dim "Proceeding, but this download could not be verified."
elif [ "$EXPECTED_SHA" = "$ACTUAL_SHA" ]; then
  print_ok "Checksum verified"
else
  print_err "Checksum mismatch, refusing to install"
  print_dim "expected: $EXPECTED_SHA"
  print_dim "actual:   $ACTUAL_SHA"
  print_dim "The file may be corrupt or tampered with. Aborting."
  exit 1
fi

_sudo() { command -v sudo >/dev/null 2>&1 && sudo "$@" || "$@"; }

case "$INSTALL_METHOD" in

  dmg)
    MOUNT_POINT="$(mktemp -d)"
    hdiutil attach -quiet -nobrowse -mountpoint "$MOUNT_POINT" "$TMP_FILE"

    APP_SRC="$(find "$MOUNT_POINT" -maxdepth 1 -name '*.app' | head -1)"
    if [ -z "$APP_SRC" ]; then
      hdiutil detach -quiet "$MOUNT_POINT" || true
      print_err "Could not find .app bundle inside the DMG"
      exit 1
    fi

    DEST="/Applications/Kursal.app"
    [ -d "$DEST" ] && rm -rf "$DEST"
    cp -R "$APP_SRC" "$DEST"
    hdiutil detach -quiet "$MOUNT_POINT" || true

    xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

    print_ok "Installed to $DEST"
    ;;

  deb)
    _sudo dpkg -i "$TMP_FILE" >/dev/null
    print_ok "Installed via dpkg"
    ;;

  rpm)
    _sudo rpm -U --quiet "$TMP_FILE"
    print_ok "Installed via rpm"
    ;;

  arch)
    if ! command -v pacman >/dev/null 2>&1; then
      print_err "pacman is required to install the Arch package"
      exit 1
    fi
    _sudo pacman -U --noconfirm "$TMP_FILE" >/dev/null
    print_ok "Installed via pacman"
    ;;

  appimage)
    mkdir -p "$KURSAL_BIN_DIR"
    DEST="$KURSAL_BIN_DIR/kursal"
    cp "$TMP_FILE" "$DEST"
    chmod +x "$DEST"
    print_ok "Installed to $DEST"

    APPS_DIR="$HOME/.local/share/applications"
    DATA_DIR="$HOME/.local/share/kursal"
    mkdir -p "$APPS_DIR" "$DATA_DIR"

    (cd "$TMP_DIR" && "$DEST" --appimage-extract '*.png' >/dev/null 2>&1) || true
    ICON_SRC="$(find "$TMP_DIR/squashfs-root" -maxdepth 1 -name '*.png' -type f 2>/dev/null | head -1)"

    if [ -n "$ICON_SRC" ]; then
      cp "$ICON_SRC" "$DATA_DIR/icon.png"
      ICON="$DATA_DIR/icon.png"
    else
      ICON="application-x-executable"
    fi

    cat > "$APPS_DIR/kursal.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Kursal
Comment=Peer-to-peer, end-to-end encrypted messaging that puts you in control.
Exec=$DEST %u
Icon=$ICON
Terminal=false
Categories=Network;InstantMessaging;
MimeType=application/octet-stream;x-scheme-handler/kursal;
StartupWMClass=kursal
EOF
    chmod 644 "$APPS_DIR/kursal.desktop"

    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true

    print_ok "Registered in the application menu"

    if ! echo ":$PATH:" | grep -q ":$KURSAL_BIN_DIR:"; then
      printf "\n"
      print_warn "$KURSAL_BIN_DIR is not in your PATH"
      print_dim "Add this to your shell config (~/.bashrc, etc.):"
      printf "\n    ${bold}export PATH=\"\$HOME/.local/bin:\$PATH\"${r}\n"
    fi
    ;;

esac


printf "\n"
printf "  ${bold}${green}Kursal installed successfully!${r}\n"
printf "\n"

if [ "$PLATFORM" = "macos" ]; then
  print_dim "Launch it from Applications, or:"
  printf "    ${bold}open /Applications/Kursal.app${r}\n"
else
  print_dim "Launch it from your application menu, or:"
  printf "    ${bold}kursal${r}\n"
fi

printf "\n  ${dim}Having issues? https://kursal.chat/issues${r}\n\n"