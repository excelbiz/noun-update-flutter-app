"""Render one private PDF page with the buyer's viewing reference."""

from __future__ import annotations

from pathlib import Path
import base64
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
    font_size = min(10, rect.width / 33)
    width = fitz.get_text_length(label, fontname="helv", fontsize=font_size)
    point = fitz.Point(max(1, (rect.width - width) / 2), rect.height * 0.975)
    page.insert_text(point * page.derotation_matrix, label, fontsize=font_size,
                     color=(0.03, 0.32, 0.19), fill_opacity=0.095, rotate=page.rotation)


def normal_rect(page, box, *, rotate=False):
    box = fitz.Rect(box)
    if rotate:
        box = box * page.rotation_matrix
    bounds = page.rect
    box = box & bounds
    if box.is_empty or bounds.is_empty:
        return None
    return [round((value - origin) / size, 5) for value, origin, size in (
        (box.x0, bounds.x0, bounds.width), (box.y0, bounds.y0, bounds.height),
        (box.x1, bounds.x0, bounds.width), (box.y1, bounds.y0, bounds.height),
    )]


def internal_links(page, total):
    for link in page.get_links()[:180]:
        destination = link.get('page')
        if link.get('kind') == fitz.LINK_GOTO and isinstance(destination, int) and 0 <= destination < total:
            rect = normal_rect(page, link['from'])
            if rect:
                yield {'page': destination + 1, 'rect': rect}


def clean_heading(value):
    return ' '.join(str(value).split())[:180]


def document_contents(document):
    contents = [
        {'title': clean_heading(title), 'page': page, 'level': min(level, 4)}
        for level, title, page in document.get_toc()
        if 1 <= page <= len(document) and clean_heading(title)
    ]
    if contents:
        return contents[:240]

    # Publishers may use clickable contents without saving a PDF bookmark tree.
    for page in (document[index] for index in range(min(16, len(document)))):
        for link in internal_links(page, len(document)):
            x0, y0, x1, y1 = link['rect']
            bounds = page.rect
            box = fitz.Rect(x0 * bounds.width, y0 * bounds.height,
                            x1 * bounds.width, y1 * bounds.height) * page.derotation_matrix
            title = clean_heading(page.get_textbox(box + (-2, -2, 2, 2)))
            if title and link['page'] > page.number + 1:
                entry = {'title': title, 'page': link['page'], 'level': 1}
                if entry not in contents:
                    contents.append(entry)
                if len(contents) >= 200:
                    return contents
    return contents


def search_document(document, query, first):
    matches = []
    limit = min(len(document), first + 95)
    for number in range(first, limit + 1):
        page = document[number - 1]
        rects = []
        for box in page.search_for(query)[:32]:
            coordinates = normal_rect(page, box, rotate=True)
            if coordinates:
                rects.append(coordinates)
        if rects:
            matches.append({'page': number, 'rects': rects})
        if len(matches) == 30:
            limit = number
            break
    return {'matches': matches, 'next_page': limit + 1 if limit < len(document) else None}


def packet(data):
    return json.dumps(data, ensure_ascii=False, separators=(',', ':')).encode('utf-8')


def encode_jpeg(pixmap, lite=False) -> bytes | None:
    for quality in ((67, 52) if lite else (84, 68, 52)):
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
                master_password: str = "", export_password: str | None = None,
                reader: dict | None = None) -> bytes:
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
        reader = reader or {}
        if number == 0:
            if reader.get('mode') == 'contents':
                return packet({'pages': len(document), 'contents': document_contents(document)})
            if reader.get('mode') == 'search':
                query = reader.get('query')
                first = reader.get('first')
                if not isinstance(query, str) or not 2 <= len(query) <= 64 or not isinstance(first, int) or not 1 <= first <= len(document):
                    raise ValueError('Invalid search')
                return packet(search_document(document, query, first))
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
        lite = reader.get('lite') is True
        links = list(internal_links(page, len(document))) if reader.get('mode') == 'interactive' else []
        for target in ((980, 760) if lite else (1500, 1100, 760)):
            scale = min(3, target / long_edge)
            pixmap = page.get_pixmap(matrix=fitz.Matrix(scale, scale), colorspace=fitz.csRGB, alpha=False)
            jpeg = encode_jpeg(pixmap, lite)
            if jpeg is not None:
                if number == -1:
                    return str(len(document)).encode("ascii")
                if reader.get('mode') == 'interactive':
                    return packet({'jpeg': base64.b64encode(jpeg).decode('ascii'), 'links': links,
                                   'width': pixmap.width, 'height': pixmap.height})
                return jpeg
        raise ReaderIssue("NU_READER_DOCUMENT")


if __name__ == "__main__":
    try:
        credentials = json.loads(sys.stdin.buffer.read(2048) or b"{}")
        sys.stdout.buffer.write(render_page(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3],
                                           int(sys.argv[4]), int(sys.argv[5]),
                                           credentials.get("master", ""), credentials.get("export"),
                                           credentials.get("reader")))
    except ReaderIssue as error:
        sys.stdout.write(str(error))
        sys.exit(1)
    except (OSError, RuntimeError, ValueError):
        sys.stdout.write("NU_READER_DOCUMENT")
        sys.exit(1)
