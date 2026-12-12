#!/bin/sh
# Nectar install script
# Usage: curl -fsSL https://buildnectar.com/install.sh | sh

set -e

REPO="HibiscusConsulting/nectar-lang"
INSTALL_DIR="${NECTAR_INSTALL_DIR:-$HOME/.nectar/bin}"

# Detect OS and architecture
detect_platform() {
    OS="$(uname -s)"
    ARCH="$(uname -m)"

    case "$OS" in
        Linux)  OS="unknown-linux-gnu" ;;
        Darwin) OS="apple-darwin" ;;
        MINGW*|MSYS*|CYGWIN*)
            echo "On Windows, download the .zip from https://github.com/${REPO}/releases/latest"
            exit 1 ;;
        *) echo "Error: unsupported OS: $OS"; exit 1 ;;
    esac

    case "$ARCH" in
        x86_64|amd64) ARCH="x86_64" ;;
        aarch64|arm64) ARCH="aarch64" ;;
        *) echo "Error: unsupported architecture: $ARCH"; exit 1 ;;
    esac

    PLATFORM="${ARCH}-${OS}"
}

# Get latest version from GitHub
get_latest_version() {
    VERSION=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')
    if [ -z "$VERSION" ]; then
        echo "Error: could not determine latest version"
        exit 1
    fi
}

main() {
    echo "Installing Nectar..."
    echo ""

    detect_platform
    get_latest_version

    ARCHIVE="nectar-${VERSION}-${PLATFORM}.tar.gz"
    URL="https://github.com/${REPO}/releases/download/${VERSION}/${ARCHIVE}"

    echo "  Platform: ${PLATFORM}"
    echo "  Version:  ${VERSION}"
    echo "  URL:      ${URL}"
    echo ""

    # Create install directory
    mkdir -p "$INSTALL_DIR"

    # Download and extract
    TMPDIR=$(mktemp -d)
    trap "rm -rf $TMPDIR" EXIT

    echo "Downloading..."
    curl -fsSL "$URL" -o "$TMPDIR/$ARCHIVE"

    # Verify against the release's checksum file when a sha256 tool is present
    if command -v shasum >/dev/null 2>&1; then SHA="shasum -a 256"
    elif command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"
    else SHA=""; fi
    if [ -n "$SHA" ] && curl -fsSL "https://github.com/${REPO}/releases/download/${VERSION}/SHA256SUMS" -o "$TMPDIR/SHA256SUMS"; then
        EXPECTED=$(grep " ${ARCHIVE}\$" "$TMPDIR/SHA256SUMS" | cut -d' ' -f1)
        ACTUAL=$($SHA "$TMPDIR/$ARCHIVE" | cut -d' ' -f1)
        if [ -z "$EXPECTED" ] || [ "$EXPECTED" != "$ACTUAL" ]; then
            echo "Error: checksum mismatch for ${ARCHIVE}"
            exit 1
        fi
        echo "Checksum verified."
    fi

    echo "Extracting..."
    tar xzf "$TMPDIR/$ARCHIVE" -C "$INSTALL_DIR"
    chmod +x "$INSTALL_DIR/nectar"

    echo ""
    echo "Nectar ${VERSION} installed to ${INSTALL_DIR}/nectar"
    echo ""

    # Check if install dir is on PATH
    case ":$PATH:" in
        *":$INSTALL_DIR:"*) ;;
        *)
            echo "Add Nectar to your PATH by adding this to your shell profile:"
            echo ""
            SHELL_NAME=$(basename "$SHELL")
            case "$SHELL_NAME" in
                zsh)  echo "  echo 'export PATH=\"\$HOME/.nectar/bin:\$PATH\"' >> ~/.zshrc" ;;
                bash) echo "  echo 'export PATH=\"\$HOME/.nectar/bin:\$PATH\"' >> ~/.bashrc" ;;
                fish) echo "  set -Ux fish_user_paths \$HOME/.nectar/bin \$fish_user_paths" ;;
                *)    echo "  export PATH=\"\$HOME/.nectar/bin:\$PATH\"" ;;
            esac
            echo ""
            echo "Then restart your shell or run: export PATH=\"\$HOME/.nectar/bin:\$PATH\""
            ;;
    esac

    echo ""
    echo "Get started:"
    echo "  nectar new my-app"
    echo "  cd my-app"
    echo "  nectar dev"
    echo ""
}

main
