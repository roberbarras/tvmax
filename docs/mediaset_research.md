# Investigación Mediaset — ContentSource para app Flutter de TV

> **Histórico.** Es la investigación con la que se añadieron los directos en la 1.4. Lo que hace hoy la app está en
> `lib/features/live/data/live_service.dart`, y cambia en tres puntos respecto a lo que se dice aquí:
> - `caronte` y `gbx` se piden directamente por el nombre del canal, sin leer antes su configuración.
> - Se prefiere **akamai**, no fastly: mpv pide las listas con cabecera `Range` y fastly las responde sin el token de los trozos.
> - `mediasetHeaders` sí lleva `user-agent`: la dirección firmada solo abre con el mismo que la pidió.

Preservado al reiniciar la sesión (investigación COMPLETA, solo falta implementar).

## INVESTIGACIÓN VERIFICADA (NO REPETIR)

### RTVE — feeds claros directos (sin tokens, unificados)

- URL patrón: `https://rtvelivestream.rtve.es/rtvesec/{slug}/{slug}_main.m3u8`
- Slugs por idAsset: la1=1688877, la2=1688885, tdp=1712295, 24h=1694255, clan=5466990
- La 1 y Teledeporte: añadir como canales (antes solo había 24h, Clan, La 2).
- ztnr para la1/tdp devuelve feeds DRM (`_dvr_drm` con SESSION-KEY) → por eso se usa rtvesec directo.
- Tdp verificado: 3 variantes muxed, master SIN SESSION-KEY.
- Feeds regionales (la-1-cat) = DRM → NO tocar.
- `HlsUtils.isEncrypted` detecta SESSION-KEY → DrmProtectedException.
- yt-dlp inservible para estos lives.

### Mediaset — cadena completa verificada (8 canales)

Canales: telecinco, cuatro, energy, fdf, divinity, boing, bemad, mtmad-24h.

#### Cadena real (corregida en esta sesión)

1. **Config por canal** (mab.mediaset.es) → JSON con `info.title` ("Directo Telecinco"), `services.caronte`, `services.gbx`, `services.program`.
   URLs config verificadas (todas bajo namespace cuatro):
   - telecinco:  `.../cuatro/videos/MDSVST20210525_0002/config/final.json?platform=multisite`
   - divinity:   `.../cuatro/videos/MDSVST20210525_0012/...`
   - fdf:        `.../cuatro/videos/MDSVST20210525_0014/...`
   - energy:     `.../cuatro/videos/MDSVST20210525_0013/...`
   - bemad:      `.../cuatro/videos/MDSVST20210525_0018/...`
   - boing:      `.../cuatro/videos/MDSVST20210525_0021/...`
   - mtmad-24h:  `.../cuatro/videos/MDSVST20210525_0016/...`
   - cuatro:     `.../cuatro/videos/MDSVST20210525_0003/...`  (Cuatro NO aparece en el multi-EPG; usar su propia config)

   Prefijo mab: `https://mab.mediaset.es/1.0.0/get?oid=bitban_api&eid=%2Fapi%2Fcms%2F...`
2. **EPG real** = services.program (`oid=mmc_live&eid=/eventv/{channel}`) → JSON con `{name: "El Tiempo Justo", ...}`. Es el "EPG (title best-effort)" del spec: nombre del programa en emisión. Fallback: info.title del config.
3. **services.caronte** → caronte JSON con `dls[]` (lid, cdn, quality, adtype, location, drm) + bbx + cerbero URL.
4. **services.gbx** → JSON con valor gbx.
5. **POST cerbero** (caronte.cerbero o `'https://cerbero.mediaset.es'`) con `{bbx, gbx}` + headers Mediaset → `tokens[lid].cdn`.
6. **Selección dls por scoring**: cdn=fastly +8, quality=hd +4, adtype=linear +2, location=peninsula +1, drm==true −8. Ordenar por score desc (estable), iterar y elegir el primero con token presente. mtmad-24h cae a lid 5 fastly/sd.
   IMPORTANTE TTL: akamai lids (1,2,5,7) = 180s; fastly lids (3,4,6) = 14400s (4 horas). Por eso se prioriza fastly — akamai caduca en 3 min.
7. **Master URL** = stream + '?' + token → `HlsUtils.variants` → mejor variante (mayor bandwidth, muxed; audio-only queda última) → check encriptación en master y variante → DrmProtectedException si cifrado.
8. Devolver `LiveStream(url: variant, programTitle: epgName ?? info.title)`.

Headers Mediaset: Origin: `https://www.mediaset.es`, Referer: `https://www.mediaset.es/` (funciona en livek y fastk). Sin DRM. Cerbero con origen malo → HTTP 403 `{"code":4031}` → ServerException(403) (mapea a "¿fuera de España?"). Geobloqueo 403 códigos 4036/4038/40313 fuera de ES (documentar en comentario).

`csai.m3u8` = client-side ads → NO usar; usar `ctv.m3u8` (lineal).
Canal Five no está en el multichannel listado.

#### PENDIENTES RESUELTOS EN LA IMPLEMENTACIÓN

- **UA**: mab.mediaset.es acepta el User-Agent por defecto de Dart (curl con `Dart/3.10 (dart:io)` → 200).
  mediasetHeaders = solo {origin, referer}, sin user-agent.
- **Colores de marca**: aplicados los de "DECISIONES DE DISEÑO" (decorativos, ajustables).
- Nombres de display verificados contra info.title de cada config: Telecinco, Cuatro, Energy,
  FDF ("Factoría de ficción"), Divinity, Boing, Be Mad ("Bemad") y mtmad 24h ("Directo mtmad 24h").
- Cerbero en vivo: `tokens` viene como `{"1": {"cdn": "hdnts=..."}, ...}` (claves = lid como string).
  TTL confirmados: akamai ~180s, fastly ~14400s. El master `ctv.m3u8?token` SÍ es master playlist,
  pero sus variantes relativas ya vienen firmadas (`hdntl=`) y muxed → `HlsUtils.variants` +
  resolve contra la URL final funciona sin arrastrar el token de cerbero (verificado en telecinco).

## DECISIONES DE DISEÑO

- LiveChannel.id de Mediaset = slug ('telecinco', 'cuatro', ...). RTVE sigue con idAsset.
- LiveService tendrá: `_rtveSlugs` (idAsset→slug) y `_mediasetConfigs` (slug→config URL completa).
- `_getRtveStream` refactorizado a rtvesec directo con slug.
- `_getMediasetStream`: config → (EPG services.program best-effort + info.title fallback) → caronte+gbx → cerbero → scoring dls → master → variante → LiveStream.
- Tokens Mediaset ~4h + resolución fresca por apertura → NO hace falta StreamExpiredException para live. Documentar en comentario.
- Repositorios (programs/episodes): si `remoteDataSources[source] == null` → devolver vacío/404 en vez de crash. Mediaset no tiene data source de catálogo (solo live).
- Colores propuestos (ajustables, son decorativos):
  - ContentSource.mediaset → 0xFF00A651 (verde Telecinco/corporativo)
  - La 1 '1688877': 0xFFB71C1C | La 2 '1688885': 0xFF00695C (ya existe) | Teledeporte '1712295': 0xFF43A047
  - telecinco: 0xFF00A651 | cuatro: 0xFF0288D1 | energy: 0xFFAB47BC | fdf: 0xFFEF6C00
  - divinity: 0xFF5E35B1 | boing: 0xFFFFB300 | bemad: 0xFFD81B60 | mtmad-24h: 0xFF00838F
- Orden canales RTVE: la1, la2, tdp, 24h, clan.

## NO HACER

- Re-verificar endpoints con curl (salvo el UA pendiente); StreamExpiredException para live; csai.m3u8; yt-dlp; feeds regionales RTVE; tocar video_player_screen.dart.