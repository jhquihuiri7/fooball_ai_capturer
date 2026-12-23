#!/usr/bin/env python3
"""Pruebas de configurar_cuentas.py, con valores inventados."""

import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

GUION = Path(__file__).with_name("configurar_cuentas.py")
BUENO = {
    "BUNDLE_ID": "com.logicielapplab.zero",
    "API_KEY": "clave-de-mentira",
    "GOOGLE_APP_ID": "1:1:ios:abc",
    "PROJECT_ID": "proyecto",
    "GCM_SENDER_ID": "1",
    "CLIENT_ID": "1-a.apps.ejemplo",
    "REVERSED_CLIENT_ID": "ejemplo.apps.1-a",
}


class Configurar(unittest.TestCase):
    def correr(self, datos):
        with tempfile.TemporaryDirectory() as d:
            plist, salida = Path(d, "g.plist"), Path(d, "o.xcconfig")
            plist.write_bytes(plistlib.dumps(datos))
            r = subprocess.run([sys.executable, GUION, plist, "--salida", salida], capture_output=True, text=True)
            self.assertNotIn(BUENO["API_KEY"], r.stdout + r.stderr)
            return r.returncode, salida.read_text() if salida.exists() else None

    def test_escribe_los_seis_valores(self):
        codigo, texto = self.correr(BUENO)
        self.assertEqual(codigo, 0)
        self.assertIn("ZERO_FIREBASE_API_KEY = clave-de-mentira\n", texto)
        self.assertIn("ZERO_GOOGLE_URL_SCHEME = ejemplo.apps.1-a\n", texto)
        self.assertEqual(texto.count(" = "), 6)

    def test_rechaza_otra_app_y_lo_incompleto(self):
        self.assertEqual(self.correr({**BUENO, "BUNDLE_ID": "otra"}), (1, None))
        self.assertEqual(self.correr({k: v for k, v in BUENO.items() if k != "CLIENT_ID"}), (1, None))
        self.assertEqual(self.correr({**BUENO, "API_KEY": "a\n#include x"}), (1, None))


if __name__ == "__main__":
    unittest.main()
