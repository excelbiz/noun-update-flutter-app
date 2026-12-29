"""Package the 0.10.40 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.40"
BASE = "91be281109f27881c479f46f8ffc8a7f7c7baa3f"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.40.md"
FILES = {
    'public_html/api/central/index.php': 'Linked wallet history, General chat and current course membership',
    'public_html/admin/mobile/index.php': 'Independent General chat pause switch',
    'public_html/nu-mobile/workspace/service.php': 'Authoritative current-semester selection',
    'public_html/nu-mobile/semester-learning/service.php': 'Current course lecture authorization',
    'public_html/nu-mobile/study-hub/mobile.php': 'Current course and membership-filtered Study Hub',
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
        archive.write(Path("backend/sql/workspace-semesters-0.10.39.sql"),"sql/workspace-semesters-0.10.39.sql")
        archive.write(Path("docs/semester-learning-0.10.37.md"),"INSTALL-SEMESTER-LEARNING-0.10.37.md")
        archive.write(Path("backend/private-examples/mobile-push.example.php"),"private-examples/mobile-push.example.php")
        archive.writestr("CHANGES.csv", manifest.getvalue())
    (destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(manifest.getvalue())

    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
