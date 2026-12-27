"""Download the Road Traffic Fine Management Process log from 4TU.ResearchData.

The published GitHub repository does not store the binary log
data/Road_Traffic_Fine_Management_Process.xes.gz (MD5 dc4cae9a592938af92932ca6c043baeb).
Run this script to download it, and DATA.xml, from 4TU.ResearchData.
Source: de Leoni, M. & Mannhardt, F. (2015). DOI 10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5
"""
import hashlib
import io
import sys
import urllib.request
import zipfile
from pathlib import Path

URL = "https://data.4tu.nl/ndownloader/items/806acd1a-2bf2-4e39-be21-69b8cad10909/versions/1"
DATA = Path(__file__).resolve().parents[1] / "data"
EXPECTED = {
    "Road_Traffic_Fine_Management_Process.xes.gz": "dc4cae9a592938af92932ca6c043baeb",
    "DATA.xml": "9ab41266e9d6d75fa4fe612bd140fbbf",
}


def main() -> None:
    print(f"Downloading {URL}")
    with urllib.request.urlopen(URL, timeout=120) as r:
        blob = r.read()
    with zipfile.ZipFile(io.BytesIO(blob)) as z:
        for name, md5 in EXPECTED.items():
            content = z.read(name)
            got = hashlib.md5(content).hexdigest()
            if got != md5:
                sys.exit(f"MD5 mismatch for {name}: {got}")
            (DATA / name).write_bytes(content)
            print(f"Saved data/{name} ({len(content):,} bytes, MD5 OK)")


if __name__ == "__main__":
    main()
