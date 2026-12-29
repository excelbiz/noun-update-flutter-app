"""Package the 0.10.39 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.39"
BASE = "f6600753949526e5b6fe723c130ae7fbef158563"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.39.md"
FILES = {
    'public_html/api/central/index.php': 'Semester workspace and course history',
    'public_html/api/v1/index.php': 'Public semester controller',
    'public_html/nu-mobile/workspace/service.php': 'Semester rollover and self-reported outcomes',
    'public_html/nu-mobile/semester-learning/service.php': 'Shared semester course selection and lecture access',
    'public_html/nu-mobile/services.json': 'New native student tools',
    'sql/workspace-semesters-0.10.39.sql': 'Import into Central Account database',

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
