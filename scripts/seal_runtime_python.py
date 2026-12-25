"""Give every module under FOLDER bytecode that Python never rewrites.

Usage: python3 -I -B scripts/seal_runtime_python.py FOLDER   (with the Python that will read it)

The app's code signature lists each file of the bundled Python. An import that finds no bytecode, or bytecode
older than its source, writes a .pyc there and breaks the signature. PYTHONDONTWRITEBYTECODE stops it only for
processes Oort NX starts, and -I and -E ignore it. Unchecked hash-based bytecode (PEP 552) is always taken as
valid, so no start of this Python has anything to write.
"""
import compileall
import py_compile
import shutil
import sys
from pathlib import Path

UNCHECKED_HASH = (1).to_bytes(4, "little")  # the flags word of a .pyc, after its magic number


def unsealed(folder, tag=sys.implementation.cache_tag):
    """The modules whose bytecode for that Python is missing or could be rewritten."""
    found = []
    for module in sorted(Path(folder).rglob("*.py")):
        try:
            header = (module.parent / "__pycache__" / f"{module.stem}.{tag}.pyc").read_bytes()[:8]
        except OSError:
            header = b""
        if header[4:] != UNCHECKED_HASH:
            found.append(module)
    return found


def seal(folder):
    for cache in list(Path(folder).rglob("__pycache__")):
        shutil.rmtree(cache)
    compileall.compile_dir(str(folder), quiet=1, stripdir=str(folder),
                           invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
    return unsealed(folder)


if __name__ == "__main__":
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_dir():
        sys.exit(__doc__)
    missing = seal(Path(sys.argv[1]))
    for module in missing:
        print(f"No sealed bytecode: {module}", file=sys.stderr)
    sys.exit(bool(missing))
