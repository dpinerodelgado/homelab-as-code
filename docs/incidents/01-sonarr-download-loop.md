# Incidente: bucle de descargas descontrolado en Sonarr

**Servicio afectado**: Sonarr, qBittorrent
**Severidad**: Alta (91GB de disco consumidos en horas, sin intervención)
**Estado**: Resuelto, causa raíz corregida

## Resumen

Al añadir una serie de anime (packs de temporada completa, numeración
absoluta) y lanzar la búsqueda automática, Sonarr entró en un bucle: cada
ciclo de búsqueda grababa una versión distinta del mismo contenido sin
llegar a importarla nunca. En pocas horas se acumularon **44 elementos en
la cola de Sonarr + 20 torrents huérfanos en qBittorrent + 91GB en disco**
(3-4 versiones duplicadas de cada temporada, incluida una versión en
francés que nadie pidió).

## Detección

Se detectó revisando manualmente el uso de disco y la cola de Sonarr, no
por ninguna alerta automática — en aquel momento no había monitorización
de espacio en disco (esto motivó más adelante desplegar Scrutiny y los
sensores de disco en Home Assistant).

## Causa raíz

Sonarr **grababa releases pero nunca los rastreaba en su propia cola**
(`queue` reportaba 0 elementos pese a estar descargando activamente). Al
no verlos en la cola, cada ciclo de búsqueda/RSS los consideraba
"pendientes" y volvía a grabar una versión distinta.

La causa de fondo era **`autoRedownloadFailed: true`** en la configuración
del cliente de descarga. Los packs de anime (numeración absoluta,
volúmenes/temporadas completas en un solo release) fallaban al importar
(`importBlocked` / `NO-MATCH`, porque Sonarr esperaba numeración `SxxExx`
estándar). Con "re-descargar fallidos" activo, cada fallo de importación
disparaba automáticamente otra búsqueda → otro release → otro fallo →
bucle infinito.

## Resolución

1. **Contención inmediata**: serie puesta en `monitored=false`
   (`PUT /api/v3/series/{id}`), vaciado de la cola de Sonarr
   (`DELETE /api/v3/queue/bulk?removeFromClient=true`), y borrado manual
   de los 20 torrents huérfanos directamente desde la API de qBittorrent
   (`deleteFiles=true`) — Sonarr no los rastreaba, así que no bastaba con
   tocar solo Sonarr.
2. **Corrección de la causa raíz**: `autoRedownloadFailed=false` y
   `autoRedownloadFailedFromInteractiveSearch=false` en
   `config/downloadclient` (`PUT /api/v3/config/downloadclient`).
3. **Verificación**: reimportar los 36 episodios restantes de la serie no
   disparó ningún grab nuevo (cola en 0, qBittorrent limpio).
4. Serie vuelta a `monitored=true`, vigilada 5 minutos sin incidencias.

## Import manual de packs (workaround permanente)

La causa raíz no elimina el problema de fondo: los packs de anime siguen
sin poder importarse automáticamente por su numeración. El flujo manual
que sí funciona:

1. `GET /api/v3/episode?seriesId=X` → mapa `(temporada, episodio) → episodeId`.
2. `manualimport?folder=<carpeta>` para extraer `path`/`quality`/`languages`
   de cada fichero.
3. Parsear el número de episodio del nombre de fichero con regex
   (`S\d+E(\d+)` o `- (\d+)`, ignorando años/resolución).
4. `POST /api/v3/command {name: ManualImport, importMode: move, files: [...]}`.

## Lecciones

- **Un contador en 0 no significa "no está pasando nada"** — significa
  "esta herramienta no lo está rastreando". Comprobar el estado real (en
  este caso, qBittorrent) antes de asumir que la cola vacía es buena
  señal.
- **Las opciones de "reintentar automáticamente" son peligrosas sin un
  límite de intentos** — combinadas con un fallo de importación
  sistemático (no puntual), se convierten en un bucle sin fin en vez de
  en resiliencia.
- Monitorización de espacio en disco (Scrutiny, sensores de Home
  Assistant) se añadió *después* de este incidente, precisamente por esto.
