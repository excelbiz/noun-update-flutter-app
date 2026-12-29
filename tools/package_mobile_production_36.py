"""Package the 0.10.38 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.38"
BASE = "3713ce32f828af44e3a03d36fd47c48ef412cfef"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.38.md"
FILES = {
    'public_html/admin/mobile/index.php': 'Semester learning and push integration',
    'public_html/api/central/index.php': 'Semester learning and push integration',
    'public_html/api/v1/index.php': 'Semester learning and push integration',
    'public_html/nu-mobile/community/service.php': 'Semester learning and push integration',
    'public_html/nu-mobile/push/.htaccess': 'Semester learning and push integration',
    'public_html/nu-mobile/push/run.php': 'Semester learning and push integration',
    'public_html/nu-mobile/push/service.php': 'Semester learning and push integration',
    'public_html/nu-mobile/semester-learning/service.php': 'Semester learning and push integration',
    'public_html/nu-mobile/study-hub/mobile.php': 'Semester learning and push integration',
    'public_html/power-space/mobile-push-notifications.php': 'Semester learning and push integration',
    'public_html/power-space/semester-learning.php': 'Semester learning and push integration',
    'sql/mobile-push-0.10.38.sql': 'Import into the designated database',
    'sql/semester-learning-wallet.sql': 'Import into the designated database',
    'sql/semester-learning.sql': 'Import into the designated database',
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
        archive.write(Path("docs/semester-learning-0.10.37.md"),"INSTALL-SEMESTER-LEARNING-0.10.37.md")
        archive.write(Path("backend/private-examples/mobile-push.example.php"),"private-examples/mobile-push.example.php")
        archive.writestr("CHANGES.csv", manifest.getvalue())
    (destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(manifest.getvalue())

    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
