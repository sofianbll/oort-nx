"""Start Python on a synthetic app bundle and check that no file appears or changes in it."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "seal_runtime_python.py"


class RuntimeSealTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="oort-seal-")
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name) / "Oort NX.app"
        self.library = self.app / "Contents/Resources/Runtime/python/lib"
        (self.library / "engine_module/nested").mkdir(parents=True)
        (self.library / "engine_module/__init__.py").write_text("from .nested import value\n")
        (self.library / "engine_module/nested/__init__.py").write_text("value = 7\n")

    def files(self):
        return {str(path.relative_to(self.app)): hashlib.sha256(path.read_bytes()).hexdigest()
                for path in self.app.rglob("*") if path.is_file()}

    def start(self, *flags):
        """The bundled module, imported with none of the variables Oort NX sets."""
        environment = {name: value for name, value in os.environ.items() if not name.startswith("PYTHON")}
        code = "import sys; sys.path.insert(0, sys.argv[1]); import engine_module; print(engine_module.value)"
        result = subprocess.run([sys.executable, *flags, "-c", code, str(self.library)],
                                env=environment, capture_output=True, text=True)
        self.assertEqual((result.returncode, result.stdout.strip()), (0, "7"), result.stderr)

    def seal(self):
        return subprocess.run([sys.executable, "-I", "-B", str(SCRIPT), str(self.library)],
                              capture_output=True, text=True)

    def age(self):
        """An update archive rounds dates, so a source no longer has the date its bytecode was made for."""
        for module in self.library.rglob("*.py"):
            os.utime(module, (1_600_000_000, 1_600_000_000))

    def test_an_unsealed_python_writes_into_the_app(self):
        before = self.files()
        self.start()
        self.assertNotEqual(self.files(), before)

    def test_a_sealed_python_never_writes_into_the_app(self):
        self.start()  # leftover bytecode, dated, as pip and the bundler leave it
        result = self.seal()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.age()
        before = self.files()
        for flags in ((), ("-I",), ("-E",), ("-s",)):
            with self.subTest(flags=flags):
                self.start(*flags)
                self.assertEqual(self.files(), before)

    def test_a_module_that_cannot_be_sealed_is_an_error(self):
        (self.library / "broken.py").write_text("def (\n")
        result = self.seal()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("broken.py", result.stderr)


if __name__ == "__main__":
    unittest.main()
