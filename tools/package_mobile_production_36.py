"""Package the 0.10.43 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.43"
BASE = "4b7186400557995b9d3c3a3bfaa670c4d321b16c"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.43.md"
FILES = {
    'sql/youtube-lecture-centre.sql': 'Shared free lecture catalogue (Central Account database)',
    'sql/media-manager.sql': 'Optional media storage tables (Central Account database)',
    'public_html/api/youtube-lectures.php': 'Public mobile catalogue',
    'public_html/lecture-centre.php': 'Public website catalogue',
    'public_html/nu-mobile/youtube/catalog.php': 'Shared catalogue validation and destination filters',
    'public_html/power-space/youtube_uploads.php': 'Power Space publication and optional media admin',
    'public_html/nu-mobile/admin-access.php': 'Share the verified Power Space mysqli connection with the legacy admin header',
    'public_html/api/central/index.php': 'Semester activation guard, private playback, sign-in hotfix',
    'public_html/nu-mobile/semester-learning/service.php': 'New ₦2,000 semester price and private library',
    'public_html/nu-mobile/media/service.php': 'Optional photo and protected streaming utilities',
    'public_html/power-space/semester-learning.php': 'Semester admin price and publisher link',
    'public_html/admin/mobile/index.php': 'Power Space mobile publishing navigation',
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--destination", type=Path, default=Path("."))
    destination = parser.parse_args().destination
    destination.mkdir(parents=True, exist_ok=True)
    changed = subprocess.check_output(
        ["git", "diff", "--name-only", BASE, "HEAD", "--", "backend/public_html", "backend/sql"], text=True,
    ).splitlines()
    if set(changed) != {"backend/" + filename for filename in FILES}:
        raise ValueError("The server delta does not match the deployment manifest.")

    manifest = io.StringIO()
    writer = csv.writer(manifest, lineterminator="\n")
    writer.writerow(["cPanel destination", "Operation", "Purpose", "SQL"])
    writer.writerows((path, "Import" if path.startswith("sql/") else "Create/Replace", purpose, "See installation guide" if path.startswith("sql/") else "None") for path, purpose in FILES.items())

    with ZipFile(destination / f"NOUN-Update-{VERSION}-cPanel-Changes.zip", "w", ZIP_DEFLATED) as archive:
        for filename in FILES:
            archive.write(Path("backend") / filename, filename)
        archive.write(Path("backend") / INSTRUCTIONS, INSTRUCTIONS)
        archive.write(Path("backend/INSTALL-OPTIONAL-MEDIA.md"),"INSTALL-OPTIONAL-MEDIA.md")
        archive.write(Path("backend/private-examples/noun-media-config.example.php"),"private-examples/noun-media-config.example.php")
        archive.writestr("CHANGES.csv", manifest.getvalue())
    (destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(manifest.getvalue())

    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
