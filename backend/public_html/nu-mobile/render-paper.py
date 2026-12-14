"""Render one private PDF page with the buyer's viewing reference."""

from pathlib import Path
import re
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


def encode_jpeg(pixmap) -> bytes:
    for quality in (84, 68, 52):
        try:
            result = pixmap.tobytes("jpeg", jpg_quality=quality)
        except (TypeError, ValueError):
            # Older PyMuPDF wheels expose JPEG through their optional Pillow adapter.
            try:
                result = pixmap.pil_tobytes(format="JPEG", quality=quality)
            except (ImportError, AttributeError) as error:
                raise ReaderIssue("NU_READER_DEPENDENCY") from error
        if result.startswith(b"\xff\xd8\xff") and len(result) < 1_500_000:
            return result
    raise ReaderIssue("NU_READER_DOCUMENT")


def render_page(path: Path, number: int, reference: str, max_pages: int, max_bytes: int) -> bytes:
    if not -1 <= number <= max_pages <= 1200 or not 1 <= max_bytes <= 50 * 1024 * 1024:
        raise ValueError("Invalid page request")
    if number and not re.fullmatch(r"[0-9A-F]{12}", reference):
        raise ValueError("Invalid reader reference")
    if not 0 < path.stat().st_size <= max_bytes:
        raise ReaderIssue("NU_READER_LIMIT")
    with fitz.open(str(path), filetype="pdf") as document:
        if document.needs_pass and not document.authenticate(""):
            raise ReaderIssue("NU_READER_PASSWORD")
        if not 1 <= len(document) <= max_pages:
            raise ReaderIssue("NU_READER_LIMIT")
        if number > len(document):
            raise ReaderIssue("NU_READER_DOCUMENT")
        if number == 0:
            return str(len(document)).encode("ascii")
        page = document[max(0, number - 1)]
        stamp_page(page, reference)
        scale = min(3, 1500 / max(page.rect.width, page.rect.height))
        pixmap = page.get_pixmap(matrix=fitz.Matrix(scale, scale), colorspace=fitz.csRGB, alpha=False)
        jpeg = encode_jpeg(pixmap)
        return str(len(document)).encode("ascii") if number == -1 else jpeg


if __name__ == "__main__":
    try:
        sys.stdout.buffer.write(render_page(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3],
                                           int(sys.argv[4]), int(sys.argv[5])))
    except ReaderIssue as error:
        sys.stdout.write(str(error))
        sys.exit(1)
    except (OSError, RuntimeError, ValueError):
        sys.stdout.write("NU_READER_DOCUMENT")
        sys.exit(1)
