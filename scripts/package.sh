#!/bin/bash
# Complete packaging script - creates distributable package

set -e

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_DIR="$( cd "$SCRIPT_DIR/.." && pwd )"
APP_NAME="AudioCap"

echo "📦 Creating AudioCap Distribution Package"
echo "=========================================="
echo ""

# Step 1: Build the app
echo "Step 1/3: Building app..."
bash "$SCRIPT_DIR/build_app.sh"
echo ""

# Step 2: Create package directory
echo "Step 2/3: Creating package..."
PACKAGE_DIR="$PROJECT_DIR/AudioCap-Package"
rm -rf "$PACKAGE_DIR"
mkdir -p "$PACKAGE_DIR"

# Copy app
cp -R "$PROJECT_DIR/dist/$APP_NAME.app" "$PACKAGE_DIR/"

# Copy setup script
cp "$SCRIPT_DIR/setup_scripts.sh" "$PACKAGE_DIR/"

# Copy Python scripts
mkdir -p "$PACKAGE_DIR/scripts"
cp "$PROJECT_DIR/transcribe_audio.py" "$PACKAGE_DIR/scripts/"
cp "$PROJECT_DIR/record.py" "$PACKAGE_DIR/scripts/"
cp "$PROJECT_DIR/requirements.txt" "$PACKAGE_DIR/scripts/" 2>/dev/null || true

# Create installation instructions
cat > "$PACKAGE_DIR/📖 README FIRST.txt" << 'EOF'
═══════════════════════════════════════════════════════════════
  AudioCap - Installation Guide
═══════════════════════════════════════════════════════════════

METHOD 1: EASY INSTALL (Recommended)
────────────────────────────────────

1. Double-click "🚀 Install AudioCap.command"
   (This will open Terminal and run everything automatically)

2. When done, drag AudioCap.app to Applications folder

3. Launch AudioCap.app from Applications


METHOD 2: MANUAL INSTALL
─────────────────────────

STEP 1: Install Python Scripts
───────────────────────────────

1. Open Terminal (Applications > Utilities > Terminal)

2. Type: cd 
   (with a space after cd)

3. Drag this DMG folder into Terminal
   (It will show the path like: /Volumes/AudioCap)

4. Press Enter

5. Type: bash setup_scripts.sh

6. Press Enter and wait for it to finish


STEP 2: Install the App
────────────────────────

1. Drag "AudioCap.app" to your Applications folder


STEP 3: First Launch
────────────────────

1. Open Applications folder
2. Double-click AudioCap.app
3. Click "Open" if macOS warns about unidentified developer
4. Grant Microphone permission
5. Grant Audio Recording permission
6. Enable "Auto-monitor Google Meet"


USAGE
─────

1. Join a Google Meet session
2. Audio records automatically!
3. Transcription starts when meeting ends
4. Files saved to: ~/Library/Application Support/AudioCap/


TROUBLESHOOTING
───────────────

Can't run scripts?
→ Right-click the script → Open With → Terminal

App won't open?
→ Right-click AudioCap.app → Open (first time only)

Scripts not found?
→ Make sure setup_scripts.sh completed successfully
→ Check ~/audiocap/ folder exists

═══════════════════════════════════════════════════════════════
EOF

# Create a double-clickable installer (macOS .command file)
cat > "$PACKAGE_DIR/🚀 Install AudioCap.command" << 'EOF'
#!/bin/bash
# Quick installer - runs setup and opens Applications folder

# Get the directory where this script is located (DMG mount point)
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# Change to script directory
cd "$SCRIPT_DIR"

clear
echo "═══════════════════════════════════════════════════════════"
echo "  AudioCap Installation"
echo "═══════════════════════════════════════════════════════════"
echo ""

# Run setup
echo "📦 Step 1/2: Setting up Python scripts..."
echo "   (This may take a few minutes...)"
echo ""
bash "$SCRIPT_DIR/setup_scripts.sh"

if [ $? -eq 0 ]; then
    echo ""
    echo "✅ Python scripts installed successfully!"
    echo ""
    echo "📱 Step 2/2: Installing app..."
    echo ""
    echo "Opening Applications folder..."
    echo "→ Please drag AudioCap.app to Applications folder"
    echo ""
    
    # Open Applications folder
    open /Applications
    
    echo ""
    echo "═══════════════════════════════════════════════════════════"
    echo "✅ Installation Complete!"
    echo "═══════════════════════════════════════════════════════════"
    echo ""
    echo "Next steps:"
    echo "1. Drag AudioCap.app to Applications (folder just opened)"
    echo "2. Launch AudioCap.app from Applications"
    echo "3. Grant permissions when prompted"
    echo "4. Enable 'Auto-monitor Google Meet'"
    echo ""
    read -p "Press Enter to close this window..."
else
    echo ""
    echo "❌ Installation failed. Please check the error messages above."
    echo ""
    read -p "Press Enter to close this window..."
fi
EOF

# Create a simple shell script version too
cat > "$PACKAGE_DIR/install.sh" << 'EOF'
#!/bin/bash
# Quick installer - runs setup and opens Applications folder

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR"

echo "🚀 AudioCap Quick Installer"
echo ""

echo "📦 Setting up Python scripts..."
bash "$SCRIPT_DIR/setup_scripts.sh"

echo ""
echo "✅ Installation complete!"
echo ""
echo "📱 Next: Drag AudioCap.app to Applications folder"
echo ""

open /Applications
EOF

chmod +x "$PACKAGE_DIR/🚀 Install AudioCap.command"
chmod +x "$PACKAGE_DIR/install.sh"
chmod +x "$PACKAGE_DIR/setup_scripts.sh"

# Create DMG (optional - requires hdiutil)
echo "Step 3/3: Creating DMG..."
DMG_NAME="$APP_NAME-$(date +%Y%m%d).dmg"
DMG_PATH="$SCRIPT_DIR/$DMG_NAME"

# Remove old DMG
rm -f "$DMG_PATH"

# Create DMG
hdiutil create -volname "$APP_NAME" -srcfolder "$PACKAGE_DIR" -ov -format UDZO "$DMG_PATH" 2>/dev/null || {
    echo "⚠️  Could not create DMG (hdiutil not available or error)"
    echo "✅ Package created in: $PACKAGE_DIR"
    exit 0
}

echo ""
echo "✅ Package created successfully!"
echo ""
echo "📦 Distribution package: $PACKAGE_DIR"
echo "💿 DMG file: $DMG_PATH"
echo ""
echo "📋 Package contents:"
ls -lh "$PACKAGE_DIR"
echo ""
echo "✨ Ready for distribution!"

