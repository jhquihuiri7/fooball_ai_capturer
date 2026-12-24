# Inicio de sesión

Correo y contraseña, Google y Apple, con Firebase Authentication en el proyecto `zero101`.

## Antes de compilar, una vez por Mac

Para compilar en GitHub no hace falta esto: `docs/TESTFLIGHT.md`.

1. En la consola de Firebase, proyecto `zero101` → Configuración del proyecto → Tus apps → Zero iOS,
   descarga `GoogleService-Info.plist`.
2. `python3 tools/configurar_cuentas.py ~/Downloads/GoogleService-Info.plist`
3. Compila como siempre.

El paso 2 escribe `ios/Flutter/Cuentas.xcconfig`, que git ignora: el repo es público. Sin él la app
compila y transmite igual, pero sin pantalla de inicio de sesión.

## En la cuenta de desarrollador de Apple

- El identificador `com.logicielapplab.zero` necesita **Sign in with Apple**. Con la firma automática,
  Xcode lo activa solo si la cuenta tiene permiso; si no, se activa en Identifiers.
- Para que al borrar una cuenta Apple retire también su permiso, hay que crear una clave de Sign in
  with Apple y ponerla en Firebase → Authentication → Apple. Sin ella la cuenta se borra igual.
- En App Store Connect, la ficha de privacidad debe declarar correo, nombre e identificador de usuario.

## Zero Nube y la organización

- Para emitir por la nube hacen falta la cuenta y una organización. Quien lo exige es Zero Nube; la app dice qué
  falta en la tarjeta del inicio. Sin cuenta solo se graba en el iPhone.
- Cada cuenta crea su organización desde la app, sin que nadie le dé permiso: una por cuenta, con el correo confirmado.
  A la de otro se entra con el enlace de una invitación.
- La app abre sin internet con la última organización que se eligió en ese iPhone.
- Borrar la cuenta borra antes lo que la nube guarda de esa persona. Si la nube no puede, no se borra nada.
- La dirección de la nube está en `ios/Flutter/*.xcconfig`, en `ZERO_NUBE_HOST`. **Hoy es la de ensayo:** antes del
  piloto hay que cambiarla. Vacía, la app va como antes de A-01.
- La web está en `ZERO_WEB_HOST`, en los mismos ficheros, y **hoy va vacía**. Al publicarla se pone ahí: entonces salen los
  enlaces a los términos y a la privacidad, que Apple exige, y quien entra los acepta.

## Lo que no cambia

- La cuenta nunca impide grabar: hay «Continuar sin cuenta», la sesión se conserva sin red, y si Firebase no
  contesta en 4 s se entra a la app. El QR Soporte también vale sin cuenta: es el respaldo.
- Los modos BENCH y AUTO_ROLE no pasan por aquí.
- Android todavía no tiene inicio de sesión.
- El logotipo de Google es el oficial (`GoogleSignIn-iOS` 9.0.0, licencia Apache 2.0): no se recolorea.
- La bienvenida sale una vez, haya o no inicio de sesión.
