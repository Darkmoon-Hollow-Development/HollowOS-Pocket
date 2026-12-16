"""Makes a compact copy of a Lua file: no comments, no indentation, and no spaces that aren't needed.
Strings (quoted and [[long]]) are copied exactly, names are never changed, and every line stays on
the same line number (so error messages point at the right line of the real source).

    python tools/minify.py file.lua   (prints the compact copy)
"""
import re, sys

WORD = re.compile(r"[A-Za-z0-9_]")
# two characters that would make a different token if the space between them went
STICKY = {("-", "-"), ("[", "["), ("[", "="), ("=", "="), ("<", "="), (">", "="), ("~", "="), (".", "."),
          ("/", "/"), (":", ":"), ("<", "<"), (">", ">"), ("=", "[")}

def _long_open(s, i):
    m = re.match(r"\[(=*)\[", s[i:i + 64])
    if m: return len(m.group(1)), m.end()
    return None

def _needs_space(a, b):
    if not a or not b or a == "\n": return False
    if WORD.match(a) and WORD.match(b): return True
    if (a, b) in STICKY: return True
    if (a.isdigit() and b == ".") or (a == "." and b.isdigit()): return True
    return False

def minify(src):
    out = []
    i, n = 0, len(src)
    pending = False   # spaces were skipped since the last thing written

    def emit(t):
        nonlocal pending
        if pending and out and _needs_space(out[-1][-1], t[0]):
            out.append(" ")
        pending = False
        out.append(t)

    while i < n:
        c = src[i]
        if c in " \t\r\f\v":
            pending = True
            i += 1
        elif c == "\n":
            out.append("\n"); pending = False; i += 1
        elif c == "-" and src.startswith("--", i):
            lb = _long_open(src, i + 2)
            if lb:                                     # --[[ block comment ]]: keep its line breaks
                level, ln = lb
                close = "]" + "=" * level + "]"
                j = src.find(close, i + 2 + ln)
                j = n if j < 0 else j + len(close)
                k = src.count("\n", i, j)
                if k: out.append("\n" * k)
                pending = True
                i = j
            else:                                      # -- line comment
                j = src.find("\n", i)
                i = n if j < 0 else j
        elif c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\": j += 2
                elif src[j] == "\n": break
                else: j += 1
            emit(src[i:j + 1]); i = j + 1
        elif c == "[" and _long_open(src, i):
            level, ln = _long_open(src, i)
            close = "]" + "=" * level + "]"
            j = src.find(close, i + ln)
            j = n if j < 0 else j + len(close)
            emit(src[i:j]); i = j
        else:
            emit(c); i += 1
    # trailing spaces never matter; drop the empty lines at the very end
    return "".join(out).rstrip("\n") + "\n"

if __name__ == "__main__":
    sys.stdout.write(minify(open(sys.argv[1], encoding="latin-1").read()))
