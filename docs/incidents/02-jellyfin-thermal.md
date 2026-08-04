# Incidente: sobrecalentamiento nocturno del mini PC

**Servicio afectado**: Jellyfin, Tdarr (sospechoso inicial, absuelto)
**Severidad**: Media (92-99°C sostenidos de madrugada, cerca del Tjmax del chip)
**Estado**: Resuelto, causa raíz corregida

## Resumen

El mini PC alcanzaba temperaturas de **92-99°C** durante varias horas cada
madrugada. La sospecha inicial recayó en **Tdarr** (transcodificación
nocturna programada 01:00-06:00), pero el análisis por hora del histórico
de Netdata reveló que la causa real era **Jellyfin generando miniaturas de
la barra de tiempo (trickplay) por software (CPU)**, solapado con la
ventana de Tdarr.

## Detección

Netdata (desplegado *a raíz* de este mismo incidente, para tener
histórico) permitió correlacionar temperatura con hora del día. El
análisis por franjas horarias fue decisivo:

| Franja | Actividad | Temperatura |
|---|---|---|
| 01:00-03:00 | Solo Tdarr (GPU) | 61°C |
| 03:00-05:00 | Tdarr (GPU) **+ Jellyfin generando trickplay (CPU)** | 86°C media, picos 91-98°C |
| Resto del día | Reposo | Baseline |

La franja de solapamiento (03:00-05:00) era, con diferencia, la más
caliente — más que Tdarr solo, más que Jellyfin solo.

## Causa raíz

El transcoding por hardware (VAAPI) de Jellyfin **parecía** estar activado
a nivel de contenedor (`devices: /dev/dri`, `group_add` con los grupos
`render`/`video`), pero **`encoding.xml` seguía en
`HardwareAccelerationType = none`** — es decir, Jellyfin hacía *todo* el
trabajo pesado por software (CPU), incluida la generación de miniaturas
(`Trickplay generation`, visible en sus logs a las 03:00-06:00 con
`ffmpeg libx264`/`tonemapx` por software).

Tener los permisos de contenedor correctos para acceso a la GPU **no
implica que la aplicación esté configurada para usarla** — son dos capas
independientes que hay que verificar por separado.

## Resolución

Con el contenedor parado y backups de los XML originales:

- `encoding.xml`: `HardwareAccelerationType` `none` → `vaapi`,
  `EnableVppTonemapping` → `true` (tonemapping HDR por GPU),
  `HardwareDecodingCodecs` ampliado (h264/hevc/mpeg2video/vc1/vp8/vp9/av1).
- `system.xml` (TrickplayOptions): `EnableHwAcceleration` y
  `EnableHwEncoding` → `true`, `EnableKeyFrameOnlyExtraction` → `true`.

Verificado en el siguiente arranque: `VAAPI device /dev/dri/renderD128 is
Intel GPU (iHD)`. Prueba real: una película de ~80 min transcodificada por
GPU en 12 min a 6,18x (pico 76°C), frente a la estimación por CPU
(`libx265` preset medium, ~0,885x → ~90 min, 7-8x más lento y mucho más
caliente).

**Además**, a petición del usuario (no usa las miniaturas de la barra de
tiempo), se **desactivó el trickplay por completo** en la única biblioteca
que lo tenía activo — elimina de raíz el trabajo nocturno, no solo lo
acelera.

## Lecciones

- **Diagnosticar por correlación temporal, no por sospecha directa**: la
  causa "obvia" (Tdarr, la única tarea programada a esa hora) no era la
  causa real. Cruzar métricas (Netdata) con logs de aplicación (Jellyfin)
  fue lo que reveló el verdadero culpable.
- **"Tiene acceso a la GPU" ≠ "la está usando"**: verificar la
  configuración de la aplicación en sí, no solo los permisos de Docker.
- Si una función no se usa (trickplay, en este caso), la solución más
  robusta es desactivarla, no solo optimizarla.
