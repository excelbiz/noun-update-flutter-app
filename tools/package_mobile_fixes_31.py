"""Package the 0.10.31 server replacements and matching Flutter source."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

VERSION = "0.10.31"
BASE = "775726e8f10c82c65eb0d9e89349cfbae53f290f"
INSTRUCTIONS = "INSTALL-NOUN-UPDATE-0.10.31.md"
FILES = {
    "public_html/api/generate-exam.php": "Share the existing generator with the mobile API.",
    "public_html/nu-mobile/pop-practice/website-engine.php": "Call the generator directly on the server.",
    "public_html/nu-mobile/pop-practice/cache.php": "Identify e-exams and store generated POP papers by difficulty.",
    "public_html/nu-mobile/pop-practice/grading.php": "Accept the existing revision format for course variants.",
    "public_html/nu-mobile/paper-reader.php": "Preserve the encrypted download stream through proxies.",
    "public_html/nu-mobile/premium-papers.php": "Show which purchases include a PDF download.",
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
