"""Run after creating the Flutter iOS runner, before signing/building it."""
from pathlib import Path
import plistlib

path = Path('ios/Runner/Info.plist')
with path.open('rb') as f:
    info = plistlib.load(f)
info.setdefault('NSCameraUsageDescription', 'Take a photo for your NOUN Update profile.')
info.setdefault('NSPhotoLibraryUsageDescription', 'Select a photo for your NOUN Update profile.')
with path.open('wb') as f:
    plistlib.dump(info, f, sort_keys=False)
