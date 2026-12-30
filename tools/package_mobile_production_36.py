"""Package the 0.10.42 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.42"
BASE = "669deb06db876e8eecda961215b66a94cb6fa73b"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.42.md"
FILES = {
    'sql/update-room-0.10.42.sql': 'Update Room recent active member roster',
    'public_html/nu-mobile/community/update-room.php': 'Server-owned rank badges and recent activity',
    'public_html/nu-mobile/community/service.php': 'Update Room title, existing message history and block-aware roster',
    'sql/study-arena-0.10.41.sql': 'Arena matches, presence, game XP, claims and budgets',
    'public_html/api/central/index.php': 'Authenticated semester-gated Study Arena routes',
    'public_html/admin/mobile/index.php': 'Study Arena administration link',
    'public_html/nu-mobile/arena/service.php': 'Server graded quiz and wallet-only reward rules',
    'public_html/power-space/study-arena.php': 'Semester budget and reviewed wallet credits',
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
