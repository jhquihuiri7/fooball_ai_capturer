---
name: lesson-dos-iphone-oct-nov
description: "Lo aprendido con los dos iPhone en pruebas reales (oct-nov 2026): angulos por lente, esperas de iOS, disco, YouTube en ensayos. Cosas que parecen fallos y no lo son, y al reves."
metadata:
  node_type: memory
  type: project
---

# Dos iPhone en la cancha: lo que ya se midió

## Parece un fallo y no lo es

- **El otro tarda minutos en enlazar.** Al reiniciar Zero, de 31 a 139 s; al cambiar de lado, unos
  216 s. Es de iOS (FB23509767) y la app no lo acorta. Volver a cerrar Zero reinicia la espera.
  Decidir los lados antes de enlazar y no cambiarlos.
- **«Sin calibrar» o hueco negro en el centro.** Suele ser el ángulo. En el soporte de Veo Go los
  móviles quedan a 80,7°: a 0,5× se solapan 24,7°, a 1× queda un hueco de 10,5° que nadie ve, y ningún
  software lo rellena. Para coser a 1×, 60° como mucho entre ellos (se recomiendan 55°); a 2×, unos 30°.
- **Lo muy cerca se ve doble en la costura.** Es paralaje: las dos cámaras no están en el mismo punto.

## Es un fallo aunque no lo parezca

- **Cada móvil con su geometría.** Si uno dice `rig: nominal` y el otro `rig.json`, el cosido sale mal
  sin dar error. Mirar `rig` y `detect_runs` en el `program-live` **de los dos** antes de analizar nada.
- **Foco congelado con lente larga:** el 17 salió desenfocado toda una prueba. Arreglado en IOS-127.
- **Audio en silencio a tramos** (16-oct): la app metía ceros y solo lo arreglaba matar Zero. Arreglo
  en la (15). No consta una prueba en iPhone que lo cierre.

## Antes de emitir

- **Un ensayo también sale por YouTube.** El VPS desplegado en noviembre emite en cuanto llega el
  programa, aunque el mando diga `stream: off`. Poner antes el directo en privado.
- **Espacio en disco.** El 24-oct el disco lleno tumbó una emisión real tras unas 5 h. La copia del
  programa gasta unos 2 GB/h. Desde la (16) se borran solas las viejas; llevar al menos 20 GB libres.
- **Nunca dejar restos de pruebas** (`bench/`, `bench4k/`, `nv12/`) en un móvil que transmite: eran 66 GB.
- **El QR Soporte caduca a las 12 h.** Desplegar desde otro ordenador cambia además las claves del VPS
  por las de su `.env`, y hay que volver a escanearlo.
- **No borrar Zero para actualizar:** la calibración y el emparejado viven dentro.
- **Calor:** unos 40 min emitiendo en una habitación llevaron al maestro a `serious`.
