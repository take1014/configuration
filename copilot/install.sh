#!/bin/bash
set -euo pipefail

# Install GitHub Copilot CLI (`copilot`) with npm, plus Node.js if needed (Linux / macOS / WSL)
# Usage:
#   ./install.sh          # install Node.js (only if node 22+ is missing) and the Copilot CLI (only if not installed)
#   ./install.sh --help   # show usage
# - Node.js 22+ (required by @github/copilot): latest LTS from nodejs.org into ~/.local/opt (no sudo), SHA-256 checked.
#   Layout: ~/.local/opt/node-<ver>-<platform>, linked as ~/.local/opt/node; bin links in ~/.local/bin.
#   An older node (e.g. from apt) is left as is; ~/.local/bin comes first in PATH.
# - Copilot CLI: npm install -g --prefix ~/.local @github/copilot (no sudo); the command lands in ~/.local/bin.
# - ~/.local/bin is added to PATH in ~/.bashrc / ~/.zshrc (only if missing).
# - WSL: Windows commands under /mnt/ (e.g. a Windows node, npm or copilot on the appended Windows PATH)
#   are ignored, so the Linux versions are installed.

usage() {
    cat <<'USAGE'
Usage: ./install.sh [-h|--help]

  (no option)  install Node.js 22+ (only if missing) and GitHub Copilot CLI (only if not installed) into ~/.local
  -h, --help   show this help

Upgrade the CLI later with: copilot update  (or:
  npm install -g --prefix ~/.local @github/copilot@latest)
USAGE
}

for arg in "$@"; do
    case "$arg" in
        -h|--help) usage; exit 0 ;;
        *)         echo "[ERROR] unknown option: $arg" >&2; usage >&2; exit 1 ;;
    esac
done

NODE_MIN_MAJOR=22
BIN_DIR="$HOME/.local/bin"
OPT_DIR="$HOME/.local/opt"

IS_WSL=0
if [ "$(uname -s)" = Linux ] && grep -qi microsoft /proc/version 2>/dev/null; then
    IS_WSL=1
fi

# find_cmd <command>
#   Print the first <command> found on PATH (~/.local/bin first), skipping Windows commands under /mnt/ on WSL.
find_cmd() {
    local p
    while IFS= read -r p; do
        if [ "$IS_WSL" -eq 1 ] && [[ "$p" == /mnt/* ]]; then
            continue
        fi
        printf '%s\n' "$p"
        return 0
    done < <(PATH="$BIN_DIR:$PATH" type -aP "$1" 2>/dev/null || true)
    return 1
}

ensure_curl() {
    command -v curl >/dev/null 2>&1 && return 0
    if command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update
        sudo apt-get install -y curl
    else
        echo "[ERROR] curl not found. Install it and re-run." >&2
        exit 1
    fi
}

# install_node
#   Install the latest Node.js LTS from nodejs.org into ~/.local/opt (no sudo), unless node 22+ exists.
#   Returns non-zero if no usable node is available afterwards.
install_node() {
    echo "== Node.js (for GitHub Copilot CLI) =="
    local os arch platform ver file tmp sum b node_cmd node_ver node_major
    node_cmd="$(find_cmd node || true)"
    if [ -n "$node_cmd" ]; then
        node_ver="$("$node_cmd" --version 2>/dev/null || true)"
        node_major="${node_ver#v}"
        node_major="${node_major%%.*}"
        if [[ "$node_major" =~ ^[0-9]+$ ]] && [ "$node_major" -ge "$NODE_MIN_MAJOR" ]; then
            echo "already installed: node $node_ver  ($node_cmd)"
            return 0
        fi
        echo "[WARN] node ${node_ver:-(unknown version)} at $node_cmd is older than v$NODE_MIN_MAJOR," \
            "which GitHub Copilot CLI needs; installing the LTS into $OPT_DIR." >&2
    fi
    ensure_curl
    case "$(uname -s)" in
        Linux)  os=linux ;;
        Darwin) os=darwin ;;
        *) echo "[WARN] $(uname -s) is not supported; skipping Node.js install." >&2; return 1 ;;
    esac
    case "$(uname -m)" in
        x86_64)        arch=x64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) echo "[WARN] $(uname -m) is not supported; skipping Node.js install (64-bit OS required)." >&2
           return 1 ;;
    esac
    platform="$os-$arch"
    # ln -sfn would create the link inside a real directory instead of replacing it
    if [ -e "$OPT_DIR/node" ] && [ ! -L "$OPT_DIR/node" ]; then
        echo "[WARN] $OPT_DIR/node exists and is not a symlink; skipping Node.js install (remove it and re-run)." >&2
        return 1
    fi

    tmp="$(mktemp -d)"
    # index.json lists one release per line, newest first; LTS releases have "lts":"<codename>"
    # (downloaded to a file first, so an early-exiting grep cannot fail the pipeline via SIGPIPE)
    ver=""
    if curl -fsSL -o "$tmp/index.json" https://nodejs.org/dist/index.json; then
        ver="$(grep -m1 '"lts":"' "$tmp/index.json" | sed -E 's/.*"version":"(v[0-9.]+)".*/\1/' || true)"
    fi
    if ! printf '%s' "$ver" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
        echo "[WARN] could not determine the Node.js LTS version; skipping Node.js install." >&2
        rm -rf "$tmp"
        return 1
    fi
    file="node-$ver-$platform.tar.gz"

    if ! curl -fsSL -o "$tmp/$file" "https://nodejs.org/dist/$ver/$file" \
        || ! curl -fsSL -o "$tmp/SHASUMS256.txt" "https://nodejs.org/dist/$ver/SHASUMS256.txt"; then
        echo "[WARN] failed to download Node.js $ver; skipping Node.js install." >&2
        rm -rf "$tmp"
        return 1
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        sum="$(sha256sum "$tmp/$file" | cut -d' ' -f1)"
    elif command -v shasum >/dev/null 2>&1; then
        sum="$(shasum -a 256 "$tmp/$file" | cut -d' ' -f1)"
    else
        echo "[WARN] sha256sum / shasum not found; skipping Node.js install." >&2
        rm -rf "$tmp"
        return 1
    fi
    if ! grep -qxF "$sum  $file" "$tmp/SHASUMS256.txt"; then
        echo "[WARN] checksum mismatch for $file; skipping Node.js install." >&2
        rm -rf "$tmp"
        return 1
    fi

    if ! mkdir -p "$OPT_DIR" "$BIN_DIR" || ! tar -xzf "$tmp/$file" -C "$OPT_DIR"; then
        echo "[WARN] failed to extract $file into $OPT_DIR; skipping Node.js install." >&2
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
    if ! ln -sfn "$OPT_DIR/node-$ver-$platform" "$OPT_DIR/node"; then
        echo "[WARN] failed to link $OPT_DIR/node; skipping Node.js install." >&2
        return 1
    fi
    for b in node npm npx corepack; do
        [ -e "$OPT_DIR/node/bin/$b" ] || continue
        # Never overwrite a real file that this script did not create
        if [ -e "$BIN_DIR/$b" ] && [ ! -L "$BIN_DIR/$b" ]; then
            echo "[WARN] $BIN_DIR/$b exists and is not a symlink; not linking it." >&2
        elif ! ln -sfn "$OPT_DIR/node/bin/$b" "$BIN_DIR/$b"; then
            echo "[WARN] failed to link $BIN_DIR/$b" >&2
        fi
    done
    echo "installed: node $ver  ($OPT_DIR/node-$ver-$platform)"
}

# add_local_bin_to_path
#   Add ~/.local/bin to PATH (only if not already set)
#   .bashrc: always on Linux, on macOS only if it exists; .zshrc: if zsh is installed or the file exists
add_local_bin_to_path() {
    local rc
    for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
        case "$rc" in
            */.bashrc) [ "$(uname -s)" != Darwin ] || [ -f "$rc" ] || continue ;;
            */.zshrc)  command -v zsh >/dev/null 2>&1 || [ -f "$rc" ] || continue ;;
        esac
        if ! grep -q '\.local/bin' "$rc" 2>/dev/null; then
            echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$rc"
            echo "updated: $rc  (PATH)"
        fi
    done
}

install_copilot() {
    echo "== GitHub Copilot CLI =="
    local copilot_cmd npm_cmd
    copilot_cmd="$(find_cmd copilot || true)"
    if [ -n "$copilot_cmd" ]; then
        echo "already installed: copilot  ($copilot_cmd)"
        echo "  upgrade: copilot update"
        return 0
    fi
    if ! install_node; then
        echo "[ERROR] Node.js $NODE_MIN_MAJOR+ is required; install it and re-run." >&2
        exit 1
    fi
    npm_cmd="$(find_cmd npm || true)"
    if [ -z "$npm_cmd" ]; then
        echo "[ERROR] npm not found; install Node.js $NODE_MIN_MAJOR+ and re-run." >&2
        exit 1
    fi
    mkdir -p "$BIN_DIR"
    # ~/.local/bin first in PATH, so the npm and node installed above are used together.
    # npm_config_ignore_scripts=false: the package's install scripts must run even if ~/.npmrc disables them.
    if ! PATH="$BIN_DIR:$PATH" npm_config_ignore_scripts=false \
        "$npm_cmd" install -g --prefix "$HOME/.local" @github/copilot; then
        echo "[ERROR] failed to install @github/copilot" >&2
        exit 1
    fi
    echo "installed: copilot  ($BIN_DIR/copilot)"
}

install_copilot
add_local_bin_to_path

echo "Done. Open a new shell, run 'copilot' and sign in with /login."
