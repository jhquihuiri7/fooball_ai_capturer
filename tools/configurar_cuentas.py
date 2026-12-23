#!/usr/bin/env python3
"""Prepara el inicio de sesión para compilar (docs/CUENTAS.md).

    tools/configurar_cuentas.py ~/Downloads/GoogleService-Info.plist

Lee el fichero que da Firebase y escribe ios/Flutter/Cuentas.xcconfig, que git ignora. Sale
con 1 si el fichero no es el de esta app o le falta algo; nunca escribe los valores en pantalla.
"""

import argparse
import plistlib
import re
import sys
from pathlib import Path

BUNDLE_ID = "com.logicielapplab.zero"
SALIDA = Path(__file__).resolve().parent.parent / "ios/Flutter/Cuentas.xcconfig"
CAMPOS = {
    "API_KEY": "ZERO_FIREBASE_API_KEY",
    "GOOGLE_APP_ID": "ZERO_FIREBASE_APP_ID",
    "PROJECT_ID": "ZERO_FIREBASE_PROJECT_ID",
    "GCM_SENDER_ID": "ZERO_FIREBASE_SENDER_ID",
    "CLIENT_ID": "ZERO_GOOGLE_CLIENT_ID",
    "REVERSED_CLIENT_ID": "ZERO_GOOGLE_URL_SCHEME",
}
# Lo que puede llevar un identificador. Fuera de esto, xcconfig lo leería como otra cosa.
VALIDO = re.compile(r"[A-Za-z0-9_.:-]+")


def convertir(datos: dict) -> str:
    if datos.get("BUNDLE_ID") != BUNDLE_ID:
        raise ValueError(f"este fichero no es el de {BUNDLE_ID}")
    lineas = ["// Generado por tools/configurar_cuentas.py. No se sube al repo."]
    for origen, destino in CAMPOS.items():
        valor = datos.get(origen)
        if not isinstance(valor, str) or not VALIDO.fullmatch(valor):
            raise ValueError(f"falta {origen} o no es válido: descarga el fichero otra vez desde Firebase")
        lineas.append(f"{destino} = {valor}")
    return "\n".join(lineas) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description="Prepara el inicio de sesión para compilar.")
    ap.add_argument("plist", type=Path, help="GoogleService-Info.plist descargado de Firebase")
    ap.add_argument("--salida", type=Path, default=SALIDA)
    a = ap.parse_args()
    try:
        texto = convertir(plistlib.loads(a.plist.read_bytes()))
    except (OSError, ValueError, AttributeError, plistlib.InvalidFileException) as e:
        print(f"no se pudo: {e}", file=sys.stderr)
        return 1
    a.salida.write_text(texto)
    print(f"listo: {a.salida}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
