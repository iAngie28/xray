-- X-Ray Plugin for KOReader v2.0.0

local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local ConfirmBox = require("ui/widget/confirmbox")
local Menu = require("ui/widget/menu")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Trapper = require("ui/trapper")
local logger = require("logger")
local _ = require("gettext")
local Screen = require("device").screen

local XRayPlugin = WidgetContainer:extend{
    name = "xray",
    is_doc_only = true,
}

function XRayPlugin:init()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end

    local Localization = require("Logica/servicios/localization_service")
    self.loc = Localization
    self.loc:init(self.path)
    
    local AIHelper = require("Logica/servicios/ai_service")
    self.ai_helper = AIHelper
    self.ai_helper:init(self.path)
    self.ai_provider = self.ai_helper.default_provider or "gemini"

    -- Inicializamos el analizador de capítulos
    local ChapterAnalyzer = require("Logica/servicios/chapter_analyzer_service")
    self.chapter_analyzer = ChapterAnalyzer:new()

    -- Modular lookup logic for text selection
    local LookupManager = require("Logica/servicios/lookup_service")
    self.lookup_manager = LookupManager:new(self)
    
    self:log("XRayPlugin: Initialized with language: " .. self.loc:getLanguage())
    self:onDispatcherRegisterActions()
    
    if self.ui then
        self.ui:registerKeyEvents({
            ShowXRayMenu = {
                { "Alt", "X" },
                event = "ShowXRayMenu",
            },
        })

        if self.ui.highlight then
            self.ui.highlight:addToHighlightDialog("xray_lookup", function(_reader_highlight_instance)
                if not self.xray_mode_enabled then return end
                return {
                    text = "X-Ray",
                    callback = function()
                        self.lookup_manager:handleLookup(_reader_highlight_instance.selected_text.text)
                    end,
                }
            end)
        end
    end
    
    logger.info("XRayPlugin: Initialized with language:", self.loc:getLanguage())
end

-- Hook for Dictionary/Selection Popup (single word)
function XRayPlugin:onDictButtonsReady(dict_popup, dict_buttons)
    if not self.xray_mode_enabled then return end
    
    local xray_button = {
        text = "X-Ray",
        callback = function()
            self.lookup_manager:handleLookup(dict_popup.word)
        end,
    }

    -- KOReader expects rows of buttons. Wrap our button in a row.
    -- We insert it at index 2 (usually the second row) to ensure it's visible.
    if #dict_buttons >= 1 then
        table.insert(dict_buttons, 2, { xray_button })
    else
        table.insert(dict_buttons, { xray_button })
    end
end

function XRayPlugin:log(msg)
    if self.ai_helper and self.ai_helper.log then
        self.ai_helper:log(msg)
    end
end

function XRayPlugin:onReaderReady()
    self:autoLoadCache()
end

function XRayPlugin:onDispatcherRegisterActions()
    local Dispatcher = require("dispatcher")
    Dispatcher:registerAction("xray_quick_menu", {
        category = "none",
        event = "ShowXRayQuickMenu",
        title = self.loc:t("quick_menu_title") or "X-Ray Quick Menu",
        general = true,
        separator = true,
    })
    Dispatcher:registerAction("xray_characters", {
        category = "none",
        event = "ShowXRayCharacters",
        title = self.loc:t("menu_characters") or "Characters",
        general = true,
    })
end

function XRayPlugin:onShowXRayQuickMenu()
    self:showQuickXRayMenu()
    return true
end

function XRayPlugin:onShowXRayMenu()
    self:showQuickXRayMenu()
    return true
end

function XRayPlugin:autoLoadCache()
    if not self.cache_manager then
        local CacheManager = require("Logica/servicios/cache_service")
        self.cache_manager = CacheManager:new()
    end
    
    local book_path = self.ui.document.file
    logger.info("XRayPlugin: Auto-loading cache for:", book_path)
    self:log("XRayPlugin: Auto-loading cache for: " .. tostring(book_path))
    local cached_data = self.cache_manager:loadCache(book_path)
    
    if cached_data then
        self:log("XRayPlugin: Cache loaded successfully")
        self.book_data = cached_data
        self.characters = cached_data.characters or {}
        self.locations = cached_data.locations or {}
        self.timeline = cached_data.timeline or {}
        self.historical_figures = cached_data.historical_figures or {}
        if cached_data.author_info then
            self.author_info = cached_data.author_info
        else
            self.author_info = {
                name = cached_data.author,
                description = cached_data.author_bio,
                birthDate = cached_data.author_birth,
                deathDate = cached_data.author_death
            }
        end
        if #self.characters > 0 then self.xray_mode_enabled = true end
    else
        self:log("XRayPlugin: No cache found or failed to load")
    end
end

function XRayPlugin:getMenuCounts()
    return {
        characters = self.characters and #self.characters or 0,
        locations = self.locations and #self.locations or 0,
        timeline = self.timeline and #self.timeline or 0,
        historical_figures = self.historical_figures and #self.historical_figures or 0,
    }
end

local reader_menu_order = require("ui/elements/reader_menu_order")
if reader_menu_order and reader_menu_order.tools then
    local found = false
    for _, v in ipairs(reader_menu_order.tools) do
        if v == "xray" then found = true; break end
    end
    if not found then table.insert(reader_menu_order.tools, 1, "xray") end
end

function XRayPlugin:addToMainMenu(menu_items)
    local counts = self:getMenuCounts()
    
    menu_items.xray = {
        text = self.loc:t("menu_xray") or "X-Ray",
        sorting_hint = "tools",
        callback = function() self:showQuickXRayMenu() end,
        hold_callback = function() self:showFullXRayMenu() end,
        sub_item_table = {
            {
                text = self.loc:t("menu_characters") .. (counts.characters > 0 and " (" .. counts.characters .. ")" or ""),
                keep_menu_open = true,
                callback = function() self:showCharacters() end,
            },
            {
                text = (self.loc:t("menu_chapter_characters") or "Personajes del capítulo"),
                keep_menu_open = true,
                callback = function() self:showChapterCharacters() end,
            },
            {
                text = self.loc:t("menu_timeline") .. (counts.timeline > 0 and " (" .. counts.timeline .. " " .. self.loc:t("events") .. ")" or ""),
                keep_menu_open = true,
                callback = function() self:showTimeline() end,
            },
            {
                text = self.loc:t("menu_historical_figures") .. (counts.historical_figures > 0 and " (" .. counts.historical_figures .. ")" or ""),
                keep_menu_open = true,
                callback = function() self:showHistoricalFigures() end,
            },
            {
                text = self.loc:t("menu_locations") .. (counts.locations > 0 and " (" .. counts.locations .. ")" or ""),
                keep_menu_open = true,
                callback = function() self:showLocations() end,
            },
            {
                text = self.loc:t("menu_author_info"),
                keep_menu_open = true,
                callback = function() self:showAuthorInfo() end,
                separator = true,
            },
            {
                text = self.loc:t("menu_fetch_xray") or "Fetch X-Ray Data",
                keep_menu_open = true,
                callback = function() self:fetchFromAI() end,
            },
            {
                text = self.loc:t("menu_fetch_author") or "Fetch Author Info (AI)",
                keep_menu_open = true,
                callback = function() self:fetchAuthorInfo() end,
                separator = true,
            },
            {
                text = self.loc:t("menu_ai_settings"),
                keep_menu_open = true,
                sub_item_table = {
                    {
                        text = self.loc:t("menu_provider_select") .. " (" .. (self.ai_provider or "gemini") .. ")", 
                        keep_menu_open = true,
                        callback = function() self:selectAIProvider() end,
                        separator = true,
                    },
                    {
                        text = self.loc:t("menu_gemini_key") .. " (" .. (self.ai_helper.providers.gemini.api_keys and #self.ai_helper.providers.gemini.api_keys > 0 and #self.ai_helper.providers.gemini.api_keys .. " keys" or "NOT SET") .. ")", 
                        keep_menu_open = true,
                        callback = function() self:setGeminiAPIKey() end,
                        separator = true,
                    },
                    {
                        text = self.loc:t("menu_chatgpt_key") .. " (" .. (self.ai_helper.providers.chatgpt.api_key and "SET" or "NOT SET") .. ")", 
                        keep_menu_open = true,
                        callback = function() self:setChatGPTAPIKey() end,
                        separator = true,
                    },
                    {
                        text = "View All Config Values", 
                        keep_menu_open = true,
                        callback = function() self:showConfigSummary() end,
                    },
                }
            },
            {
                text = self.loc:t("menu_clear_cache"),
                keep_menu_open = true,
                callback = function() self:clearCache() end,
                separator = true,
            },
            {
                text = self.loc:t("menu_xray_mode"),
                keep_menu_open = true,
                callback = function() self:toggleXRayMode() end,
            },
            {
                text = self.loc:t("menu_language") or "Language",
                keep_menu_open = true,
                callback = function() self:showLanguageSelection() end,
                separator = true,
            },
            {
                text = self.loc:t("menu_about"),
                keep_menu_open = true,
                callback = function() self:showAbout() end,
            },
        }
    }
end

function XRayPlugin:sortDataByFrequency(list, text, key)
    if not list or #list == 0 or not text then return list end
    local lower_text = string.lower(text)
    for _, item in ipairs(list) do
        local name = item[key or "name"]
        if name and type(name) == "string" then
            local pattern = string.lower(name):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%1")
            local _, count = string.gsub(lower_text, pattern, "")
            item._frequency = count
        else
            item._frequency = 0
        end
    end
    table.sort(list, function(a, b) return (a._frequency or 0) > (b._frequency or 0) end)
    return list
end

function XRayPlugin:showLanguageSelection()
    local ButtonDialog = require("ui/widget/buttondialog")
    local InfoMessage = require("ui/widget/infomessage")
    
    local current_lang = "en"
    if self.loc and self.loc.getLanguage then
        current_lang = self.loc:getLanguage()
    end
    
    local function changeLang(lang_code)
        UIManager:close(self.ldlg)
        if self.loc and self.loc.setLanguage then
            self.loc:setLanguage(lang_code)
        end
        
        local msg = (self.loc and self.loc:t("language_changed")) or "Language changed"
        local restart_msg = (self.loc and self.loc:t("please_restart")) or "Please close and reopen the book."
        
        UIManager:show(InfoMessage:new{
            text = "[OK] " .. msg .. "\n\n" .. restart_msg,
            timeout = 4 
        })
    end
    
    local buttons = {
        {{ text = "English" .. (current_lang == "en" and " [OK]" or ""), callback = function() changeLang("en") end }},
        {{ text = "Türkçe" .. (current_lang == "tr" and " [OK]" or ""), callback = function() changeLang("tr") end }},
        {{ text = "Português" .. (current_lang == "pt_br" and " [OK]" or ""), callback = function() changeLang("pt_br") end }},
        {{ text = "Español" .. (current_lang == "es" and " [OK]" or ""), callback = function() changeLang("es") end }},
    }
    
    local dialog_title = (self.loc and self.loc:t("menu_language")) or "Language Selection"
    self.ldlg = ButtonDialog:new{title = dialog_title, buttons = buttons}
    UIManager:show(self.ldlg)
end

function XRayPlugin:showCharacters()
    local character_menu
    local function buildMenu()
        local items = {}
        table.insert(items, {
            text = "[Buscar] " .. (self.loc:t("search_character") or "Buscar personaje"),
            callback = function() self:showCharacterSearch() end
        })
        table.insert(items, {
            text = "Buscar personajes nuevos (IA)",
            callback = function()
                UIManager:nextTick(function()
                    require("ui/network/manager"):runWhenOnline(function()
                        self:askSpoilerPreferenceForCategory("characters")
                    end)
                end)
            end
        })
        if not self.characters or #self.characters == 0 then
            if character_menu then UIManager:close(character_menu) end
            UIManager:show(InfoMessage:new{ text = self.loc:t("no_character_data"), timeout = 3 })
            return
        end
        for i, char in ipairs(self.characters) do
            local name = char.name or "Unknown"
            local text = "• " .. name
            if char.description and #char.description > 0 then
                text = text .. "\n  " .. char.description:sub(1, 80) .. (#char.description > 80 and "..." or "")
            end
            table.insert(items, {
                text = text,
                callback = function() self:showCharacterDetails(char, character_menu, buildMenu) end
            })
        end
        if character_menu then UIManager:close(character_menu) end
        character_menu = Menu:new{
            title = (self.loc:t("menu_characters") or "Personajes") .. " (" .. #self.characters .. ")",
            item_table = items, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight()
        }
        UIManager:show(character_menu)
    end
    buildMenu()
end

function XRayPlugin:showCharacterDetails(character, character_menu, refreshCallback)
    local ConfirmBox = require("ui/widget/confirmbox")
    
    -- Función para truncar con "..."
    local function truncate_display(str, maxlen)
        if not str or #str == 0 then return "---" end
        if #str > maxlen then return str:sub(1, maxlen) .. "..." end
        return str
    end
    
    local lines = {
        character.name or "???",
        ""
    }
    
    -- Agregar aliases si existen
    if character.aliases and type(character.aliases) == "table" and #character.aliases > 0 then
        table.insert(lines, "Apodos: " .. table.concat(character.aliases, ", "))
        table.insert(lines, "")
    end
    
    table.insert(lines, "Rol: " .. truncate_display(character.role or "", 500))
    table.insert(lines, "Género: " .. (character.gender or "---"))
    table.insert(lines, "Ocupación: " .. truncate_display(character.occupation or "", 500))
    table.insert(lines, "")
    table.insert(lines, "Descripción:")
    table.insert(lines, truncate_display(character.description or "", 1000))
    
    local text = table.concat(lines, "\n")
    
    local detail_dialog
    detail_dialog = ConfirmBox:new{
        text = text,
        ok_text = "Borrar",
        cancel_text = self.loc:t("close") or "Cerrar",
        ok_callback = function()
            UIManager:close(detail_dialog)
            self:confirmDelete("personaje", character.name, function()
                for i = #self.characters, 1, -1 do
                    if self.characters[i].name == character.name then
                        table.remove(self.characters, i)
                        break
                    end
                end
                self:saveCurrentDataToCache()
                if character_menu then UIManager:close(character_menu) end
                if refreshCallback then refreshCallback() end
            end)
        end,
        cancel_callback = function()
            UIManager:close(detail_dialog)
        end
    }
    UIManager:show(detail_dialog)
end


function XRayPlugin:showLocationDetails(location, location_menu, refreshCallback)
    local ConfirmBox = require("ui/widget/confirmbox")
    local name = location.name or "???"
    local desc = location.description or ""
    
    local text = name .. "\n\n" .. (desc and (desc:len() > 300 and desc:sub(1, 300) .. "..." or desc) or "---")
    
    local detail_dialog
    detail_dialog = ConfirmBox:new{
        text = text,
        ok_text = "Borrar",
        cancel_text = self.loc:t("close") or "Cerrar",
        ok_callback = function()
            UIManager:close(detail_dialog)
            self:confirmDelete("lugar", name, function()
                for i = #self.locations, 1, -1 do
                    if self.locations[i].name == name then
                        table.remove(self.locations, i)
                        break
                    end
                end
                self:saveCurrentDataToCache()
                if location_menu then UIManager:close(location_menu) end
                if refreshCallback then refreshCallback() end
            end)
        end,
        cancel_callback = function()
            UIManager:close(detail_dialog)
        end
    }
    UIManager:show(detail_dialog)
end

function XRayPlugin:showHistoricalFigureDetails(figure, figure_menu, refreshCallback)
    local ConfirmBox = require("ui/widget/confirmbox")
    local name = figure.name or "???"
    local bio = figure.biography or ""
    local role = figure.role or ""
    local importance = figure.importance_in_book or ""
    
    -- Truncar si son muy largos (no truncar tan agresivamente)
    local function truncate_display(str, maxlen)
        if not str or #str == 0 then return "---" end
        if #str > maxlen then return str:sub(1, maxlen) .. "..." end
        return str
    end
    
    local lines = {
        name,
        ""
    }
    
    -- Agregar aliases si existen
    if figure.aliases and type(figure.aliases) == "table" and #figure.aliases > 0 then
        table.insert(lines, "Apodos: " .. table.concat(figure.aliases, ", "))
        table.insert(lines, "")
    end
    
    table.insert(lines, "Rol histórico: " .. (role ~= "" and truncate_display(role, 500) or "---"))
    table.insert(lines, "En el libro: " .. (importance ~= "" and truncate_display(importance, 500) or "---"))
    table.insert(lines, "")
    table.insert(lines, "Biografía:")
    table.insert(lines, bio ~= "" and truncate_display(bio, 1000) or "---")
    
    local text = table.concat(lines, "\n")
    
    local detail_dialog
    detail_dialog = ConfirmBox:new{
        text = text,
        ok_text = "Borrar",
        cancel_text = self.loc:t("close") or "Cerrar",
        ok_callback = function()
            UIManager:close(detail_dialog)
            self:confirmDelete("figura histórica", name, function()
                for i = #self.historical_figures, 1, -1 do
                    if self.historical_figures[i].name == name then
                        table.remove(self.historical_figures, i)
                        break
                    end
                end
                self:saveCurrentDataToCache()
                if figure_menu then UIManager:close(figure_menu) end
                if refreshCallback then refreshCallback() end
            end)
        end,
        cancel_callback = function()
            UIManager:close(detail_dialog)
        end
    }
    UIManager:show(detail_dialog)
end

function XRayPlugin:fetchFromAI()
    require("ui/network/manager"):runWhenOnline(function() self:showFetchMenu() end)
end

-- Buscar UNA SOLA entidad (personaje, lugar o figura histórica) - CON CATEGORIZACIÓN
function XRayPlugin:fetchSingleEntityFromAI(entity_name)
    if not self.ai_helper then
        local AIHelper = require("Logica/servicios/ai_service")
        self.ai_helper = AIHelper
        self.ai_helper:init(self.path)
    end
    
    local props = self.ui.document:getProps() or {}
    local function sanitize(val)
        if type(val) == "string" then return val
        elseif type(val) == "table" then return table.concat(val, ", ")
        else return "Unknown" end
    end
    
    local title = sanitize(props.title)
    local author = sanitize(props.authors)
    
    local wait_msg = InfoMessage:new{
        text = "Buscando: " .. entity_name .. "\n\nEspera...",
        timeout = 120
    }
    UIManager:show(wait_msg)
    
    -- Usar scheduleIn para no bloquear la UI
    UIManager:scheduleIn(0.2, function()
        local provider = self.ai_provider or "gemini"
        local config = self.ai_helper.providers[provider]
        
        self.ai_helper:setTrapWidget(wait_msg)
        
        -- Obtener el prompt del archivo de prompts
        local prompt_key = "single_entity_search"
        self:log("DEBUG: fetchSingleEntityFromAI - Looking for prompt key: " .. prompt_key)
        self:log("DEBUG: Available prompts: " .. table.concat(self.ai_helper:_getPromptKeys() or {}, ", "))
        
        local prompt_template = self.ai_helper.prompts[prompt_key]
        if not prompt_template then
            self:log("ERROR: Prompt template not found for key: " .. prompt_key)
            self.ai_helper:resetTrapWidget()
            UIManager:close(wait_msg)
            UIManager:show(InfoMessage:new{ text = "Error: Plantilla de búsqueda no disponible.", timeout = 2 })
            return
        end
        
        local context_text = ""
        
        -- Obtener MUESTRAS estratégicas de TODO el libro (IGUAL a fetchFromAI)
        if self.chapter_analyzer and self.ui then
            local success, samples, chapter_titles = pcall(function()
                local reading_percent = 100
                if self.ui.document.getProgress then
                    reading_percent = math.floor(self.ui.document:getProgress() * 100)
                end
                return self.chapter_analyzer:getDetailedChapterSamples(self.ui, 200, 150000, reading_percent == 100)
            end)
            if success and samples and #samples > 0 then
                context_text = samples
            end
        end
        
        -- Si no hay muestras, intentar con el capítulo actual completo
        if #context_text == 0 and self.chapter_analyzer and self.ui then
            local success, chapter_text = pcall(function()
                return self.chapter_analyzer:getCurrentChapterText(self.ui)
            end)
            if success and chapter_text and #chapter_text > 0 then
                context_text = chapter_text
            end
        end
        
        -- Último recurso: texto completo del libro hasta posición actual
        if #context_text == 0 and self.chapter_analyzer and self.ui then
            local success, book_text = pcall(function()
                return self.chapter_analyzer:getTextForAnalysis(self.ui, 500000)
            end)
            if success and book_text and #book_text > 0 then
                context_text = book_text
            end
        end
        
        -- Si aún no hay contexto, retornar con error
        if #context_text == 0 then
            self.ai_helper:resetTrapWidget()
            UIManager:close(wait_msg)
            UIManager:show(InfoMessage:new{ text = "Error: No se puede extraer contexto del libro.", timeout = 2 })
            self:log("ERROR: No context available for entity search: " .. entity_name)
            return
        end
        
        self:log("DEBUG: fetchSingleEntityFromAI - Context length: " .. #context_text)
        
        local prompt = string.format(prompt_template, title, author, context_text, entity_name)
        
        local ok, result_data = pcall(function() return self.ai_helper:callGemini(prompt, config) end)
        
        self.ai_helper:resetTrapWidget()
        UIManager:close(wait_msg)
        
        if not ok then
            UIManager:show(InfoMessage:new{ text = "Error al obtener datos.", timeout = 2 })
            return
        end
        
        if not result_data or (type(result_data) == "table" and not result_data.found) then
            UIManager:show(InfoMessage:new{ text = "No encontrado.", timeout = 2 })
            return
        end
        
        -- Validar que result_data es una tabla antes de acceder
        if type(result_data) ~= "table" then
            UIManager:show(InfoMessage:new{ text = "Error: respuesta inválida de IA.", timeout = 2 })
            return
        end
        
        -- Normalizar género (convertir m/f a palabras completas)
        if result_data.gender and type(result_data.gender) == "string" then
            local g = result_data.gender:lower()
            if g == "m" or g == "male" or g == "masculino" then
                result_data.gender = "Masculino"
            elseif g == "f" or g == "female" or g == "femenino" then
                result_data.gender = "Femenino"
            else
                result_data.gender = "Desconocido"
            end
        else
            result_data.gender = "Desconocido"
        end
        
        -- Truncar campos largos
        local function truncate(str, maxlen)
            if not str or type(str) ~= "string" then return "" end
            if #str > maxlen then return str:sub(1, maxlen - 3) .. "..." end
            return str
        end
        
        -- Categorizar y agregar a la lista correcta
        local entity_type = result_data.type or "character"
        local clean_data = {}
        
        if entity_type == "character" then
            if not self.characters then self.characters = {} end
            clean_data = {
                name = result_data.name or "",
                role = truncate(result_data.role, 500),
                occupation = truncate(result_data.occupation, 500),
                description = truncate(result_data.description, 1000),
                gender = result_data.gender or "Desconocido"
            }
            -- Agregar aliases solo si existen y no está vacío
            if result_data.aliases and type(result_data.aliases) == "table" and #result_data.aliases > 0 then
                clean_data.aliases = result_data.aliases
            end
            table.insert(self.characters, clean_data)
            
        elseif entity_type == "location" then
            if not self.locations then self.locations = {} end
            clean_data = {
                name = result_data.name or "",
                description = truncate(result_data.description, 1000)
            }
            table.insert(self.locations, clean_data)
            
        elseif entity_type == "historical" then
            if not self.historical_figures then self.historical_figures = {} end
            clean_data = {
                name = result_data.name or "",
                role = truncate(result_data.role, 500),
                biography = truncate(result_data.biography, 1000),
                importance_in_book = truncate(result_data.importance_in_book, 500)
            }
            -- Agregar aliases solo si existen y no está vacío
            if result_data.aliases and type(result_data.aliases) == "table" and #result_data.aliases > 0 then
                clean_data.aliases = result_data.aliases
            end
            table.insert(self.historical_figures, clean_data)
        end
        
        self:saveCurrentDataToCache()
        
        local msg = "Agregado: " .. (entity_type == "character" and "Personaje" or entity_type == "location" and "Lugar" or entity_type == "historical" and "Historico" or "")
        UIManager:show(InfoMessage:new{ text = msg, timeout = 2 })
    end)
end

-- Menú principal de obtención: categorías individuales o todo junto
function XRayPlugin:showFetchMenu()
    local n_chars = (self.characters and #self.characters) or 0
    local n_locs  = (self.locations and #self.locations) or 0
    local n_hist  = (self.historical_figures and #self.historical_figures) or 0
    local has_data = (n_chars + n_locs + n_hist) > 0

    local items = {}

    if has_data then
        -- Buscar nuevos en categorías individuales
        table.insert(items, {
            text = string.format("Personajes nuevos (%d guardados)", n_chars),
            callback = function() self:askSpoilerPreferenceForCategory("characters") end
        })
        table.insert(items, {
            text = string.format("Lugares nuevos (%d guardados)", n_locs),
            callback = function() self:askSpoilerPreferenceForCategory("locations") end
        })
        table.insert(items, {
            text = string.format("Figuras históricas nuevas (%d guardadas)", n_hist),
            callback = function() self:askSpoilerPreferenceForCategory("historical") end
        })
        table.insert(items, {
            text = "Buscar nuevos en TODO",
            callback = function() self:askSpoilerPreferenceForCategory("all_new") end
        })
        table.insert(items, {
            text = "Reemplazar TODO (re-analisis completo)",
            callback = function() self:askSpoilerPreference() end
        })
    else
        -- No hay datos aún: ir directo al re-análisis completo
        table.insert(items, {
            text = "Obtener datos completos (primer análisis)",
            callback = function() self:askSpoilerPreference() end
        })
    end

    table.insert(items, {
        text = self.loc:t("cancel") or "Cancelar",
        callback = function() end  -- cierra solo
    })

    local fetch_menu
    fetch_menu = Menu:new{
        title = "Obtener datos de IA",
        item_table = items,
        is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight(),
    }
    UIManager:show(fetch_menu)
end

-- Para el re-análisis completo (reemplaza todo)
function XRayPlugin:askSpoilerPreference()
    local current_page = self.ui:getCurrentPage()
    local reading_percent = math.floor((current_page / self.ui.document:getPageCount()) * 100)
    local spoiler_menu
    spoiler_menu = Menu:new{
        title = self.loc:t("spoiler_preference_title") or "Preferencia de spoilers",
        item_table = {
            { text = self.loc:t("spoiler_free_option", reading_percent), callback = function() UIManager:close(spoiler_menu); self:continueWithFetch(reading_percent, "replace", nil) end },
            { text = self.loc:t("full_book_option"), callback = function() UIManager:close(spoiler_menu); self:continueWithFetch(100, "replace", nil) end },
            { text = self.loc:t("cancel") or "Cancelar", callback = function() UIManager:close(spoiler_menu) end },
        },
        is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight(),
    }
    UIManager:show(spoiler_menu)
end

-- Para buscar nuevos en una categoría específica (o todas)
-- category: "characters" | "locations" | "historical" | "all_new"
function XRayPlugin:askSpoilerPreferenceForCategory(category)
    local current_page = self.ui:getCurrentPage()
    local reading_percent = math.floor((current_page / self.ui.document:getPageCount()) * 100)
    local spoiler_menu
    spoiler_menu = Menu:new{
        title = self.loc:t("spoiler_preference_title") or "Preferencia de spoilers",
        item_table = {
            { text = self.loc:t("spoiler_free_option", reading_percent), callback = function() UIManager:close(spoiler_menu); self:continueWithFetch(reading_percent, "merge", category) end },
            { text = self.loc:t("full_book_option"), callback = function() UIManager:close(spoiler_menu); self:continueWithFetch(100, "merge", category) end },
            { text = self.loc:t("cancel") or "Cancelar", callback = function() UIManager:close(spoiler_menu) end },
        },
        is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight(),
    }
    UIManager:show(spoiler_menu)
end

-- Función auxiliar: diálogo de confirmación de borrado
function XRayPlugin:confirmDelete(tipo, nombre, on_confirm)
    local ConfirmBox = require("ui/widget/confirmbox")
    local dlg
    dlg = ConfirmBox:new{
        text = string.format("¿Eliminar %s?\n\n%s", tipo, nombre or ""),
        ok_text = "Eliminar",
        cancel_text = self.loc:t("cancel") or "Cancelar",
        ok_callback = function()
            UIManager:close(dlg)
            on_confirm()
        end,
        cancel_callback = function() UIManager:close(dlg) end,
    }
    UIManager:show(dlg)
end

-- Guarda el estado actual en caché sin re-fetchear
function XRayPlugin:saveCurrentDataToCache()
    if not self.cache_manager then self.cache_manager = require("Logica/servicios/cache_service"):new() end
    local data = self.cache_manager:loadCache(self.ui.document.file) or {}
    data.characters         = self.characters or {}
    data.locations          = self.locations or {}
    data.historical_figures = self.historical_figures or {}
    data.timeline           = self.timeline or {}
    self.cache_manager:saveCache(self.ui.document.file, data)
end

-- Merge: añade solo entradas nuevas que no existan ya (por nombre normalizado)
function XRayPlugin:mergeNewData(existing_list, new_list, key)
    if not new_list or #new_list == 0 then return existing_list or {}, 0 end
    if not existing_list then existing_list = {} end
    
    local result = {}
    local seen = {}
    local function normalize(s)
        if not s then return "" end
        if type(s) ~= "string" then s = tostring(s) end
        return s:lower():gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    end
    
    for _, item in ipairs(existing_list) do
        if item and item[key or "name"] then
            seen[normalize(item[key or "name"])] = true
            table.insert(result, item)
        end
    end
    
    local added = 0
    for _, item in ipairs(new_list) do
        if item and item[key or "name"] then
            local norm = normalize(item[key or "name"])
            if norm ~= "" and not seen[norm] then
                seen[norm] = true
                table.insert(result, item)
                added = added + 1
            end
        end
    end
    
    return result, added
end

local function sanitizeMetadata(val)
    if type(val) == "string" then return val
    elseif type(val) == "table" then return table.concat(val, ", ")
    else return "Unknown" end
end

-- fetch_mode: "replace" | "merge"
-- category: nil (todo) | "characters" | "locations" | "historical" | "all_new"
function XRayPlugin:continueWithFetch(reading_percent, fetch_mode, category)
    fetch_mode = fetch_mode or "replace"
    if not self.ai_helper then
        local AIHelper = require("Logica/servicios/ai_service")
        self.ai_helper = AIHelper
        self.ai_helper:init(self.path)
    end
    
    local props = self.ui.document:getProps() or {}
    local title = sanitizeMetadata(props.title)
    local author = sanitizeMetadata(props.authors)
    
    -- Determinar etiqueta del fetch según modo y categoría
    local label_map = {
        characters = "Buscando personajes nuevos...",
        locations  = "Buscando lugares nuevos...",
        historical = "Buscando figuras históricas nuevas...",
        all_new    = "Buscando todo lo nuevo...",
    }
    local fetch_label = (fetch_mode == "merge" and label_map[category or "all_new"]) 
        or self.loc:t("fetching_ai", self.ai_provider or "AI") or "Obteniendo datos de IA..."
    
    local wait_msg = InfoMessage:new{
        text = fetch_label .. "\n\n" .. title .. "\n\n" .. self.loc:t("fetching_wait"),
        timeout = 120
    }
    UIManager:show(wait_msg)
    
    UIManager:scheduleIn(0.5, function()
        if not self.chapter_analyzer then self.chapter_analyzer = require("Logica/servicios/chapter_analyzer_service"):new() end
        
        local book_text = self.chapter_analyzer:getTextForAnalysis(self.ui, 20000, nil, self.ui:getCurrentPage())
        local samples, chapter_titles = self.chapter_analyzer:getDetailedChapterSamples(self.ui, 200, 150000, reading_percent == 100)
        local annots = self.chapter_analyzer:getAnnotationsForAnalysis(self.ui)
        
        if (not book_text or #book_text < 10) and not samples then
            UIManager:close(wait_msg)
            UIManager:show(InfoMessage:new{ text = "Error: No se pudo extraer el texto.", timeout = 5 })
            return
        end

        -- Construir listas existentes solo para las categorías que se van a buscar
        local want_chars = (fetch_mode == "replace") or (category == "characters") or (category == "all_new")
        local want_locs  = (fetch_mode == "replace") or (category == "locations")  or (category == "all_new")
        local want_hist  = (fetch_mode == "replace") or (category == "historical") or (category == "all_new")

        local existing_chars, existing_locs, existing_hist = nil, nil, nil
        if fetch_mode == "merge" then
            if want_chars and self.characters and #self.characters > 0 then
                existing_chars = {}
                for _, c in ipairs(self.characters) do if c.name then table.insert(existing_chars, c.name) end end
            end
            if want_locs and self.locations and #self.locations > 0 then
                existing_locs = {}
                for _, l in ipairs(self.locations) do if l.name then table.insert(existing_locs, l.name) end end
            end
            if want_hist and self.historical_figures and #self.historical_figures > 0 then
                existing_hist = {}
                for _, h in ipairs(self.historical_figures) do if h.name then table.insert(existing_hist, h.name) end end
            end
        end

        local context = {
            reading_percent = reading_percent,
            spoiler_free    = reading_percent < 100,
            filename        = self.ui.document.file:match("([^/\\]+)$"),
            series          = props.series or props.Series,
            chapter_samples = samples,
            chapter_titles  = chapter_titles,
            annotations     = annots,
            book_text       = book_text,
            existing_characters = existing_chars,
            existing_locations  = existing_locs,
            existing_historical = existing_hist,
            fetch_mode      = fetch_mode,
            category        = category,
        }

        self.ai_helper:setTrapWidget(wait_msg)
        local ok, final_book_data, error_code, error_msg = pcall(function() 
            return self.ai_helper:getBookDataComprehensive(title, author, self.ai_provider, context) 
        end)
        self.ai_helper:resetTrapWidget()

        UIManager:close(wait_msg)
        
        -- Manejar resultado de pcall correctamente
        if not ok then
            -- Excepción en la función
            logger:warn("XRayPlugin: Error critical in getBookDataComprehensive: " .. tostring(final_book_data))
            local ButtonDialog = require("ui/widget/buttondialog")
            local dlg
            dlg = ButtonDialog:new{
                title = "Error al obtener datos",
                text = "Error interno: " .. tostring(final_book_data),
                buttons = {{{ text = "OK", callback = function() UIManager:close(dlg) end }}}
            }
            UIManager:show(dlg)
            return
        end
        
        if error_code == "USER_CANCELLED" then 
            logger:info("XRayPlugin: User cancelled fetch")
            return 
        end

        if not final_book_data then
            -- Error desde la API (retorna nil, error_code, error_msg)
            logger:warn("XRayPlugin: getBookDataComprehensive returned nil. Error: " .. tostring(error_code) .. " - " .. tostring(error_msg))
            local ButtonDialog = require("ui/widget/buttondialog")
            local dlg
            dlg = ButtonDialog:new{
                title = "Error al obtener datos",
                text = error_msg or "No se pudieron obtener los datos.",
                buttons = {{{ text = "OK", callback = function() UIManager:close(dlg) end }}}
            }
            UIManager:show(dlg)
            return
        end

        final_book_data.book_title = title
        final_book_data.author = author

        -- Proteger sortDataByFrequency con pcall
        local ok_sort, err_sort = pcall(function()
            final_book_data.characters         = self:sortDataByFrequency(final_book_data.characters or {}, book_text, "name")
            final_book_data.historical_figures  = self:sortDataByFrequency(final_book_data.historical_figures or {}, book_text, "name")
            final_book_data.locations           = self:sortDataByFrequency(final_book_data.locations or {}, book_text, "name")
        end)
        
        if not ok_sort then
            local ButtonDialog = require("ui/widget/buttondialog")
            local dlg
            dlg = ButtonDialog:new{
                title = "Error al procesar datos",
                text = "Error al ordenar: " .. tostring(err_sort),
                buttons = {{{ text = "OK", callback = function() UIManager:close(dlg) end }}}
            }
            UIManager:show(dlg)
            return
        end

        local added_chars, added_locs, added_hist = 0, 0, 0

        if fetch_mode == "merge" then
            if want_chars then
                self.characters, added_chars = self:mergeNewData(self.characters, final_book_data.characters, "name")
            end
            if want_locs then
                self.locations, added_locs = self:mergeNewData(self.locations, final_book_data.locations, "name")
            end
            if want_hist then
                self.historical_figures, added_hist = self:mergeNewData(self.historical_figures, final_book_data.historical_figures, "name")
            end
            -- Timeline: siempre merge por capítulo
            self.timeline = self:mergeNewData(self.timeline or {}, final_book_data.timeline or {}, "chapter")
        else
            self.characters         = final_book_data.characters or {}
            self.historical_figures = final_book_data.historical_figures or {}
            self.locations          = final_book_data.locations or {}
            self.timeline           = final_book_data.timeline or {}
            added_chars = #self.characters
            added_locs  = #self.locations
            added_hist  = #self.historical_figures
        end

        -- Guardar en caché con protección
        local ok_cache = true
        local cache_saved = false
        if ok_cache then
            ok_cache, cache_saved = pcall(function()
                if not self.cache_manager then self.cache_manager = require("Logica/servicios/cache_service"):new() end
                local cache = self.cache_manager:loadCache(self.ui.document.file) or {}
                cache.characters         = self.characters
                cache.locations          = self.locations
                cache.historical_figures = self.historical_figures
                cache.timeline           = self.timeline
                cache.book_title         = title
                cache.author             = author
                return self.cache_manager:saveCache(self.ui.document.file, cache)
            end)
        end

        local summary
        if fetch_mode == "merge" then
            summary = string.format(
                "Actualizacion completa!\n\n+%d personajes nuevos\n+%d lugares nuevos\n+%d figuras históricas nuevas\n\nTotal: %d pers · %d lug · %d hist\n\n%s",
                added_chars, added_locs, added_hist,
                #self.characters, #self.locations, #self.historical_figures,
                cache_saved and "Cache actualizada." or "Error al guardar."
            )
        else
            summary = string.format(
                "Analisis completo!\n\nPersonajes: %d\nLugares: %d\nEventos: %d\nFiguras hist.: %d\n\n%s",
                #self.characters, #self.locations, #(self.timeline or {}), #self.historical_figures,
                cache_saved and "Cache guardada." or "Error al guardar."
            )
        end

        local ButtonDialog = require("ui/widget/buttondialog")
        local dlg
        dlg = ButtonDialog:new{
            title = (self.loc and self.loc:t("fetch_successful")) or "Éxito",
            text = summary,
            buttons = {{{ text = (self.loc and self.loc:t("ok")) or "OK", callback = function() UIManager:close(dlg) end }}}
        }
        UIManager:show(dlg)
    end)
end

function XRayPlugin:fetchAuthorInfo()
    require("ui/network/manager"):runWhenOnline(function()
        self:log("fetchAuthorInfo: Starting fetch.")
        if not self.ai_helper then
            local AIHelper = require("Logica/servicios/ai_service")
            self.ai_helper = AIHelper
            self.ai_helper:init(self.path)
        end
        
        local props = self.ui.document:getProps() or {}
        local title = sanitizeMetadata(props.title)
        local author = sanitizeMetadata(props.authors)
        self:log("fetchAuthorInfo: Sanitized author: " .. tostring(author))
        
        if not author or author == "Unknown" then
            self:log("fetchAuthorInfo: Author is nil or Unknown. Aborting.")
            UIManager:show(InfoMessage:new{ text = self.loc:t("author_unknown"), timeout = 5 })
            return
        end
        
        local wait_msg = InfoMessage:new{ 
            text = self.loc:t("fetching_author_info", author) .. "\n\n" .. self.loc:t("fetching_wait"),
            timeout = 120 
        }
        UIManager:show(wait_msg)
        
        UIManager:scheduleIn(0.5, function()
            local provider = self.ai_helper.default_provider or "gemini"
            self:log("fetchAuthorInfo: Calling getAuthorData with provider=" .. provider)
            local author_data, error_code, error_msg = self.ai_helper:getAuthorData(title, author, provider)
            self:log("fetchAuthorInfo: API call returned. Data is " .. (author_data and "present" or "nil"))
            
            if wait_msg then UIManager:close(wait_msg) end
            
            if not author_data then
                local error_text = error_msg or "Failed to fetch author info"
                self:log("fetchAuthorInfo: Error - " .. error_code .. ": " .. error_text)
                local ButtonDialog = require("ui/widget/buttondialog")
                local error_dialog
                error_dialog = ButtonDialog:new{ 
                    title = "Error: Author Fetch",
                    text = error_text .. "\n\n(Code: " .. (error_code or "unknown") .. ")",
                    buttons = {{{ text = self.loc:t("ok") or "OK", callback = function() UIManager:close(error_dialog) end }}}
                }
                UIManager:show(error_dialog)
                return
            end
            
            if author_data.author_info then
                self.author_info = author_data.author_info
                self:log("fetchAuthorInfo: Success - author info loaded")
                if not self.cache_manager then self.cache_manager = require("Logica/servicios/cache_service"):new() end
                local cache = self.cache_manager:loadCache(self.ui.document.file) or {}
                cache.author_info = self.author_info
                self.cache_manager:saveCache(self.ui.document.file, cache)
                self:showAuthorInfo()
            else
                self:log("fetchAuthorInfo: No author_info in response")
                UIManager:show(InfoMessage:new{ text = "No se pudo obtener información del autor.", timeout = 5 })
            end
        end)
    end)
end

function XRayPlugin:showAuthorInfo()
    self:log("showAuthorInfo: Checking for author data.")
    if not self.author_info or not self.author_info.description or self.author_info.description == "" or self.author_info.description == "No biography available." then
        self:log("showAuthorInfo: No valid author data found, showing fetch prompt.")
        local ButtonDialog = require("ui/widget/buttondialog")
        local ask_dialog
        ask_dialog = ButtonDialog:new{ title = self.loc:t("menu_fetch_author") or "Fetch Author Info", text = self.loc:t("no_author_data_fetch"), buttons = {{{ text = self.loc:t("cancel"), callback = function() UIManager:close(ask_dialog) end }, { text = self.loc:t("fetch_button") or "Fetch", is_enter_default = true, callback = function() UIManager:close(ask_dialog); UIManager:nextTick(function() self:fetchAuthorInfo() end) end }}} }
        UIManager:show(ask_dialog); return
    end
    self:log("showAuthorInfo: Valid data found, displaying info.")
    local lines = { 
        "NAME: " .. (self.author_info.name or "Unknown"), 
        "BORN: " .. (self.author_info.birthDate and self.author_info.birthDate ~= "" and self.author_info.birthDate or "---"), 
        "DIED: " .. (self.author_info.deathDate and self.author_info.deathDate ~= "" and self.author_info.deathDate or "---"), 
        "", 
        "BIOGRAPHY:", 
        (self.author_info.description or "No biography available.") 
    }
    UIManager:show(InfoMessage:new{ text = table.concat(lines, "\n"), timeout = 30 })
end

function XRayPlugin:showLocations()
    local location_menu
    local function buildMenu()
        local items = {}
        table.insert(items, {
            text = "Buscar lugares nuevos (IA)",
            callback = function()
                UIManager:nextTick(function()
                    require("ui/network/manager"):runWhenOnline(function()
                        self:askSpoilerPreferenceForCategory("locations")
                    end)
                end)
            end
        })
        if not self.locations or #self.locations == 0 then
            if location_menu then UIManager:close(location_menu) end
            UIManager:show(InfoMessage:new{ text = self.loc:t("no_location_data"), timeout = 3 })
            return
        end
        for i, loc in ipairs(self.locations) do
            if type(loc) == "table" then
                local name = loc.name or "???"
                local desc = loc.description or ""
                table.insert(items, {
                    text = name,
                    callback = function()
                        self:showLocationDetails(loc, location_menu, buildMenu)
                    end
                })
            end
        end
        if location_menu then UIManager:close(location_menu) end
        location_menu = Menu:new{
            title = (self.loc:t("menu_locations") or "Lugares") .. " (" .. #self.locations .. ")",
            item_table = items, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight()
        }
        UIManager:show(location_menu)
    end
    buildMenu()
end

function XRayPlugin:showAbout()
    local meta = dofile(self.path .. "/_meta.lua")
    UIManager:show(InfoMessage:new{ text = (meta.fullname or "X-Ray") .. " v" .. (meta.version or "?.?.?") .. "\n\n" .. (meta.description or ""), timeout = 15 })
end

function XRayPlugin:clearCache()
    if not self.cache_manager then self.cache_manager = require("Logica/servicios/cache_service"):new() end
    self.cache_manager:clearCache(self.ui.document.file)
    self.characters = {}; self.locations = {}; self.timeline = {}; self.historical_figures = {}; self.author_info = nil
    UIManager:show(InfoMessage:new{ text = self.loc:t("cache_cleared"), timeout = 3 })
end

function XRayPlugin:toggleXRayMode()
    local ButtonDialog = require("ui/widget/buttondialog")
    local info_dialog
    
    local function showSettings()
        if info_dialog then UIManager:close(info_dialog) end
        
        info_dialog = ButtonDialog:new{
            title = self.loc:t("menu_xray_mode") or "X-Ray Mode Settings",
            text = self.loc:t("xray_mode_desc"),
            buttons = {
                {
                    {
                        text = (self.xray_mode_enabled and "[✓] " or "[  ] ") .. self.loc:t("xray_enabled_label"),
                        callback = function()
                            self.xray_mode_enabled = true
                            UIManager:nextTick(function() showSettings() end)
                        end
                    },
                    {
                        text = (not self.xray_mode_enabled and "[✓] " or "[  ] ") .. self.loc:t("xray_disabled_label"),
                        callback = function()
                            self.xray_mode_enabled = false
                            UIManager:nextTick(function() showSettings() end)
                        end
                    }
                },
                {
                    {
                        text = self.loc:t("menu_about") or "About",
                        callback = function()
                            UIManager:show(InfoMessage:new{
                                text = self.loc:t("xray_mode_desc"),
                                timeout = 30
                            })
                        end
                    },
                    {
                        text = self.loc:t("close") or "Close",
                        callback = function()
                            UIManager:close(info_dialog)
                        end
                    }
                }
            }
        }
        UIManager:show(info_dialog)
    end
    
    showSettings()
end

function XRayPlugin:showTimeline()
    if not self.timeline or #self.timeline == 0 then UIManager:show(InfoMessage:new{ text = self.loc:t("no_timeline_data"), timeout = 3 }); return end
    local items = {}
    for _, ev in ipairs(self.timeline) do table.insert(items, { text = (ev.chapter or "") .. ": " .. (ev.event or ""), callback = function() UIManager:show(InfoMessage:new{ text = (ev.event or ""), timeout = 10 }) end }) end
    UIManager:show(Menu:new{ title = self.loc:t("menu_timeline"), item_table = items, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight() })
end

function XRayPlugin:showHistoricalFigures()
    local figure_menu
    local function buildMenu()
        local items = {}
        table.insert(items, {
            text = "Buscar figuras históricas nuevas (IA)",
            callback = function()
                UIManager:nextTick(function()
                    require("ui/network/manager"):runWhenOnline(function()
                        self:askSpoilerPreferenceForCategory("historical")
                    end)
                end)
            end
        })
        if not self.historical_figures or #self.historical_figures == 0 then
            if figure_menu then UIManager:close(figure_menu) end
            UIManager:show(InfoMessage:new{ text = self.loc:t("no_historical_data"), timeout = 3 })
            return
        end
        for i, fig in ipairs(self.historical_figures) do
            table.insert(items, {
                text = fig.name or "???",
                callback = function()
                    self:showHistoricalFigureDetails(fig, figure_menu, buildMenu)
                end
            })
        end
        if figure_menu then UIManager:close(figure_menu) end
        figure_menu = Menu:new{
            title = (self.loc:t("menu_historical_figures") or "Figuras Históricas") .. " (" .. #self.historical_figures .. ")",
            item_table = items, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight()
        }
        UIManager:show(figure_menu)
    end
    buildMenu()
end

function XRayPlugin:showQuickXRayMenu() self:showFullXRayMenu() end
function XRayPlugin:showFullXRayMenu()
    local menu_items = {}; self:addToMainMenu(menu_items)
    if menu_items.xray then UIManager:show(Menu:new{ title = self.loc:t("menu_xray") or "X-Ray", item_table = menu_items.xray.sub_item_table, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight() }) end
end

function XRayPlugin:setGeminiAPIKey()
    local InputDialog = require("ui/widget/inputdialog")
    if not self.ai_helper then require("Logica/servicios/ai_service"):init(self.path) end
    local current_keys = ""
    if self.ai_helper.providers.gemini.api_keys and #self.ai_helper.providers.gemini.api_keys > 0 then
        current_keys = table.concat(self.ai_helper.providers.gemini.api_keys, "\n")
    end
    local input_dialog
    input_dialog = InputDialog:new{ title = self.loc:t("gemini_key_title"), input = current_keys, input_hint = "key1\nkey2\nkey3", description = self.loc:t("gemini_key_desc") .. "\n\n(Ingresa múltiples claves separadas por saltos de línea o comas)", buttons = {{{ text = self.loc:t("cancel"), callback = function() UIManager:close(input_dialog) end }, { text = self.loc:t("save"), is_enter_default = true, callback = function() local api_keys_input = input_dialog:getInputText(); if api_keys_input and #api_keys_input > 0 then self.ai_helper:setAPIKey("gemini", api_keys_input); self.ai_provider = "gemini"; UIManager:show(InfoMessage:new{ text = self.loc:t("gemini_key_saved") .. " (" .. #self.ai_helper.providers.gemini.api_keys .. " keys)", timeout = 3 }) end; UIManager:close(input_dialog) end }}} }
    UIManager:show(input_dialog); input_dialog:onShowKeyboard()
end

function XRayPlugin:setChatGPTAPIKey()
    local InputDialog = require("ui/widget/inputdialog")
    if not self.ai_helper then require("Logica/servicios/ai_service"):init(self.path) end
    local input_dialog
    input_dialog = InputDialog:new{ title = self.loc:t("chatgpt_key_title"), input = self.ai_helper.providers.chatgpt.api_key or "", input_hint = self.loc:t("chatgpt_key_hint"), description = self.loc:t("chatgpt_key_desc"), buttons = {{{ text = self.loc:t("cancel"), callback = function() UIManager:close(input_dialog) end }, { text = self.loc:t("save"), is_enter_default = true, callback = function() local api_key = input_dialog:getInputText(); if api_key and #api_key > 0 then self.ai_helper:setAPIKey("chatgpt", api_key); self.ai_provider = "chatgpt"; UIManager:show(InfoMessage:new{ text = self.loc:t("chatgpt_key_saved"), timeout = 3 }) end; UIManager:close(input_dialog) end }}} }
    UIManager:show(input_dialog); input_dialog:onShowKeyboard()
end

function XRayPlugin:selectAIProvider()
    if not self.ai_helper then require("Logica/servicios/ai_service"):init(self.path) end
    local provider_menu
    local providers = {}
    local function add(p, n)
        local has_key = false
        local key_info = ""
        if p == "gemini" then
            has_key = self.ai_helper.providers[p] and self.ai_helper.providers[p].api_keys and #self.ai_helper.providers[p].api_keys > 0
            key_info = has_key and (#self.ai_helper.providers[p].api_keys .. " keys") or "No API key"
        else
            local key = self.ai_helper.providers[p] and self.ai_helper.providers[p].api_key
            has_key = key and key ~= ""
            key_info = has_key and "SET" or "No API key"
        end
        if has_key then
            table.insert(providers, { text = "[OK] " .. n .. " (" .. (self.ai_provider == p and "ACTIVE" or "INACTIVE") .. ") - " .. key_info, callback = function() self.ai_provider = p; self.ai_helper:setDefaultProvider(p); UIManager:show(InfoMessage:new{ text = self.loc:t(p .. "_selected"), timeout = 2 }); if provider_menu then UIManager:close(provider_menu) end end })
        else
            table.insert(providers, { text = n .. " (" .. key_info .. ")", callback = function() UIManager:show(InfoMessage:new{ text = self.loc:t("set_key_first"), timeout = 3 }) end })
        end
    end
    add("gemini", "Google Gemini"); add("chatgpt", "ChatGPT")
    provider_menu = Menu:new{ title = self.loc:t("provider_select_title"), item_table = providers, is_borderless = true, width = Screen:getWidth(), height = Screen:getHeight() }
    UIManager:show(provider_menu)
end

function XRayPlugin:showCharacterSearch()
    if not self.characters or #self.characters == 0 then UIManager:show(InfoMessage:new{ text = self.loc:t("no_character_data"), timeout = 3 }); return end
    local InputDialog = require("ui/widget/inputdialog")
    local input_dialog
    input_dialog = InputDialog:new{ title = self.loc:t("search_character_title"), input = "", input_hint = self.loc:t("search_hint"), buttons = {{{ text = self.loc:t("cancel"), callback = function() UIManager:close(input_dialog) end }, { text = self.loc:t("search_button"), is_enter_default = true, callback = function() local search_text = input_dialog:getInputText(); UIManager:close(input_dialog); if search_text and #search_text > 0 then local found_char = self:findCharacterByName(search_text); if found_char then self:showCharacterDetails(found_char) else UIManager:show(InfoMessage:new{ text = string.format(self.loc:t("character_not_found"), search_text), timeout = 3 }) end end end }}} }
    UIManager:show(input_dialog); input_dialog:onShowKeyboard()
end

function XRayPlugin:showConfigSummary()
    local text = "--- Current Configuration ---\n\nDefault Provider: " .. (self.ai_provider or "gemini") .. "\n\n"
    local function add(p, n)
        local c = self.ai_helper.providers[p]
        text = text .. n .. ":\n  Model: " .. (c.model or "???") .. "\n  Key Status: " .. (c.api_key and "SET" or "NOT SET") .. "\n" .. (c.ui_key_active and "  (Using UI Override Key)\n" or "  (Using Key from config.lua)\n") .. "\n"
    end
    add("gemini", "Google Gemini"); add("chatgpt", "ChatGPT")
    UIManager:show(InfoMessage:new{ text = text, timeout = 15 })
end

function XRayPlugin:findCharacterByName(word)
    if not self.characters or not word then return nil end
    local word_lower = string.lower(word)
    for _, char in ipairs(self.characters) do
        local name_lower = string.lower(char.name or "")
        if name_lower == word_lower or string.find(name_lower, word_lower, 1, true) then
            return char
        end
    end
    return nil
end

function XRayPlugin:showChapterCharacters()
    -- Validar que existan personajes cargados en el plugin
    if not self.characters or #self.characters == 0 then
        UIManager:show(InfoMessage:new{ 
            text = self.loc:t("no_character_data") or "No hay personajes cargados.", 
            timeout = 3 
        })
        return
    end

    local wait_msg = InfoMessage:new{ text = "Analizando capítulo actual...", timeout = 0 }
    UIManager:show(wait_msg)

    -- Retraso de 100ms para permitir que la UI muestre el mensaje de espera
    UIManager:scheduleIn(0.1, function()
        -- 1. Extraemos el texto del capítulo usando el analyzer
        local text, chapter_title = self.chapter_analyzer:getCurrentChapterText(self.ui)
        UIManager:close(wait_msg)

        if not text or #text < 10 then
            UIManager:show(InfoMessage:new{ text = "No se pudo leer el contenido del capítulo.", timeout = 3 })
            return
        end

        -- 2. Llamada a la lógica de detección (devuelve tabla de {character, count})
        local found = self.chapter_analyzer:findCharactersInText(text, self.characters)

        if #found == 0 then
            UIManager:show(InfoMessage:new{ text = "No se detectaron personajes conocidos aquí.", timeout = 3 })
            return
        end

        -- 3. Preparamos los elementos del menú
        local items = {}
        for _, item in ipairs(found) do
            -- IMPORTANTE: Referencia local para el closure
            local char_data = item.character 
            local count = item.count
            
            table.insert(items, {
                text = "• " .. (char_data.name or "???") .. " (" .. count .. ")",
                callback = function()
                    self:showCharacterDetails(char_data)
                end
            })
        end

        -- Configuración del título del menú
        local menu_title = (self.loc:t("menu_chapter_characters") or "Personajes en el capítulo")
        if chapter_title then
            menu_title = menu_title .. " - " .. chapter_title
        end

        -- 4. Mostrar el menú con las MISMAS DIMENSIONES que showCharacters
        UIManager:show(Menu:new{
            title = menu_title .. " (" .. #found .. ")",
            item_table = items,
            is_borderless = true, -- Igual que showCharacters
            width = Screen:getWidth(), -- Pantalla completa
            height = Screen:getHeight(), -- Pantalla completa
        })
    end)
end

return XRayPlugin
