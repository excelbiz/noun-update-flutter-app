"""Package the minimal 0.10.29 Study Hub server delta and exact source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.29"
BASE = "8795e0800782a71f5da22ea2ffc33e31ba5373f2"
MOBILE = "public_html/nu-mobile/study-hub/mobile.php"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--destination", type=Path, default=Path("."))
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    changed = subprocess.check_output(
        ["git", "diff", "--name-only", BASE, "HEAD", "--", "backend/public_html", "backend/sql"], text=True,
    ).splitlines()
    if changed != ["backend/" + MOBILE]:
        raise ValueError("The 0.10.29 server delta does not match the deployment manifest.")

    text = io.StringIO()
    writer = csv.writer(text, lineterminator="\n")
    writer.writerow(["cPanel destination", "Operation", "Purpose", "SQL"])
    writer.writerow([MOBILE, "Replace", "Deliver detailed Study Hub progress and repair older knowledge checks.", "None"])
    with ZipFile(args.destination / f"NOUN-Update-{VERSION}-cPanel-Changes.zip", "w", ZIP_DEFLATED) as archive:
        archive.write(Path("backend") / MOBILE, MOBILE)
        archive.write("backend/INSTALL-STUDY-SPRINTS-0.10.29.md", "INSTALL-STUDY-SPRINTS-0.10.29.md")
        archive.writestr("CHANGES.csv", text.getvalue())
    (args.destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(text.getvalue())
    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(args.destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
