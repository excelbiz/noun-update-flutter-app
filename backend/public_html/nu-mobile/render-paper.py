"""Render one private PDF page with the buyer's viewing reference."""

from __future__ import annotations

from pathlib import Path
import json
import re
import secrets
import sys

try:
    import pymupdf as fitz
except ImportError:
    try:
        import fitz
    except ImportError:
        sys.stdout.write("NU_READER_DEPENDENCY")
        sys.exit(1)

if not hasattr(fitz, "open") or not hasattr(fitz, "Pixmap"):
    sys.stdout.write("NU_READER_DEPENDENCY")
    sys.exit(1)


class ReaderIssue(Exception):
    pass


def stamp_page(page, reference: str) -> None:
    label = f"NOUN Update | VIEW {reference}"
    rect = page.rect
    font_size = min(14, rect.width / 23)
    width = fitz.get_text_length(label, fontname="helv", fontsize=font_size)
    for offset in (0.23, 0.52, 0.81, 0.97):
        point = fitz.Point(max(1, (rect.width - width) / 2), rect.height * offset)
        page.insert_text(point * page.derotation_matrix, label, fontsize=font_size,
                         color=(0.03, 0.32, 0.19), fill_opacity=0.5, rotate=page.rotation)


def encode_jpeg(pixmap) -> bytes | None:
    for quality in (84, 68, 52):
        try:
            result = pixmap.tobytes("jpeg", jpg_quality=quality)
        except (TypeError, ValueError):
            # Older PyMuPDF wheels expose JPEG through their optional Pillow adapter.
            try:
                result = pixmap.pil_tobytes(format="JPEG", quality=quality)
            except (ImportError, AttributeError) as error:
                raise ReaderIssue("NU_READER_DEPENDENCY") from error
        if (result.startswith(b"\xff\xd8\xff") and result.endswith(b"\xff\xd9")
                and len(result) < 1_500_000):
            return result
    return None


def render_page(path: Path, number: int, reference: str, max_pages: int, max_bytes: int,
                master_password: str = "", export_password: str | None = None) -> bytes:
    if not -2 <= number <= max_pages <= 1200 or not 1 <= max_bytes <= 50 * 1024 * 1024:
        raise ValueError("Invalid page request")
    if number and not re.fullmatch(r"[0-9A-F]{12}", reference):
        raise ValueError("Invalid reader reference")
    if not 0 < path.stat().st_size <= max_bytes:
        raise ReaderIssue("NU_READER_LIMIT")
    with fitz.open(str(path), filetype="pdf") as document:
        if document.needs_pass and not document.authenticate(master_password):
            raise ReaderIssue("NU_READER_PASSWORD")
        if not 1 <= len(document) <= max_pages:
            raise ReaderIssue("NU_READER_LIMIT")
        if number > len(document):
            raise ReaderIssue("NU_READER_DOCUMENT")
        if number == 0:
            return str(len(document)).encode("ascii")
        if number == -2:
            if not export_password or not re.fullmatch(r"NOUN?[0-9]{8,14}", export_password):
                raise ValueError("Invalid download password")
            for page in document:
                stamp_page(page, reference)
            return document.tobytes(
                garbage=3, deflate=True, encryption=fitz.PDF_ENCRYPT_AES_256,
                owner_pw=secrets.token_hex(16), user_pw=export_password,
                permissions=fitz.PDF_PERM_PRINT | fitz.PDF_PERM_PRINT_HQ,
            )
        page = document[max(0, number - 1)]
        stamp_page(page, reference)
        long_edge = max(page.rect.width, page.rect.height)
        if long_edge <= 0:
            raise ReaderIssue("NU_READER_DOCUMENT")
        for target in (1500, 1100, 760):
            scale = min(3, target / long_edge)
            pixmap = page.get_pixmap(matrix=fitz.Matrix(scale, scale), colorspace=fitz.csRGB, alpha=False)
            jpeg = encode_jpeg(pixmap)
            if jpeg is not None:
                return str(len(document)).encode("ascii") if number == -1 else jpeg
        raise ReaderIssue("NU_READER_DOCUMENT")


if __name__ == "__main__":
    try:
        credentials = json.loads(sys.stdin.buffer.read(2048) or b"{}")
        sys.stdout.buffer.write(render_page(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3],
                                           int(sys.argv[4]), int(sys.argv[5]),
                                           credentials.get("master", ""), credentials.get("export")))
    except ReaderIssue as error:
        sys.stdout.write(str(error))
        sys.exit(1)
    except (OSError, RuntimeError, ValueError):
        sys.stdout.write("NU_READER_DOCUMENT")
        sys.exit(1)
