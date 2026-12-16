"""Prepare Android artwork using the website logo or the verified bundled logo."""
from pathlib import Path
from urllib.request import Request, urlopen
from PIL import Image
from io import BytesIO
url = 'https://nounupdate.com/images/logo.webp'
folder = Path('assets/images')
folder.mkdir(parents=True, exist_ok=True)
try:
    with urlopen(Request(url, headers={'User-Agent': 'NOUNUpdate-App-Build/1.0'}), timeout=12) as response:
        data = response.read(5_000_001)
    if len(data) > 5_000_000:
        raise ValueError('Logo exceeds 5 MB')
    logo = Image.open(BytesIO(data)).convert('RGBA')
    if min(logo.size) < 32 or logo.getbbox() is None:
        raise ValueError('Invalid logo dimensions')
    (folder / 'logo.webp').write_bytes(data)
    print('Prepared branding from the live NOUN Update logo.')
except (OSError, ValueError):
    logo = Image.open(folder / 'noun_update_logo.png').convert('RGBA')
    print('Website logo download unavailable. Using the verified NOUN Update logo bundled with the source.')

box = logo.getbbox()
if box is None or min(logo.size) < 32:
    raise ValueError('Invalid bundled NOUN Update logo')
logo = logo.crop(box)
logo.save(folder / 'noun_update_logo.png')
# Adaptive icons need a safe inner region so launchers do not clip the emblem.
canvas=Image.new('RGBA',(1024,1024));logo.thumbnail((600,600),Image.Resampling.LANCZOS)
canvas.alpha_composite(logo,((1024-logo.width)//2,(1024-logo.height)//2))
canvas.save(folder/'launcher_foreground.png')
