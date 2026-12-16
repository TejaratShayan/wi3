#!/usr/bin/env bash
# Kubernetes client tools:
#   kubectl  official release binary (checksum-verified) -> ~/.local/bin
#   k9s      terminal UI for clusters (checksum-verified) -> ~/.local/bin
#   kube-import  merge kubeconfigs (e.g. from Freelens on Windows) into ~/.kube/config
# Clusters: run `kube-import --freelens` once (or set KUBE_IMPORT_FREELENS=1).
# Versions: KUBECTL_VERSION=v1.37.0 K9S_VERSION=v0.60.0 ./install.sh 15-kubernetes
set -euo pipefail
source "$ROOT/lib/common.sh"

KUBECTL_VERSION="${KUBECTL_VERSION:-v1.37.0}"
K9S_VERSION="${K9S_VERSION:-v0.60.0}"
BIN="$HOME/.local/bin"; mkdir -p "$BIN"
apt_install ca-certificates curl tar

case "$(uname -m)" in
  x86_64)  ARCH=amd64 ;;
  aarch64) ARCH=arm64 ;;
  *) die "Unsupported architecture $(uname -m)" ;;
esac
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
dl() { curl -fsSL -C - --retry 5 --retry-delay 3 --speed-limit 1024 --speed-time 60 -o "$1" "$2"; }

# --- kubectl ---------------------------------------------------------------------
have="$("$BIN/kubectl" version --client -o json 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["clientVersion"]["gitVersion"])' 2>/dev/null || true)"
if [[ $have == "$KUBECTL_VERSION" ]]; then
  info "kubectl $KUBECTL_VERSION already installed"
else
  U="https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/$ARCH"
  info "Downloading kubectl $KUBECTL_VERSION"
  dl "$tmp/kubectl" "$U/kubectl"
  dl "$tmp/kubectl.sha256" "$U/kubectl.sha256"
  echo "$(cat "$tmp/kubectl.sha256")  $tmp/kubectl" | sha256sum -c --quiet - || die "kubectl download damaged (checksum mismatch)"
  install -m 755 "$tmp/kubectl" "$BIN/kubectl"
  ok "kubectl $KUBECTL_VERSION installed"
fi

# --- k9s -------------------------------------------------------------------------
if [[ "$("$BIN/k9s" version -s 2>/dev/null | awk '/Version/{print $2}')" == "$K9S_VERSION" ]]; then
  info "k9s $K9S_VERSION already installed"
else
  A="k9s_Linux_${ARCH}.tar.gz"
  U="https://github.com/derailed/k9s/releases/download/$K9S_VERSION"
  info "Downloading k9s $K9S_VERSION"
  dl "$tmp/$A" "$U/$A"
  dl "$tmp/checksums.sha256" "$U/checksums.sha256"
  (cd "$tmp" && grep " $A\$" checksums.sha256 | sha256sum -c --quiet -) || die "k9s download damaged (checksum mismatch)"
  tar -xzf "$tmp/$A" -C "$tmp" k9s
  install -m 755 "$tmp/k9s" "$BIN/k9s"
  ok "k9s $K9S_VERSION installed"
fi

# --- kube-import + clusters --------------------------------------------------------
link_file "$ROOT/bin/kube-import" "$BIN/kube-import"
if [[ ${KUBE_IMPORT_FREELENS:-0} == 1 ]]; then
  "$BIN/kube-import" --freelens
elif [[ ! -s $HOME/.kube/config ]]; then
  warn "No ~/.kube/config yet: run 'kube-import --freelens' (or kube-import <file>)"
fi
