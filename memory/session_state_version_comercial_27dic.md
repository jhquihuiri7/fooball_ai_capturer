---
name: session-state-version-comercial-27dic
description: "Estado al 27 Dic 2026: la version comercial (Zero Nube, un servidor por partido) esta escrita; en la app son 43 PR encadenados sin fusionar y falta probar la 1.0.0 (201) en los dos iPhone. Empezar aqui."
metadata:
  node_type: memory
  type: project
---

# 27 Dic 2026: la versión comercial, escrita y pendiente de los iPhone

Reconstruido leyendo GitHub (PROGRESS, ADR y PR de los dos repos), no probado en esta sesión.

## Dónde está el código

- **App (este repo):** `migracion/dos-moviles` sigue en el 9-nov (IOS-130). Lo de diciembre está en
  **43 PR abiertos y encadenados**; `version/testflight-2` los lleva todos, 196 commits por delante.
  Quien mire solo `migracion/dos-moviles` cree que diciembre no existió.
- **Servidor (`fooball_ai_streaming`):** lo de diciembre sí está fusionado en `migracion/dos-moviles`.
- **`zero_nube`:** repo nuevo y privado (organizaciones, canales, partidos). No está clonado en este Mac.

## Qué cambia (ADR 0038 a 0040, en el servidor)

- «Preparar» enciende un servidor solo para ese partido y lo borra al terminar. El VPS de siempre
  queda para Gala Sports.
- Cuentas y organizaciones, YouTube y Facebook con un botón, y los colores y el logo de cada una.
- El detector de jugadores va dentro de la app (IOS-134) y se entrenó solo con fotos de uso comercial.
- Con dos iPhone se parte de 1×, a unos 55° entre ellos (IOS-131), y se nivela solo (IOS-132).
- Si se cae internet, el público ve «Volvemos enseguida» y el directo no se corta.

## Probado de verdad / sin probar

- **Probado (25-dic, Jhonatan):** 67 s a YouTube con un servidor de partido real. De «Preparar» a los
  servicios en marcha, 42 s. La grabación se dio por mala por error; arreglado en `77febfa`, pero hace
  falta otra imagen del servidor.
- **Sin probar en iPhone, según PROGRESS:** casi todo lo de la app desde el 21-dic. Compila y pasa los
  tests en GitHub, nada más.
- **Sin probar:** un partido entero con servidor propio.

## Lo que toca, en orden

1. Alexander: `docs/PRUEBAS-IPHONE.md` con la 1.0.0 (201), partes A a E, en casa.
2. La cancha a 1×: `docs/PRUEBA-1X.md`.
3. Jhonatan decide si se fusionan los PR. Hasta entonces, la 201 no se usa en un partido de verdad.
4. Cuatro partidos (`docs/PROTOCOLO-4-PARTIDOS.md`, en el servidor): deciden si el piloto va con dos
   iPhone o con uno.

Las dos guías de la app están en `version/testflight-2`, no en `migracion/dos-moviles`.

## Orden que no se puede invertir

**Los dos iPhone con la 201 ANTES de redesplegar el VPS.** El servidor nuevo ya no emite al llegar el
programa: espera a que EMITIR lo ponga al aire (IOS-135), y con una app anterior ese botón no llega.
Al terminar, además, solo la app nueva quita la tarjeta de espera del aire.

## Prueba del 27-dic por la noche, con la 201 en los dos iPhone (sin EMITIR)

- **Bien:** enlace por Aware, emparejado y calibración a 1× desde el servidor del partido. `rig-1x.json`
  de las 19:07: 54,6° entre los móviles y 16,7° de solape.
- **BUG ABIERTO, sin corregir: antes de EMITIR, el panorama del mando enseña la mitad del esclavo con
  «mucho zoom» y sin coser.** El maestro manda su plano (320×320) y el esclavo su foto cruda (640×360),
  que el panel estira en su mitad. Causa, por lectura del código: el encuadre sin programa
  (`FramingHub.preparer`, IOS-130) solo se monta al preguntar el mando, y el mando solo pregunta al
  maestro; el esclavo nunca monta `mountPanorama` hasta EMITIR. Es la vista previa, no la calibración.
  Arreglo propuesto: que el esclavo lo monte al enlazar y al recibir `rig_file`.
- **Por comprobar:** con la geometría de las 19:07, la baranda queda unos 3° más alta a la derecha en la
  simulación. Puede ser que un móvil se moviera después de calibrar.
