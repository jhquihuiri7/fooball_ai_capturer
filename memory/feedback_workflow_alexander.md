---
name: feedback-workflow-alexander
description: "Cómo quiere trabajar Alexander en este repo (17 Sep 2026): un milestone cada vez, él prueba en el iPhone, commit y push en migracion/dos-moviles, respuestas cortas."
metadata:
  node_type: memory
  type: feedback
---

# Cómo trabaja Alexander aquí

- **Un milestone cada vez, probable en el iPhone.** Se entrega instalado en su móvil con
  una lista corta de qué mirar. Él prueba y dice si vale.
- **Commit y push sin pedir permiso, en `migracion/dos-moviles`** (desde el 3-oct). Sustituye a la
  regla de septiembre de esperar a que él confirmara. `main` no recibe nada (29-sep).
- **Menos texto.** Se quejó de una respuesta larga ("no entendí nada"). Ir al grano:
  qué pasa, qué mirar, una pregunta si hace falta. Sin listas largas de causas.
- Pega los logs de `flutter run`. Los `FigCaptureSourceRemote err=-17281`,
  `FigApplicationStateMonitor err=-19431` y `AppleProResHW` son ruido; un
  `NSInternalInconsistencyException` es un crash real.
- Pregunta dónde están las grabaciones: **Archivos → En mi iPhone → Football Ai
  Capture**, o Finder → iPhone → Archivos. No van a Fotos, a propósito.
- Quiere ver la cámara en pantalla y saber sin duda si está grabando y si se envía algo.
- Pidió opciones de grabación para el usuario: **no**, los ajustes son fijos por el ADR
  0012. Se le explicó y lo aceptó.
- Esta carpeta `memory/` se lee solo cuando él dice "revisa la memoria".

## Añadido por la tarde (17 Sep 2026): lo que NO hacer

Perdió la paciencia, y con razón: en el paso 3 le pedí cuatro veces "abre, pulsa,
dime qué sale", y teclear la IP del Mac en el móvil. Cita: *"no me tengas a mí haciendo
pruebitas para ver si vale; dame a mí a probar cuando tengas algo conciso"*.

- **Diagnosticar desde el Mac todo lo que se pueda** antes de involucrarle: probar el
  servidor con `srt-live-transmit` + `ingest_probe.py send`, mirar logs, copiar archivos
  del móvil con `devicectl device copy from`, dejar un vigilante que detecte su prueba.
- **Una sola prueba, de una acción**, cuando todo lo demás esté verificado. Sin IPs: el
  servidor se descubre por Bonjour y lo guardado persiste.
- Si necesito sus logs, que sea una vez, con la app ya con registro suficiente.
- Los permisos (cámara, red local) se piden al arrancar, no en mitad de la emisión.

## Vigente desde octubre de 2026

- **Trabajar de corrido, sin preguntar a cada paso.** Las decisiones que son suyas se apuntan en
  PROGRESS y se sigue con otra tarea; no se termina el turno con una pregunta si queda trabajo.
- **Lo que describe de un fallo es un dato.** No pedirle que lo repita: leer la memoria y los
  informes de los móviles, y actuar.
- **Separar siempre probado en el iPhone / hecho sin probar / falta.** Nada de «está listo» si no se
  ha visto en los móviles, y para una prueba real, un plan B ya probado.
- **Memoria sí, bitácora del día no.** Se actualiza al cerrar algo, sin que lo pida.
