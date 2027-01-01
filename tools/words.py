#!/usr/bin/env python3
"""Finds the words in the app. Every text a person can see goes through `tr("…")`, and its Spanish is in Both/es.lproj.

    tools/words.py            what has no Spanish yet, and what is there for nothing
    tools/words.py loose      texts that look like words and don't go through tr()
    tools/words.py keys       every text, as it is looked up
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "Both/es.lproj/Localizable.strings"


class Literal:
    def __init__(self, path, start):
        self.path, self.start, self.end, self.parts, self.inner = path, start, start, [], []

    @property
    def key(self):
        return "%@".join(self.parts)


def literals(path, text):
    """Every string literal of a Swift file, also those inside the gaps of others."""
    found, i, n = [], 0, len(text)

    def string(i, owner):
        hashes = 0
        while text[i] == "#":
            hashes += 1; i += 1
        many = text.startswith('"""', i); close = ('"""' if many else '"') + "#" * hashes; escape = "\\" + "#" * hashes
        lit = Literal(path, i - hashes); lit.owner = owner; lit.many = many; lit.hashes = hashes; found.append(lit)
        i += 3 if many else 1
        part = []
        while True:
            if text.startswith(close, i):
                i += len(close); break
            if text.startswith(escape, i):
                i += len(escape)
                c = text[i]
                if c == "(":
                    lit.parts.append("".join(part)); part = []
                    i = code(i + 1, ")", lit)
                elif c == "u":
                    e = text.index("}", i); part.append(chr(int(text[i + 2:e], 16))); i = e + 1
                elif c == "\n":
                    i += 1
                else:
                    part.append({"n": "\n", "t": "\t", "0": "\0"}.get(c, c)); i += 1
                continue
            part.append(text[i]); i += 1
        lit.parts.append("".join(part)); lit.end = i
        if many:
            pad = len(re.search(r"\n([ \t]*)\"\"\"#*$", text[lit.start:i]).group(1))
            whole = "\0".join(lit.parts)
            whole = "\n".join(l[pad:] if l[:pad].isspace() else l for l in whole.split("\n")[1:-1])
            lit.parts = whole.split("\0")
        return i

    def code(i, until, owner):
        depth = 0
        while i < n:
            c = text[i]
            if text.startswith("//", i):
                i = text.find("\n", i); i = n if i < 0 else i; continue
            if text.startswith("/*", i):
                i = text.index("*/", i) + 2; continue
            if c == '"' or c == "#" and re.match(r'#+"', text[i:i + 5]):
                i = string(i, owner); continue
            if c == "/" and re.match(r"/[^\s/*](?:\\.|[^/\n\\])*/", text[i:i + 300]) and re.search(r"[(,=:\[{]\s*$|return\s*$", text[max(0, i - 20):i]):
                i += re.match(r"/[^\s/*](?:\\.|[^/\n\\])*/", text[i:i + 300]).end(); continue
            if c in "([{" and until:
                depth += 1
            if until and c in ")]}":
                if depth == 0 and c == until:
                    return i + 1
                depth -= 1
            i += 1
        return i

    code(0, None, None)
    return found


SKIP = ("Rehearsals.swift", "Demo.swift", "LittleCommonsIntro.swift")
def sources():
    for base in ("App", "Both", "Widgets", "Kit/Sources"):
        for p in sorted((ROOT / base).rglob("*.swift")):
            if p.name not in SKIP and "/Simulation/" not in str(p):
                yield p


def context(text, lit):
    """What a text was given in tr("brew", "verb"), when one English word is two in Spanish."""
    m = re.match(r'\s*,\s*"([^"]*)"\s*\)', text[lit.end:lit.end + 60])
    return m.group(1) if m else None


def said():
    """Each text that goes through tr(), with the places it is used."""
    out = {}
    for p in sources():
        text = p.read_text()
        for l in literals(p, text):
            if re.search(r"(\btr\(|LocalizedStringResource = )\s*$", text[max(0, l.start - 30):l.start]):
                c = context(text, l)
                out.setdefault(l.key + (f" ({c})" if c else ""), []).append(f"{p.relative_to(ROOT)}:{text.count(chr(10), 0, l.start) + 1}")
    return out


def table():
    out = {}
    if TABLE.exists():
        for m in re.finditer(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";', TABLE.read_text(), re.M | re.S):
            out[unescape(m.group(1))] = unescape(m.group(2))
    return out


def unescape(s):
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), s)


def escape(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


QUIET = re.compile(r'(?<![A-Za-z])(systemImage:|systemName:|icon:|forKey:|identifier:|subsystem:|category:|tableName:|named:|name: \.|appending\(path:|appending\(component:|Rehearsals\.(has|value)\(|hasPrefix\(|hasSuffix\(|"verb"|contains\(|separator:|#Predicate|fact\(|UIImage\(named:|Color\(|URL\(string:|case \w+ =|withExtension:|forResource:|ofType:|kind:|id:|label:)\s*$')
def loose():
    for p in sources():
        text = p.read_text()
        for l in literals(p, text):
            words = "".join(l.parts)
            before = text[max(0, l.start - 60):l.start]
            if not re.search(r"[A-Za-z]{2}", words) or re.search(r"\btr\(\s*$", before) or re.search(r'\btr\("[^"]*",\s*$', before):
                continue
            line = text.count("\n", 0, l.start) + 1
            yield p, line, l, before, text


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "keys":
        for k in said(): print(escape(k))
    elif what == "loose":
        for p, line, l, before, text in loose():
            if QUIET.search(before): continue
            print(f"{p.relative_to(ROOT)}:{line}: {escape(l.key)[:150]}")
    else:
        keys, known = said(), table()
        missing = [k for k in keys if k not in known]; spare = [k for k in known if k not in keys and not k.endswith(" (choice)")]
        def gaps(s):
            named = re.findall(r"%(\d)\$@", s); plain = s.count("%@")
            return sorted(int(n) for n in named) if named and not plain else list(range(1, plain + 1)) if not named else None
        # the names of a graph's values are never seen, but VoiceOver says them
        heard = [f"{p.relative_to(ROOT)}:{line}" for p, line, l, before, _ in loose() if re.search(r"(?<!Rehearsals)\.value\(\s*$", before)]
        odd = [k for k in known if gaps(k) != gaps(known[k])]
        for k in odd: print(f"other gaps: {escape(k)}")
        for h in heard: print(f"heard in English: {h}")
        for k in missing: print(f"no Spanish: {escape(k)}   {keys[k][0]}")
        for k in spare: print(f"not used: {escape(k)}")
        print(f"{len(keys)} texts, {len(missing)} without Spanish, {len(spare)} not used")
        sys.exit(1 if missing or spare or odd or heard else 0)
