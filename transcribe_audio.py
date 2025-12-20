#!/usr/bin/env python3
"""
Standalone script to transcribe an audio file
Usage: python3 transcribe_audio.py <audio_file_path>
"""

import sys
import os
import warnings

# Suppress warnings
warnings.filterwarnings("ignore")
os.environ['PYTHONWARNINGS'] = 'ignore::UserWarning'

# Add current directory to path to import from app.py
script_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, script_dir)

def main():
    if len(sys.argv) < 2:
        print("Usage: python3 transcribe_audio.py <audio_file_path>", file=sys.stderr)
        sys.exit(1)
    
    audio_file = sys.argv[1]
    
    if not os.path.exists(audio_file):
        print(f"Error: Audio file not found: {audio_file}", file=sys.stderr)
        sys.exit(1)
    
    if os.path.getsize(audio_file) == 0:
        print(f"Error: Audio file is empty: {audio_file}", file=sys.stderr)
        sys.exit(1)
    
    try:
        # Import TranscriptionEngine from app.py
        # We need to handle AppKit import error since it's only needed for BrowserMonitor, not TranscriptionEngine
        try:
            from app import TranscriptionEngine
        except ImportError as import_error:
            # If it's AppKit/PyObjC that's missing, mock them since we don't need them for transcription
            if "AppKit" in str(import_error) or "PyObjC" in str(import_error) or "objc" in str(import_error):
                # Mock the modules that app.py imports but we don't need
                import types
                mock_appkit = types.ModuleType('AppKit')
                mock_appkit.NSWorkspace = type('NSWorkspace', (), {})
                mock_appkit.NSObject = type('NSObject', (), {})
                sys.modules['AppKit'] = mock_appkit
                
                mock_pyobjc = types.ModuleType('PyObjCTools')
                mock_apphelper = types.ModuleType('AppHelper')
                sys.modules['PyObjCTools'] = mock_pyobjc
                sys.modules['PyObjCTools.AppHelper'] = mock_apphelper
                
                mock_objc = types.ModuleType('objc')
                sys.modules['objc'] = mock_objc
                
                # Now try importing again
                from app import TranscriptionEngine
            else:
                raise
        
        # Determine output file - use same name as audio file but with .txt extension
        # For nested structure: audio.wav -> audio.txt (in same folder)
        audio_dir = os.path.dirname(os.path.abspath(audio_file))
        audio_basename = os.path.splitext(os.path.basename(audio_file))[0]
        # Use "audio.txt" for nested structure, or "{basename}.txt" for old structure
        if audio_basename == "audio":
            output_file = os.path.join(audio_dir, "audio.txt")
        else:
            output_file = os.path.join(audio_dir, f"{audio_basename}.txt")
        
        print(f"🎙️  Starting transcription for: {os.path.basename(audio_file)}", flush=True)
        print(f"📁 Output will be saved to: {output_file}", flush=True)
        print(f"🔧 Initializing Whisper model (base)...", flush=True)
        
        # Create engine and load Whisper model
        engine = TranscriptionEngine(enable_transcription=True, model_size="base", language=None)
        import whisper
        whisper_model = whisper.load_model("base")
        
        # Transcribe system audio (labeled as "speaker")
        print(f"🎤 Transcribing system audio with Whisper...", flush=True)
        system_result = whisper_model.transcribe(audio_file, word_timestamps=True, language=None)
        
        # Collect system audio segments
        system_segments = []
        for seg in system_result['segments']:
            system_segments.append({
                'start': seg['start'],
                'end': seg['end'],
                'speaker': 'speaker',
                'text': seg['text'].strip()
            })
        
        print(f"✅ System audio transcription completed ({len(system_segments)} segments)", flush=True)
        
        # Check if microphone audio file exists in the same folder
        # Try both naming conventions: mic.wav (new nested structure) and {basename}_mic.wav (old structure)
        mic_audio_file = os.path.join(audio_dir, "mic.wav")
        if not os.path.exists(mic_audio_file):
            # Fallback to old naming convention
            mic_audio_file = os.path.join(audio_dir, f"{audio_basename}_mic.wav")
        mic_segments = []
        
        if os.path.exists(mic_audio_file) and os.path.getsize(mic_audio_file) > 0:
            print(f"", flush=True)
            print(f"🎤 Found microphone audio: {os.path.basename(mic_audio_file)}", flush=True)
            print(f"🎙️  Transcribing microphone audio...", flush=True)
            
            # Transcribe microphone audio (labeled as "user")
            mic_result = whisper_model.transcribe(mic_audio_file, word_timestamps=True, language=None)
            
            for seg in mic_result['segments']:
                mic_segments.append({
                    'start': seg['start'],
                    'end': seg['end'],
                    'speaker': 'user',
                    'text': seg['text'].strip()
                })
            
            print(f"✅ Microphone audio transcription completed ({len(mic_segments)} segments)", flush=True)
        else:
            print(f"ℹ️  No microphone audio file found (looking for: {os.path.basename(mic_audio_file)})", flush=True)
        
        # Merge and sort all segments by timestamp
        print(f"", flush=True)
        print(f"🔄 Merging transcripts...", flush=True)
        all_segments = system_segments + mic_segments
        all_segments.sort(key=lambda x: x['start'])
        
        # Build merged full text
        merged_text_parts = []
        for seg in all_segments:
            if seg['text']:
                merged_text_parts.append(seg['text'])
        merged_full_text = ' '.join(merged_text_parts)
        
        # Helper function to format time
        def format_time(seconds):
            """Format seconds to HH:MM:SS"""
            hours = int(seconds // 3600)
            minutes = int((seconds % 3600) // 60)
            secs = int(seconds % 60)
            return f"{hours:02d}:{minutes:02d}:{secs:02d}"
        
        # Save merged transcript as single text file (no JSON)
        print(f"💾 Saving merged transcript...", flush=True)
        with open(output_file, 'w', encoding='utf-8') as f:
            f.write("=" * 60 + "\n")
            f.write("TRANSCRIPT\n")
            f.write("=" * 60 + "\n\n")
            
            for seg in all_segments:
                start_time = format_time(seg['start'])
                end_time = format_time(seg['end'])
                f.write(f"[{start_time} - {end_time}] {seg['speaker']}:\n")
                f.write(f"{seg['text']}\n\n")
            
            f.write("\n" + "=" * 60 + "\n")
            f.write("FULL TEXT:\n")
            f.write("=" * 60 + "\n")
            f.write(merged_full_text)
        
        print(f"✅ Merged transcription saved to: {output_file}", flush=True)
        print(f"   Total segments: {len(all_segments)} (System: {len(system_segments)}, Mic: {len(mic_segments)})", flush=True)
        
        sys.exit(0)
            
    except ImportError as e:
        print(f"Error: Could not import TranscriptionEngine: {e}", file=sys.stderr)
        print("Make sure app.py is in the same directory as this script", file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"❌ Transcription failed: {e}", file=sys.stderr)
        import traceback
        traceback.print_exc()
        sys.exit(1)

if __name__ == "__main__":
    main()

