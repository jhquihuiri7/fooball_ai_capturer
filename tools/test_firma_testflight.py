#!/usr/bin/env python3
"""Pruebas de firma_testflight.py, con una firma de mentira hecha aquí mismo.

En GitHub, con un Mac de verdad, prueba además el llavero y lo que Xcode entiende.
"""

import base64
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path

from firma_testflight import BUNDLE_ID, EQUIPO, PERMISOS, RAIZ, openssl
from test_configurar_cuentas import BUENO as GOOGLE

GUION = Path(__file__).with_name("firma_testflight.py")
MAC_DE_GITHUB = sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true"
EMISOR = "00000000-1111-2222-3333-444444444444"
UUID = "AAAAAAAA-0000-0000-0000-000000000000"


def correr(*args, **entorno):
    r = subprocess.run([sys.executable, GUION, *map(str, args)], capture_output=True, text=True, env={**os.environ, **entorno})
    return r.returncode, r.stdout + r.stderr


class Firma(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.tmp = Path(d.name)
        self.dir = self.tmp / "zero-firma"
        self.assertEqual(correr("solicitud", "--carpeta", self.dir)[0], 0)
        self.certificar()
        self.perfil()
        openssl("genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256", "-out", self.dir / "AuthKey_ABCDE12345.p8")
        (self.dir / "GoogleService-Info.plist").write_bytes(plistlib.dumps(GOOGLE))

    def certificar(self, nombre=f"Apple Distribution: Prueba ({EQUIPO})", clave=None):
        """Lo que devolvería Apple: un certificado para la clave de la solicitud."""
        conf = self.tmp / "ca.cnf"
        conf.write_text(
            f"[req]\ndistinguished_name = dn\nx509_extensions = ext\nprompt = no\n[dn]\nCN = {nombre}\nOU = {EQUIPO}\n"
            "[ext]\nkeyUsage = critical, digitalSignature\nextendedKeyUsage = critical, codeSigning\n"
        )
        self.cer = self.dir / "distribution.cer"
        openssl("req", "-x509", "-new", "-key", clave or self.dir / "clave.key", "-config", conf, "-days", 2, "-outform", "DER", "-out", self.cer)

    def perfil(self, app=BUNDLE_ID, dias=1, sin=None, **mas):
        permisos = {k: v for k, v in plistlib.loads(PERMISOS.read_bytes()).items() if k != sin}
        datos = {
            "UUID": UUID,
            "ExpirationDate": datetime.now() + timedelta(days=dias),
            "DeveloperCertificates": [self.cer.read_bytes()],
            "Entitlements": {**permisos, "application-identifier": f"{EQUIPO}.{app}"},
            **mas,
        }
        (self.dir / "Zero.mobileprovision").write_bytes(b"\x30\x82sobre" + plistlib.dumps(datos) + b"\x00firma")

    def secreto(self, emisor=EMISOR):
        codigo, dicho = correr("secreto", "--carpeta", self.dir, "--emisor", emisor)
        salida = self.dir / "ZERO_FIRMA.txt"
        return codigo, dicho, salida.read_text() if salida.exists() else None

    def preparar(self, texto, flutter, **entorno):
        (self.tmp / "env").touch()
        return correr("preparar", "--flutter", flutter, ZERO_FIRMA=texto, RUNNER_TEMP=str(self.tmp), GITHUB_ENV=str(self.tmp / "env"), **entorno)

    def test_junta_todo_en_un_secreto_sin_ensenarlo(self):
        codigo, dicho, texto = self.secreto()
        self.assertEqual(codigo, 0, dicho)
        s = json.loads(texto)
        self.assertEqual((s["asc_id"], s["asc_emisor"]), ("ABCDE12345", EMISOR))
        self.assertLess(len(texto), 48_000)  # lo que admite GitHub
        self.assertNotIn(s["p12_clave"], dicho)
        (p12 := self.tmp / "x.p12").write_bytes(base64.b64decode(s["p12"]))
        self.assertIn(b"PRIVATE KEY", openssl("pkcs12", "-in", p12, "-nodes", "-passin", "env:ZERO_P12", clave=s["p12_clave"]))
        self.assertEqual(sorted(p.name for p in self.dir.glob("*.p*")), ["AuthKey_ABCDE12345.p8"] + ["GoogleService-Info.plist"])

    def test_no_pisa_la_clave(self):
        antes = (self.dir / "clave.key").read_bytes()
        self.assertEqual(correr("solicitud", "--carpeta", self.dir)[0], 1)
        self.assertEqual((self.dir / "clave.key").read_bytes(), antes)

    def test_dice_que_esta_mal_y_no_escribe_nada(self):
        otra = self.tmp / "otra.key"
        openssl("genpkey", "-algorithm", "RSA", "-out", otra)
        casos = {
            "no es de com": lambda: self.perfil(app="otra.app"),
            "App Store Connect»": lambda: self.perfil(ProvisionedDevices=["x"]),
            "caducado": lambda: self.perfil(dias=-1),
            "no lleva este certificado": lambda: self.perfil(DeveloperCertificates=[b"otro"]),
            "applesignin": lambda: self.perfil(sin="com.apple.developer.applesignin"),
            "wifi-aware": lambda: self.perfil(sin="com.apple.developer.wifi-aware"),
            "no salió de la solicitud": lambda: self.certificar(clave=otra),
            "no es «Apple Distribution»": lambda: self.certificar(nombre=f"Apple Development: Prueba ({EQUIPO})"),
            "no es un perfil": lambda: (self.dir / "Zero.mobileprovision").write_bytes(b"nada"),
            r"\*.cer (hay 0)": lambda: self.cer.unlink(),
        }
        for aviso, estropear in casos.items():
            with self.subTest(aviso):
                self.certificar()
                self.perfil()
                estropear()
                codigo, dicho, texto = self.secreto()
                self.assertEqual((codigo, texto), (1, None))
                self.assertIn(aviso.replace("\\", ""), dicho)
        self.certificar()
        self.perfil()
        self.assertIn("Issuer ID", self.secreto(emisor="mal")[1])

    def test_sin_el_secreto_lo_dice(self):
        codigo, dicho = self.preparar("", self.tmp)
        self.assertEqual(codigo, 1)
        self.assertIn("falta el secreto ZERO_FIRMA", dicho)

    @unittest.skipIf(sys.platform == "win32", "el llavero es del Mac")
    def test_deja_la_maquina_lista(self):
        texto = self.secreto()[2]
        s = json.loads(texto)
        if MAC_DE_GITHUB:
            casa, flutter, entorno = Path.home(), RAIZ / "ios/Flutter", {}
        else:
            casa, flutter = self.tmp / "casa", self.tmp / "flutter"
            (falso := self.tmp / "bin/security").parent.mkdir()
            falso.write_text("#!/bin/sh\n")
            falso.chmod(0o755)
            entorno = {"HOME": str(casa), "PATH": f"{falso.parent}:{os.environ['PATH']}"}
        codigo, dicho = self.preparar(texto, flutter, **entorno)
        self.assertEqual(codigo, 0, dicho)
        a_la_vista = "\n".join(linea for linea in dicho.splitlines() if not linea.startswith("::add-mask::"))
        for valor in (s["p12_clave"], s["asc_id"], EMISOR, GOOGLE["API_KEY"]):
            self.assertIn(f"::add-mask::{valor}\n", dicho)
            self.assertNotIn(valor, a_la_vista)
        p8 = casa / ".appstoreconnect/private_keys/AuthKey_ABCDE12345.p8"
        self.assertEqual(p8.stat().st_mode & 0o777, 0o600)
        self.assertIn(f"API_KEY = {GOOGLE['API_KEY']}\n", (flutter / "Cuentas.xcconfig").read_text())
        exportar = plistlib.loads((self.tmp / "zero-firma/ExportOptions.plist").read_bytes())
        self.assertEqual(exportar["provisioningProfiles"], {BUNDLE_ID: UUID})
        self.assertIn("ZERO_ASC_ID=ABCDE12345\n", (self.tmp / "env").read_text())
        if MAC_DE_GITHUB:
            self.con_un_mac_de_verdad()

    def con_un_mac_de_verdad(self):
        llavero = self.tmp / "zero-firma/zero.keychain-db"
        hay = subprocess.run(["security", "find-identity", "-p", "codesigning", llavero], capture_output=True, text=True).stdout
        self.assertIn(f"Apple Distribution: Prueba ({EQUIPO})", hay)
        orden = ["xcodebuild", "-showBuildSettings", "-project", RAIZ / "ios/Runner.xcodeproj", "-target", "Runner"]
        visto = subprocess.run([*orden, "-configuration", "Release", "-sdk", "iphoneos"], capture_output=True, text=True).stdout
        ajustes = dict(re.findall(r"^ +(\w+) = (.*)$", visto, re.MULTILINE))
        esperado = {
            "CODE_SIGN_STYLE": "Manual",
            "CODE_SIGN_IDENTITY": "Apple Distribution",
            "PROVISIONING_PROFILE_SPECIFIER": UUID,
            "DEVELOPMENT_TEAM": EQUIPO,
            "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
            "ZERO_FIREBASE_API_KEY": GOOGLE["API_KEY"],
        }
        self.assertEqual({n: ajustes.get(n) for n in esperado}, esperado)
        ayuda = subprocess.run(["xcrun", "altool", "--help"], capture_output=True, text=True)
        for opcion in ("--upload-package", "--api-key", "--api-issuer"):
            self.assertIn(opcion, ayuda.stdout + ayuda.stderr)


if __name__ == "__main__":
    unittest.main()
