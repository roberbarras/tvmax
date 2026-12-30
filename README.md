# TVMax (Cliente No Oficial de Atresplayer, RTVE y Mediaset)

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-000000?style=for-the-badge&logo=apple&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black)
![macOS](https://img.shields.io/badge/macOS-000000?style=for-the-badge&logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-0078D6?style=for-the-badge&logo=windows&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-green?style=for-the-badge)

Aplicación multiplataforma (**Android, iOS, Linux, macOS y Windows**) desarrollada como proyecto educativo para explorar las capacidades de Flutter en el desarrollo de aplicaciones móviles y de escritorio.

Este proyecto tiene como objetivo principal el aprendizaje de:
*   Arquitectura Limpia (Clean Architecture).
*   Consumo y gestión de APIs REST complejas.
*   Manejo avanzado de Streams y descargas en segundo plano.
*   Integración nativa (FFI) con reproductores de vídeo (MediaKit).

Diseñada para ser rápida, privada y funcional, ofreciendo una experiencia fluida sin coste adicional, utilizando tu propia cuenta o contenido gratuito.

---

## Roadmap

*   **Ecosistema Apple (iOS / macOS):**
    *   Actualmente se ofrecen binarios **sin firmar** (.app/.zip) generados automáticamente por GitHub Actions.
    *   Para instalarlos en dispositivos físicos, es necesario realizar el proceso de firma manual o utilizar herramientas como AltStore (iOS) o permitir la ejecución de apps sin firmar (macOS).

---

## Descargas (última versión)

Elige la versión adecuada para tu dispositivo:

| Plataforma | Archivo | Descripción | Enlace |
| :--- | :--- | :--- | :--- |
| **Android (Moderno)** | `tvmax-arm64-v8a-release.apk` | Para móviles actuales (últimos 5-6 años). Mayor rendimiento. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-arm64-v8a-release.apk) |
| **Android (Antiguo)** | `tvmax-armeabi-v7a-release.apk` | Para móviles antiguos o gama baja. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-armeabi-v7a-release.apk) |
| **Windows** | `tvmax-full-x64-setup.exe` | Instalador completo. Incluye dependencias necesarias. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-full-x64-setup.exe) |
| **Linux (Recomendado)**| `tvmax-full.AppImage` | Versión autónoma. Incluye ffmpeg y yt-dlp. Funciona en cualquier distribución. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-full.AppImage) |
| **Linux (Ligero)** | `tvmax-lite.AppImage` | Versión reducida (~18MB). Requiere tener ffmpeg instalado. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-lite.AppImage) |
| **macOS (Intel/M1)** | `tvmax-macos-unsigned.zip` | Binario (.app) sin firmar. | [Descargar](https://github.com/roberbarras/tvmax/releases/latest/download/tvmax-macos-unsigned.zip) |
| **iOS (Experimental)** | `tvmax-ios-unsigned.zip` | App sin firmar (.app). Requiere firma manual. Está en los artefactos de la última compilación (hace falta cuenta de GitHub). | [Descargar](https://github.com/roberbarras/tvmax/actions/workflows/build.yml) |

---

## Características Principales

*   **Rendimiento Optimizado**:
    *   **Modo Eco**: Detecta automáticamente equipos con recursos limitados y ajusta la carga gráfica.
    *   **Gestión de Memoria**: Carga de imágenes optimizada para reducir el consumo de RAM.
*   **Todo en un mismo sitio**:
    *   Atresplayer, RTVE y Mediaset mezclados en Programas, Noticias, Series y Documentales, con un buscador para todo el catálogo. Cada proveedor se puede activar o desactivar en Ajustes.
    *   Películas de RTVE en su propia pestaña: las que no llevan DRM se ven y se descargan aquí, y las demás se abren en RTVE Play.
    *   El contenido de RTVE y Mediaset no necesita cuenta. El que tiene DRM se muestra como protegido y nunca se reproduce.
    *   De Mediaset se ven y se descargan los episodios sin DRM. Los demás, que son la mayoría, se abren en la web o la app de Mediaset. Los clips no se muestran.
    *   Directos de Antena 3 y laSexta; La 1, La 2, Teledeporte, 24h y Clan (RTVE); y Telecinco, Cuatro, Energy, FDF, Divinity, Boing, Be Mad, Infinity Comedia, Infinity Top Series, Infinity En la calle, Infinity Viajes y mtmad 24h (Mediaset).
*   **Se adapta a la pantalla**: móvil (vertical y horizontal), tableta, televisión con mando y escritorio.
*   **Descargas Fiables**:
    *   **Reanudación**: si se corta la red o se cierra la app, la descarga continúa por donde iba, y ningún fragmento se salta.
    *   **Cola**: dos descargas a la vez, con progreso y velocidad. En Android siguen con la app en segundo plano.
    *   **Portabilidad**: Los vídeos se descargan en formato .mp4 estándar.
*   **Reproductor Híbrido**:
    *   Soporte para subtítulos y selección de calidad manual o automática.
    *   Velocidad de 0,5× a 2×, tanto en streaming como en los vídeos descargados.
    *   Ventana flotante (picture in picture) en móviles y tabletas Android, configurable en Ajustes.
    *   **Fallback Automático (Linux)**: Cambio automático a renderizado por software en caso de fallo de drivers gráficos.
*   **Diagnóstico**:
    *   Registro opcional de lo que hace la app, que se puede guardar en un fichero o compartir desde Ajustes. No contiene cookies ni enlaces privados.
*   **Gestión de Sesión**:
    *   Posibilidad de utilizar cuenta propia (Free o Premium) mediante inyección de cookie de sesión.

---

## Requisitos e Instalación

### Android
*   **Versión:** Android 7.0 o superior.
*   **Instalación:** Descarga e instala el archivo APK. Es posible que debas autorizar la instalación desde orígenes desconocidos.
*   **Actualizar desde la 1.3 o anterior:** hay que desinstalar antes la app, porque esas versiones no compartían firma. Se pierden los ajustes y los vídeos guardados dentro de la app. Las versiones posteriores se instalan encima sin perder nada.
*   **Firma (mantenimiento):** las versiones publicadas se firman con la clave guardada en los secretos del repositorio. Se crea una sola vez con `bash scripts/create_signing_key.sh`. Hay que conservar una copia de la clave y de su contraseña: sin ellas no se puede publicar una actualización que se instale encima.

### Windows
*   **Requisitos:** Windows 10/11 (64 bits).
*   **Instalación:** Ejecuta el instalador `setup.exe`. El asistente configurará todas las dependencias automáticamente.

### Linux
*   **Full (.AppImage)**:
    1.  Descarga el archivo.
    2.  Otorga permisos de ejecución: `chmod +x tvmax-full.AppImage`
    3.  Ejecuta el archivo.
*   **Lite (.AppImage)**:
    *   Requiere tener instalados `ffmpeg` y `python3` en el sistema (`sudo apt install ffmpeg python3` en Debian/Ubuntu).

### macOS
*   **Nota Importante:** Al no estar firmada con un certificado de desarrollador de Apple (requiere pago anual), el sistema bloqueará la ejecución por defecto ("Software malicioso no verificado").
*   **Instalación:**
    1.  Descomprime el archivo ZIP.
    2.  Arrastra la app a la carpeta Aplicaciones.
    3.  Al abrirla por primera vez, si muestra el error de seguridad, ve a **Preferencias del Sistema > Seguridad y Privacidad** y pulsa en "Abrir de todas formas".
    4.  Alternativamente, haz clic derecho sobre la app y selecciona **Abrir**, y confirma en el diálogo emergente.

### iOS
*   **Nota Importante:** Para instalar aplicaciones fuera de la App Store (.ipa/.app) es necesario firmarlas.
*   **Instalación (Sideloading):**
    *   **AltStore (Recomendado):** Utiliza AltServer en tu PC/Mac para instalar la app en tu iPhone/iPad (requiere renovar cada 7 días).
    *   **Certificado de Desarrollador:** Si dispones de uno, puedes firmar y desplegar la app usando Xcode o herramientas similares.

---

## Manual de Uso Rápido

### 1. Configuración Inicial
Para acceder a contenido restringido, es necesario configurar la Cookie de Sesión:
1.  Accede a la web oficial desde un navegador de escritorio.
2.  Inicia sesión con tus credenciales.
3.  Abre las Herramientas de Desarrollador (F12) y localiza la petición principal en la pestaña **Red**.
4.  Copia el valor del encabezado `Cookie`.
5.  En TVMax, ve a **Ajustes > Cuenta de Atresplayer**, pega el valor y guárdalo.

### 2. Reproducción
*   **Calidad:** Icono HQ para selección manual (1080p, 720p, etc).
*   **Subtítulos:** Icono CC para activar/desactivar.
*   **Velocidad:** Botón «1×», junto a la calidad, de 0,5× a 2×.

### 3. Descargas
*   Utiliza el botón de descarga en la ficha del episodio.
*   La descarga sigue en segundo plano y se reintenta sola si falla la red.

### 4. Si algo falla
*   En **Ajustes > Diagnóstico**, comparte el registro o guárdalo en un fichero para adjuntarlo al informar del problema.

Para más detalles, consulta la **[Guía de Usuario (USER_GUIDE.md)](USER_GUIDE.md)**.

---

> **Aviso:** Este es un proyecto estrictamente educativo sin ánimo de lucro. La aplicación no aloja contenido ni elude sistemas de protección DRM. El usuario es responsable de utilizar sus propias credenciales de acceso legítimas.

---
Creado con Flutter.
