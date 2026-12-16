"""Exercise the private PDF renderer with a real outline, link and searchable text."""

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

import pymupdf as fitz

renderer = Path(__file__).resolve().parents[1] / "public_html/nu-mobile/render-paper.py"


def render(path, number, mode=None, **options):
    return subprocess.check_output(
        [sys.executable, str(renderer), str(path), str(number), "ABCDEF123456", "40", "10485760"],
        input=json.dumps({"reader": {"mode": mode, **options}, "export": "NOU123456789"}).encode(),
    )


with TemporaryDirectory() as temp:
    source = Path(temp) / "fixture.pdf"
    copy = Path(temp) / "download.pdf"
    with fitz.open() as pdf:
        pdf.new_page()
        pdf.new_page()
        pdf[0].insert_text((50, 75), "Thermodynamics")
        pdf[0].insert_link({"kind": fitz.LINK_GOTO, "from": fitz.Rect(47, 60, 155, 79), "page": 1, "to": fitz.Point(0, 0)})
        pdf[1].insert_text((50, 72), "Thermodynamics explains energy transfer.")
        pdf.set_toc([[1, "Contents", 1], [1, "Thermodynamics", 2]])
        pdf.save(source)

    document = json.loads(render(source, 0, "contents"))
    assert document["pages"] == 2 and document["contents"][1]["page"] == 2
    standard = json.loads(render(source, 1, "interactive"))
    low = json.loads(render(source, 1, "interactive", lite=True))
    assert standard["links"][0]["page"] == 2 and low["links"] == standard["links"]
    assert len(low["jpeg"]) < len(standard["jpeg"]) * 0.7
    assert max(low["width"], low["height"]) < max(standard["width"], standard["height"])
    matches = json.loads(render(source, 0, "search", query="Thermodynamics", first=1))
    assert [row["page"] for row in matches["matches"]] == [1, 2]
    assert all(0 < box[0] < box[2] < 1 for row in matches["matches"] for box in row["rects"])

    copy.write_bytes(render(source, -2))
    with fitz.open(copy) as pdf:
        assert pdf.needs_pass and not pdf.authenticate("wrong") and pdf.authenticate("NOU123456789")
        assert pdf[0].get_links()[0]["page"] == 1 and pdf.get_toc()[1][2] == 2
        assert "VIEW ABCDEF123456" in pdf[1].get_text()
        original = fitz.open(source)
        # Only the final part of the page gains visible pixels from the footer.
        raw = original[1].get_pixmap(alpha=False)
        stamped = pdf[1].get_pixmap(alpha=False)
        cutoff = round(raw.height * 0.9) * raw.stride
        assert raw.samples[:cutoff] == stamped.samples[:cutoff]
        assert raw.samples[cutoff:] != stamped.samples[cutoff:]
        assert max(abs(a - b) for a, b in zip(raw.samples[cutoff:], stamped.samples[cutoff:])) < 35
        original.close()
    print("PASS: contents, page links, keyword coordinates, lower-bandwidth JPEG, faded footer and encrypted export")
