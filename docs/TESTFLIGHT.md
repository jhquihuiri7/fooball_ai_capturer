# Subir a TestFlight desde GitHub

GitHub compila Zero en un Mac suyo, la firma y la sube a TestFlight. No hace falta el Mac de nadie, y
no cuesta nada mientras el repositorio sea público.

## Una sola vez

Hace falta ser administrador en la cuenta de Apple, y un PC con Python y Git. Las claves se quedan en
tu PC, en la carpeta `zero-firma` de tu usuario, y en GitHub. No las mandes por chat ni por correo.

1. **Pide el certificado.** En la carpeta del repositorio, con esta rama:

   ```
   python tools/firma_testflight.py solicitud
   ```

2. **En developer.apple.com → Certificates, Identifiers & Profiles.** Guarda en `zero-firma` lo que
   descargues.
   - *Identifiers → com.logicielapplab.zero*: marca **Sign In with Apple**, comprueba que **Wi-Fi
     Aware** sigue marcado y guarda.
   - *Certificates → + → Apple Distribution*: sube `solicitud.csr` y descarga el `.cer`. Si Apple no
     deja crear otro, no revoques ninguno sin hablarlo antes.
   - *Profiles → + → App Store Connect*: elige Zero y el certificado recién creado, ponle un nombre y
     descarga el `.mobileprovision`.
3. **En App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys.**
   Crea una clave con el rol **Developer** y descarga el `.p8` en `zero-firma` sin cambiarle el nombre:
   solo se puede descargar una vez. Copia el **Issuer ID** de esa misma página.
4. **En Firebase → zero101 → Configuración del proyecto → Zero iOS.** Descarga
   `GoogleService-Info.plist` en `zero-firma`.
5. **Júntalo todo.** Este paso revisa que encaje y, si algo está mal, dice qué:

   ```
   python tools/firma_testflight.py secreto --emisor <Issuer ID>
   ```

6. **En GitHub → Settings → Environments → New environment**, con el nombre `testflight`:
   - *Required reviewers*: tú. Deja sin marcar *Prevent self-review*.
   - *Deployment branches and tags → Selected branches and tags*: añade la regla de etiqueta
     `testflight-*`.
   - *Environment secrets*: crea `ZERO_FIRMA` y pega todo el contenido de `ZERO_FIRMA.txt`. Después
     borra ese fichero.
7. **En App Store Connect → Zero → TestFlight.** El grupo ya existe: `Zero-Internal`, con distribución
   automática. Para sumar a alguien, tiene que ser antes usuario de App Store Connect. En su iPhone,
   instala la app TestFlight.

## Cada versión

1. En GitHub, *Releases → Draft a new release → Choose a tag*. Escribe una etiqueta nueva
   (`testflight-1`, `testflight-2`…), elige la rama en *Target*, marca *Set as a pre-release* y publica.
2. En *Actions → testflight*, pulsa *Review deployments* y aprueba.
3. Cuando Apple termine de procesarla, aparece en la app TestFlight del iPhone.

Se puede subir una rama sin fusionarla, pero solo si dart, zerokit y app están en verde en ese commit.
El número lo pone GitHub y siempre crece: 101, 201, 301… Quien suba una a mano tiene que ponerle uno
mayor que el último.

## Lo que conviene saber

- **El detector de jugadores todavía no va dentro de la app.** Se copia a cada iPhone por cable, y los
  que ya lo tienen lo conservan al actualizar. En un iPhone nuevo Zero transmite, pero la cámara no
  sigue el juego.
- **Cada versión le llega sola a todo el grupo** y sustituye a la que tenga. Si un iPhone se usa para
  transmitir partidos de verdad, apaga en él las actualizaciones automáticas de Zero, dentro de TestFlight.
- **Desde abril de 2027 Apple solo acepta apps hechas con el SDK de iOS 27**, que viene en Xcode 27. Hoy se
  compila con Xcode 26.6: hay que cambiarlo antes, y coincide con el piloto.
- El certificado y el perfil caducan al año. Para renovarlos, borra de `zero-firma` la clave, el
  certificado y el perfil, y repite los pasos 1, 2, 5 y 6. La clave de App Store Connect vale mientras
  no se revoque.
- Si una clave se filtra, se revoca en la misma página donde se creó.
- Con el repositorio privado, los secretos de un entorno piden GitHub Pro, la aprobación del paso 6 deja
  de existir y los minutos del Mac se cobran.
