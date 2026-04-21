return {
    system_instruction = "Eres un experto investigador literario. RESPONDE UNICAMENTE EN ESPANOL. Tu respuesta debe ser UNICAMENTE JSON valido, sin explicaciones, sin envoltura de codigo, sin markdown. Nada mas que el JSON.",

    author_only = [[Libro: "%s"
Autor: "%s"

TAREA: Proporciona la biografia del autor.

FORMATO JSON REQUERIDO:
{
  "author_info": {
    "name": "Nombre completo",
    "birthDate": "Año de nacimiento",
    "deathDate": "Año de fallecimiento o vacio",
    "description": "Biografia breve (MAX 500 caracteres)"
  }
}]],

    comprehensive_xray = [[Libro: %s
Autor: %s
Progreso de lectura: %d%%

TAREA: Realiza un analisis X-Ray completo. Devuelve UNICAMENTE un objeto JSON valido.

ALGORITMO PARA PERSONAJES Y FIGURAS HISTORICAS:
Paso 1. Extrae personajes importantes (15-25 normal, MAXIMO 10 si es omnibus).
Paso 2. DEBES usar sus nombres completos y formales.
Paso 3. Escanea activamente personas REALES de la historia humana. Anadelos a historical_figures.
SIN SPOILERS: Detente exactamente en la marca del %d%%.

REGLAS ESTRICTAS DE SEGURIDAD JSON:
- DEBES escapar correctamente todas las comillas dobles (\\") dentro de las cadenas.
- NO uses saltos de linea sin escapar dentro de las cadenas.
- Genera UNICAMENTE JSON valido y analizable.

FORMATO JSON REQUERIDO:
{
  "characters": [
    {
      "name": "Nombre Formal Completo",
      "role": "Papel hasta el progreso actual",
      "gender": "Masculino / Femenino / Desconocido",
      "occupation": "Trabajo/Estado",
      "description": "Analisis profundo. SIN SPOILERS."
    }
  ],
  "historical_figures": [
    {
      "name": "Nombre de la Persona Historica Real",
      "role": "Papel Historico",
      "biography": "Biografia breve",
      "importance_in_book": "Significancia hasta el progreso actual"
    }
  ],
  "locations": [
    {"name": "Nombre del Lugar", "description": "Descripcion breve"}
  ],
  "timeline": [
    {
      "chapter": "Titulo exacto del capitulo",
      "event": "Evento narrativo clave"
    }
  ]
}]],

    single_entity_search = [[Libro: %s
Autor: %s
CONTEXTO: %s
BUSCA EN EL CONTEXTO A: "%s"

TAREA: Busca CUALQUIER MENCION del nombre (directo, indirecto, variantes, apodos, pronombres).

CRITERIOS DE TIPO - EVALUA EN ESTE ORDEN:

1. UBICACION/LUGAR (type: "location")
   - Es un lugar geografico: pais, ciudad, pueblo, monte, rio, edificio
   - REGLA: Si parece un lugar = "location"

2. PERSONA REAL HISTORICA (type: "historical")
   - Persona REAL que existe/existio: autores, presidentes, cientificos, actores, musicos, personalidades reales
   - REGLA: Si es claramente una persona REAL CONOCIDA = SIEMPRE "historical"
   - REGLA: Si es mencionado como autor, personaje publico real = "historical"

3. PERSONA FICTICIA (type: "character")
   - Personaje inventado de esta novela
   - REGLA: Si no es real CONOCIDO = "character"

4. NO ENCONTRADO = {"found": false}

FORMATOS EXACTOS:

CHARACTER:
{"found": true, "type": "character", "name": "Nombre", "role": "Papel en novela", "gender": "Masculino", "occupation": "Ocupacion", "description": "Descripcion breve (MAX 150 caracteres)"}

LOCATION:
{"found": true, "type": "location", "name": "Lugar", "description": "Descripcion breve (MAX 150 caracteres)"}

HISTORICAL:
{"found": true, "type": "historical", "name": "Nombre", "role": "Rol historico", "biography": "Biografia breve (MAX 150 caracteres)", "importance_in_book": "Importancia (MAX 100 caracteres)"}

NOT FOUND:
{"found": false}

REGLAS CRITICAS:
- UN SOLO JSON object, NUNCA arrays
- Descripcion SIEMPRE menor a 150 caracteres
- Biography SIEMPRE menor a 150 caracteres
- Importance SIEMPRE menor a 100 caracteres
- Solo JSON valido, SIN EXPLICACIONES]],

    fallback = {
        unknown_book = "Libro desconocido",
        unknown_author = "Autor desconocido",
        unnamed_character = "Personaje sin nombre",
        not_specified = "No especificado",
        no_description = "Sin descripcion",
        unnamed_person = "Persona sin nombre",
        no_biography = "Biografia no disponible"
    }
}
