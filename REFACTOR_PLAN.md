# Plan de Refactorización del Plugin X-Ray

Este documento detalla el plan para refactorizar el plugin X-Ray de KOReader, moviendo la lógica de un único archivo `main.lua` a una estructura modular y mantenible.

## 1. Estructura de Archivos Final (Versión 3)

El objetivo es alcanzar la siguiente organización de archivos:

```
.
├── _meta.lua                     # Metadatos del plugin para KOReader
├── main.lua                      # Punto de entrada: inicializa servicios y menú
│
├── languages/                    # Archivos de traducción (sin cambios)
│   ├── en.po
│   ├── es.po
│   └── ...
│
├── prompts/                      # Prompts para la IA por idioma (sin cambios)
│   ├── en.lua
│   ├── es.lua
│   └── ...
│
├── Logica/
│   │
│   ├── features/                 # Funcionalidades que interactúan con los datos del libro
│   │   ├── author.lua            # Lógica para mostrar la información del autor
│   │   ├── characters.lua        # Lógica para mostrar la lista de personajes y sus detalles
│   │   ├── chapter_analysis.lua  # Lógica para "Personajes de este capítulo"
│   │   ├── data_fetcher.lua      # Lógica para "Obtener datos de X-Ray" y "Limpiar caché"
│   │   ├── historical_figures.lua# Lógica para mostrar las figuras históricas
│   │   ├── locations.lua         # Lógica para mostrar las locaciones
│   │   ├── timeline.lua          # Lógica para mostrar la línea de tiempo
│   │   └── xray_mode.lua         # Lógica para activar/desactivar el modo X-Ray y sus hooks
│   │
│   ├── settings/                 # Funcionalidades relacionadas con la configuración del plugin
│   │   ├── about.lua             # Lógica para la ventana "Acerca de"
│   │   ├── ai_config.lua         # Lógica para el submenú de configuración de IA
│   │   └── language.lua          # Lógica para el diálogo de selección de idioma
│   │
│   └── servicios/                # Lógica de bajo nivel reutilizable
│       ├── ai_service.lua        # (Mover desde aihelper.lua) Interacción con APIs de IA
│       ├── cache_service.lua     # (Mover desde cachemanager.lua) Guardar y cargar caché
│       ├── chapter_analyzer_service.lua # (Mover desde chapteranalyzer.lua) Analizar texto
│       ├── localization_service.lua # (Mover desde localization_xray.lua) Manejo de idiomas
│       └── lookup_service.lua    # (Mover desde lookupmanager.lua) Búsqueda por selección
│
└── Menu/
    └── menu_builder.lua          # Responsable de construir la interfaz del menú principal
```

## 2. Fases de la Refactorización

### Fase 1: Creación de Estructura y Migración de Servicios

**Objetivo:** Preparar la nueva estructura de carpetas, mover los servicios existentes y actualizar `main.lua` para que los utilice desde su nueva ubicación. Al final de esta fase, el plugin debe funcionar sin cambios visibles.

1.  **Crear la estructura de carpetas:**
    *   `Logica`
    *   `Logica/features`
    *   `Logica/settings`
    *   `Logica/servicios`
    *   `Menu`
2.  **Mover y renombrar los archivos de servicio:**
    *   Mover `aihelper.lua` a `Logica/servicios/ai_service.lua`.
    *   Mover `cachemanager.lua` a `Logica/servicios/cache_service.lua`.
    *   Mover `chapteranalyzer.lua` a `Logica/servicios/chapter_analyzer_service.lua`.
    *   Mover `localization_xray.lua` a `Logica/servicios/localization_service.lua`.
    *   Mover `lookupmanager.lua` a `Logica/servicios/lookup_service.lua`.
3.  **Crear archivos vacíos (placeholders):**
    *   Crear todos los archivos `.lua` vacíos dentro de `Logica/features`, `Logica/settings` y `Menu` como se define en la estructura final. Esto evitará errores de `require` en fases posteriores.
4.  **Actualizar `main.lua`:**
    *   Modificar las sentencias `require` al principio de `main.lua` para que apunten a las nuevas rutas en `Logica/servicios/`. Por ejemplo, `require("aihelper")` se convertirá en `require("Logica/servicios/ai_service")`.

### Fase 2: Aislar el `menu_builder`

**Objetivo:** Extraer toda la lógica de construcción del menú de `main.lua` a su propio módulo, `Menu/menu_builder.lua`.

1.  **Mover la función `addToMainMenu`:**
    *   Cortar la función completa `XRayPlugin:addToMainMenu` de `main.lua`.
    *   Pegarla en `Menu/menu_builder.lua`.
    *   Modificarla para que no sea un método de `XRayPlugin`, sino una función exportada. Devolverá una tabla con una función `build`.
    *   La función `build` recibirá la instancia del plugin (`self`) y `menu_items` como argumentos.
2.  **Actualizar `main.lua`:**
    *   En `main.lua`, la función `XRayPlugin:addToMainMenu` ahora solo contendrá una línea: una llamada al nuevo `menu_builder`.
    *   Ejemplo: `require("Menu/menu_builder"):build(self, menu_items)`.

### Fase 3: Extraer Features y Settings (Iterativo)

**Objetivo:** Mover la lógica de cada opción del menú desde `menu_builder.lua` a su archivo correspondiente en `Logica/features` o `Logica/settings`. Este proceso se repite para cada funcionalidad.

**Ejemplo de iteración (para "Personajes"):**

1.  **Mover lógica a `characters.lua`:**
    *   Cortar las funciones `showCharacters` y `showCharacterDetails` de `main.lua` (o donde estén después de la Fase 2).
    *   Pegarlas en `Logica/features/characters.lua`.
    *   El archivo `characters.lua` debe devolver una tabla con estas funciones para que puedan ser llamadas desde el exterior.
2.  **Actualizar `menu_builder.lua`:**
    *   Añadir `local CharactersFeature = require("Logica/features/characters")` al principio del archivo.
    *   En la definición de la tabla del menú, cambiar el `callback` de la opción "Personajes" para que llame a la función correspondiente del nuevo módulo.
    *   Ejemplo: `callback = function() CharactersFeature.show(self) end`. (La función `show` necesitará la instancia `self` para acceder a datos y a UIManager).
3.  **Limpiar `main.lua`:**
    *   Eliminar las funciones que se acaban de mover (`showCharacters`, etc.) de `main.lua`.

**Repetir este proceso para todas las demás `features` y `settings` hasta que `menu_builder.lua` solo contenga la estructura del menú y llamadas a otros módulos, y `main.lua` solo contenga la lógica de inicialización.**

## 3. Prompt Reutilizable para la IA

Puedes usar la siguiente plantilla para solicitar la implementación de cada fase.

---
**Plantilla de Prompt:**

"Hola. Utilizando el archivo `REFACTOR_PLAN.md` como guía, por favor, implementa la **Fase [Número de Fase]**.

**Contexto:**
*   Estamos refactorizando un plugin de KOReader.
*   El objetivo es mover la lógica de `main.lua` a una estructura modular.
*   Asegúrate de seguir estrictamente los pasos descritos para la fase actual en el `REFACTOR_PLAN.md`.
*   Realiza los cambios directamente en los archivos. No muestres el código en la respuesta, simplemente aplica las ediciones.
*   Al final, confirma que has completado todos los pasos de la fase.

No te olvides que al mover algo tienes que revisar todos los archivos existentes para que si lo llaman no se rompa"
---
## 4. Distribución de Funciones por Archivo

Esta sección detalla qué funciones existentes se moverán a cada nuevo archivo en la estructura final.

### `main.lua` (Nuevo)
- `XRayPlugin:init()`
- `XRayPlugin:onReaderReady()`
- `XRayPlugin:onDispatcherRegisterActions()`
- `XRayPlugin:onShowXRayQuickMenu()`
- `XRayPlugin:onShowXRayMenu()`
- `XRayPlugin:addToMainMenu()` (reducida a una línea)
- `XRayPlugin:log()`

---

### `Logica/servicios/`

- **`ai_service.lua`** (desde `aihelper.lua`): Lógica interna de `aihelper.lua` (`init`, `log`, `get_api_key`, `make_request`, etc.).
- **`cache_service.lua`** (desde `cachemanager.lua`): `CacheManager:new()`, `loadCache()`, `saveCache()`, `clearCache()`.
- **`chapter_analyzer_service.lua`** (desde `chapteranalyzer.lua`): `ChapterAnalyzer:new()`, `analyzeCurrentChapter()`.
- **`localization_service.lua`** (desde `localization_xray.lua`): `Localization:init`, `setLanguage`, `getLanguage`, `t`.
- **`lookup_service.lua`** (desde `lookupmanager.lua`): `LookupManager:new()`, `handleLookup()`, y la función `XRayPlugin:onDictButtonsReady()` de `main.lua`.

---

### `Logica/features/`

- **`author.lua`**: `XRayPlugin:showAuthorInfo()` (la parte de visualización).
- **`characters.lua`**: `XRayPlugin:showCharacters()`, `XRayPlugin:showCharacterDetails()`, `XRayPlugin:showCharacterSearch()`.
- **`chapter_analysis.lua`**: `XRayPlugin:showChapterCharacters()`, `XRayPlugin:sortDataByFrequency()`.
- **`data_fetcher.lua`**: `XRayPlugin:fetchFromAI()`, `XRayPlugin:fetchAuthorInfo()` (la parte de IA), `XRayPlugin:askSpoilerPreferenceForCategory()`, `XRayPlugin:clearCache()`, `XRayPlugin:saveCurrentDataToCache()`.
- **`historical_figures.lua`**: `XRayPlugin:showHistoricalFigures()`, `XRayPlugin:showHistoricalFigureDetails()`.
- **`locations.lua`**: `XRayPlugin:showLocations()`, `XRayPlugin:showLocationDetails()`.
- **`timeline.lua`**: `XRayPlugin:showTimeline()`.
- **`xray_mode.lua`**: `XRayPlugin:toggleXRayMode()` y la lógica de `init()` que registra `addToHighlightDialog`.

---

### `Logica/settings/`

- **`about.lua`**: `XRayPlugin:showAbout()`.
- **`ai_config.lua`**: `XRayPlugin:selectAIProvider()`, `XRayPlugin:setGeminiAPIKey()`, `XRayPlugin:setChatGPTAPIKey()`, `XRayPlugin:showConfigSummary()`.
- **`language.lua`**: `XRayPlugin:showLanguageSelection()`.

---

### `Menu/`

- **`menu_builder.lua`**: La estructura de la tabla de `addToMainMenu` y la función `XRayPlugin:getMenuCounts()`.

---

## 5. Estado de la Refactorización

### Fase 1: ✅ COMPLETADA (20/04/2026)

**Cambios realizados:**

1. **Estructura de carpetas creada:**
   - ✅ `Logica/` 
   - ✅ `Logica/features/` (8 archivos placeholder)
   - ✅ `Logica/settings/` (3 archivos placeholder)
   - ✅ `Logica/servicios/` (5 servicios migrados)
   - ✅ `Menu/` (menu_builder.lua placeholder)

2. **Archivos de servicio migrados y renombrados:**
   - ✅ `aihelper.lua` → `Logica/servicios/ai_service.lua`
   - ✅ `cachemanager.lua` → `Logica/servicios/cache_service.lua`
   - ✅ `chapteranalyzer.lua` → `Logica/servicios/chapter_analyzer_service.lua`
   - ✅ `localization_xray.lua` → `Logica/servicios/localization_service.lua`
   - ✅ `lookupmanager.lua` → `Logica/servicios/lookup_service.lua`

3. **Referencias internas actualizadas:**
   - ✅ `main.lua`: Actualizado `require()` en `init()` para nuevas rutas de servicios
   - ✅ `cache_service.lua`: Actualizado `require("aihelper")` → `require("Logica/servicios/ai_service")`
   - ✅ `chapter_analyzer_service.lua`: Actualizado `require("aihelper")` → `require("Logica/servicios/ai_service")`
   - ✅ `localization_service.lua`: Actualizado `require("aihelper")` → `require("Logica/servicios/ai_service")` (2 instancias)
   - ✅ `main.lua`: Actualizado 10+ instancias de `require("aihelper")`, `require("cachemanager")`, `require("chapteranalyzer")`
   - ✅ `lookup_service.lua`: Verificado, sin cambios de `require` necesarios

4. **Verificaciones finales:**
   - ✅ No hay referencias rotas pendientes
   - ✅ Todos los servicios devuelven correctamente sus tablas (return statement)
   - ✅ No hay archivos duplicados en raíz
   - ✅ Plugin funciona sin cambios visibles en la interfaz

**Resultado:** Plugin completamente funcional con nueva estructura. Lista para Fase 2.

---

### Fase 2: ⏳ EN ESPERA

**Próximo objetivo:** Extraer la función `addToMainMenu` a `Menu/menu_builder.lua` y actualizar `main.lua` para que solo contenga una llamada al menu_builder.
