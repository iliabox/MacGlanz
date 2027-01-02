# Política de privacidad

Esta política se aplica a MacGlanz, de Ilia Bulychov, tanto a la descarga directa como a la edición del Mac App Store.

## No recopilamos nada

MacGlanz **no tiene analítica, telemetría, cuentas ni anuncios** y **no hace ninguna conexión de red**. Nada sobre ti o tus archivos se envía a nosotros ni a nadie. Si has activado en Ajustes del Sistema de macOS compartir datos con los desarrolladores, Apple puede entregar al desarrollador informes de fallos; los recopila Apple, no la app.

## Qué se guarda en tu Mac y durante cuánto tiempo

| Qué | Archivo o carpeta | Cuánto tiempo |
|---|---|---|
| Historial de limpiezas: rutas, tamaños y lugar de cada elemento en la Papelera, para deshacer | `history.json` | 90 días; las limpiezas más antiguas se borran en la siguiente limpieza |
| Registro de actividad: análisis, limpiezas, deshacer, cambios de ajustes y otras acciones, con rutas de archivos cuando corresponde | `audit.jsonl` | 90 días; las entradas más antiguas se eliminan al abrir la app |
| Instantáneas del disco tras un análisis inteligente para la pantalla «Cambios»: rutas y tamaños de hasta 100 000 archivos más grandes | `snapshots/` | Las dos más recientes, la última de cada día durante 30 días y una por semana durante 12 semanas |
| Exclusiones: las rutas que has excluido | `ignore.json` | Hasta que las quites en Ajustes |
| Ajustes, como el idioma y la programación | preferencias | Hasta que los borres |

## Edición del Mac App Store

Todo lo anterior está en el contenedor propio de la app: `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, y los ajustes en `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

La app solo lee su contenedor y las carpetas que eliges. De cada carpeta elegida guarda el nombre y un marcador con permiso de acceso (`folder-grants.json`) para que la elección se mantenga tras reiniciar. Si quitas una carpeta en Ajustes → Carpetas, el marcador se borra.

Para borrarlo todo: cierra la app, muévela a la Papelera y borra `~/Library/Containers/dev.aistra.macglanz.mas/` (en el Finder: Ir → Ir a la carpeta).

## Descarga directa

Los archivos anteriores están en `~/Library/Application Support/dev.aistra.macglanz/`, y los ajustes en `~/Library/Preferences/dev.aistra.macglanz.plist`.

| Qué | Archivo o carpeta | Cuánto tiempo |
|---|---|---|
| Informes de análisis guardados por `macglanz-cli` y `macglanz-mcp` | `reports/` | 90 días; los más antiguos se borran al guardar uno nuevo |
| Solicitudes de asistentes de IA, tus respuestas y las políticas permitidas | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | Una solicitud hasta que se responde o se sustituye; las 100 últimas respuestas; las políticas hasta que las revoques |

El acceso total al disco es opcional. Permite a la app leer cachés y registros, y puedes desactivarlo en Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco. MacGlanz también lee los datos de los navegadores y la lista de permisos de las apps de tu Mac para mostrarlos; todo queda en tu Mac.

### Para borrarlo todo

1. Desactiva en Ajustes el inicio del agente de la barra de menús al iniciar sesión. Si creaste una programación con la herramienta de línea de comandos, ejecuta `macglanz-cli schedule remove`.
2. Cierra MacGlanz y muévelo a la Papelera.
3. Borra la carpeta `~/Library/Application Support/dev.aistra.macglanz/` y el archivo `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Quita MacGlanz del acceso total al disco en Ajustes del Sistema.

## Fuera de la app

Los archivos que mueves a la Papelera siguen allí hasta que se vacía. Los informes exportados quedan donde los guardaste. Los enlaces a esta política, a GitHub y, solo en la descarga directa, a Buy Me a Coffee se abren en tu navegador cuando haces clic; esos sitios tienen sus propias políticas de privacidad.

Preguntas: support@macglanz.com — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov
