"""Render one private PDF page with the buyer's viewing reference."""

from io import BytesIO
from pathlib import Path
import re
import sys

import fitz
from PIL import Image, ImageDraw, ImageFont


def render_page(path: Path, number: int, reference: str, max_pages: int, max_bytes: int) -> bytes:
    if not 0 <= number <= max_pages <= 1200 or not 1 <= max_bytes <= 50_000_000:
        raise ValueError("Invalid page request")
    if number and not re.fullmatch(r"[0-9A-F]{12}", reference):
        raise ValueError("Invalid reader reference")
    if not 0 < path.stat().st_size <= max_bytes:
        raise ValueError("Unsupported paper size")
    with fitz.open(str(path), filetype="pdf") as document:
        if (document.needs_pass and not document.authenticate("")) or not 1 <= len(document) <= max_pages or number > len(document):
            raise ValueError("Page unavailable")
        if number == 0:
            return str(len(document)).encode("ascii")
        page = document[number - 1]
        scale = min(3, 1500 / max(page.rect.width, page.rect.height))
        pixmap = page.get_pixmap(matrix=fitz.Matrix(scale, scale), colorspace=fitz.csRGB, alpha=False)
        image = Image.frombytes("RGB", (pixmap.width, pixmap.height), pixmap.samples)

    label = f"NOUN Update | VIEW {reference}"
    stamp = Image.new("RGBA", image.size)
    draw = ImageDraw.Draw(stamp)
    try:
        font = ImageFont.load_default(size=20)
    except TypeError:
        font = ImageFont.load_default()
    for offset in [0.23, 0.52, 0.81, 0.97]:
        draw.text((image.width * 0.5, image.height * offset), label,
                  fill=(7, 82, 48, 120), font=font, anchor="mm")
    page_image = Image.alpha_composite(image.convert("RGBA"), stamp).convert("RGB")
    output = BytesIO()
    page_image.save(output, "JPEG", quality=86, optimize=True)
    return output.getvalue()


if __name__ == "__main__":
    sys.stdout.buffer.write(render_page(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3],
                                       int(sys.argv[4]), int(sys.argv[5])))
