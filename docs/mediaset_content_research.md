# Mediaset a la carta: de dónde sale cada cosa

Investigación del 2026-12-28 al 30 para añadir programas, noticias, series y documentales de Mediaset, que antes solo
aportaba canales en directo. Todo lo que se dice aquí está comprobado desde una conexión doméstica en España.

## Qué se puede ver en TVMax y qué no

| Vídeos (`editorialType`) | Cifrado | En TVMax |
|---|---|---|
| Clips y avances (`Clip`, `Promo`, `Trailer`) | No, salvo alguno suelto | **No se listan** |
| Episodios completos (`Full Episode`) con identificador `M…` | **Siempre** (Widevine y PlayReady en DASH, FairPlay en HLS) | Se listan y se abren en Mediaset |
| Episodios completos subidos por la web (`MD…`) | Casi siempre | Se comprueba cada uno: se ven aquí o se abren en Mediaset |
| Extras (`Extra`) | Siempre, en los 48 comprobados | Igual que los anteriores |
| Con `channelLabels` | — | Piden suscripción: se marcan como premium |

- **Los clips se distinguen por su tipo, no por su duración.** Hay episodios completos de minuto y medio (las series
  verticales) y clips de 40 minutos. Con un mínimo de 15 minutos se perdían 212 episodios completos en 120 programas.
- Contado el 2026-12-30 en la primera página de 477 programas: 3.114 clips, 19 avances, 5.667 episodios completos
  y 50 extras. De los episodios y extras `MD…` sin suscripción, 57 no llevan DRM: las entrevistas de Noticias Cuatro,
  Divinity Extra, Cada día y dos de Gastro.

- El identificador `MD…` no garantiza nada: hay programas enteros con él, y van cifrados. **Lo que decide es la lista de
  reproducción**, no lo que diga la página.
- TVMax no reproduce ni sortea el DRM. Si un vídeo resulta estar cifrado, se ofrece abrirlo en Mediaset.
- El `contentUrl` del JSON-LD (`link-ott-prod.mediaset.net/finder/esp/{guid}`) **no sirve**: responde 403 también desde
  una conexión doméstica y con las cabeceras del propio sitio. No es cosa de la IP.

## El sitio

`https://www.mediasetinfinity.es` es un Next.js. Cada página trae, además del HTML, los datos con los que el navegador la
reconstruye: `self.__next_f.push([1,"…"])`. Unidos forman filas `id:json`, y `id:T<bytes en hexadecimal>,texto` para los
textos largos, que terminan sin salto de línea. Los lee `lib/core/utils/next_data.dart`. Ahí están el título, la fecha, la
duración y la descripción exactos de cada vídeo, sin tener que deducirlos del texto de las tarjetas.

### Catálogo

`sitemapListingPages_0.xml` enumera las páginas de colección (`/explorar/{nombre}_e{id}`). Con diez de ellas (menos de
2 MB) salen unos 500 programas con su título, género, descripción e imágenes. Los objetos son `SeriesItem`, y su dirección
está en el `cardLink` que los acompaña (`referenceId` = identificador `MS…`).

- El `id` de la colección cambia, así que se buscan por nombre. La lista está en `MediasetProgramsRemoteDataSource`.
- Los programas con `channelLabels` (AContra+, Kanal D Drama, Dizi, Infinity+) piden suscripción enteros y no se ofrecen.
- La sección de la dirección manda sobre el género: «Actualidad» aparece también en series, deportes y mtmad.
- Quedan fuera unos 40 programas que no están en ninguna colección (casi todos de mtmad y series verticales).

**No usar** `sitemapPrograms_*.xml`: son nueve archivos y 129 MB sin comprimir, solo con episodios. Tampoco leer la página
de cada programa para montar el catálogo: son unos 70 MB.

Imágenes: el servidor las escala y la firma `?r=` es opcional.
`…/api/images/mse/v5/esp/{MS…}/image_vertical/400/600`, `…/image_header_poster/640/336` y, para los vídeos,
`…/mp/v5/esp/{guid}/image_keyframe_poster/640/360`.

### Vídeos de un programa

`/{sección}/{programa}/` trae los `VideoItem` de la temporada que el sitio abre primero, hasta 24 por carrusel, y también
algunos de otros programas: se filtran por la dirección. En `SeriesItem.seasons` están las direcciones de las demás
temporadas. Algunas no tienen vídeos y otras repiten los de la anterior.

La temporada que abre primero puede tener solo clips y las demás los episodios (Planeta Calleja, 12 temporadas): entonces
la lista empieza por la primera que tenga alguno. Siete programas solo tienen clips (Supervivientes, Bailando con las
estrellas…) y salen vacíos, con un aviso. No se puede saber desde el catálogo.

Antes de dar una página se pregunta por los vídeos `MD…`, para que cada uno salga en su lista. Se espera como mucho
6 segundos: los que queden sin respuesta van a «Se ven aquí» y se comprueban al aparecer en pantalla.

## Reproducción

Todo en `MediasetEpisodesRemoteDataSource`:

1. `POST services-ott-prod-fe.mediaset.net/esp/idm/v3.0/anonymous/login`: pase de visitante, sin cuenta. Lleva un
   `client_id` inventado cada vez.
2. `POST …/playback/v3.0/check` con el identificador del vídeo. Responde `PL022` si pide suscripción, `PL304` si no existe,
   `401` si el pase ha caducado, y si no, dónde pedir el vídeo (`mediaSelector`).
3. `GET link-ott-prod.mediaset.net/smil` con esos parámetros y `formats=M3U`. El atributo `security` dice si está cifrado.
4. La lista HLS y su mejor variante se leen antes de darlas por buenas: con cualquier clave, el vídeo no se reproduce.

Las variantes llevan el sonido dentro, hasta 1080p. La dirección firmada dura unas 4 horas.

El reproductor abre solo la variante elegida (`VideoQuality.isSelfContained`). Con la lista maestra, mpv descarga antes el
primer trozo de cada calidad, y aquí pesan hasta 4 MB: tardaba unos 12 segundos en empezar.
