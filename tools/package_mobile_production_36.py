"""Package the 0.10.36 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.36"
BASE = "7f1545e5c784ff9d416eca6774cb3638c17e3f90"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.36.md"
FILES = {
    "public_html/admin/mobile/index.php": "Power Space release status and audited switches.",
    "public_html/api/central/index.php": "Apply service pauses and public publishing restrictions.",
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
    writer.writerows((path, "Replace", purpose, "None") for path, purpose in FILES.items())

    with ZipFile(destination / f"NOUN-Update-{VERSION}-cPanel-Changes.zip", "w", ZIP_DEFLATED) as archive:
        for filename in FILES:
            archive.write(Path("backend") / filename, filename)
        archive.write(Path("backend") / INSTRUCTIONS, INSTRUCTIONS)
        archive.writestr("CHANGES.csv", manifest.getvalue())
    (destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(manifest.getvalue())

    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
