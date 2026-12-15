"""Build the cPanel delta and a separate backup of the exact release source."""
import csv
import io
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

BASE = "c10018201ab7cd8ed1737c22ebb7ac06d86875c5"
VERSION = "0.10.26"
PURPOSE = {
    "public_html/admin/mobile/index.php": "Configure WhatsApp support and review mobile support initiations in Power Space.",
    "public_html/api/central/index.php": "Serve support contact settings and record authenticated mobile support initiations.",
    "public_html/nu-mobile/account-settings/service.php": "Validate and synchronize style, cover and dark mode settings in the existing JSON.",
    "public_html/nu-mobile/support/service.php": "Validate support settings and record rate-limited initiation metadata.",
    "sql/mobile-support-0.10.26.sql": "Create the optional support event log in the Central Account database.",
}

def main():
    status = subprocess.check_output(
        ["git","diff","--name-status","--diff-filter=AM",BASE,"HEAD","--",
         "backend/public_html","backend/sql"], text=True,
    ).splitlines()
    changes = {name.removeprefix("backend/"): kind for kind, name in (row.split("\t") for row in status)}
    if changes.keys() != PURPOSE.keys():
        raise ValueError(f"Update the release manifest for {sorted(changes.keys() ^ PURPOSE.keys())}")

    manifest = io.StringIO()
    writer = csv.writer(manifest, lineterminator="\n")
    writer.writerow(["File name","Path in package","Change","Purpose","Upload to server","Database migration required"])
    bundle = Path(f"NOUN-Update-{VERSION}-cPanel-Changes.zip")
    with ZipFile(bundle,"w",ZIP_DEFLATED) as archive:
        for name, purpose in sorted(PURPOSE.items()):
            sql = name.startswith("sql/")
            writer.writerow([Path(name).name,name,{"A":"New","M":"Modified"}[changes[name]],purpose,
                "Import in phpMyAdmin" if sql else "Yes",
                "For support initiation logging only" if sql or name.endswith("/support/service.php") else "No"])
            archive.write(Path("backend")/name, arcname=name)
        for filename in (f"INSTALL-MOBILE-{VERSION}.md", f"CHANGELOG-{VERSION}.md"):
            archive.write(Path("backend")/filename, arcname=filename)
        archive.writestr("CHANGES.csv", manifest.getvalue())
    with ZipFile(bundle) as archive:
        if archive.testzip() is not None:
            raise ValueError("Invalid cPanel ZIP")

    subprocess.run(["git","archive","--format=zip",f"--prefix=NOUN-Update-{VERSION}-source/",
        "-o",f"NOUN-Update-{VERSION}-Source.zip","HEAD"],check=True)

if __name__=="__main__":
    main()
