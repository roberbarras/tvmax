# TVMax - Manual de Usuario Avanzado

Este manual detalla todas las funcionalidades, configuración y solución de problemas para **TVMax**.

---

## 1. Introducción

TVMax es un cliente no oficial de código abierto para Atresplayer, RTVE y Mediaset. Su objetivo es ofrecer una experiencia rápida, sin publicidad y privada, permitiendo descargar contenido para verlo offline en cualquier lugar.

---

## 2. Instalación

### Android (Móviles y Tablets)
*   **Requisitos:** Android 7.0 o superior.
*   **Arquitecturas:**
    *   **ARM64 (v8a):** Recomendado para dispositivos modernos (últimos 5-6 años). Mayor rendimiento.
    *   **ARMv7:** Para dispositivos más antiguos o de gama de entrada.
*   **Pasos:**
    1.  Descarga el archivo APK correspondiente.
    2.  Abre el archivo y selecciona "Instalar".
    3.  Si el sistema lo solicita, autoriza la instalación desde "Orígenes Desconocidos" en los ajustes de seguridad.
*   **Actualizar:** instala el APK nuevo encima; se conservan los ajustes y las descargas.
    *   **Desde la 1.3 o anterior** Android no lo permite, porque esas versiones no compartían firma. Hay que desinstalar la app una última vez. Se pierden los ajustes, incluida la cookie, y los vídeos guardados «Dentro de la app». Los guardados en Películas o Descargas siguen en el dispositivo.

### Linux (Todas las Distribuciones)
*   Formato **AppImage** (Portable).
*   **Variantes:**
    1.  **Full (Recomendado):** Incluye todas las dependencias (ffmpeg, yt-dlp). Tamaño aproximado: 100MB.
    2.  **Lite:** Tamaño reducido (~18MB). Requiere tener instalados `ffmpeg` y `python3` en el sistema.
*   **Ejecución:**
    1.  Haz clic derecho en el archivo descargado.
    2.  Propiedades > Permisos.
    3.  Marca la casilla "Permitir ejecutar como un programa" (o similar).
    4.  Doble clic para iniciar.

### Windows (10/11)
*   Usa el instalador **setup.exe**.
*   El instalador configura automáticamente las rutas y dependencias necesarias en el sistema. No se requiere configuración manual adicional.

### macOS
*   **Aviso de Seguridad:** Al tratarse de una aplicación no firmada (sin certificado Apple Developer), macOS bloqueará la ejecución inicial.
*   **Pasos para abrir:**
    1.  Descomprime el archivo descargado y mueve la app a la carpeta **Aplicaciones**.
    2.  Intenta abrirla. Si aparece un mensaje de error indicando que no se puede verificar el desarrollador, ciérralo.
    3.  Ve a **Preferencias del Sistema > Seguridad y Privacidad**.
    4.  En la pestaña General, verás un aviso sobre TVMax. Pulsa **Abrir de todas formas**.
    5.  Alternativamente, haz clic derecho sobre la app y selecciona **Abrir**, confirmando la acción en el cuadro de diálogo.

### iOS (iPhone / iPad)
*   **Sideloading:** La instalación requiere métodos alternativos a la App Store.
*   **Método AltStore (Recomendado):**
    1.  Instala AltServer en tu ordenador (Windows/macOS).
    2.  Conecta tu dispositivo iOS por cable.
    3.  Instala AltStore en el dispositivo usando AltServer.
    4.  Descarga el archivo `.ipa` de TVMax (o el ZIP y renómbralo si es necesario) en tu dispositivo.
    5.  Abre AltStore y selecciona el archivo para instalarlo (requiere renovar cada 7 días).

---

## 3. Configuración Vital (Cookies)

Para acceder a capítulos completos, contenido Premium o evitar restricciones geográficas, se recomienda utilizar tu propia cuenta.

1.  **Obtener Cookie:**
    *   Accede a la web oficial de atresplayer.com desde un navegador de escritorio (Chrome/Firefox).
    *   Inicia sesión con tu cuenta.
    *   Abre las Herramientas de Desarrollador (Tecla F12).
    *   Ve a la pestaña **Red (Network)** y recarga la página.
    *   Selecciona la primera petición (normalmente `www.atresplayer.com`).
    *   En la sección "Encabezados de Solicitud" (Request Headers), localiza el campo `Cookie`.
    *   Copia el valor completo de esa línea.

2.  **Configurar en la App:**
    *   Abre TVMax y ve a **Ajustes** (icono de engranaje).
    *   En **Cuenta de Atresplayer**, abre **Cookie de sesión** y pega el valor copiado.
    *   Pulsa **Guardar**.

**Nota:** Si tu cuenta es Premium, la aplicación reconocerá el estado y habilitará las funciones exclusivas automáticamente.

---

## 4. Uso de la Aplicación

### Navegación
*   **Barra de navegación:** Programas, Directo, Noticias, Series, Documentales, Películas, Favoritos, Descargas y Ajustes. Está abajo en los móviles y a la izquierda en pantallas anchas. Mantén pulsada una sección para moverla.
*   **Proveedores:** Los programas de Atresplayer, RTVE y Mediaset aparecen mezclados, con una etiqueta que indica de dónde es cada uno. En **Ajustes > Proveedores** puedes ocultar el que no uses.
*   **Buscador:** Busca en todas las secciones; primero salen los resultados de la que tienes abierta.
*   **RTVE y Mediaset:** No necesitan cuenta ni cookie. Los episodios que RTVE marca como protegidos (DRM) no se pueden ver ni descargar.
*   **Programas de Mediaset:** al abrir uno puedes encontrar dos listas:
    *   **Se ven aquí:** los episodios sin DRM, como las entrevistas de Noticias Cuatro. Se ven y se descargan como los de los demás proveedores. Son pocos.
    *   **En Mediaset:** los episodios con DRM, que son la mayoría. TVMax no los reproduce: al elegir uno, marcado como «Web», se abre en la web o la app de Mediaset. Los marcados como premium piden una suscripción a Mediaset Infinity.
    *   Si todos son de la segunda clase, verás una sola lista con un aviso.
    *   Los clips y los avances no aparecen. Algún programa, como Supervivientes, solo tiene clips y sale vacío. Tampoco aparecen los programas que exigen suscripción de principio a fin.
*   **Directo:** Antena 3 y laSexta; La 1, La 2, Teledeporte, 24h y Clan (RTVE); y Telecinco, Cuatro, Energy, FDF, Divinity, Boing, Be Mad, Infinity Comedia, Infinity Top Series, Infinity En la calle, Infinity Viajes y mtmad 24h (Mediaset). Los directos con DRM no se ofrecen.
    *   Los cuatro canales Infinity emiten series y programas completos las 24 horas, como Aída, Hospital Central, Callejeros o Volando voy.
    *   Cada canal muestra una imagen de lo que está emitiendo. En los de Atresplayer y Mediaset verás también el nombre del programa, a qué hora termina y cuánto lleva emitido.
    *   Se actualiza sola mientras tienes la pantalla abierta. Para hacerlo al momento, desliza hacia abajo o pulsa el botón de actualizar.
*   **Películas:** unas 600 de RTVE, con las últimas publicadas primero y su propio buscador. No hace falta cuenta en TVMax.
    *   **Se ven aquí:** las que RTVE ofrece sin DRM. Son unas 30, muchas del canal ARTE, y se pueden descargar. Las de ARTE que no están en español salen con subtítulos; puedes quitarlos en el reproductor. Las descargas no los llevan.
    *   **En RTVE:** las demás. TVMax no las reproduce: al elegir una se abre en la web o la app de RTVE Play.
    *   Cuando una está también en catalán aparece dos veces, y esa versión lo indica en el título.
    *   Si desactivas RTVE en Ajustes, la sección queda vacía.
*   **Favoritos:** Utiliza el icono del corazón en la ficha de cualquier contenido para añadirlo a tu lista de seguimiento.

### Reproductor
*   **Calidad de Vídeo:**
    *   Pulsa el botón **HQ** para seleccionar la resolución (1080p, 720p, etc).
    *   En conexiones inestables, se recomienda reducir la calidad manualmente.
*   **Subtítulos:**
    *   Pulsa el botón **CC** para activar o desactivar los subtítulos.
    *   Esta preferencia se puede configurar por defecto en los Ajustes.
*   **Velocidad:**
    *   Pulsa el botón **1×**, junto a la calidad y los subtítulos, para ver el vídeo entre 0,5× y 2×. Funciona en los descargados y en streaming, pero no en los directos.
    *   Cada vídeo empieza a velocidad normal.
*   **Ventana flotante (picture in picture), en móviles y tabletas Android 8 o superior:**
    *   Si sales de la app mientras ves un vídeo, sigue en una ventana pequeña con botones para pausar y para retroceder o avanzar 10 segundos. También puedes abrirla con su botón en el reproductor.
    *   En **Ajustes > General > Ventana flotante** eliges si se abre sola, solo con el botón o nunca.
*   **Mando de Android TV:** OK pausa, ◀ ▶ retroceden y avanzan, ▲ abre los subtítulos y ▼ la calidad y la velocidad.
*   **Gestos:** Doble toque en los laterales de la pantalla para avanzar o retroceder 10 segundos.

### Descargas
1.  Selecciona un episodio, pulsa **Descargar** y elige la calidad.
2.  En **Descargas** verás el progreso y la velocidad. Se descargan dos episodios a la vez y el resto espera en la cola.
3.  Si la conexión se corta, la app lo vuelve a intentar sola y continúa por donde iba. Si cierras la app a mitad, la descarga queda como interrumpida: tócala para continuar.
4.  En Android la descarga sigue aunque cambies de aplicación; una notificación muestra el progreso.

La carpeta se elige en **Ajustes > Descargas**. En Android, «Películas» y «Descargas» permiten ver los vídeos desde otras aplicaciones.

---

## 5. Optimización de Rendimiento

La aplicación incluye un "Modo Eco" automático para equipos con recursos limitados.
*   **Funcionamiento:** Si se detecta un procesador con menos de 4 núcleos o memoria limitada, la aplicación reduce el paralelismo en la carga de imágenes y disminuye la resolución de las miniaturas en memoria para evitar bloqueos y reducir el consumo de RAM.

---

## 6. Solución de Problemas Frecuentes

### Linux: Pantalla Azul / Vídeo no visible
*   **Causa:** Incompatibilidad de los drivers gráficos con la aceleración por hardware de mpv.
*   **Solución:** La aplicación detectará el fallo tras unos segundos y cambiará automáticamente al modo de renderizado por software. No es necesaria intervención del usuario.

### Error "Video no disponible" o Bloqueo Geográfico
*   **Causa:** La cookie de sesión ha caducado o la cuenta no tiene permisos para ese contenido específico.
*   **Solución:** Repite el proceso de obtención de la cookie en el navegador y actualízala en los Ajustes de la aplicación.
*   Los directos de Mediaset están restringidos a España: fuera de ella el canal avisa de que no está disponible (¿fuera de España?).

### Una descarga falla o algo no funciona
1.  Comprueba que **Ajustes > Diagnóstico > Guardar registros** está activado (lo está de serie) y repite lo que falla.
2.  Pulsa **Compartir registro** para enviarlo por WhatsApp, Telegram o correo, o **Guardar en un fichero**. En Linux solo se puede guardar o copiar.
3.  El registro incluye la versión, el sistema, la lista de descargas y lo que ha hecho la app. No incluye la cookie, los enlaces firmados ni tu nombre de usuario en las rutas. Puedes revisarlo antes en **Ver registro**.

### Lentitud al hacer scroll
*   En versiones anteriores esto podía deberse a la carga excesiva de imágenes de alta resolución. La versión actual gestiona la caché de memoria de forma más estricta para mitigar este problema en listas largas.

---

## 7. Notas Legales

Este software es un proyecto educativo diseñado para demostrar conceptos de arquitectura de software.
*   La aplicación no aloja ningún tipo de contenido audiovisual.
*   No se eluden medidas de protección DRM; la reproducción depende legítimamente de las credenciales del usuario.
*   El uso de esta herramienta es responsabilidad exclusiva del usuario final.

---
Manual actualizado: Diciembre 2026.
