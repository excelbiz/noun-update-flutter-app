"""Check native ELF page alignment for the Play Android App Bundle."""

import struct
import sys
from zipfile import ZipFile


def verify(path: str) -> None:
    with ZipFile(path) as bundle:
        libraries = [name for name in bundle.namelist()
                     if '/lib/arm64-v8a/' in name and name.endswith('.so')]
        if not libraries:
            raise SystemExit('The bundle is missing ARM64 libraries.')
        for name in libraries:
            with bundle.open(name) as library:
                header = library.read(64)
                if header[:6] != b'\x7fELF\x02\x01':
                    raise SystemExit(f'Unexpected ARM64 ELF format in {name}')
                offset = struct.unpack_from('<Q', header, 32)[0]
                entry_size, count = struct.unpack_from('<HH', header, 54)
                library.seek(offset)
                for _ in range(count):
                    program_header = library.read(entry_size)
                    if struct.unpack_from('<I', program_header)[0] != 1:
                        continue
                    alignment = struct.unpack_from('<Q', program_header, 48)[0]
                    if alignment < 16384:
                        raise SystemExit(f'{name} has a load segment aligned to {alignment} bytes.')
            print(f'16 KB ELF alignment verified for {name}')
        if any(name.startswith('META-INF/') and name.endswith(('.RSA', '.DSA', '.EC')) for name in bundle.namelist()):
            raise SystemExit('The Play bundle unexpectedly has a signature.')


if __name__ == '__main__':
    verify(sys.argv[1])
