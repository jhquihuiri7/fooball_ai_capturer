#!/usr/bin/env python3
"""La firma con la que GitHub sube Zero a TestFlight (docs/TESTFLIGHT.md).

    python tools/firma_testflight.py solicitud               # en tu PC, lo primero
    python tools/firma_testflight.py secreto --emisor <ID>   # en tu PC, con todo descargado
    python tools/firma_testflight.py preparar                # en GitHub, antes de compilar

Lo de tu PC vive en ~/zero-firma, fuera del repo. Sale con 1 si algo no cuadra, y nunca
escribe en pantalla una clave.
"""

import argparse
import base64
import json
import os
import plistlib
import re
import secrets
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

from configurar_cuentas import BUNDLE_ID, convertir

EQUIPO = "5AKXUHD733"
SECRETO = "ZERO_FIRMA"
RAIZ = Path(__file__).resolve().parent.parent
PERMISOS = RAIZ / "ios/Runner/Runner.entitlements"
CERTIFICADO = "Apple Distribution"
# Lo que se junta en la carpeta, uno de cada.
FICHEROS = ("clave.key", "*.cer", "*.mobileprovision", "AuthKey_*.p8", "GoogleService-Info*.plist")
# Dónde busca Xcode los perfiles: el sitio de siempre y el de Xcode 16 en adelante.
PERFILES = ("Library/MobileDevice/Provisioning Profiles", "Library/Developer/Xcode/UserData/Provisioning Profiles")
# Lo que dura abierto el llavero, en segundos: más que el trabajo entero.
LLAVERO_S = 7200


def openssl(*args, clave: str = "") -> bytes:
    """Ejecuta openssl. En Windows vale el que trae Git, aunque no esté en el PATH."""
    git = Path(os.environ.get("ProgramFiles", "C:/Program Files"), "Git")
    otros = [str(p) for d in ("mingw64", "usr") if (p := git / d / "bin/openssl.exe").exists()]
    exe = shutil.which("openssl") or (otros or [None])[0]
    if exe is None:
        raise ValueError("falta openssl (en Windows viene con Git)")
    r = subprocess.run([exe, *map(str, args)], capture_output=True, env={**os.environ, "ZERO_P12": clave})
    if r.returncode:
        raise ValueError(f"openssl {args[0]} falló: {r.stderr.decode(errors='replace').strip()[-300:]}")
    return r.stdout


def guardar(ruta: Path, datos: bytes) -> None:
    """Escribe un fichero que solo puede leer su dueño."""
    ruta.parent.mkdir(parents=True, exist_ok=True)
    ruta.touch(mode=0o600)
    ruta.write_bytes(datos)


def revisar_perfil(datos: bytes, certificado: bytes) -> str:
    """El UUID del perfil, si sirve para subir esta app con ese certificado."""
    # El perfil es un plist en claro dentro de un sobre firmado.
    plist = re.search(rb"<\?xml.*?</plist>", datos, re.DOTALL)
    if plist is None:
        raise ValueError("el .mobileprovision no es un perfil de Apple")
    perfil = plistlib.loads(plist[0])
    dados = perfil["Entitlements"]
    if dados.get("application-identifier") != f"{EQUIPO}.{BUNDLE_ID}":
        raise ValueError(f"el perfil no es de {BUNDLE_ID}")
    if "ProvisionedDevices" in perfil or "ProvisionsAllDevices" in perfil:
        raise ValueError("el perfil no es para la App Store: al crearlo elige «App Store Connect»")
    if perfil["ExpirationDate"] <= datetime.now(timezone.utc).replace(tzinfo=None):
        raise ValueError("el perfil está caducado: hay que crear otro")
    if certificado not in perfil["DeveloperCertificates"]:
        raise ValueError("el perfil no lleva este certificado: edítalo en Apple y márcalo")
    for nombre, pedido in plistlib.loads(PERMISOS.read_bytes()).items():
        pide, da = (v if isinstance(v, list) else [v] for v in (pedido, dados.get(nombre, [])))
        if "*" not in da and not set(pide) <= set(da):
            raise ValueError(f"al perfil le falta {nombre}: actívalo en Identifiers y vuelve a generarlo")
    return perfil["UUID"]


def solicitud(carpeta: Path) -> None:
    clave, csr, conf = (carpeta / n for n in ("clave.key", "solicitud.csr", "solicitud.cnf"))
    if clave.exists():
        raise ValueError(f"ya hay una clave en {carpeta}, y el certificado depende de ella: no la piso")
    carpeta.mkdir(mode=0o700, parents=True, exist_ok=True)
    conf.write_bytes(b"[req]\ndistinguished_name = dn\nprompt = no\n[dn]\nCN = Zero TestFlight\n")
    openssl("req", "-new", "-newkey", "rsa:2048", "-nodes", "-config", conf, "-keyout", clave, "-out", csr)
    conf.unlink()
    print(f"listo: sube {csr} a Apple (Certificates, +, Apple Distribution)")


def reunir(carpeta: Path, emisor: str) -> dict:
    """Lo descargado, revisado, en un solo secreto."""
    hay = {patron: sorted(carpeta.glob(patron)) for patron in FICHEROS}
    if mal := [f"{patron} (hay {len(f)})" for patron, f in hay.items() if len(f) != 1]:
        raise ValueError(f"en {carpeta} tiene que haber uno de cada: {', '.join(mal)}")
    clave, cer, perfil, p8, google = (f[0] for f in hay.values())
    if not re.fullmatch(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", emisor):
        raise ValueError("el Issuer ID no tiene su forma: cópialo entero de App Store Connect")
    if not re.fullmatch(r"AuthKey_[A-Z0-9]+", p8.stem) or b"BEGIN PRIVATE KEY" not in p8.read_bytes():
        raise ValueError("la clave de App Store Connect no es la que da Apple: AuthKey_<ID>.p8, sin cambiarle el nombre")
    de = ("x509", "-inform", "DER", "-in", cer)
    sujeto = openssl(*de, "-noout", "-subject").decode(errors="replace")
    if CERTIFICADO not in sujeto or EQUIPO not in sujeto:
        raise ValueError(f"el certificado no es «{CERTIFICADO}» del equipo {EQUIPO}")
    if openssl(*de, "-noout", "-pubkey").split() != openssl("pkey", "-in", clave, "-pubout").split():
        raise ValueError("el certificado no salió de la solicitud de esta carpeta")
    revisar_perfil(perfil.read_bytes(), cer.read_bytes())
    convertir(plistlib.loads(google.read_bytes()))

    pem, p12, clave_p12 = carpeta / "certificado.pem", carpeta / "firma.p12", secrets.token_urlsafe(24)
    openssl(*de, "-out", pem)
    # Con los algoritmos que admite el llavero del Mac: los que pone OpenSSL 3 los rechaza.
    viejos = ("-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha1")
    openssl("pkcs12", "-export", "-inkey", clave, "-in", pem, "-out", p12, "-passout", "env:ZERO_P12", *viejos, clave=clave_p12)
    binarios = {"p12": p12, "cer": cer, "perfil": perfil, "asc_clave": p8, "google": google}
    todo = {n: base64.b64encode(f.read_bytes()).decode() for n, f in binarios.items()}
    pem.unlink()
    p12.unlink()
    return {**todo, "p12_clave": clave_p12, "asc_id": p8.stem[len("AuthKey_") :], "asc_emisor": emisor}


def preparar(texto: str, flutter: Path) -> None:
    """Deja la máquina de GitHub lista para firmar y subir."""
    if not texto:
        raise ValueError(f"falta el secreto {SECRETO} en el entorno testflight")
    s = json.loads(texto)
    p12, cer, perfil, p8, google = (base64.b64decode(s[n]) for n in ("p12", "cer", "perfil", "asc_clave", "google"))
    cuentas = convertir(plistlib.loads(google))
    # GitHub tapa el secreto entero, no sus partes: se le dicen, por si algo las escribiera.
    partes = [s["p12_clave"], s["asc_id"], s["asc_emisor"], *p8.decode().splitlines()[1:-1]]
    for parte in partes + [linea.split(" = ")[1] for linea in cuentas.splitlines() if " = " in linea]:
        print(f"::add-mask::{parte}")
    uuid = revisar_perfil(perfil, cer)

    tmp, casa = Path(os.environ["RUNNER_TEMP"]) / "zero-firma", Path.home()
    llavero, clave = tmp / "zero.keychain-db", secrets.token_urlsafe(24)
    guardar(tmp / "firma.p12", p12)
    for orden in (
        ("create-keychain", "-p", clave, llavero),
        ("set-keychain-settings", "-lut", LLAVERO_S, llavero),
        ("unlock-keychain", "-p", clave, llavero),
        ("import", tmp / "firma.p12", "-k", llavero, "-f", "pkcs12", "-P", s["p12_clave"], "-T", "/usr/bin/codesign"),
        # Sin esto, firmar abre una ventana que en GitHub nadie puede aceptar.
        ("set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", clave, llavero),
        ("list-keychains", "-d", "user", "-s", llavero, "login.keychain-db"),
    ):
        r = subprocess.run(["security", *map(str, orden)], capture_output=True, text=True)
        if r.returncode:
            raise ValueError(f"security {orden[0]} falló: {r.stderr.strip()}")
    for sitio in PERFILES:
        guardar(casa / sitio / f"{uuid}.mobileprovision", perfil)
    guardar(casa / ".appstoreconnect/private_keys" / f"AuthKey_{s['asc_id']}.p8", p8)
    guardar(flutter / "Cuentas.xcconfig", cuentas.encode())
    # En un xcconfig de Runner y no en la línea de órdenes: los paquetes de Swift no admiten perfil.
    ajustes = {
        "CODE_SIGN_STYLE": "Manual",
        "CODE_SIGN_IDENTITY": CERTIFICADO,
        "CODE_SIGN_IDENTITY[sdk=iphoneos*]": CERTIFICADO,
        "PROVISIONING_PROFILE_SPECIFIER": uuid,
    }
    guardar(flutter / "Firma.xcconfig", "".join(f"{n} = {v}\n" for n, v in ajustes.items()).encode())
    exportar = {
        "method": "app-store-connect",
        "teamID": EQUIPO,
        "signingStyle": "manual",
        "signingCertificate": CERTIFICADO,
        "provisioningProfiles": {BUNDLE_ID: uuid},
        "manageAppVersionAndBuildNumber": False,
    }
    guardar(tmp / "ExportOptions.plist", plistlib.dumps(exportar))
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write(f"ZERO_EXPORTAR={tmp / 'ExportOptions.plist'}\nZERO_ASC_ID={s['asc_id']}\nZERO_ASC_EMISOR={s['asc_emisor']}\n")
    print("listo para firmar")


def main() -> int:
    ap = argparse.ArgumentParser(description="La firma con la que GitHub sube Zero a TestFlight.")
    ap.add_argument("orden", choices=("solicitud", "secreto", "preparar"))
    ap.add_argument("--carpeta", type=Path, default=Path.home() / "zero-firma")
    ap.add_argument("--emisor", default="", help="el Issuer ID de App Store Connect")
    ap.add_argument("--flutter", type=Path, default=RAIZ / "ios/Flutter", help=argparse.SUPPRESS)
    a = ap.parse_args()
    try:
        if a.orden == "solicitud":
            solicitud(a.carpeta)
        elif a.orden == "secreto":
            salida = a.carpeta / f"{SECRETO}.txt"
            guardar(salida, json.dumps(reunir(a.carpeta, a.emisor.strip().lower())).encode())
            print(f"listo: copia todo {salida} en el secreto {SECRETO} de GitHub y borra ese fichero")
        else:
            preparar(os.environ.get(SECRETO, ""), a.flutter)
    except KeyError as e:
        print(f"no se pudo: falta {e}", file=sys.stderr)
        return 1
    except (OSError, ValueError, AttributeError, plistlib.InvalidFileException) as e:
        print(f"no se pudo: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
