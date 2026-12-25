# Pruebas de la versión 1.0.0 (201) en los dos iPhone

Para Alexander. Esta versión lleva **todos los PR abiertos de la app**, así que se prueba una vez y vale para todos. Una
hora en casa y, otro día, la cancha: `docs/PRUEBA-1X.md`.

Cada línea es una prueba: lo que haces → lo que tiene que pasar. **Apunta solo las que fallen**, con su
número (por ejemplo, B3), una captura y la hora, y pásaselas a Jhonatan.

## Antes de empezar

- **No borres Zero de ningún iPhone.** Actualiza encima: la calibración y el emparejado viven dentro.
- **Instalar:** abre TestFlight y actualiza Zero a la **1.0.0 (201)**, encima de la que haya. Si algo falla y
  necesitas transmitir, en TestFlight → Zero → *Compilaciones anteriores* puedes volver a la 101, o a la 23, que caduca
  el 8 de febrero de 2027.
- Si ya habías empezado con la 101, no repitas lo que salió bien en **A** y **B**.
- **Pon en privado el directo de YouTube del VPS.** El VPS emite en cuanto llega el programa, también en
  un ensayo.
- Los dos iPhone con internet, el VPS encendido y el QR Soporte de `/pair` recién abierto: caduca a las
  12 h.

En esta lista, el **principal** es el 17 (IZQUIERDA, «Este móvil dirige») y el **otro**, el 16 Pro.

## A. Bienvenida y cuenta · un iPhone

- **A1.** Abre Zero → Sale la bienvenida: cuatro escenas que se mueven sin tirones. «Empezar» lleva a
  «Entra a Zero».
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
- **A11.** Toca la persona, arriba a la derecha, y abajo del todo «Términos, privacidad y licencias» → Dice **Versión 1.0.0
  (201)**. En «Licencias» sale una lista larga, y se abre cualquiera. Los términos y la privacidad todavía no salen: es lo
  esperado.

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
  Enlace conectado y, en Soporte, «Servidor: conectado». Puede tardar 3 minutos: no toques nada.
- **C2.** Mira el otro, que nunca escaneó el QR Soporte → También dice «Servidor: conectado».
- **C2b.** En el principal, la tarjeta **Antes de emitir** → Internet, Batería, Espacio y Servidor, cada una con su
  punto de color. Apunta lo que dice de la subida y compáralo con un test de velocidad en la misma red.
- **C3.** Pulsa **EMITIR** mientras el otro dice «AJUSTANDO FASE» → El otro pasa a EMITIENDO. Con
  **PARAR** se paran los dos.
- **C4.** EMITIR 10 minutos seguidos → Llega a YouTube, y en Programa la fila Detector sube en los dos. Ese detector
  es nuevo y va dentro de la app: fíjate en si los iPhone se calientan más que antes.
- **C5.** Emitiendo, cierra Zero en el principal → En unos segundos, el otro avisa: «No responde ni por el
  enlace ni por internet…». **No toma el mando: es lo esperado.** Abre Zero en el principal → Pregunta «Zero se cerró
  mientras transmitías». «Volver al aire» → Vuelve sola, con el marcador como estaba.
- **C6.** Si hay un tercer iPhone con Zero: Fútbol, «Solo mando, sin cámara», y escanea el **QR MANDO** del
  principal. Quítale la Wi-Fi y suma un gol → El marcador cambia en el principal.

## D. Lo que ya funcionaba · un iPhone

- **D1.** «Una cámara (sin pareja)», sin cuenta, EMITIR 5 minutos → Emite igual que antes.

## E. Con un servidor propio · primero con un iPhone y luego con los dos

Desde el 25 de diciembre, «Preparar» enciende un servidor solo para ese partido y lo borra al terminar. Aquí no se usa ni el
VPS ni el QR Soporte. Hace falta una cuenta con organización: Jhonatan te invita desde la suya, en «Gente».

- **E1.** Pon un título, marca YouTube y, en «Quién lo ve», «Solo tú». «Preparar» → Sale «Tu servidor está listo». Apunta
  cuánto tardó: tiene que ser alrededor de un minuto.
- **E2.** «Abrir la cámara» y EMITIR 10 minutos → En YouTube se ve y se oye bien.
- **E3.** Emitiendo, modo avión 30 segundos → A los 10 segundos, YouTube enseña «Volvemos enseguida». Al quitarlo, la imagen
  vuelve sola. Apunta cuánto tarda.
- **E4.** PARAR, «Terminar el partido» y «Terminar» → En tu organización → «Partidos», el partido dice GUARDANDO y, a los
  pocos minutos, sale «Bajar». Es un solo video y está entero.
- **E5.** Lo mismo con «Dos iPhone». En el otro, entra con una cuenta de la misma organización y toca la transmisión, que sale
  en el inicio. Los dos preguntan de qué lado van y se juntan → Los dos llegan a **LISTA** sin escanear ningún QR.

## Para cerrar

Con A, B, C, D y E bien, y la cancha después, Jhonatan decide si se fusionan los PR. Mientras tanto, no uses esta versión en
un partido de verdad.

**Lo único que todavía no se puede probar es Facebook** con la cuenta de cualquiera: hasta que Meta apruebe la app, solo
entran las cuentas que Jhonatan añade como probadoras, y hace falta una página propia.
