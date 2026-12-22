#!/usr/bin/env python3
"""Busca secretos en claro en lo sacado de los móviles (IOS-97).

    tools/barrer_secretos.py --secretos <fichero> <carpeta o fichero>...

`--secretos`: un secreto por línea, tal como se guarda (base64 los del soporte). Se busca
cada uno como está y, si es base64, también en base64url, en hexadecimal y en bytes. Se le
pasan Documents/, Library/Preferences y el log volcado de cada iPhone.

Sale con 0 si no aparece ninguno, 1 si aparece alguno y 2 si no se pudo mirar todo. Dice el
fichero y el número de línea del secreto en su lista, nunca su valor.
"""

import argparse
import base64
import binascii
import plistlib
import sys
from pathlib import Path

# Más corto que esto casaría por casualidad con cualquier cosa.
MIN_CHARS = 8


def variants(secret: str) -> set[bytes]:
    out = {secret.encode()}
    try:
        raw = base64.b64decode(secret, validate=True)
    except (binascii.Error, ValueError):
        return out
    if len(raw) >= MIN_CHARS:
        url = base64.urlsafe_b64encode(raw)
        out |= {raw, url, url.rstrip(b"="), secret.rstrip("=").encode(), raw.hex().encode(), raw.hex().upper().encode()}
        # JSON puede escribir «/» como «\/».
        out.add(secret.replace("/", "\\/").encode())
    return out


def contents(path: Path) -> bytes:
    data = path.read_bytes()
    if data.startswith(b"bplist"):
        # Un plist binario guarda en UTF-16 los textos con acentos: se mira también en XML.
        try:
            data += plistlib.dumps(plistlib.loads(data))
        except (ValueError, TypeError, OverflowError, plistlib.InvalidFileException):
            pass
    return data


def main() -> int:
    ap = argparse.ArgumentParser(description="Busca secretos en claro en lo sacado de los móviles.")
    ap.add_argument("--secretos", type=Path, required=True)
    ap.add_argument("rutas", type=Path, nargs="+")
    a = ap.parse_args()

    lista = []
    for n, linea in enumerate(a.secretos.read_text().splitlines(), 1):
        s = linea.strip()
        if not s:
            continue
        if len(s) < MIN_CHARS:
            print(f"el secreto de la línea {n} es demasiado corto para buscarlo", file=sys.stderr)
            return 2
        lista.append((n, variants(s)))
    if not lista:
        print("la lista de secretos está vacía", file=sys.stderr)
        return 2

    ficheros: list[Path] = []
    for r in a.rutas:
        if not r.exists():
            print(f"no existe {r}", file=sys.stderr)
            return 2
        ficheros += [r] if r.is_file() else sorted(p for p in r.rglob("*") if p.is_file())
    if not ficheros:
        print("no hay ningún fichero que mirar", file=sys.stderr)
        return 2

    hallados = fallos = 0
    for f in ficheros:
        try:
            datos = contents(f)
        except OSError as e:
            print(f"no se pudo leer {f}: {e.strerror}", file=sys.stderr)
            fallos += 1
            continue
        for n, formas in lista:
            if any(v in datos for v in formas):
                print(f"SECRETO de la línea {n} en {f}")
                hallados += 1
    print(f"{len(ficheros)} ficheros, {len(lista)} secretos: {hallados} apariciones")
    return 1 if hallados else 2 if fallos else 0


if __name__ == "__main__":
    sys.exit(main())
