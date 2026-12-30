# Películas de RTVE: de dónde salen

Investigación del 2026-12-30. Lo usa `RtveFilmsService`.

## Qué hay

Contado ese día: **604 películas, 29 sin DRM**. De esas 29, dos ya no se pueden ver aunque RTVE las siga listando
(Blackthorn e Ispansi: sus tres direcciones responden 403) y salen como «No disponible». RTVE marca el resto con
`hasDRM: true`.

No hay una sección de películas en la API: son vídeos de los ciclos de cine, que son programas normales.

| Programa | Ciclo | Qué se pide |
|---|---|---|
| 61150 | Somos cine | Todos los completos |
| 77590 | Cine internacional | Todos los completos |
| 136150 | Cine de siempre | Todos los completos |
| 1001122 | Cine en familia | Todos los completos |
| 174770 | Cinema en català | Todos los completos |
| 1742 | Versión española | Solo las películas: también tiene coloquios |
| 88070 | Historia de nuestro cine | Solo las películas |
| 1559 | Cine de barrio | Solo las películas |
| 1032309 | Canal ARTE | Solo las películas. De aquí salen la mayoría de las que no llevan DRM |

`GET /api/programas/{id}/videos.json?type=39816&size=60&page=N`, y `&subType=130734` («Película») para las últimas. Son
18 peticiones y unos 2 segundos.

- **Las más antiguas no traen `subType`** (Blackthorn, La plaça del Diamant…) y son casi todas de las que se ven aquí.
  Por eso en los cinco primeros ciclos se piden todos los vídeos, y sin tipo cuentan como película desde 60 minutos.
- **No usar** `/api/videos.json?subType=130734`: dice que hay 628, pero sus páginas repiten unas y se saltan otras. Con
  todas leídas salieron entre 40 y 120 distintas.
- La versión en catalán es otro vídeo, con `language: "ca"` y a veces el mismo título.
- Cartel vertical a escala: `https://img.rtve.es/v/{id}/vertical?w=400` (unos 50 KB). La dirección de `previews.vertical`
  no admite tamaño y pesa 300 KB.

## Reproducir las de Canal ARTE

Son 20 de las 29. Su HLS trae el sonido y los subtítulos aparte, y cada lista son trozos (`EXT-X-BYTERANGE`) de un único
MP4 por pista. Con esas listas, FFmpeg (el que lleva mpv) tiene dos fallos, comprobados fuera de la app con FFmpeg 7.0.2:

- **No abre los vídeos de más de unos 88 minutos.** Su cabecera (`EXT-X-MAP`) lleva el índice de todo el archivo; cuando
  pasa de 32 KB la lee mal y da `sidx reference_type 1 is not implemented`.
- **No sabe saltar dentro del vídeo**, dure lo que dure: lee desde ahí hasta el final sin mostrar nada.

Tampoco lee los subtítulos de ningún HLS. `SingleFileStream` busca el archivo de cada pista y el reproductor los abre
directamente: el MP4 del vídeo, el del sonido (`audio-files`) y el VTT (`sub-add`). Si la película no está en español,
los subtítulos que ARTE marca por defecto salen activados. Vale para todos los vídeos de Canal ARTE en RTVE.

## DRM

La marca `hasDRM` manda: `RtveEpisodesRemoteDataSource.getStreamingUrl` rechaza esas películas antes de pedir ninguna
dirección, y se abren en RTVE Play con su `htmlUrl`.
