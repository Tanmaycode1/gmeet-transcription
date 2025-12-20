#!/bin/bash
# Setup script to install Python scripts in a common location
# This should be run on each Mac where AudioCap will be used

set -e

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_DIR="$( cd "$SCRIPT_DIR/.." && pwd )"
INSTALL_DIR="$HOME/audiocap"
VENV_DIR="$INSTALL_DIR/venv"

echo "🚀 Setting up AudioCap Python scripts..."
echo ""

# Create installation directory
echo "📁 Creating installation directory: $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"

# Copy Python scripts (check both root and scripts/ folder)
echo "📋 Copying Python scripts..."

# Check if scripts are in scripts/ subfolder (DMG package) or project root (development)
if [ -f "$SCRIPT_DIR/../scripts/transcribe_audio.py" ]; then
    # DMG package structure (when run from package)
    SCRIPTS_SOURCE="$SCRIPT_DIR/../scripts"
    echo "   Found scripts in scripts/ folder"
elif [ -f "$PROJECT_DIR/transcribe_audio.py" ]; then
    # Development structure (project root)
    SCRIPTS_SOURCE="$PROJECT_DIR"
    echo "   Found scripts in project root"
else
    echo "❌ Error: Could not find Python scripts"
    echo "   Looked in: $PROJECT_DIR/ and $SCRIPT_DIR/../scripts/"
    exit 1
fi

cp "$SCRIPTS_SOURCE/transcribe_audio.py" "$INSTALL_DIR/"
cp "$SCRIPTS_SOURCE/record.py" "$INSTALL_DIR/"

# Copy requirements if it exists
if [ -f "$SCRIPTS_SOURCE/requirements.txt" ]; then
    cp "$SCRIPTS_SOURCE/requirements.txt" "$INSTALL_DIR/"
elif [ -f "$PROJECT_DIR/requirements.txt" ]; then
    cp "$PROJECT_DIR/requirements.txt" "$INSTALL_DIR/"
fi

# Create virtual environment if it doesn't exist
if [ ! -d "$VENV_DIR" ]; then
    echo "🐍 Creating Python virtual environment..."
    python3 -m venv "$VENV_DIR"
    echo "✅ Virtual environment created"
else
    echo "✅ Virtual environment already exists"
fi

# Activate venv and install requirements
echo "📦 Installing Python packages..."
source "$VENV_DIR/bin/activate"

# Upgrade pip
pip install --upgrade pip --quiet

# Install requirements if available
if [ -f "$INSTALL_DIR/requirements.txt" ]; then
    pip install -r "$INSTALL_DIR/requirements.txt" --quiet
    echo "✅ Requirements installed"
else
    echo "⚠️  requirements.txt not found, installing basic packages..."
    pip install openai-whisper pyaudio --quiet
    echo "✅ Basic packages installed"
fi

deactivate

# Set permissions
chmod +x "$INSTALL_DIR/transcribe_audio.py"
chmod +x "$INSTALL_DIR/record.py"

echo ""
echo "✅ Setup complete!"
echo ""
echo "📂 Installation directory: $INSTALL_DIR"
echo "🐍 Virtual environment: $VENV_DIR"
echo ""
echo "The AudioCap app will automatically find scripts in:"
echo "  $INSTALL_DIR"
echo ""
echo "Next steps:"
echo "1. Copy AudioCap.app to Applications folder"
echo "2. Launch AudioCap.app"
echo "3. Grant permissions when prompted"

