# Mediaset a la carta — investigación de catálogo (Mediaset Infinity)

Investigación del 2026-12-28 para añadir programas, noticias, series y documentales
a la carta de Mediaset (antes solo aportaba canales en directo). Complementa
`mediaset_research.md` (la cadena de los directos), que se preserva tal cual.

## El sitio: Mediaset Infinity

`www.mediaset.es` ya no tiene catálogo (`/play` da 404 vía Akamai; el sitio completo
da 403 desde IP de datacenter). El VOD vive en **https://www.mediasetinfinity.es**,
un sitio Next.js con SSR (CloudFront) que **no expone API pública alcanzable**:

| Endpoint | Estado desde aquí | Notas |
|---|---|---|
| `www.mediasetinfinity.es/*` | ✅ 200 | SSR completo, JSON-LD incrustado |
| `img-prod-api2.mediasetplay.mediaset.it/api/images/...` | ✅ 200 | JPEG; tamaño y ruta configurables en la URL; el `?r=` es opcional |
| `mab.mediaset.es` (bitban_api, jero, mmc_live) | ✅ 200 | Solo configs de canales VOD/lives conocidos; sin listado de catálogo |
| `caronte.mediaset.es` | ✅ 200 | Delivery live; con GUID de episodio da `{"code":4001}` |
| `link-ott-prod.mediaset.net/finder/esp/{guid}` | ❌ 403 | WAF CloudFront bloquea IP de datacenter (con cualquier UA). Es el `<source src>` que usa el reproductor web → se usa tal cual, sin verificar |
| `ottesp.api-graph.mediaset.it` (GraphQL APQ) | ❌ 403 | Lo que usa el reproductor en el navegador; inalcanzable desde aquí |
| `api-ott-prod-fe.mediaset.net` (plataforma IT del plugin Kodi) | ⚠️ 500 | Responde en ~21-26 s; descartado |
| `www.mediaset.es`, `link-ott` sin más | ❌ 403/404 | Akamai/WAF |

DNS NXDOMAIN: `api2.mediasetplay.mediaset.it`, `play.mediasetplay.mediaset.it`.

**Conclusión:** el catálogo se lee del SSR de Infinity (sitemap + JSON-LD + tarjetas
de episodio). El 403 del finder es de IP, no de headers: en el móvil de usuario
(de IP residencial) funciona, igual que el propio sitio web.

## Descubrimiento: sitemaps

`https://www.mediasetinfinity.es/sitemap.xml` (índice) →

- `sitemapSeries_0.xml` (~20-300 KB): **las 569 páginas de programa/serie** (URLs de
  2 segmentos). Es el catálogo completo: `programas-tv` 317, `series-online` 99,
  `mtmad` 62, `miniseries` 23, `deportes` 20, `kanal-d-drama` 12,
  `series-vertical` 12, `a-contra-plus` 9, `dizi` 5, `canal-mtmad` 4,
  `informativos` 2, `musica` 2, `originales-mtmad` 2.
- `sitemapPrograms_0..8.xml` (~16 MB crudos cada uno, ~50 KB gzip): 81.277 URLs
  **solo de episodios/vídeos** (0 páginas de programa). Sirven de red de seguridad
  por si algún día aparece un programa fuera del sitemap de series.
- `sitemapNews_0.xml` (3.797 artículos `/noticias/...`), `sitemapListingPages_0.xml`
  (65 páginas `/explorar/...` curadas), `sitemapVanity_0.xml`,
  `sitemapChannelVideos_0.xml`: no aportan programas → se ignoran.

Las páginas `/explorar/*` traen tarjetas SSR con título (`alt`), póster, género y a
veces descripción, pero solo ~40 por página y sin paginación SSR → descartadas como
fuente principal (útiles como verificación cruzada).

## Metadatos por programa: JSON-LD `TVSeries`

Cada página `/seccion/slug/` incluye un `<script type="application/ld+json">` con
`@type: TVSeries`: `name` (con sufijo « | Mediaset Infinity» y a veces edición y
temporada: «Horizonte T7», «El programa de Ana Rosa 2026»), `description`, `genre`
(texto libre), `image` (póster horizontal firmado), `containsSeason`,
`numberOfSeasons`. Verificado en 11 páginas de secciones diversas.

Géneros observados: `Actualidad`, `Reportajes`, `Reality`, `Telenovela`,
`Dating Show`, `Deporte`, `Acción`, `Microdrama`. Mapeo (en
`ProgramCategory.fromMediasetGenre`; lo no mapeado cae al género de la sección):

- news: actualidad, informativos, noticias…
- documentaries: reportajes, documental, historia, naturaleza, viajes, ciencia…
- series: serie(s), telenovela, microdrama, ficción, acción, comedia, drama…
- programs: reality, dating show, deporte y el resto.

Sección → categoría por defecto: `series-online`, `miniseries`, `kanal-d-drama`,
`dizi`, `series-vertical`, `a-contra-plus` → series; `informativos` → news;
el resto → programs.

Imágenes: la API escala en el servidor y no exige firma — del id `MS…` del póster se
construye `image_header_poster/1200/630` (horizontal, tal cual lo da el JSON-LD) e
`image_vertical/400/600` (vertical). Verificado 200 JPEG en ambas.

## Episodios: tarjetas dentro de la página del programa

La página del programa lista sus vídeos como `<a href="…/player/">`:

- Programas diarios: `/programas-tv/{slug}/{año|edición}/episodios/programa-{n}-{guid}/player/`
  (más reciente primero) + clips en `…/top-videos/{título}-{guid}/player/`.
- Series: `/series-online/{slug}/temporada-{t}/episodios/episodio-{n}-{guid}/player/`
  (orden de temporada).
- Informativos: `/informativos/{slug}/{año}/mediodia/programa-{n}-{guid}/player/`
  (boletines) y `…/es-noticia/{título}-{guid}/player/` (segmentos), sin `/episodios/`.

Regla (como el filtro de episode completo de RTVE): si hay hrefs con `/episodios/`,
solo esos; si no, todos los vídeos de la página.

Cada tarjeta trae en SSR: descripción, imagen keyframe (`mp/v5/esp/{id}/image_keyframe_poster/240/136`),
y en los diarios fecha (`dd/mm/yyyy`), canal («Telecinco») y duración («132 MIN»).
Las series no llevan fecha ni duración. Hay una tarjeta-promo («Último episodio»)
con el mismo href que la tarjeta real → se deduplica por href quedándose la más rica
(la que trae imagen).

No hay título por episodio en las tarjetas: se usa la fecha; si no, «Episodio N»
(desde `episodio-{n}`); si no, el slug legible pretificado.

## Reproducción: `VideoObject` + finder

La página `/player/` de cada episodio trae JSON-LD `@type: ["VideoObject","Episode"]`
con `name`, `description`, `duration` ISO-8601 (`PT8287S`), `thumbnailUrl`,
`uploadDate`, `requiresSubscription` y **`contentUrl` =
`https://link-ott-prod.mediaset.net/finder/esp/{guid}`**, que es lo que el reproductor
web pone en `<source src>` (verificado en el bundle JS: `finder/${propiedad}/${guid}`).
`getStreamingUrl` devuelve ese `contentUrl` tras leer la página del episodio; si
`requiresSubscription` es true → `PremiumContentException`. El finder redirige al
HLS firmado (no verificable desde IP de datacenter; el sitio lo usa igual).

No se resuelven variantes ni se comprueba DRM aquí (a diferencia de RTVE/live): el
VOD de Infinity es gratuito con publicidad y los directos de Mediaset no llevan DRM.
Si algún día aparece DRM cifrado, tocaría resolver el finder como hace
`RtveEpisodesRemoteDataSource.pickPlayableUrl`.

## Costes y diseño del data source

- Descubrimiento: índice + sitemaps (~0,5 MB gzip) → lista ordenada de `seccion/slug`,
  en memoria, se repite solo con `refresh`.
- Cada página de catálogo = ventana de 200 slugs (2 lotes de 100, como las 5 páginas
  API de RTVE por sección): se descargan las páginas de programa (≈160-250 KB gzip
  cada una), se parsea el JSON-LD y se filtra por categoría. Las páginas pueden salir
  parciales o vacías con más detrás (contrato ya existente en `ProgramsPage`).
- Los programas parseados se memoizan en memoria (`_models`) y el repositorio los
  guarda en la base de datos: cada programa se paga una vez por sesión.
- Concurrencia limitada a 20 peticiones por lote; timeout 20 s por petición
  (como el resto de data sources). Headers: `AppConstants.mediasetHeaders`.

## NO HACER

- Reintentar `ottesp.api-graph.mediaset.it` ni `link-ott-prod` desde IP de
  datacenter (403 de WAF, no de headers).
- Usar `sitemapNews`/`sitemapListingPages` para el catálogo (artículos y páginas
  curadas, no programas).
- Pedir el GraphQL para listado: es lo que usa el navegador, pero no es alcanzable
  fuera de IP residencial y el SSR ya trae todo.