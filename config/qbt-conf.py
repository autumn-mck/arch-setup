#!/usr/bin/env python3
"""Set the qBittorrent options qbt-flatten needs, leaving the rest of the config alone.

Usage: qbt-conf.py <path to qBittorrent.conf> <path to qbt-flatten>
"""

import configparser
import os
import sys

conf_path, flatten_path = sys.argv[1:3]

SETTINGS = {
    "Preferences": {
        "WebUI\\Enabled": "true",
        "WebUI\\Address": "127.0.0.1",
        "WebUI\\Port": "8080",
        "WebUI\\LocalHostAuth": "false",
    },
    "AutoRun": {
        "OnTorrentAdded\\Enabled": "true",
        "OnTorrentAdded\\Program": f'{flatten_path} \\"%K\\"',
    },
}

# Qt's ini flavour: case-sensitive keys, "=" only, nothing is a comment or an interpolation
conf = configparser.RawConfigParser(
    delimiters=("=",), comment_prefixes=("\0",), strict=False, default_section="\0"
)
conf.optionxform = str
conf.read(conf_path, encoding="utf-8")

for section, values in SETTINGS.items():
    if not conf.has_section(section):
        conf.add_section(section)
    for key, value in values.items():
        conf.set(section, key, value)

os.makedirs(os.path.dirname(conf_path), exist_ok=True)
tmp_path = conf_path + ".new"
with open(tmp_path, "w", encoding="utf-8") as f:
    conf.write(f, space_around_delimiters=False)
os.replace(tmp_path, conf_path)
