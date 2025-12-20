#!/usr/bin/env python3
"""
Simple microphone recorder - runs in background until terminated
Usage: python3 record_microphone.py <output_file_path>
"""

import sys
import signal
import os
import wave
import pyaudio
from datetime import datetime

# Global flag for graceful shutdown
is_recording = True
log_file = None

def log_message(message):
    """Write message to log file and stdout"""
    global log_file
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    log_entry = f"[{timestamp}] {message}\n"
    
    if log_file:
        log_file.write(log_entry)
        log_file.flush()
    print(message, flush=True)

def signal_handler(sig, frame):
    """Handle termination signals gracefully"""
    global is_recording
    is_recording = False
    log_message("Stopping microphone recording...")

# Register signal handlers for graceful shutdown
signal.signal(signal.SIGTERM, signal_handler)
signal.signal(signal.SIGINT, signal_handler)

def record_microphone(output_file):
    """Record microphone audio to WAV file"""
    # Audio settings (match typical recording format)
    CHUNK = 1024
    FORMAT = pyaudio.paInt16  # 16-bit audio
    RATE = 44100  # 44.1kHz sample rate
    
    audio = pyaudio.PyAudio()
    stream = None
    wf = None
    
    try:
        log_message("Starting microphone recording...")
        log_message(f"Output file: {output_file}")
        
        # Get default input device info to determine supported channels
        default_input = audio.get_default_input_device_info()
        max_channels = int(default_input.get('maxInputChannels', 1))
        
        # Use mono if stereo not supported
        CHANNELS = min(2, max_channels)
        
        log_message(f"Audio settings: {CHANNELS} channel(s) at {RATE}Hz, {FORMAT}")
        
        # Open microphone stream
        log_message(f"Opening microphone stream...")
        stream = audio.open(
            format=FORMAT,
            channels=CHANNELS,
            rate=RATE,
            input=True,
            frames_per_buffer=CHUNK
        )
        
        # Open WAV file for writing
        log_message(f"Creating WAV file: {os.path.basename(output_file)}")
        wf = wave.open(output_file, 'wb')
        wf.setnchannels(CHANNELS)
        wf.setsampwidth(audio.get_sample_size(FORMAT))
        wf.setframerate(RATE)
        
        log_message("✅ Microphone recording started successfully")
        
        # Record until stopped
        frame_count = 0
        while is_recording:
            try:
                data = stream.read(CHUNK, exception_on_overflow=False)
                wf.writeframes(data)
                frame_count += 1
            except Exception as e:
                log_message(f"⚠️  Error reading audio: {e}")
                continue
        
        log_message(f"Recording stopped. Total frames recorded: {frame_count}")
        
        # Verify file was saved
        if os.path.exists(output_file):
            file_size = os.path.getsize(output_file)
            log_message(f"✅ File saved successfully: {os.path.basename(output_file)} ({file_size} bytes)")
        else:
            log_message(f"❌ ERROR: File was not saved: {output_file}")
        
    except Exception as e:
        log_message(f"❌ Microphone recording failed: {e}")
        import traceback
        log_message(f"Traceback: {traceback.format_exc()}")
        sys.exit(1)
    finally:
        # Cleanup
        log_message("Cleaning up resources...")
        if stream is not None:
            try:
                stream.stop_stream()
                stream.close()
                log_message("Microphone stream closed")
            except Exception as e:
                log_message(f"Error closing stream: {e}")
        if wf is not None:
            try:
                wf.close()
                log_message("WAV file closed")
            except Exception as e:
                log_message(f"Error closing WAV file: {e}")
        try:
            audio.terminate()
            log_message("PyAudio terminated")
        except Exception as e:
            log_message(f"Error terminating PyAudio: {e}")
        
        log_message("✅ Recording session completed")

def main():
    global log_file
    
    if len(sys.argv) < 2:
        print("Usage: python3 record_microphone.py <output_file_path>", file=sys.stderr)
        sys.exit(1)
    
    output_file = sys.argv[1]
    
    # Get current directory for log file
    current_dir = os.getcwd()
    log_path = os.path.join(current_dir, "log.txt")
    
    # Open log file (append mode to keep history)
    try:
        log_file = open(log_path, 'a', encoding='utf-8')
        log_message("=" * 60)
        log_message("Microphone recording session started")
        log_message(f"Script: {os.path.basename(__file__)}")
        log_message(f"Working directory: {current_dir}")
        log_message(f"Log file: {log_path}")
    except Exception as e:
        print(f"Warning: Could not open log file: {e}", flush=True)
        log_file = None
    
    # Ensure output directory exists
    output_dir = os.path.dirname(output_file)
    if output_dir and not os.path.exists(output_dir):
        os.makedirs(output_dir, exist_ok=True)
        if log_file:
            log_message(f"Created output directory: {output_dir}")
    
    try:
        # Start recording
        record_microphone(output_file)
        sys.exit(0)
    finally:
        # Close log file
        if log_file:
            log_file.close()

if __name__ == "__main__":
    main()

