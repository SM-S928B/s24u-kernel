#!/usr/bin/env python3
"""Check that a rebuilt kernel preserves the stock kernel's built-in exports."""

import argparse
from pathlib import Path


def read_vmlinux_exports(path):
    exports = {}
    for number, line in enumerate(path.read_text().splitlines(), start=1):
        if not line:
            continue
        fields = line.split("\t")
        if len(fields) not in (4, 5):
            raise ValueError(f"invalid Module.symvers row in {path}:{number}")
        crc, symbol, provider, export_type = fields[:4]
        namespace = fields[4] if len(fields) == 5 else ""
        if provider != "vmlinux":
            continue
        entry = (int(crc, 16), export_type, namespace)
        if symbol in exports:
            raise ValueError(f"duplicate vmlinux symbol in {path}:{number}: {symbol}")
        exports[symbol] = entry
    if not exports or "module_layout" not in exports:
        raise ValueError(f"no complete vmlinux export table in {path}")
    return exports


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--require-added", action="store_true", help="require at least one restored export")
    args = parser.parse_args()

    stock = read_vmlinux_exports(args.stock)
    candidate = read_vmlinux_exports(args.candidate)
    missing = sorted(stock.keys() - candidate.keys())
    changed = sorted(name for name in stock.keys() & candidate.keys() if stock[name] != candidate[name])
    for name in missing:
        print(f"Missing export: {name}")
    for name in changed:
        old_crc, old_type, old_namespace = stock[name]
        new_crc, new_type, new_namespace = candidate[name]
        print(
            f"Changed export {name}: "
            f"{old_crc:#010x} {old_type} {old_namespace!r} -> "
            f"{new_crc:#010x} {new_type} {new_namespace!r}"
        )
    added = len(candidate.keys() - stock.keys())
    print(f"{len(stock)} stock exports checked. {len(missing)} missing, {len(changed)} changed, {added} added.")
    if args.require_added and not added:
        print("Expected at least one restored export in the rebuilt kernel.")
        return 1
    return int(bool(missing or changed))


if __name__ == "__main__":
    raise SystemExit(main())
