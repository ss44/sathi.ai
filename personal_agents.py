"""Local, read-only bridge for the Sathi composer. Outputs one JSON value."""

import json
import os
import re
import stat
import sys
from contextlib import contextmanager

MAX_BYTES = 256 * 1024
SKILL_ID = re.compile(r"\w[\w.-]{0,127}")


@contextmanager
def directory(name, parent=None):
    # Each component is opened relative to a pinned directory. Never check a
    # path and reopen it by name, including when a skill changes after discovery.
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    try:
        yield fd
    finally:
        os.close(fd)


def read_text(parent, name):
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_NOCTTY
    with os.fdopen(os.open(name, flags, dir_fd=parent), "rb") as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_BYTES:
            raise ValueError("Expected a small regular file")
        data = stream.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES or b"\0" in data:
            raise ValueError("Invalid text file")
        return data.decode("utf-8-sig")


def preferences(root):
    try:
        try:
            return read_text(root, "AGENTS.md")
        except FileNotFoundError:
            return read_text(root, "agent.md")
    except (OSError, ValueError):
        return ""


def metadata(document):
    # Read only the two display fields. Support plain and quoted strings,
    # indented continuations and block descriptions. Never evaluate YAML tags.
    lines = document.splitlines()
    if not lines or lines[0] != "---":
        raise ValueError("Missing front matter")
    end = lines.index("---", 1)
    if not any(line.strip() for line in lines[end + 1:]):
        raise ValueError("Missing skill instructions")
    fields = {}
    i = 1
    while i < end:
        line = lines[i]
        i += 1
        key, sep, value = line.partition(":")
        if not sep or key not in ("name", "description"):
            continue
        if key in fields:
            raise ValueError("Duplicate field")
        value = value.strip()
        if value in ("|", ">", "|-", ">-", "|+", ">+"):
            value = ""
        while i < end and (not lines[i] or lines[i][0].isspace()):
            value += " " + lines[i].strip()
            i += 1
        value = value.strip()
        if value.startswith('"'):
            value = json.loads(value)
        elif value.startswith("'") and value.endswith("'"):
            value = value[1:-1].replace("''", "'")
        elif not value or value[0] in "'[{!&*#|>":
            raise ValueError("Expected a string")
        fields[key] = value.strip()
    if not SKILL_ID.fullmatch(fields.get("name", "")) or not fields.get("description"):
        raise ValueError("Invalid skill metadata")
    return fields


def skill(skills, key, include_body=False):
    if not SKILL_ID.fullmatch(key):
        raise ValueError("Invalid directory")
    with directory(key, skills) as folder:
        document = read_text(folder, "SKILL.md")
    result = metadata(document)
    result["id"] = key
    if include_body:
        result["document"] = document
    return result


def discover(root):
    items = []
    with directory("skills", root) as skills:
        for key in sorted(os.listdir(skills)):
            try:
                items.append(skill(skills, key))
            except (OSError, ValueError):
                continue
    return items


def load(action, key=""):
    result = {}
    try:
        with directory(os.path.expanduser("~/.agents")) as root:
            if action == "list":
                return {"skills": discover(root)}
            if action == "send":
                result["preferences"] = preferences(root)
                if key:
                    with directory("skills", root) as skills:
                        result["skill"] = skill(skills, key, include_body=True)
    except (OSError, ValueError):
        pass  # Absent sources are optional. The caller checks any selection.
    return result


if __name__ == "__main__":
    print(json.dumps(load(*sys.argv[1:])))
