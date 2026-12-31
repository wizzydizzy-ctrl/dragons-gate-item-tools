"""Run the sellall tests on the public DragonGateItemTools package in a temporary profile."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
from zipfile import ZipFile


def main(archive):
    with ZipFile(archive) as package:
        root = ElementTree.fromstring(package.read("DragonGateItemTools.xml"))
        script = root.findtext(".//Script/script")
        if not script:
            raise ValueError("Missing DragonGateItemTools script")
    with TemporaryDirectory() as profile:
        runtime = Path(profile) / "DragonGateItemTools.lua"
        runtime.write_text(script, encoding="utf-8")
        (Path(profile) / "DragonGateItemToolsData").mkdir(parents=True)
        subprocess.run([os.environ.get("LUA", "lua"), Path(__file__).with_name("sellall.lua"),
                        runtime, profile], check=True)


if __name__ == "__main__":
    main(sys.argv[1])
