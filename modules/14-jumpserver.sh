#!/usr/bin/env bash
# Company PAM (JumpServer):
#   - JumpServer Client 4.1.2 (handles the portal's jms:// "Connect" links and
#     opens SSH sessions in a local terminal, RDP in xfreerdp)
#   - `ssh pam`  -> JumpServer's SSH gateway (default port 2222), menu of your servers
#   - rofi entries "JumpServer SSH" and "JumpServer Client"
#
# Your PAM address and username are NOT stored in this repo. Put them in
# ~/.config/wi3/pam.env (or pass them as environment variables):
#     PAM_HOST=pam.example.com
#     PAM_USER=your.username
#     PAM_SSH_PORT=2222        # optional
# If you use ~/vless-tun.sh, add the PAM's IP range to its DIRECT_CIDRS.
set -euo pipefail
source "$ROOT/lib/common.sh"

PAM_ENV="${XDG_CONFIG_HOME:-$HOME/.config}/wi3/pam.env"
# shellcheck disable=SC1090
[[ -f $PAM_ENV ]] && source "$PAM_ENV"
[[ -n ${PAM_HOST:-} && -n ${PAM_USER:-} ]] ||
  die "Set PAM_HOST and PAM_USER in $PAM_ENV (see the top of this module)"
PAM_SSH_PORT="${PAM_SSH_PORT:-2222}"
JMS_VERSION=4.1.2
JMS_SHA256=e7bd41111eb9d3cd59e46fd51f8dd63a6ad336f8c8a15391c6f496036a1f167b
APPS="$HOME/.local/share/applications"

# --- client + RDP viewer ---------------------------------------------------------
apt_install libwebkit2gtk-4.1-0 libayatana-appindicator3-1 libgtk-3-0 \
            freerdp3-x11 openssh-client ca-certificates curl

if [[ "$(dpkg-query -W -f='${Version}' jump-server-client 2>/dev/null)" == "$JMS_VERSION" ]]; then
  info "JumpServer Client $JMS_VERSION already installed"
else
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  deb="$tmp/JumpServerClient_${JMS_VERSION}_amd64.deb"
  info "Downloading JumpServer Client $JMS_VERSION"
  # (a JumpServer's own /download/ page redirects here too)
  curl -fsSL -C - --retry 5 --retry-delay 3 --speed-limit 1024 --speed-time 60 \
    -o "$deb" "https://static.jumpserver.org/download/public/JumpServerClient_${JMS_VERSION}_amd64.deb"
  echo "$JMS_SHA256  $deb" | sha256sum -c --quiet - || die "JumpServer Client download damaged (checksum mismatch)"
  sudo apt-get install -y --no-install-recommends "$deb"
  ok "JumpServer Client $JMS_VERSION installed"
fi

# --- wrapper, xfreerdp name, terminal ----------------------------------------------
link_file "$ROOT/bin/jumpserver-client" "$HOME/.local/bin/jumpserver-client"
# the client's "xfreerdp" option expects that name; Ubuntu ships xfreerdp3
link_file /usr/bin/xfreerdp3 "$HOME/.local/bin/xfreerdp"
# On Linux the client opens SSH sessions with x-terminal-emulator -> use alacritty
if [[ -x /usr/bin/alacritty ]]; then
  sudo update-alternatives --install /usr/bin/x-terminal-emulator x-terminal-emulator /usr/bin/alacritty 60 >/dev/null
  sudo update-alternatives --set x-terminal-emulator /usr/bin/alacritty >/dev/null
  ok "x-terminal-emulator -> alacritty"
fi

# --- jms:// handler + rofi entries ---------------------------------------------------
# (the packaged .desktop has no %u, so portal links would not reach the client)
mkdir -p "$APPS"
cat > "$APPS/JumpServerClient.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=JumpServer Client
Comment=Company PAM ($PAM_HOST)
Exec=$HOME/.local/bin/jumpserver-client %u
Icon=JumpServerClient
StartupWMClass=JumpServerClient
Categories=Network;RemoteAccess;
MimeType=x-scheme-handler/jms;
Terminal=false
EOF
cat > "$APPS/jumpserver-ssh.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=JumpServer SSH
Comment=SSH to the company PAM ($PAM_USER@$PAM_HOST:$PAM_SSH_PORT)
Exec=alacritty --title "JumpServer" -e ssh pam
Icon=utilities-terminal
Categories=Network;RemoteAccess;
Terminal=false
EOF
xdg-mime default JumpServerClient.desktop x-scheme-handler/jms
update-desktop-database "$APPS" 2>/dev/null || true
ok "jms:// links -> JumpServer Client"

# --- ssh pam -------------------------------------------------------------------------
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
cfg="$HOME/.ssh/config"; touch "$cfg"; chmod 600 "$cfg"
begin="# >>> setup-i3-environment: jumpserver >>>"; end="# <<< setup-i3-environment: jumpserver <<<"
block="$begin
Host pam
    HostName $PAM_HOST
    Port $PAM_SSH_PORT
    User $PAM_USER
    ServerAliveInterval 30
    ServerAliveCountMax 4
$end"
python3 - "$cfg" "$begin" "$end" "$block" <<'PY'
import sys, re
path, begin, end, block = sys.argv[1:]
s = open(path).read()
pat = re.compile(re.escape(begin) + r".*?" + re.escape(end), re.S)
s = pat.sub(lambda _: block, s) if pat.search(s) else (s.rstrip("\n") + "\n\n" + block + "\n").lstrip("\n")
open(path, "w").write(s)
PY
ok "~/.ssh/config: 'ssh pam' -> $PAM_USER@$PAM_HOST:$PAM_SSH_PORT"
