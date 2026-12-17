"""Create the Study Coach delta and the exact tracked application source."""
import argparse
import csv
import hashlib
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

from patch_study_coach import patch_api, patch_course

BASE = "76a10fdc7c3289a8d2e28deda8f7fe9faac43b40"
VERSION = "0.10.28"
FILES = {
    "public_html/admin/mobile/index.php": ("Modified", "Link the coach from Power Space.", "Replace"),
    "public_html/nu-mobile/study-hub/mobile.php": ("Modified", "Recognise signed-in Study Hub links and sync coach access and progress.", "Replace"),
    "public_html/nu-mobile/study-hub/coach.php": ("New", "Read published lessons, mark reviewed questions, and serve authorised audio.", "Upload"),
    "public_html/nu-mobile/study-hub/coach-editor.php": ("New", "Author approved revisions and reserve generation budget.", "Upload"),
    "public_html/nu-mobile/study-hub/coach-web.php": ("New", "Open the same coach modules with the website Study Hub session.", "Upload"),
    "public_html/power-space/study-coach.php": ("New", "Manage pilot, recordings, revision history and aggregate usage.", "Upload"),
    "sql/study-hub-coach-0.10.28.sql": ("New", "Add disabled pilot settings, revisions, publication, audio jobs and usage.", "Import into the existing Study Hub DB"),
}
HOOKS = {
    "study-hub-api.php": ("Add the coach dispatch and shared website completion lock.", patch_api),
    "course_view.php": ("Route pilot lesson tiles and one sample from the existing website course path.", patch_course),
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--destination", type=Path, default=Path("."))
    parser.add_argument("--api-source", type=Path)
    parser.add_argument("--course-source", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    names = subprocess.check_output(["git", "diff", "--name-only", BASE, "HEAD",
                                     "--", "backend/public_html", "backend/sql"], text=True).splitlines()
    if {name.removeprefix("backend/") for name in names} != set(FILES):
        raise ValueError("The server delta differs from the Study Coach manifest.")

    manifest = io.StringIO()
    writer = csv.writer(manifest, lineterminator="\n")
    writer.writerow(["Destination", "Change", "Purpose", "Operation"])
    package = args.destination / f"NOUN-Update-{VERSION}-cPanel-Changes.zip"
    with ZipFile(package, "w", ZIP_DEFLATED) as archive:
        for path, change in FILES.items():
            archive.write(Path("backend") / path, path)
            writer.writerow([path, *change])
        origins = {"study-hub-api.php": args.api_source, "course_view.php": args.course_source}
        digest_list = []
        for path, (purpose, patch) in HOOKS.items():
            writer.writerow([f"public_html/{path}", "Modified", purpose, "Patch a current copy"])
            if origins[path]:
                data = origins[path].read_bytes()
                archive.writestr(f"website-base-matched/{path}", patch(data))
                digest_list.append(f"{hashlib.sha256(data).hexdigest()}  {path} (original supplied copy)")
        if digest_list:
            archive.writestr("website-base-matched/ORIGINAL-SHA256.txt", "\n".join(digest_list) + "\n")
        writer.writerow(["private-tools/study-coach-generate.php", "New", "Process one authorised synthesis job.", "Optional upload outside public_html"])
        archive.write("tools/study-coach-generate.php", "private-tools/study-coach-generate.php")
        archive.write("tools/patch_study_coach.py", "patch_study_coach.py")
        archive.write("backend/INSTALL-STUDY-COACH-0.10.28.md", "INSTALL-STUDY-COACH-0.10.28.md")
        archive.writestr("CHANGES.csv", manifest.getvalue())
    with ZipFile(package) as archive:
        if archive.testzip() is not None:
            raise ValueError("cPanel ZIP verification failed.")
    (args.destination / f"NOUN-Update-{VERSION}-Changed-Files.csv").write_text(manifest.getvalue())
    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(args.destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
