# Voice Dictation Fix - Nov 10, 2026

## Problem
Voice dictation in Research Chat was failing immediately with "Microphone or speech recognition access denied" error. The microphone permission dialog never appeared, even though Speech Recognition permission could be granted.

## Root Cause
**macOS Sandboxing Quirk:** In sandboxed apps, `AVCaptureDevice.authorizationStatus(for: .audio)` returns `.denied` on first run, even when the user has never been asked for permission. This prevented our code from even attempting to request microphone access.

### Previous Flow (Broken)
1. User clicks mic button
2. `requestPermissions()` checks Speech Recognition → Dialog appears → User allows ✅
3. `requestPermissions()` checks `AVCaptureDevice.authorizationStatus(for: .audio)` → Returns `.denied` ❌
4. Throws error immediately → Microphone dialog never appears ❌

## Solution
**Remove the microphone pre-check** and let `AVAudioEngine` handle permission requests naturally when it tries to access the audio input.

### New Flow (Fixed)
1. User clicks mic button
2. `requestPermissions()` checks Speech Recognition → Dialog appears → User allows ✅
3. `startRecording()` starts `AVAudioEngine` → **Microphone dialog appears naturally** ✅
4. User allows → Recording starts ✅

## Changes Made

### File: `SpeechRecognitionService.swift`

**Lines 37-55:** Removed microphone pre-check logic
- Deleted `AVCaptureDevice.authorizationStatus` check
- Deleted manual `requestAccess` call
- Added comment explaining why we skip the pre-check

**Lines 122-129:** Improved error handling
- Wrapped `audioEngine.start()` in do-catch
- Throws `.audioEngineFailure` with helpful message if microphone is denied

**Line 30:** Updated error message
- Now explicitly mentions "Microphone access" in System Settings path

## Testing Checklist

### First-Time Permission Flow
- [ ] Clean build in Xcode (⌘⇧K then ⌘B)
- [ ] Reset TCC permissions:
  ```bash
  tccutil reset SpeechRecognition com.porteos.native.v2.dev
  tccutil reset Microphone com.porteos.native.v2.dev
  ```
- [ ] Launch app from Xcode
- [ ] Navigate to RESEARCH tab
- [ ] Click microphone button (🎤)
- [ ] **Expected:** Speech Recognition dialog appears → Click "Allow"
- [ ] **Expected:** Microphone dialog appears → Click "Allow"
- [ ] **Expected:** Recording indicator shows (pulsing mic)
- [ ] Speak some text
- [ ] **Expected:** Text appears in input field
- [ ] Stop recording (click mic again or auto-stop)
- [ ] **Expected:** Message is sent automatically

### Already-Granted Permissions
- [ ] Click mic button again
- [ ] **Expected:** No dialogs, recording starts immediately
- [ ] Speak text
- [ ] **Expected:** Works normally

### Permission Denied Scenarios
- [ ] Reset permissions again
- [ ] Grant Speech Recognition but **deny Microphone**
- [ ] **Expected:** Error message: "Could not start audio recording. Please enable Microphone access in System Settings > Privacy & Security > Microphone."
- [ ] Open System Settings → Privacy & Security → Microphone
- [ ] Enable for PorteosIntelligence.app
- [ ] Try again → Should work

## Why This Fix Works
1. **Avoids the sandboxing quirk** - We don't check `authorizationStatus` which lies in sandboxed apps
2. **Natural permission flow** - macOS handles the dialog when hardware is actually accessed
3. **Better error messages** - If permission is denied, we tell the user exactly where to go
4. **Follows Apple's guidance** - Let the system trigger permission dialogs at point of use

## Previous Attempts That Failed
- ❌ Checking `AVCaptureDevice.authorizationStatus` first (always returned `.denied`)
- ❌ Manually calling `AVCaptureDevice.requestAccess` (never showed dialog)
- ❌ Changing bundle ID (didn't fix the root cause)
- ❌ Resetting TCC database (temporary, didn't fix the code issue)

## Build Status
✅ Swift syntax validated  
✅ No compiler errors  
⚠️ Full Xcode build blocked by Simulator environment issues (not related to our changes)

## Files Modified
- `PorteosIntelligence/Services/SpeechRecognitionService.swift`

## Verification
Code compiles cleanly:
```bash
swiftc -typecheck -sdk $(xcrun --show-sdk-path --sdk macosx) \
  -target arm64-apple-macos14.6 \
  PorteosIntelligence/Services/SpeechRecognitionService.swift
# Exit code: 0 (success)
```

## Next Steps
1. Build and run in Xcode (⌘R)
2. Test the checklist above
3. If successful, commit with message: "Fix voice dictation microphone permission issue in sandboxed macOS app"
4. Update `PUNCHLIST.md` to mark dictation as ✅ complete
