#!/bin/bash
# Build script for AudioCap.app bundle

set -e

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_DIR="$( cd "$SCRIPT_DIR/.." && pwd )"
AUDIOCAP_DIR="$PROJECT_DIR/AudioCap"
BUILD_DIR="$AUDIOCAP_DIR/build"
APP_NAME="AudioCap"
SCHEME="AudioCap"
CONFIGURATION="Release"

echo "🔨 Building $APP_NAME..."
echo ""

# Clean previous build
echo "🧹 Cleaning previous build..."
rm -rf "$BUILD_DIR"
xcodebuild clean -project "$AUDIOCAP_DIR/$APP_NAME.xcodeproj" -scheme "$SCHEME" -configuration "$CONFIGURATION" > /dev/null 2>&1 || true

# Build the app
echo "📦 Building app bundle..."
xcodebuild build \
    -project "$AUDIOCAP_DIR/$APP_NAME.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO

# Find the built app
APP_PATH=$(find "$BUILD_DIR/DerivedData" -name "$APP_NAME.app" -type d | head -1)

if [ -z "$APP_PATH" ]; then
    echo "❌ Error: Could not find built app bundle"
    exit 1
fi

echo "✅ App built successfully: $APP_PATH"
echo ""

# Create distribution directory
DIST_DIR="$SCRIPT_DIR/dist"
echo "📁 Creating distribution package..."
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# Copy app to distribution
cp -R "$APP_PATH" "$DIST_DIR/"

# Create README
cat > "$DIST_DIR/README.txt" << 'EOF'
AudioCap - Google Meet Audio Recorder

INSTALLATION:
1. Copy AudioCap.app to your Applications folder
2. Run setup_scripts.sh to install Python scripts
3. Grant microphone and audio recording permissions when prompted

REQUIREMENTS:
- macOS 14.4 or later
- Python 3 with required packages (installed by setup_scripts.sh)

USAGE:
1. Launch AudioCap.app
2. Enable "Auto-monitor Google Meet"
3. Join a Google Meet session
4. Audio will be automatically recorded and transcribed

For more information, see SETUP.md
EOF

echo "✅ Distribution package created in: $DIST_DIR"
echo ""
echo "📦 Contents:"
ls -lh "$DIST_DIR"
echo ""
echo "✨ Build complete! App is ready for distribution."

