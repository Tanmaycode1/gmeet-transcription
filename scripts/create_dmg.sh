#!/bin/bash
# Create a distributable DMG for AudioCap
# This script builds the app, bundles dependencies, and creates an installer DMG

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="AudioCap"
BUILD_DIR="$PROJECT_ROOT/build"
DMG_DIR="$BUILD_DIR/dmg"
DMG_NAME="${APP_NAME}_Installer"
VERSION="1.0.0"

echo "🚀 Creating AudioCap DMG Installer..."
echo ""

# Clean previous builds
echo "🧹 Cleaning previous builds..."
rm -rf "$DMG_DIR"
mkdir -p "$DMG_DIR"

# Build the app
echo "🔨 Building AudioCap..."
cd "$PROJECT_ROOT/AudioCap"
xcodebuild -project AudioCap.xcodeproj \
    -scheme AudioCap \
    -configuration Release \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    build

# Find the built app bundle
echo "🔍 Locating built app..."
APP_BUNDLE=$(find "$BUILD_DIR/DerivedData" -name "$APP_NAME.app" -type d | head -1)

if [ -z "$APP_BUNDLE" ]; then
    # Try alternative locations
    APP_BUNDLE=$(find "$BUILD_DIR" -name "$APP_NAME.app" -type d | head -1)
fi

if [ -z "$APP_BUNDLE" ] || [ ! -d "$APP_BUNDLE" ]; then
    echo "❌ Error: App bundle not found"
    echo "   Searched in: $BUILD_DIR"
    exit 1
fi

echo "✅ App built successfully: $APP_BUNDLE"

# Create DMG structure
echo "📦 Creating DMG structure..."
mkdir -p "$DMG_DIR/Scripts"

# Copy app
echo "📋 Copying app bundle..."
cp -R "$APP_BUNDLE" "$DMG_DIR/"

# Create installer app (macOS app bundle that runs setup)
echo "🔧 Creating installer app..."
mkdir -p "$DMG_DIR/Install Dependencies.app/Contents/MacOS"
cat > "$DMG_DIR/Install Dependencies.app/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>installer</string>
    <key>CFBundleIdentifier</key>
    <string>com.audiocap.installer</string>
    <key>CFBundleName</key>
    <string>Install Dependencies</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
</dict>
</plist>
EOF

cat > "$DMG_DIR/Install Dependencies.app/Contents/MacOS/installer" << 'INSTALLER_SCRIPT'
#!/bin/bash
# Installer script for AudioCap dependencies

APP_DIR="/Applications/AudioCap.app"
INSTALL_DIR="$HOME/audiocap"

# Get the DMG mount point (where this script is running from)
# Find the directory containing this app bundle
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUNDLE_DIR="$(cd "$(dirname "$(dirname "$(dirname "$SCRIPT_DIR")")")" && pwd)"
DMG_MOUNT="$BUNDLE_DIR"

# Auto-remove quarantine attributes (fixes "cannot open" errors)
echo "Removing security restrictions..."
xattr -cr "$DMG_MOUNT/Install Dependencies.app" 2>/dev/null || true
xattr -cr "$DMG_MOUNT/AudioCap.app" 2>/dev/null || true
xattr -cr "$DMG_MOUNT/Scripts" 2>/dev/null || true

# Create install directory
mkdir -p "$INSTALL_DIR"

# Show dialog
osascript << 'APPLESCRIPT'
display dialog "AudioCap Installer

This will install:
• ffmpeg (required for transcription)
• Python dependencies (whisper, torch, etc.)
• PortAudio (for microphone recording)
• AudioCap application files

Click OK to continue." buttons {"Cancel", "Install"} default button "Install" with icon note
if button returned of result is "Cancel" then
    error number -128
end if
APPLESCRIPT

# Check for Homebrew - try multiple methods
BREW_FOUND=false
BREW_PATH=""

# Method 1: Check if brew command is in PATH
if command -v brew &> /dev/null; then
    BREW_FOUND=true
    BREW_PATH=$(which brew)
    echo "✅ Found Homebrew in PATH: $BREW_PATH"
# Method 2: Check common Homebrew locations
elif [ -f "/opt/homebrew/bin/brew" ]; then
    BREW_FOUND=true
    BREW_PATH="/opt/homebrew/bin/brew"
    export PATH="/opt/homebrew/bin:$PATH"
    echo "✅ Found Homebrew at: $BREW_PATH"
elif [ -f "/usr/local/bin/brew" ]; then
    BREW_FOUND=true
    BREW_PATH="/usr/local/bin/brew"
    export PATH="/usr/local/bin:$PATH"
    echo "✅ Found Homebrew at: $BREW_PATH"
fi

if [ "$BREW_FOUND" = false ]; then
    # Ask user if they want to install Homebrew
    RESPONSE=$(osascript << 'APPLESCRIPT'
    set response to display dialog "Homebrew is not installed.

Homebrew is required to install:
• ffmpeg (essential for transcription)
• PortAudio (for microphone recording)

Would you like to install Homebrew?" buttons {"Cancel", "Install Homebrew"} default button "Install Homebrew" with icon note
    return button returned of result
APPLESCRIPT
    )
    
    if [ "$RESPONSE" = "Install Homebrew" ]; then
        # Open Homebrew installation page
        open "https://brew.sh"
        osascript -e 'display dialog "Please install Homebrew from the website that just opened, then run this installer again." buttons {"OK"} with icon note'
        exit 0
    else
        osascript -e 'display dialog "Homebrew is required to install dependencies.

Please install Homebrew from https://brew.sh and run this installer again." buttons {"OK"} with icon stop'
        exit 1
    fi
fi

# Homebrew is available - install dependencies
echo "Installing required dependencies via Homebrew..."

# Use the found brew path
BREW_CMD="$BREW_PATH"
if [ -z "$BREW_CMD" ]; then
    BREW_CMD="brew"
fi

# Install ffmpeg (required by Whisper)
if ! command -v ffmpeg &> /dev/null && [ ! -f "/opt/homebrew/bin/ffmpeg" ] && [ ! -f "/usr/local/bin/ffmpeg" ]; then
    echo "Installing ffmpeg (required for audio transcription)..."
    if "$BREW_CMD" install ffmpeg 2>&1 | tee /tmp/ffmpeg_install.log; then
        echo "✅ ffmpeg installed successfully"
    else
        osascript -e 'display dialog "Failed to install ffmpeg. Please check the error and try manually: brew install ffmpeg" buttons {"OK"} with icon stop'
        exit 1
    fi
else
    echo "✅ ffmpeg is already installed"
fi

# Verify ffmpeg is available (check both PATH and common locations)
FFMPEG_FOUND=false
if command -v ffmpeg &> /dev/null; then
    FFMPEG_FOUND=true
    echo "✅ ffmpeg found in PATH"
elif [ -f "/opt/homebrew/bin/ffmpeg" ]; then
    FFMPEG_FOUND=true
    export PATH="/opt/homebrew/bin:$PATH"
    echo "✅ ffmpeg found at /opt/homebrew/bin/ffmpeg"
elif [ -f "/usr/local/bin/ffmpeg" ]; then
    FFMPEG_FOUND=true
    export PATH="/usr/local/bin:$PATH"
    echo "✅ ffmpeg found at /usr/local/bin/ffmpeg"
fi

if [ "$FFMPEG_FOUND" = false ]; then
    osascript -e 'display dialog "ffmpeg installation failed or ffmpeg not found in PATH.

Please try installing manually:
brew install ffmpeg

Then run this installer again." buttons {"OK"} with icon stop'
    exit 1
fi

# Install PortAudio (optional, for mic recording)
PORT_AUDIO_INSTALLED=false
if pkg-config --exists portaudio-2.0 2>/dev/null; then
    PORT_AUDIO_INSTALLED=true
    echo "✅ PortAudio is already installed"
elif [ -f "/opt/homebrew/lib/libportaudio.dylib" ] || [ -f "/usr/local/lib/libportaudio.dylib" ]; then
    PORT_AUDIO_INSTALLED=true
    echo "✅ PortAudio is already installed"
else
    echo "Installing PortAudio (optional, for microphone recording)..."
    if "$BREW_CMD" install portaudio 2>&1 | tee /tmp/portaudio_install.log; then
        PORT_AUDIO_INSTALLED=true
        echo "✅ PortAudio installed successfully"
    else
        echo "⚠️  Failed to install PortAudio (optional - system audio will still work)"
    fi
fi

# Check for Python 3
PYTHON_FOUND=false
PYTHON_CMD=""

# Check for python3 in PATH
if command -v python3 &> /dev/null; then
    PYTHON_FOUND=true
    PYTHON_CMD="python3"
    PYTHON_VERSION=$("$PYTHON_CMD" --version 2>&1)
    echo "✅ Found Python: $PYTHON_VERSION"
# Check common Python locations
elif [ -f "/usr/bin/python3" ]; then
    PYTHON_FOUND=true
    PYTHON_CMD="/usr/bin/python3"
    PYTHON_VERSION=$("$PYTHON_CMD" --version 2>&1)
    echo "✅ Found Python at /usr/bin/python3: $PYTHON_VERSION"
elif [ -f "/opt/homebrew/bin/python3" ]; then
    PYTHON_FOUND=true
    PYTHON_CMD="/opt/homebrew/bin/python3"
    PYTHON_VERSION=$("$PYTHON_CMD" --version 2>&1)
    echo "✅ Found Python at /opt/homebrew/bin/python3: $PYTHON_VERSION"
fi

if [ "$PYTHON_FOUND" = false ]; then
    osascript -e 'display dialog "Python 3 is required but not found.

Python 3 is usually pre-installed on macOS. If missing, you can:
1. Install from python.org
2. Install via Homebrew: brew install python3

Then run this installer again." buttons {"OK"} with icon stop'
    exit 1
fi

# Verify Python version (need 3.7+)
PYTHON_MAJOR=$("$PYTHON_CMD" -c "import sys; print(sys.version_info.major)" 2>/dev/null)
PYTHON_MINOR=$("$PYTHON_CMD" -c "import sys; print(sys.version_info.minor)" 2>/dev/null)

if [ -z "$PYTHON_MAJOR" ] || [ "$PYTHON_MAJOR" -lt 3 ] || ([ "$PYTHON_MAJOR" -eq 3 ] && [ "$PYTHON_MINOR" -lt 7 ]); then
    osascript -e 'display dialog "Python 3.7 or later is required.

Your Python version may be too old. Please update Python and run this installer again." buttons {"OK"} with icon stop'
    exit 1
fi

# Copy Python scripts to ~/audiocap/ (not in a subdirectory)
echo "Copying Python scripts..."
cp "$DMG_MOUNT/Scripts/transcribe_audio.py" "$INSTALL_DIR/"
cp "$DMG_MOUNT/Scripts/record.py" "$INSTALL_DIR/" 2>/dev/null || true
cp "$DMG_MOUNT/Scripts/requirements.txt" "$INSTALL_DIR/" 2>/dev/null || true
chmod +x "$INSTALL_DIR/transcribe_audio.py"
[ -f "$INSTALL_DIR/record.py" ] && chmod +x "$INSTALL_DIR/record.py" || true

# Create venv and install dependencies
echo "Setting up Python environment..."
cd "$INSTALL_DIR"
"$PYTHON_CMD" -m venv venv || {
    osascript -e 'display dialog "Failed to create Python virtual environment.

Please ensure Python 3 is properly installed." buttons {"OK"} with icon stop'
    exit 1
}

source venv/bin/activate

# Upgrade pip
echo "Upgrading pip..."
"$PYTHON_CMD" -m pip install --upgrade pip --quiet || {
    echo "⚠️  Warning: Failed to upgrade pip, continuing anyway..."
}

# Install dependencies
echo "Installing Python dependencies (this may take a few minutes)..."
"$PYTHON_CMD" -m pip install openai-whisper torch torchaudio --quiet || {
    osascript -e 'display dialog "Failed to install Python dependencies.

Please check your internet connection and try again.

You can also install manually:
cd ~/audiocap
source venv/bin/activate
pip install openai-whisper torch torchaudio" buttons {"OK"} with icon stop'
    exit 1
}

echo "✅ Python dependencies installed successfully"

# Copy app to Applications
echo "Installing AudioCap app..."
if [ -d "$APP_DIR" ]; then
    rm -rf "$APP_DIR"
fi
cp -R "$DMG_MOUNT/AudioCap.app" "$APP_DIR"

# Create logs directory
mkdir -p "$INSTALL_DIR"
touch "$INSTALL_DIR/logs.txt"

# Success message
osascript << 'SUCCESS'
display dialog "Installation Complete!

AudioCap has been installed to:
/Applications/AudioCap.app

Python scripts are in:
~/audiocap/

Click OK to launch AudioCap." buttons {"OK"} default button "OK" with icon note
SUCCESS

# Launch the app
open "$APP_DIR"

exit 0
INSTALLER_SCRIPT

chmod +x "$DMG_DIR/Install Dependencies.app/Contents/MacOS/installer"

# Copy Python scripts to DMG
echo "📝 Copying Python scripts..."
mkdir -p "$DMG_DIR/Scripts"
cp "$PROJECT_ROOT/transcribe_audio.py" "$DMG_DIR/Scripts/"
cp "$PROJECT_ROOT/record.py" "$DMG_DIR/Scripts/" 2>/dev/null || true
cp "$PROJECT_ROOT/requirements.txt" "$DMG_DIR/Scripts/" 2>/dev/null || true

# Create README
cat > "$DMG_DIR/README.txt" << 'README'
AudioCap Installer
==================

⚠️ IMPORTANT: If you see "cannot be opened" or "damaged" error:

⚠️⚠️⚠️ CRITICAL: If you see "cannot be opened" or "damaged" error:

METHOD 1 - Terminal (MOST RELIABLE):
1. Open Terminal (Cmd+Space, type "Terminal")
2. Copy this command and paste it:
   xattr -cr "/Volumes/AudioCap Installer"/*
3. Press Enter
4. Then open "Install Dependencies.app"

METHOD 2 - Right-Click:
1. Right-click "Install Dependencies.app" → Select "Open"
2. Click "Open" in security dialog
3. If that doesn't work, use Method 1

METHOD 3 - Fix Security.command:
1. Try double-clicking "Fix Security.command"
2. If that's also blocked, use Method 1

See TERMINAL_COMMANDS.txt for detailed instructions.

This is normal for unsigned apps on macOS.

INSTALLATION INSTRUCTIONS:
1. Right-click "Install Dependencies.app" → Select "Open"
   (Or double-click, then click "Open" if security warning appears)
2. Follow the installation prompts
3. AudioCap will be installed to /Applications/
4. Python scripts will be installed to ~/audiocap/

REQUIREMENTS:
- macOS 14.4 or later
- Homebrew (https://brew.sh) - REQUIRED for ffmpeg installation
- Python 3 (usually pre-installed on macOS)
- Internet connection (for downloading dependencies)

WHAT GETS INSTALLED:
- AudioCap application
- ffmpeg (required for Whisper transcription)
- Python virtual environment with Whisper, Torch, etc.
- PortAudio (optional, for microphone recording)
- Transcription scripts

After installation, launch AudioCap from /Applications/

For support, check ~/audiocap/logs.txt
README

# Create a simple text file with Terminal commands (can't be blocked)
cat > "$DMG_DIR/TERMINAL_COMMANDS.txt" << 'TERMINAL_INSTRUCTIONS'
═══════════════════════════════════════════════════════════════
  FIX "CANNOT OPEN" ERROR - COPY & PASTE IN TERMINAL
═══════════════════════════════════════════════════════════════

If apps show "damaged" or "cannot open", follow these steps:

STEP 1: Open Terminal
  - Press Cmd+Space, type "Terminal", press Enter

STEP 2: Copy and paste this command (one line):
───────────────────────────────────────────────────────────────
xattr -cr "/Volumes/AudioCap Installer"/*
───────────────────────────────────────────────────────────────

STEP 3: Press Enter

STEP 4: You should see no errors. Then:
  - Double-click "Install Dependencies.app"
  - Or right-click it → Open

═══════════════════════════════════════════════════════════════
ALTERNATIVE: Right-Click Method
═══════════════════════════════════════════════════════════════

1. Right-click "Install Dependencies.app"
2. Select "Open" (NOT double-click)
3. Click "Open" in the security dialog
4. App will be added to allowed apps

═══════════════════════════════════════════════════════════════
TERMINAL_COMMANDS

# Also create a .command file (may work on some systems)
cat > "$DMG_DIR/Fix Security.command" << 'FIX_SCRIPT'
#!/bin/bash
# Fix Security.command - Double-click this to remove quarantine attributes

echo "🔓 Removing security restrictions..."
echo ""

# Get the DMG mount point
DMG_MOUNT="/Volumes/AudioCap Installer"

if [ ! -d "$DMG_MOUNT" ]; then
    echo "❌ Error: AudioCap Installer DMG is not mounted"
    echo "   Please make sure the DMG is open"
    echo ""
    echo "If this doesn't work, use TERMINAL_COMMANDS.txt instead"
    read -p "Press Enter to exit..."
    exit 1
fi

# Remove quarantine from all apps
echo "Removing quarantine from Install Dependencies.app..."
xattr -cr "$DMG_MOUNT/Install Dependencies.app" 2>/dev/null

echo "Removing quarantine from AudioCap.app..."
xattr -cr "$DMG_MOUNT/AudioCap.app" 2>/dev/null

echo "Removing quarantine from Scripts..."
xattr -cr "$DMG_MOUNT/Scripts" 2>/dev/null

echo ""
echo "✅ Done! Security restrictions removed."
echo ""
echo "You can now:"
echo "  1. Double-click 'Install Dependencies.app' to start installation"
echo "  2. Or right-click it → Open"
echo ""
read -p "Press Enter to close this window..."
FIX_SCRIPT

chmod +x "$DMG_DIR/Fix Security.command"

# Create DMG
echo "💿 Creating DMG..."
DMG_PATH="$BUILD_DIR/${DMG_NAME}.dmg"
rm -f "$DMG_PATH"

hdiutil create -srcfolder "$DMG_DIR" \
    -volname "$APP_NAME Installer" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size 1g \
    "$DMG_PATH.temp.dmg"

# Mount and configure DMG
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$DMG_PATH.temp.dmg" | \
    egrep '^/dev/' | sed 1q | awk '{print $1}')

sleep 2

# Set DMG properties (try to position icons, but don't fail if it doesn't work)
echo '
   tell application "Finder"
     try
       tell disk "'"$APP_NAME Installer"'"
         open
         set current view of container window to icon view
         set toolbar visible of container window to false
         set statusbar visible of container window to false
         set the bounds of container window to {400, 100, 920, 520}
         set viewOptions to the icon view options of container window
         set arrangement of viewOptions to not arranged
         set icon size of viewOptions to 72
       try
         set position of item "'"$APP_NAME.app"'" of container window to {120, 205}
       end try
       try
         set position of item "Install Dependencies.app" of container window to {320, 205}
       end try
       try
         set position of item "TERMINAL_COMMANDS.txt" of container window to {520, 205}
       end try
       try
         set position of item "Fix Security.command" of container window to {720, 205}
       end try
       try
         set position of item "README.txt" of container window to {920, 205}
       end try
         close
         open
         update without registering applications
         delay 2
       end tell
     on error
       -- Ignore positioning errors
     end try
   end tell
' | osascript || true

chmod -Rf go-w /Volumes/"$APP_NAME Installer"
sync
sync

# Unmount
hdiutil detach "$DEVICE"

# Convert to read-only and compress
hdiutil convert "$DMG_PATH.temp.dmg" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$DMG_PATH"

rm -f "$DMG_PATH.temp.dmg"

# Remove ALL quarantine attributes from the DMG (so it can be opened on other Macs)
echo "🔓 Removing quarantine from DMG..."
xattr -cr "$DMG_PATH" 2>/dev/null || true
# Remove specific quarantine attributes
xattr -d com.apple.quarantine "$DMG_PATH" 2>/dev/null || true
xattr -d com.apple.provenance "$DMG_PATH" 2>/dev/null || true

# Also remove quarantine from contents
echo "🔓 Removing quarantine from DMG contents..."
hdiutil attach -quiet -nobrowse "$DMG_PATH" > /dev/null 2>&1
sleep 2
if [ -d "/Volumes/AudioCap Installer" ]; then
    xattr -cr "/Volumes/AudioCap Installer" 2>/dev/null || true
    xattr -d com.apple.quarantine "/Volumes/AudioCap Installer"/* 2>/dev/null || true
    xattr -d com.apple.provenance "/Volumes/AudioCap Installer"/* 2>/dev/null || true
    hdiutil detach "/Volumes/AudioCap Installer" > /dev/null 2>&1
    sleep 1
fi

# Final pass - remove quarantine again after detach
xattr -cr "$DMG_PATH" 2>/dev/null || true
xattr -d com.apple.quarantine "$DMG_PATH" 2>/dev/null || true
xattr -d com.apple.provenance "$DMG_PATH" 2>/dev/null || true

echo ""
echo "✅ DMG created successfully!"
echo "📦 Location: $DMG_PATH"
echo ""
echo "The DMG contains:"
echo "  • AudioCap.app"
echo "  • Install Dependencies.app (auto-installer)"
echo "  • TERMINAL_COMMANDS.txt (copy-paste commands if blocked)"
echo "  • Fix Security.command (alternative fix)"
echo "  • Python scripts"
echo "  • README.txt"
echo ""
echo "🔓 Quarantine attributes removed - DMG should open on other Macs!"
echo ""
echo "Share this DMG file with others!"
