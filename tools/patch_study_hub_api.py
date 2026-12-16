"""Add the isolated mobile action to the existing Study Hub API."""

from pathlib import Path
import argparse

ANCHOR = b"$action = $_GET['action'] ?? $_POST['action'] ?? '';"
HOOK = b"""// NOUN Update mobile reader and membership bridge.
if (($_GET['action'] ?? null) === 'nounMobileStudyHub') {
    require_once __DIR__ . '/nu-mobile/study-hub/mobile.php';
    nu_mobile_study_hub($pdo, $geminiApiKeys);
}

"""


def patch(source: Path, output: Path) -> None:
    data = source.read_bytes()
    if data.count(ANCHOR) != 1 or not data.lstrip().startswith(b'<?php'):
        raise ValueError('This is not the expected website Study Hub API.')
    if b'nu_mobile_study_hub($pdo, $geminiApiKeys);' in data:
        raise ValueError('The Study Hub API already has its mobile bridge.')
    newline = b'\r\n' if b'\r\n' in data else b'\n'
    output.write_bytes(data.replace(ANCHOR, HOOK.replace(b'\n', newline) + ANCHOR, 1))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    arguments = parser.parse_args()
    patch(arguments.source, arguments.output)
