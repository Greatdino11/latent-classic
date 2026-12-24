#!/usr/bin/env python3
"""Make an old (TBD v1) iOS SDK usable with current Xcode's linker.

Old .tbd stubs list Intel slices (i386, x86_64) next to the ARM ones and say only `platform: ios`. Today's
linker takes such a stub for a simulator library and refuses it when linking for a device. Dropping the Intel
architectures from the stubs fixes that.

The SDK's libSystem also points to a library the SDK doesn't include (liblaunch). Xcode 27 warns about that and
Xcode 26 stops, so such pointers are dropped too. Edits the SDK in place; safe to run twice.
Usage: Tools/fix-sdk.py sdk/iPhoneOS9.3.sdk
"""
import os, re, sys

root = sys.argv[1]
changed = 0
for dirpath, _, files in os.walk(root):
    for name in files:
        if not name.endswith(".tbd"):
            continue
        path = os.path.join(dirpath, name)
        with open(path, encoding="utf-8") as f:
            text = f.read()
        def fix(m):
            archs = [a.strip() for a in m.group(2).split(",") if a.strip() not in ("i386", "x86_64", "")]
            return m.group(1) + "[ " + ", ".join(archs or ["armv7"]) + " ]"
        new = re.sub(r"(archs:\s*)\[([^\]]*)\]", fix, text)
        def present(m):
            lib = m.group(1)
            return m.group(0) if os.path.exists(root + lib[:-len(".dylib")] + ".tbd") else ""
        new = re.sub(r"(/usr/lib/system/\w+\.dylib),\s*", present, new)
        if new != text:
            with open(path, "w", encoding="utf-8") as f:
                f.write(new)
            changed += 1
print(f"fixed {changed} stubs")
