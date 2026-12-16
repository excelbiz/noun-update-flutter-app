"""Package the cPanel delta and the exact source, without importing private website code into Git."""
import argparse
import csv
import io
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

from patch_study_hub_api import patch

BASE = "6172c3de695eeca23ca433f7f39590aecdca45b2"
VERSION = "0.10.27"
FILES = {
    "public_html/admin/mobile/index.php": ("Configure device push and link the review queues in Power Space.", "No"),
    "public_html/api/central/index.php": ("Provide referral, account deletion, Play checkout rules and reader actions.", "Central Account for referral and deletion"),
    "public_html/nu-mobile/core.php": ("Validate push configuration and rate-limit signed-in actions.", "No"),
    "public_html/nu-mobile/paper-reader.php": ("Read protected PDFs with bounded navigation, search and export.", "No"),
    "public_html/nu-mobile/premium-papers.php": ("Verify paper ownership for interactive reading, search and download.", "No"),
    "public_html/nu-mobile/render-paper.py": ("Render a lighter watermark and return private links and search highlights.", "No"),
    "public_html/nu-mobile/study-commerce/exams.php": ("Verify wallet-purchased summary search access.", "No"),
    "public_html/nu-mobile/study-commerce/summary-reader.php": ("Provide interactive page reading and encrypted private summary exports.", "No"),
    "public_html/nu-mobile/study-commerce/website-orders.php": ("Verify website-purchased summary search access.", "No"),
    "public_html/nu-mobile/mobile-accounts.php": ("Handle verified referrals, wallet credits and deletion requests.", "Central Account"),
    "public_html/power-space/mobile-account-requests.php": ("Review referrals and deletion requests in Power Space.", "Central Account"),
    "public_html/account/delete-request.php": ("Let verified signed-in students request deletion from the web.", "Central Account"),
    "public_html/nu-mobile/study-hub/mobile.php": ("Synchronize membership, courses, progress, XP and Central Wallet billing.", "Study Hub"),
    "sql/mobile-accounts-0.10.27.sql": ("Add referral codes, referral reviews and deletion requests.", "Central Account"),
    "sql/study-hub-mobile-0.10.27.sql": ("Add Study Hub account links and saved activity request IDs.", "Study Hub"),
}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default=BASE)
    parser.add_argument("--destination", type=Path, default=Path("."))
    parser.add_argument("--website-study-hub-source", type=Path)
    options = parser.parse_args()
    options.destination.mkdir(parents=True, exist_ok=True)
    changes = subprocess.check_output(
        ["git", "diff", "--name-status", "--diff-filter=AM", options.base, "HEAD", "--", "backend/public_html", "backend/sql"],
        text=True,
    ).splitlines()
    changed = {name.removeprefix("backend/"): action for action, name in (row.split("\t") for row in changes)}
    if changed.keys() != FILES.keys():
        raise ValueError(f"Check the release manifest for {sorted(changed.keys() ^ FILES.keys())}")

    manifest = io.StringIO()
    writer = csv.writer(manifest, lineterminator="\n")
    writer.writerow(["File name", "Path in package", "Change", "Purpose", "Upload to server", "Database migration required"])
    package = options.destination / f"NOUN-Update-{VERSION}-cPanel-Changes.zip"
    with ZipFile(package, "w", ZIP_DEFLATED) as archive:
        for name, (purpose, db) in FILES.items():
            sql = name.startswith("sql/")
            writer.writerow([Path(name).name, name, {"A": "New", "M": "Modified"}[changed[name]], purpose,
                             "Import in phpMyAdmin" if sql else "Yes", db])
            archive.write(Path("backend") / name, arcname=name)
        if options.website_study_hub_source:
            with TemporaryDirectory() as temporary:
                output = Path(temporary) / "study-hub-api.php"
                patch(options.website_study_hub_source, output)
                archive.write(output, arcname="public_html/study-hub-api.php")
            how = "Yes, or apply the hook to a more recent live copy"
        else:
            how = "Apply STUDY-HUB-API-HOOK.md to the live file"
        writer.writerow(["study-hub-api.php", "public_html/study-hub-api.php", "Modified",
                         "Dispatch the new bearer-authenticated mobile actions to the existing Study Hub API.", how, "Study Hub"])
        for name in (f"INSTALL-MOBILE-{VERSION}.md", f"CHANGELOG-{VERSION}.md", "STUDY-HUB-API-HOOK.md"):
            archive.write(Path("backend") / name, arcname=name)
        archive.writestr("CHANGES.csv", manifest.getvalue())
    with ZipFile(package) as archive:
        if archive.testzip() is not None:
            raise ValueError("Invalid cPanel ZIP")
    subprocess.run(["git", "archive", "--format=zip", f"--prefix=NOUN-Update-{VERSION}-source/",
                    "-o", str(options.destination / f"NOUN-Update-{VERSION}-Source.zip"), "HEAD"], check=True)


if __name__ == "__main__":
    main()
