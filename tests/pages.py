"""Check project-relative navigation and published installer bytes."""
from html.parser import HTMLParser
from pathlib import Path
import sys
from urllib.parse import urljoin, urlsplit
from urllib.request import urlopen

BASE = "https://xentek.github.io/homezick/"
PAGES = {"", "install/", "castles/", "commands/", "commands/link/"}
ASSETS = {"style.css", "images/homezick.svg", "images/icon.svg"}


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.urls = set()

    def handle_starttag(self, tag, attrs):
        self.urls.update(value for key, value in attrs if key in ("href", "src"))


def check(live):
    def read(path):
        if live:
            with urlopen(BASE + path, timeout=15) as response:
                if response.geturl() != BASE + path:
                    raise ValueError(f"Unexpected redirect for {path}")
                data = response.read()
        else:
            file = Path("site/public") / path
            data = (file / "index.html" if file.is_dir() else file).read_bytes()
        if not data:
            raise ValueError(f"Empty file at {path}")
        return data

    found = set()
    pending = {""}
    while pending:
        path = pending.pop()
        if path in found:
            continue
        found.add(path)
        data = read(path)
        if path and not path.endswith("/"):
            continue
        parser = Links()
        parser.feed(data.decode())
        for ref in parser.urls:
            url = urljoin(BASE + path, ref)
            if urlsplit(url).netloc != urlsplit(BASE).netloc:
                continue
            if not url.startswith(BASE):
                raise ValueError(f"{path} links outside the project at {ref}")
            pending.add(url.split("#")[0][len(BASE):])
    missing = (PAGES | ASSETS) - found
    if missing:
        raise ValueError(f"Unreachable pages or assets: {missing}")
    if read("installer.sh") != Path("installer.sh").read_bytes():
        raise ValueError("The installer differs from the checked-out revision")
    print(f"Checked {len(found)} pages and assets plus installer.sh")


if __name__ == "__main__":
    check(sys.argv[1:] == ["--live"])
