# Pruebas de los PR #1 y #2 en los dos iPhone

Para Alexander. Se prueba la rama `feat/testflight-github`, que ya lleva los dos PR.

Cada línea es una prueba: lo que haces → lo que tiene que pasar. **Apunta solo las que fallen**, con su
número (por ejemplo, B3), una captura y la hora, y pásaselas a Jhonatan.

## Antes de empezar

- **No borres Zero de ningún iPhone.** Actualiza encima: el detector y la calibración viven dentro.
- **Instalar:** por TestFlight si ya está puesto (`docs/TESTFLIGHT.md`). Si no, desde el Mac, con el
  `GoogleService-Info.plist` que te pase Jhonatan:

  ```bash
  git fetch && git checkout feat/testflight-github && git pull --ff-only
  python3 tools/configurar_cuentas.py ~/Downloads/GoogleService-Info.plist
  flutter build ipa --release --build-number 24   # o uno mayor que el último de TestFlight
  ```

- **Pon en privado el directo de YouTube del VPS.** El VPS emite en cuanto llega el programa, también en
  un ensayo.
- Los dos iPhone con internet, el VPS encendido y el QR Soporte de `/pair` recién abierto: caduca a las
  12 h.

En esta lista, el **principal** es el 17 (IZQUIERDA, «Este móvil dirige») y el **otro**, el 16 Pro.

## A. Bienvenida y cuenta · un iPhone

- **A1.** Abre Zero → Sale la bienvenida: cuatro escenas que se mueven sin tirones. «Empezar» lleva a
  «Entra a Zero». Si no sale el inicio de sesión, faltó `configurar_cuentas.py`.
- **A2.** «Crear cuenta», con tu correo y 8 caracteres o más → Entras a «¿Qué vas a transmitir?» y llega
  un correo en español para confirmar la dirección. Mira en no deseados.
- **A3.** Toca la persona, arriba a la derecha → Sale tu correo y «Entras con: Correo y contraseña».
- **A4.** «Cerrar sesión» y entra con una contraseña mala → «El correo o la contraseña no son correctos.»
- **A5.** «Olvidé mi contraseña» → Llega el correo, la cambias y entras con la nueva.
- **A6.** Cierra sesión. «Continuar con Google» y cancela → No sale ningún error. Repite y entra.
- **A7.** Lo mismo con «Continuar con Apple».
- **A8.** Con la sesión abierta, modo avión, cierra Zero y ábrela → Sigues dentro, y la bienvenida no
  vuelve a salir.
- **A9.** Con internet, «Borrar cuenta» en la del correo → Pide la contraseña y vuelve a «Entra a Zero».
  Esa cuenta ya no entra.
- **A10.** «Continuar sin cuenta» → Llegas a «¿Qué vas a transmitir?». Cierra y abre: no vuelve a pedir
  cuenta.

## B. Dar de alta los dos iPhone · los dos en la mano

Esto cambia el secreto del soporte. Los guiones del Mac que usan `~/.config/football-ai/secreto-soporte`
dejan de enlazar hasta que los lances contra los dos iPhone o repitas el alta.

En los dos: Fútbol, su lado y «Enlace y emisión» → **Aware**.

- **B1.** «Emparejar acercando» en los dos, y acepta los permisos → Dicen «Acerca los dos iPhone».
- **B2.** Júntalos a unos 10 cm → Vibran y enseñan **el mismo** código de 6 cifras. Apunta a qué distancia
  saltó y si apareció NameDrop.
- **B3.** «Emparejar» en los dos → «Listo. Los dos iPhone ya son del mismo soporte.»
- **B4.** Repite y pulsa «Cancelar» en uno → El otro también se cierra y no cambia nada.
- **B5.** «Mostrar QR de alta» en uno, «Escanear QR de alta» en el otro y luego «Ya lo escaneó» → Los dos
  dicen que están dados de alta.

## C. Transmitir con los dos · en el soporte

- **C1.** En el principal, «Escanear QR Soporte». «Abrir cámara» en los dos → Llegan a **LISTA**, con
  Enlace conectado y, en Soporte, «VPS: conectado». Puede tardar 3 minutos: no toques nada.
- **C2.** Mira el otro, que nunca escaneó el QR Soporte → También dice «VPS: conectado».
- **C3.** Pulsa **EMITIR** mientras el otro dice «AJUSTANDO FASE» → El otro pasa a EMITIENDO. Con
  **PARAR** se paran los dos.
- **C4.** EMITIR 10 minutos seguidos → Llega a YouTube, y en Programa la fila Detector sube en los dos.
- **C5.** Emitiendo, cierra Zero en el principal → En unos segundos, el otro avisa: «No responde ni por el
  enlace ni por internet…». **No toma el mando: es lo esperado.** Abre Zero en el principal, «Abrir
  cámara» y EMITIR → Vuelve al aire.
- **C6.** Si hay un tercer iPhone con Zero: Fútbol, «Solo mando, sin cámara», y escanea el **QR MANDO** del
  principal. Quítale la Wi-Fi y suma un gol → El marcador cambia en el principal.

## D. Lo que ya funcionaba · un iPhone

- **D1.** «Una cámara (sin pareja)», sin cuenta, EMITIR 5 minutos → Emite igual que antes.

## Para cerrar

Con A, B, C y D bien, Jhonatan decide si se fusionan, en orden: #1, #2 y #3. Mientras tanto, no uses esta
versión en un partido de verdad.
