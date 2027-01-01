#!/usr/bin/env python3
"""Build versioned Mudlet Item Tools packages."""
import argparse
import hashlib
import json
import re
from pathlib import Path
from xml.etree import ElementTree as ET
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

HERE = Path(__file__).resolve().parent
NAME = "DragonGateItemTools"
RELEASES = "https://github.com/wizzydizzy-ctrl/dragons-gate-item-tools/releases"


def lua_function(path):
    return "function(...)\n" + path.read_text(encoding="utf-8") + "\nend"


def write_package(output, name, script, *, version=None):
    root = ET.Element("MudletPackage", version="1.001")
    script_node = ET.SubElement(ET.SubElement(root, "ScriptPackage"), "Script",
                                isActive="yes", isFolder="no")
    ET.SubElement(script_node, "name").text = name + " Runtime"
    ET.SubElement(script_node, "script").text = script
    metadata = f'mpackage = "{name}"\n'
    if version:
        metadata += f'title = "Dragon\'s Gate Item Tools"\nversion = "{version}"\n'
        aliases = ET.SubElement(root, "AliasPackage")
        for command, names in (("getall", "getall|pickroom"), ("sellall", "sellall|sellcarried"), ("sellhunt", "sellhunt")):
            alias = ET.SubElement(aliases, "Alias", isActive="yes", isFolder="no")
            ET.SubElement(alias, "name").text = command + " Command"
            ET.SubElement(alias, "regex").text = rf"(?i)^(?:{names})(?:[ \t]+(.*))?$"
            ET.SubElement(alias, "script").text = (
                f'if DGItemTools then DGItemTools.command("{command}", matches[2]) '
                'else echo("\\n[DG Items] Package failed to load.\\n") end'
            )
    path = output / f"{name}.mpackage"
    members = {
        f"{name}.xml": ET.tostring(root, encoding="utf-8", xml_declaration=True),
        "config.lua": metadata,
        "NOTICE.txt": (HERE / "NOTICE.txt").read_bytes(),
    }
    with ZipFile(path, "w") as archive:
        for filename, data in members.items():
            member = ZipInfo(filename, (2020, 1, 1, 0, 0, 0))
            member.compress_type = ZIP_DEFLATED
            member.external_attr = 0o644 << 16
            archive.writestr(member, data)
    return path


def build(version, output):
    if not re.fullmatch(r"\d{1,6}\.\d{1,6}\.\d{1,6}", version):
        raise ValueError("Use a version such as 1.1.0.")
    output.mkdir(parents=True, exist_ok=True)
    bootstrap = "local initialize = " + lua_function(HERE / "package.lua") + "\n"
    functions = ",\n".join(lua_function(HERE / fn) for fn in ("updater.lua", "sha256.lua"))
    catalog = lua_function(HERE / "data" / "DragonGateItemSelectors.lua")
    engine = lua_function(HERE / "src" / "DragonGateItemTools.lua")
    sellhunt = lua_function(HERE / "src" / "SellHunt.lua")
    smith = lua_function(HERE / "src" / "Skugz.lua")
    shared = lua_function(HERE / "data" / "DragonGateLootWords.lua")
    values = lua_function(HERE / "data" / "DragonGateLootValues.lua")
    status_box = lua_function(HERE / "StatusBox.lua")
    abbreviations = lua_function(HERE / "CommandAbbreviations.lua")
    client = lua_function(HERE / "CoreClient.lua")
    game_data = lua_function(HERE / "GameData.lua")
    runtime = (bootstrap + f'initialize({{version = "{version}", catalog = ({catalog})(),'
               f' engine = {engine}, sellhunt = {sellhunt}, smith = {smith}, sharedLoot = {shared},'
               f' lootValues = ({values})(), statusBox = ({status_box})(), abbreviate = ({abbreviations})(), client = ({client})(), game = ({game_data})()}}, {functions})\n')
    installer_name = NAME + "Installer"
    installer = (
        bootstrap + "tempTimer(0.25, function()\n"
        f'    local removed, reason = uninstallPackage("{installer_name}")\n'
        '    if not removed then echo("\\n[DG Items] " .. tostring(reason) .. "\\n"); return end\n'
        f"    initialize({{}}, {functions})\nend)\n"
    )

    for script in (runtime, installer):
        if "/Users/" in script or "docs.google.com/" in script:
            raise ValueError("The release contains a local path or a nonpublic source link.")

    asset = write_package(output, NAME, runtime, version=version)
    write_package(output, installer_name, installer)
    payload = asset.read_bytes()
    manifest = {
        "package": NAME, "version": version, "minimum_mudlet": "5.0.0",
        "archive_url": f"{RELEASES}/download/v{version}/{asset.name}",
        "archive_size": len(payload), "sha256": hashlib.sha256(payload).hexdigest(),
    }
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return asset


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("--output", type=Path, default=HERE / "dist")
    args = parser.parse_args()
    print(build(args.version, args.output))
