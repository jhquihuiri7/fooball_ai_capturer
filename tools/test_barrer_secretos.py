#!/usr/bin/env python3
"""Pruebas de barrer_secretos.py: python3 tools/test_barrer_secretos.py"""

import base64
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("barrer_secretos.py")
RAW = bytes(range(200, 232))
S = base64.b64encode(RAW).decode()


class Barrido(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name) / "movil"
        self.dir.mkdir()
        self.lista = Path(tmp.name) / "secretos"
        self.lista.write_text(f"{S}\nclave-del-programa\n")

    def corre(self) -> subprocess.CompletedProcess[str]:
        return subprocess.run([sys.executable, SCRIPT, "--secretos", self.lista, self.dir],
                              capture_output=True, text=True)

    def test_limpio(self) -> None:
        (self.dir / "log.txt").write_text("[enlace] alta por QR: secreto nuevo en el Keychain")
        self.assertEqual(self.corre().returncode, 0)

    def test_en_cada_forma_y_sin_decir_el_valor(self) -> None:
        url = base64.urlsafe_b64encode(RAW).rstrip(b"=")
        for forma in (S.encode(), url, RAW, RAW.hex().encode(), S.replace("/", "\\/").encode(),
                      b"rtmp://rig:clave-del-programa@x"):
            (self.dir / "sub").mkdir(exist_ok=True)
            (self.dir / "sub" / "f").write_bytes(b"antes " + forma + b" despues")
            r = self.corre()
            self.assertEqual(r.returncode, 1, forma)
            self.assertNotIn(S, r.stdout + r.stderr)
            self.assertNotIn("clave-del-programa", r.stdout + r.stderr)

    def test_en_un_plist_binario_en_utf16(self) -> None:
        (self.dir / "p.plist").write_bytes(plistlib.dumps({"k": f"añadido {S}"}, fmt=plistlib.FMT_BINARY))
        self.assertEqual(self.corre().returncode, 1)

    def test_sin_nada_que_mirar_no_es_un_aprobado(self) -> None:
        self.assertEqual(self.corre().returncode, 2)
        (self.dir / "f").write_text("x")
        self.lista.write_text("\n")
        self.assertEqual(self.corre().returncode, 2)


if __name__ == "__main__":
    unittest.main()
