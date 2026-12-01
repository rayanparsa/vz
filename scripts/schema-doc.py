#!/usr/bin/env python3
"""Writes docs/reference/schema.md from schema/27.json.

    python3 scripts/schema-doc.py           write the file
    python3 scripts/schema-doc.py --check   fail when the file is out of date

Everything in the page comes from the schema: descriptions, types, defaults,
allowed values, examples and the rules in allOf/oneOf/dependentRequired. To
change the page, change the schema and run `make schema-doc`. A rule shape this
script does not know stops it with an error instead of being left out.
"""
from __future__ import annotations

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCHEMA = ROOT / "schema" / "27.json"
OUTPUT = ROOT / "docs" / "reference" / "schema.md"

schema = json.loads(SCHEMA.read_text())
defs = schema["$defs"]


def at(*keys):
    node = schema
    for key in keys:
        node = node[key]
    return node


# Objects in the order the page lists them: (anchor, title, where in lab.yaml, depth in the map, schema node).
SECTIONS = [
    ("lab", "Lab", "the top level", 0, schema),
    ("storage", "Storage", "storages.<name>", 1, defs["storage"]),
    ("node", "Node", "nodes[]", 1, defs["node"]),
    ("disk", "Disk", "nodes[].disks[]", 2, defs["disk"]),
    ("share", "Share", "nodes[].shares[]", 2, defs["share"]),
    ("display", "Display", "nodes[].displays[]", 2, defs["display"]),
    ("sound", "Sound", "nodes[].sound", 2, defs["node"]["properties"]["sound"]),
    ("usb-device", "USB device", "nodes[].usb[]", 2, defs["node"]["properties"]["usb"]["items"]),
    ("interface", "Interface", "nodes[].interfaces[]", 2, defs["interface"]),
    ("link", "Link", "links.<name>", 1, defs["link"]),
    ("switch", "Switch", "switches.<name>", 1, defs["switch"]),
    ("dhcp-reservation", "DHCP reservation", "switches.<name>.dhcpReservations[]", 2,
     defs["switch"]["properties"]["dhcpReservations"]["items"]),
    ("port-forwarding-rule", "Port forwarding rule", "switches.<name>.portForwarding[]", 2,
     defs["switch"]["properties"]["portForwarding"]["items"]),
]
OBJECT_ANCHORS = {id(node): anchor for anchor, _, _, _, node in SECTIONS}
DEF_ANCHORS = {name: anchor for anchor, _, _, _, node in SECTIONS for name, d in defs.items() if d is node}
VALUE_FORMATS = [name for name, d in defs.items() if d.get("type") != "object"]


def fail(message: str):
    sys.exit(f"schema-doc: {message}. Teach scripts/schema-doc.py this shape.")


def code(value) -> str:
    return f"`{value}`"


def scalar(value) -> str:
    """A value as YAML spells it."""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return f'"{value}"' if value in ("", "true", "false") or value[0].isdigit() and not value[-1].isalpha() else value
    if isinstance(value, dict):
        return "{" + ", ".join(f"{k}: {scalar(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "[" + ", ".join(scalar(v) for v in value) + "]"
    return json.dumps(value)


def resolve(node: dict) -> dict:
    ref = node.get("$ref")
    return defs[ref.split("/")[-1]] if ref else node


def describe_type(node: dict) -> str:
    """The Type column: the shape of a value and its limits."""
    ref = node.get("$ref")
    if ref:
        name = ref.split("/")[-1]
        if name in DEF_ANCHORS:
            return f"[{DEF_ANCHORS[name]}](#{DEF_ANCHORS[name]})"
        return f"[{name}](#{name.lower()})"
    if id(node) in OBJECT_ANCHORS:
        anchor = OBJECT_ANCHORS[id(node)]
        return f"[{anchor.replace('-', ' ')}](#{anchor})"
    if "const" in node:
        return code(scalar(node["const"]))
    if "enum" in node:
        return " \\| ".join(code(v) for v in node["enum"])
    if "anyOf" in node and all("format" in alt for alt in node["anyOf"]):
        return " or ".join(fmt_format(alt["format"]) for alt in node["anyOf"])
    if "oneOf" in node:
        return " or ".join(describe_type(alt) for alt in node["oneOf"])
    kind = node.get("type")
    if kind == "array":
        text = "list of " + describe_type(node["items"])
        if "minItems" in node:
            text += f", at least {node['minItems']}"
        return text
    if kind == "object" and isinstance(node.get("additionalProperties"), dict):
        keys = describe_type(node["propertyNames"]) if "propertyNames" in node else "string"
        return f"map of {keys} to {describe_type(node['additionalProperties'])}"
    if kind in ("integer", "number"):
        low, high = node.get("minimum"), node.get("maximum")
        if low is not None and high is not None:
            return f"{kind}, {low} to {high}"
        if low is not None:
            return f"{kind}, at least {low}"
        return kind
    if kind == "string":
        if "format" in node:
            return fmt_format(node["format"])
        if "pattern" in node:
            return f"string matching `{node['pattern']}`"
        if node.get("minLength") == 1:
            return "string, not empty"
        return "string"
    if kind:
        return kind
    fail(f"no type for {json.dumps(node)[:80]}")


def fmt_format(name: str) -> str:
    return {"ipv4": "IPv4 address", "ipv6": "IPv6 address"}.get(name) or fail(f"format {name}")


def prose(text: str) -> str:
    """Schema text as Markdown: <name> outside code spans is a placeholder, not an HTML tag."""
    parts = text.split("`")
    for i in range(0, len(parts), 2):
        parts[i] = parts[i].replace("<", "&lt;").replace(">", "&gt;")
    return "`".join(parts)


def cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def table(node: dict) -> list[str]:
    required = set(node.get("required", []))
    lines = ["| Field | Type | Required | Default | Description |", "|---|---|---|---|---|"]
    for name, prop in node.get("properties", {}).items():
        description = prop.get("description") or resolve(prop).get("description", "")
        default = code(scalar(prop["default"])) if "default" in prop else ""
        lines.append(
            f"| `{name}` | {cell(describe_type(prop))} | {'yes' if name in required else ''} | {default} | {cell(prose(description))} |"
        )
    return lines


# Rules ---------------------------------------------------------------------


def condition(node: dict, props: dict) -> str:
    required = node.get("required", [])
    parts = []
    for name, rule in node.get("properties", {}).items():
        if "const" not in rule:
            fail(f"condition on {name} without const")
        text = code(f"{name}: {scalar(rule['const'])}")
        if name not in required and props.get(name, {}).get("default") == rule["const"]:
            text += " (also when not set)"
        parts.append(text)
    for name in required:
        if name not in node.get("properties", {}):
            parts.append(f"{code(name)} is set")
    if not parts:
        fail("empty condition")
    return " and ".join(parts)


def consequence(node: dict) -> str:
    parts = []
    properties = node.get("properties", {})
    for name in node.get("required", []):
        if name in properties and "const" in properties[name]:
            value = scalar(properties[name]["const"])
            parts.append(f"{code(f'{name}: {value}')} is needed")
        else:
            parts.append(f"{code(name)} is needed")
    for name, rule in properties.items():
        if name in node.get("required", []):
            continue
        if set(rule) == {"minItems"}:
            parts.append(f"{code(name)} needs at least {rule['minItems']} entry")
        else:
            fail(f"consequence on {name}: {json.dumps(rule)}")
    if "not" in node:
        forbidden = node["not"].get("required")
        if not forbidden or set(node["not"]) != {"required"}:
            fail(f"consequence not: {json.dumps(node['not'])}")
        parts.append(", ".join(code(name) for name in forbidden) + " is not allowed")
    unknown = set(node) - {"required", "properties", "not"}
    if unknown or not parts:
        fail(f"consequence {json.dumps(node)[:80]}")
    return "; ".join(parts)


def exclusive(branches: list[dict]) -> list[str]:
    """oneOf whose branches each require one key: exactly one of them, plus keys each one forbids."""
    keys = []
    for branch in branches:
        if len(branch.get("required", [])) != 1:
            fail(f"oneOf branch {json.dumps(branch)[:80]}")
        keys.append(branch["required"][0])
    rules = ["Set exactly one of " + " and ".join(code(k) for k in keys) + "."]
    for key, branch in zip(keys, branches):
        excluded = branch.get("not", {})
        names = excluded.get("required", []) + [n for alt in excluded.get("anyOf", []) for n in alt["required"]]
        extra = [n for n in names if n not in keys]
        if extra:
            rules.append(", ".join(code(n) for n in extra) + f" is not allowed with {code(key)}.")
    return rules


def rules(node: dict) -> list[str]:
    props = node.get("properties", {})
    found = []
    for rule in node.get("allOf", []):
        if set(rule) != {"if", "then"}:
            fail(f"allOf entry {json.dumps(rule)[:80]}")
        found.append(f"When {condition(rule['if'], props)}: {consequence(rule['then'])}.")
    if "oneOf" in node:
        found += exclusive(node["oneOf"])
    for key, needs in node.get("dependentRequired", {}).items():
        found.append(f"{code(key)} needs " + " and ".join(code(n) for n in needs) + ".")
    return found


# Examples ------------------------------------------------------------------


def yaml_lines(value, indent: int = 0) -> list[str]:
    pad = " " * indent
    lines = []
    if isinstance(value, dict):
        for key, item in value.items():
            if isinstance(item, (dict, list)) and item:
                lines.append(f"{pad}{key}:")
                lines += yaml_lines(item, indent + 2)
            else:
                lines.append(f"{pad}{key}: {scalar(item)}")
    elif isinstance(value, list):
        for item in value:
            nested = yaml_lines(item, indent + 2)
            nested[0] = f"{pad}- " + nested[0].lstrip()
            lines += nested
    else:
        lines.append(pad + scalar(value))
    return lines


# Keys the examples use for map entries, and the keys a list item needs around a nested example.
SAMPLE_KEYS = {"storages": "shared", "links": "r1-r2", "switches": "mgmt"}
PARENT_ITEMS = {"nodes": {"name": "vm1"}}


def example(where: str, value) -> list[str]:
    """The example nested where it goes in lab.yaml, e.g. storages: {shared: ...}."""
    if where == "the top level":
        return ["```yaml"] + yaml_lines(value) + ["```"]
    segments = where.split(".")
    nested = value
    for index in range(len(segments) - 1, -1, -1):
        segment = segments[index]
        if segment == "<name>":
            continue
        key = segment.rstrip("[]")
        if index + 1 < len(segments) and segments[index + 1] == "<name>":
            nested = {SAMPLE_KEYS.get(key) or fail(f"no sample key for {key}"): nested}
        elif segment.endswith("[]"):
            item = nested if index == len(segments) - 1 else {**PARENT_ITEMS.get(key, {}), **nested}
            nested = [item]
        nested = {key: nested}
    return ["```yaml"] + yaml_lines(nested) + ["```"]


# Page ----------------------------------------------------------------------


def parent_description(node: dict) -> str:
    """For a list item without a description: the description of the list."""

    def search(tree):
        if isinstance(tree, dict):
            if tree.get("items") is node:
                return tree.get("description", "")
            for value in tree.values():
                found = search(value)
                if found:
                    return found
        return ""

    return search(schema)


def page() -> str:
    out = [
        "# Schema reference",
        "",
        "<!-- Generated from schema/27.json by scripts/schema-doc.py. Do not edit: change the schema and run `make schema-doc`. -->",
        "",
        f"Every object and field of `lab.yaml`, generated from the [JSON Schema](../../schema/27.json) (`{schema['$id']}`).",
        "",
        "- [Lab file reference](lab-file.md) explains what each part does, with examples.",
        "- [Validation](validation.md) lists the checks `vz validate` runs beyond the schema, such as names",
        "  that must exist, subnets that must not overlap and MACs that must be unique.",
        "",
        "Keys not listed here are errors. Paths are relative to the lab file, and `~` is your home folder.",
        "",
        "## Map",
        "",
        "```text",
        "lab.yaml",
    ]
    tree = SECTIONS[1:]

    def is_last(index: int) -> bool:
        depth = tree[index][3]
        for _, _, _, later, _ in tree[index + 1:]:
            if later < depth:
                return True
            if later == depth:
                return False
        return True

    parent_last = False
    for index, (_, title, where, depth, _) in enumerate(tree):
        last = is_last(index)
        if depth == 1:
            parent_last = last
            prefix, key = "", where
        else:
            prefix, key = ("    " if parent_last else "│   "), where.split("].")[-1].split(">.")[-1]
        out.append(f"{prefix}{'└── ' if last else '├── '}{key:<{32 - len(prefix)}}{title}")
    out += ["```", "", "## Contents", ""]
    out += [f"- [{title}](#{anchor})" + (f": `{where}`" if anchor != "lab" else "") for anchor, title, where, _, _ in SECTIONS]
    out.append("- [Value formats](#value-formats): " + ", ".join(f"[{n}](#{n.lower()})" for n in VALUE_FORMATS))

    for anchor, title, where, _, node in SECTIONS:
        out += ["", f"## {title}", "", f"Where: `{where}`" if anchor != "lab" else "The top level of `lab.yaml`."]
        description = node.get("description") or parent_description(node)
        if description:
            out += ["", prose(description)]
        out += [""] + table(node)
        found = rules(node)
        if found:
            out += ["", "Rules:", ""] + [f"- {rule}" for rule in found]
        if node.get("examples"):
            out += [""] + example(where, node["examples"][0])

    out += ["", "## Value formats", "", "Fields above that link here share these formats."]
    for name in VALUE_FORMATS:
        d = defs[name]
        kinds = describe_type(d) if "oneOf" in d else (
            f"{d['type']} matching `{d['pattern']}`" if "pattern" in d else describe_type(d))
        out += ["", f"### {name}", ""]
        if d.get("description"):
            out += [prose(d["description"]), ""]
        out.append(f"- Type: {kinds}")
        if d.get("examples"):
            out.append("- Examples: " + ", ".join(code(scalar(e)) for e in d["examples"]))
    return "\n".join(out) + "\n"


text = page()
if "\u2014" in text:
    sys.exit("schema-doc: the schema contains an em dash; use a comma, colon or hyphen")
if "--check" in sys.argv[1:]:
    if not OUTPUT.exists() or OUTPUT.read_text() != text:
        sys.exit(f"{OUTPUT.relative_to(ROOT)} is out of date: run make schema-doc")
    print(f"{OUTPUT.relative_to(ROOT)} is up to date")
else:
    OUTPUT.write_text(text)
    print(f"wrote {OUTPUT.relative_to(ROOT)}")
