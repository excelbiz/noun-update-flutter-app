"""Configure the generated Android runner for a device preview or Play bundle."""

from pathlib import Path
import re
import sys


def configure(mode: str) -> None:
    android = Path('android/app')
    manifest = android / 'src/main/AndroidManifest.xml'
    code = Path('pubspec.yaml').read_text().split('version:', 1)[1].splitlines()[0].strip()
    version, build_number = code.split('+')
    preview_label = f'NOUN Update Preview {version}'
    text = manifest.read_text().replace('android:label="noun_update_student_app"', 'android:label="NOUN Update"')
    text = text.replace(f'android:label="{preview_label}"', 'android:label="NOUN Update"')
    if mode == 'preview':
        text = text.replace('android:label="NOUN Update"', f'android:label="{preview_label}"')
    for permission in ('INTERNET', 'RECORD_AUDIO', 'POST_NOTIFICATIONS', 'RECEIVE_BOOT_COMPLETED'):
        if f'android.permission.{permission}' not in text:
            text = text.replace('<application', f'<uses-permission android:name="android.permission.{permission}"/>\n    <application', 1)
    if '.StudyReminderReceiver' not in text:
        text = text.replace('</application>', '''    <receiver android:name=".StudyReminderReceiver" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
            </intent-filter>
        </receiver>
    </application>''', 1)
    if 'android:usesCleartextTraffic' not in text:
        text = text.replace('<application', '<application android:usesCleartextTraffic="false"', 1)
    if 'android:allowBackup' not in text:
        text = text.replace('<application', '<application android:allowBackup="false"', 1)
    if 'android.intent.action.TTS_SERVICE' not in text:
        tts = '<intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>'
        if '</queries>' in text:
            text = text.replace('</queries>', f'    {tts}\n    </queries>', 1)
        else:
            text = text.replace('</manifest>', f'    <queries>{tts}</queries>\n</manifest>', 1)
    manifest.write_text(text)

    gradle = android / 'build.gradle.kts'
    text = gradle.read_text()
    app_id = 'com.nounupdate.noun_update_student_app'
    if mode == 'preview':
        app_id += f'.preview.v{build_number}'
    text, count = re.subn(r'applicationId\s*=\s*"com\.nounupdate\.noun_update_student_app(?:\.preview\.v\d+)?"',
                         f'applicationId = "{app_id}"', text)
    if count != 1:
        raise ValueError('The generated Android application ID could not be configured.')
    # Preserve a higher SDK if the current Flutter runner already targets one.
    def sdk(match):
        setting, number = match[1], match[2]
        return f'{setting} = {max(36, int(number) if number.isdigit() else 36)}'

    text, count = re.subn(r'(compileSdk|targetSdk)\s*=\s*(flutter\.\w+|\d+)', sdk, text)
    if count != 2:
        raise ValueError('The Android compile and target SDKs could not be configured.')
    if mode == 'play':
        text, count = re.subn(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
                              'signingConfig = null', text)
        if count != 1:
            raise ValueError('The generated debug signing configuration could not be removed.')
    gradle.write_text(text)


if __name__ == '__main__':
    if len(sys.argv) != 2 or sys.argv[1] not in {'preview', 'play'}:
        raise SystemExit('Usage: configure_android_distribution.py preview|play')
    configure(sys.argv[1])
