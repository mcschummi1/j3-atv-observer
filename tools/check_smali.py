#!/usr/bin/env python3
import re, sys, glob
issues = 0
files = sys.argv[1:] or glob.glob("reference/smali/smali_classes*/atvobserver/**/*.smali", recursive=True) or glob.glob("build/decoded/smali_classes*/com/cgs/**/*.smali", recursive=True)
for path in files:
    s = open(path, encoding="utf-8").read()
    for m in re.findall(r"^\.method .*?\n(.*?)^\.end method", s, re.S | re.M):
        defined = set(re.findall(r"^    (:\w+)\s*$", m, re.M))
        counts = {}
        for d in re.findall(r"^    (:\w+)\s*$", m, re.M):
            counts[d] = counts.get(d, 0) + 1
        dups = [k for k, v in counts.items() if v > 1]
        if dups:
            print(f"{path}: DUPLICATE LABELS {dups}"); issues += 1
        refs = set()
        for l in m.split("\n"):
            ls = l.strip()
            if ls.startswith(("goto", "if-", "packed-switch", "sparse-switch")):
                refs |= set(re.findall(r"(:\w+)", ls))
        missing = refs - defined
        if missing:
            print(f"{path}: MISSING JUMP TARGETS {missing}"); issues += 1
        for tbl in re.findall(r"\.(?:sparse|packed)-switch\n((?:        :.*\n)+)", m):
            for t in re.findall(r":(\w+)", tbl):
                if f"    :{t}" not in m:
                    print(f"{path}: switch target :{t} not defined"); issues += 1
        lm = re.search(r"^    \.locals (\d+)", m, re.M)
        if lm:
            n = int(lm.group(1))
            for l in m.split("\n"):
                ls = l.strip()
                if ls.startswith(".") or ls.startswith(":") or not ls:
                    continue
                for x in re.findall(r"\bv(\d+)\b", ls):
                    if int(x) >= n:
                        print(f"{path}: register v{x} >= .locals {n}: {ls[:70]}"); issues += 1
                        break
                else:
                    continue
                break
print(f"CHECKED {len(files)} files, issues: {issues}")

