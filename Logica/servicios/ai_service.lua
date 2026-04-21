-- AIHelper - Google Gemini & ChatGPT for X-Ray
local http = require("socket.http")
local https = require("ssl.https")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local logger = require("logger")
local Trapper = require("ui/trapper")

-- Optimization: Use rapidjson if available
local rapidjson_ok, rapidjson = pcall(require, "rapidjson")
local json = rapidjson_ok and rapidjson or require("json")

local AIHelper = {
    path = nil,
    providers = {
        gemini = {
            name = "Google Gemini",
            enabled = true,
            api_keys = {},
            current_key_index = 1,
            primary_model = "gemini-2.5-flash",
            secondary_model = "gemini-2.5-flash-lite",
        },
        chatgpt = {
            name = "ChatGPT",
            enabled = true,
            api_key = nil,
            endpoint = "https://api.openai.com/v1/chat/completions",
            model = "gpt-4o-mini",
        }
    },
    default_provider = nil,
    current_language = "en",
    prompts = nil,
    trap_widget = nil,
}

-- Custom logger for X-Ray
function AIHelper:log(message)
    if not self.path then return end
    local log_path = self.path .. "/xray.log"
    local f = io.open(log_path, "a")
    if f then
        f:write(os.date("%Y-%m-%d %H:%M:%S") .. " " .. tostring(message) .. "\n")
        f:close()
    end
end

function AIHelper:setTrapWidget(trap_widget) self.trap_widget = trap_widget end
function AIHelper:resetTrapWidget() self.trap_widget = nil end

function AIHelper:makeRequest(url, headers, request_body, timeout, maxtime)
    timeout = timeout or 300; maxtime = maxtime or 900
    local function performRequest()
        local http_req = require("socket.http"); local https_req = require("ssl.https")
        local ltn12_req = require("ltn12"); local socketutil_req = require("socketutil")
        https_req.cert_verify = false; socketutil_req:set_timeout(timeout, maxtime)
        local response_body = {}
        local request = { url = url, method = "POST", headers = headers or {}, source = ltn12_req.source.string(request_body or ""), sink = socketutil_req.table_sink(response_body) }
        local ok, code, response_headers, status
        local pcall_ok, pcall_err = pcall(function() ok, code, response_headers, status = http_req.request(request) end)
        if not pcall_ok then return nil, "error_crash", tostring(pcall_err) end
        socketutil_req:reset_timeout()
        local response_text = table.concat(response_body)
        if response_headers and response_headers["content-length"] then
            local clen = tonumber(response_headers["content-length"])
            if clen and #response_text < clen then return nil, "error_incomplete", "Incomplete response" end
        end
        if ok == nil and (code == "timeout" or tostring(code):find("timeout")) then return nil, "error_timeout", "Connection timed out" end
        return ok, code, response_text, status
    end
    
    if self.trap_widget then
        local completed, ok, code, response_text, status = Trapper:dismissableRunInSubprocess(performRequest, self.trap_widget)
        if not completed then return nil, "USER_CANCELLED", "Request cancelled" end
        -- Note: Subprocess results can sometimes be nil if not handled perfectly, fallback to sync if needed
        if ok == nil and code == nil then return performRequest() end
        return ok, code, response_text, status
    else
        return performRequest()
    end
end

function AIHelper:init(path)
    self.path = path or "plugins/xray.koplugin"
    local f = io.open(self.path .. "/xray.log", "a")
    if f then
        f:write("\n" .. string.rep("=", 40) .. "\n")
        f:write("--- X-Ray Session Started: " .. os.date("%Y-%m-%d %H:%M:%S") .. " ---\n")
        f:close()
    end
    self:loadConfig(); self:loadModelFromFile(); self:loadGeminiKeyIndex(); self:loadLanguage()
    self:log("AIHelper initialized")
end

function AIHelper:loadConfig()
    local config_file = self.path .. "/config.lua"
    local success, config = pcall(dofile, config_file)
    self.config_keys = { gemini = nil, chatgpt = nil }
    if success and config then
        -- Load Gemini API keys (support both old single key and new multiple keys)
        if config.gemini_api_keys and type(config.gemini_api_keys) == "table" then
            self.providers.gemini.api_keys = config.gemini_api_keys
        elseif config.gemini_api_key then
            self.providers.gemini.api_keys = { config.gemini_api_key }
        end
        if config.gemini_primary_model then self.providers.gemini.primary_model = config.gemini_primary_model end
        if config.gemini_secondary_model then self.providers.gemini.secondary_model = config.gemini_secondary_model end
        if config.chatgpt_api_key then self.providers.chatgpt.api_key = config.chatgpt_api_key; self.config_keys.chatgpt = config.chatgpt_api_key end
        if config.chatgpt_model then self.providers.chatgpt.model = config.chatgpt_model end
        if config.default_provider then self.default_provider = config.default_provider end
    end
end

function AIHelper:loadModelFromFile()
    local DataStorage = require("datastorage")
    local xray_dir = DataStorage:getSettingsDir() .. "/xray"
    local provider_file = io.open(xray_dir .. "/default_provider.txt", "r")
    if provider_file then
        local provider = provider_file:read("*a"):match("^%s*(.-)%s*$"); provider_file:close()
        if provider and (provider == "gemini" or provider == "chatgpt") then self.default_provider = provider end
    end
    -- Load Gemini API keys from file (multiple keys, one per line)
    local gemini_keys_file = io.open(xray_dir .. "/gemini_api_keys.txt", "r")
    if gemini_keys_file then
        self.providers.gemini.api_keys = {}
        for line in gemini_keys_file:lines() do
            line = line:gsub("%s+", "")
            if #line > 0 then
                table.insert(self.providers.gemini.api_keys, line)
            end
        end
        gemini_keys_file:close()
        if #self.providers.gemini.api_keys > 0 then
            self.providers.gemini.ui_key_active = true
        else
            self.providers.gemini.ui_key_active = false
        end
    else
        self.providers.gemini.ui_key_active = false
    end
    -- If no keys loaded from file, use config keys
    if #self.providers.gemini.api_keys == 0 and self.config_keys and self.config_keys.gemini then
        self.providers.gemini.api_keys = { self.config_keys.gemini }
    end
    -- Load ChatGPT API key
    local chatgpt_key_file = io.open(xray_dir .. "/chatgpt_api_key.txt", "r")
    if chatgpt_key_file then
        local k = chatgpt_key_file:read("*a"):gsub("%s+", ""); chatgpt_key_file:close()
        if #k > 0 then self.providers.chatgpt.api_key = k; self.providers.chatgpt.ui_key_active = true; return end
    end
    self.providers.chatgpt.ui_key_active = false
    if self.config_keys and self.config_keys.chatgpt then self.providers.chatgpt.api_key = self.config_keys.chatgpt end
end

function AIHelper:loadLanguage()
    local DataStorage = require("datastorage")
    local f = io.open(DataStorage:getSettingsDir() .. "/xray/language.txt", "r")
    self.current_language = f and f:read("*a"):match("^%s*(.-)%s*$") or "en"
    if f then f:close() end
    self:loadPrompts()
end

function AIHelper:loadPrompts()
    local en_file = self.path .. "/prompts/en.lua"
    self:log("DEBUG: Attempting to load prompts from: " .. tostring(en_file))
    local lfs = require("libs/libkoreader-lfs")
    local attr = lfs.attributes(en_file)
    self:log("DEBUG: File exists? " .. tostring(attr and "YES" or "NO"))
    
    local ok_en, en_prompts = pcall(dofile, en_file)
    self:log("DEBUG: dofile(en_file) ok? " .. tostring(ok_en) .. " | result type: " .. type(en_prompts))
    self.prompts = ok_en and en_prompts or {}
    self:log("DEBUG: Prompts loaded. Count: " .. tostring(ok_en and #en_prompts or 0))
    
    if self.current_language ~= "en" then
        local loc_file = self.path .. "/prompts/" .. self.current_language .. ".lua"
        self:log("DEBUG: Loading language-specific prompts from: " .. tostring(loc_file))
        local ok_loc, loc_prompts = pcall(dofile, loc_file)
        self:log("DEBUG: dofile(loc_file) ok? " .. tostring(ok_loc))
        if ok_loc and type(loc_prompts) == "table" then for k, v in pairs(loc_prompts) do self.prompts[k] = v end end
    end
    
    self:log("DEBUG: Final prompts keys: " .. table.concat(self:_getPromptKeys(), ", "))
end

function AIHelper:_getPromptKeys()
    local keys = {}
    if self.prompts then
        for k, _ in pairs(self.prompts) do
            table.insert(keys, k)
        end
    end
    return keys
end

function AIHelper:_getTableKeys(t)
    local keys = {}
    if type(t) == "table" then
        for k, _ in pairs(t) do
            table.insert(keys, tostring(k))
        end
    end
    return keys
end

-- Get the next Gemini API key with rotation
function AIHelper:getNextGeminiKey()
    if not self.providers.gemini.api_keys or #self.providers.gemini.api_keys == 0 then
        return nil
    end
    local key = self.providers.gemini.api_keys[self.providers.gemini.current_key_index]
    -- Rotate to next key for next time
    self.providers.gemini.current_key_index = (self.providers.gemini.current_key_index % #self.providers.gemini.api_keys) + 1
    -- Save current index to file for persistence
    self:saveGeminiKeyIndex()
    return key
end

-- Save current Gemini key index to file
function AIHelper:saveGeminiKeyIndex()
    local DataStorage = require("datastorage")
    local xray_dir = DataStorage:getSettingsDir() .. "/xray"
    local f = io.open(xray_dir .. "/gemini_key_index.txt", "w")
    if f then
        f:write(tostring(self.providers.gemini.current_key_index))
        f:close()
    end
end

-- Load current Gemini key index from file
function AIHelper:loadGeminiKeyIndex()
    local DataStorage = require("datastorage")
    local xray_dir = DataStorage:getSettingsDir() .. "/xray"
    local f = io.open(xray_dir .. "/gemini_key_index.txt", "r")
    if f then
        local index = tonumber(f:read("*a"))
        f:close()
        if index and index >= 1 then
            self.providers.gemini.current_key_index = index
        end
    end
end

function AIHelper:createPrompt(title, author, context, section_name)
    if not self.prompts then self:loadLanguage() end
    section_name = section_name or "character_section"
    local template = self.prompts[section_name] or self.prompts.character_section
    local enhanced_title, enhanced_author, extra_context = title, author or "Unknown", ""
    
    -- Special handling for author_only: only needs title and author
    if section_name == "author_only" then
        return string.format(template, enhanced_title, enhanced_author)
    end
    
    if context then
        if context.series then enhanced_title = enhanced_title .. " | Series: " .. context.series end
        if context.book_text then extra_context = extra_context .. "\n\nBOOK TEXT CONTEXT:\n" .. context.book_text end
        if context.chapter_titles and #context.chapter_titles > 0 then
            local numbered_chapters = {}
            for i, t in ipairs(context.chapter_titles) do
                table.insert(numbered_chapters, string.format("%d. %s", i, t))
            end
            extra_context = extra_context .. "\n\nLIST OF CHAPTERS (Provide EXACTLY 1 event for EACH, in order):\n" .. table.concat(numbered_chapters, "\n")
        end
        if context.chapter_samples then extra_context = extra_context .. "\n\nCHAPTER SAMPLES:\n" .. context.chapter_samples end
        if context.annotations then extra_context = extra_context .. "\n\nUSER HIGHLIGHTS:\n" .. context.annotations end
        -- Inyectar listas existentes para que la IA no las repita
        if context.existing_characters and #context.existing_characters > 0 then
            extra_context = extra_context .. "\n\n=== PERSONAJES YA GUARDADOS — NO INCLUIR EN LA RESPUESTA ===\n" .. table.concat(context.existing_characters, ", ") .. "\nIMPORTANTE: Solo devuelve personajes que NO estén en esa lista."
        end
        if context.existing_locations and #context.existing_locations > 0 then
            extra_context = extra_context .. "\n\n=== LUGARES YA GUARDADOS — NO INCLUIR EN LA RESPUESTA ===\n" .. table.concat(context.existing_locations, ", ") .. "\nIMPORTANTE: Solo devuelve lugares que NO estén en esa lista."
        end
        if context.existing_historical and #context.existing_historical > 0 then
            extra_context = extra_context .. "\n\n=== FIGURAS HISTÓRICAS YA GUARDADAS — NO INCLUIR EN LA RESPUESTA ===\n" .. table.concat(context.existing_historical, ", ") .. "\nIMPORTANTE: Solo devuelve figuras históricas que NO estén en esa lista."
        end
    end
    local p = (context and context.reading_percent) or 100
    local success, final_prompt = pcall(string.format, template, enhanced_title, enhanced_author, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p)
    if not success then final_prompt = string.format("Book: %s - Author: %s. Extract %s data.", enhanced_title, enhanced_author, section_name) end
    if #extra_context > 0 then final_prompt = final_prompt .. extra_context end
    return final_prompt
end

function AIHelper:getBookDataSection(title, author, provider_name, context, section_name)
    self:loadConfig()
    local provider = provider_name or "gemini"
    local config = self.providers[provider]
    -- Check for API key (single key for ChatGPT, multiple keys for Gemini)
    local has_key = false
    if provider == "gemini" then
        has_key = config and config.api_keys and #config.api_keys > 0
    else
        has_key = config and config.api_key
    end
    if not has_key then return nil, "error_no_api_key", "API Key not set." end
    local prompt = self:createPrompt(title, author, context, section_name)
    if provider == "gemini" then return self:callGemini(prompt, config)
    else return self:callChatGPT(prompt, config) end
end

function AIHelper:getAuthorData(title, author, provider_name)
    self:log("AIHelper:getAuthorData: Starting with title='" .. tostring(title) .. "', author='" .. tostring(author) .. "', provider='" .. tostring(provider_name) .. "'")
    self:loadConfig()
    local provider = provider_name or "gemini"
    local config = self.providers[provider]
    
    -- Check for API key
    local has_key = false
    if provider == "gemini" then
        has_key = config and config.api_keys and #config.api_keys > 0
    else
        has_key = config and config.api_key
    end
    
    if not has_key then
        self:log("AIHelper:getAuthorData: No API key available for provider: " .. provider)
        return nil, "error_api", "No API key configured"
    end
    
    self:log("AIHelper:getAuthorData: API key available, creating prompt")
    -- Create prompt for author only
    local prompt = self:createPrompt(title, author, nil, "author_only")
    self:log("AIHelper:getAuthorData: Prompt created (" .. #prompt .. " bytes)")
    
    -- Call the API - capture all possible return values
    local api_ok, result_data, error_code, error_msg
    if provider == "gemini" then
        self:log("AIHelper:getAuthorData: Calling Gemini API")
        api_ok, result_data, error_code, error_msg = pcall(self.callGemini, self, prompt, config)
    else
        self:log("AIHelper:getAuthorData: Calling ChatGPT API")
        api_ok, result_data, error_code, error_msg = pcall(self.callChatGPT, self, prompt, config)
    end
    
    if not api_ok then
        self:log("AIHelper:getAuthorData: pcall failed with error: " .. tostring(result_data))
        return nil, "error_api", tostring(result_data)
    end
    
    self:log("AIHelper:getAuthorData: API call completed")
    self:log("AIHelper:getAuthorData: result_data type: " .. type(result_data) .. ", error_code: " .. tostring(error_code))
    
    -- If API returned an error, propagate it
    if error_code then
        self:log("AIHelper:getAuthorData: API returned error: " .. tostring(error_code) .. " - " .. tostring(error_msg))
        return nil, error_code, error_msg
    end
    
    if result_data then
        self:log("AIHelper:getAuthorData: result_data keys: " .. table.concat(type(result_data) == "table" and self:_getTableKeys(result_data) or {"(not a table)"}, ", "))
    else
        self:log("AIHelper:getAuthorData: result_data is nil")
    end
    
    -- result_data should contain author_info directly if successful
    if result_data and result_data.author_info then
        self:log("AIHelper:getAuthorData: SUCCESS - author_info found with keys: " .. table.concat(self:_getTableKeys(result_data.author_info), ", "))
        return { author_info = result_data.author_info }, nil, nil
    end
    
    self:log("AIHelper:getAuthorData: FAILED - no author_info in result")
    return nil, "error_parse", "Failed to extract author_info from response"
end

function AIHelper:getBookDataComprehensive(title, author, provider_name, context)
    self:loadConfig()
    local provider = provider_name or "gemini"
    local config = self.providers[provider]
    -- Check for API key (single key for ChatGPT, multiple keys for Gemini)
    local has_key = false
    if provider == "gemini" then
        has_key = config and config.api_keys and #config.api_keys > 0
    else
        has_key = config and config.api_key
    end
    if not has_key then return nil, "error_no_api_key", "API Key not set." end
    
    local prompt = self:createPrompt(title, author, context, "comprehensive_xray")
    if provider == "gemini" then return self:callGemini(prompt, config)
    else return self:callChatGPT(prompt, config) end
end

function AIHelper:callGemini(prompt, config)
    local primary = config.primary_model or "gemini-2.5-flash"
    local secondary = config.secondary_model or "gemini-2.5-flash-lite"
    local fallback_chain = { primary, secondary, "gemini-1.5-flash-8b" }
    local system_instruction_text = self.prompts and self.prompts.system_instruction or "Return valid JSON ONLY."
    self:log("AIHelper: Gemini Prompt prepared")
    local api_key = self:getNextGeminiKey()
    if not api_key then
        return nil, "error_no_api_key", "No Gemini API keys configured"
    end
    
    for _, current_model in ipairs(fallback_chain) do
        -- Para cada modelo, reintentar hasta 3 veces con diferentes API keys
        for key_attempt = 1, 3 do
            if key_attempt > 1 then
                api_key = self:getNextGeminiKey()
                if not api_key then
                    self:log("AIHelper: No more API keys available for " .. current_model)
                    break  -- Pasar al siguiente modelo
                end
                self:log("AIHelper: Retrying " .. current_model .. " with different API key (attempt " .. key_attempt .. ")")
            end
            
            self:log("AIHelper: Trying model: " .. current_model)
            local url = "https://generativelanguage.googleapis.com/v1beta/models/" .. current_model .. ":generateContent"
            local request_body = json.encode({
                contents = {{ role = "user", parts = {{ text = prompt }} }},
                system_instruction = { parts = {{ text = system_instruction_text }} },
                generationConfig = { temperature = 0.2, maxOutputTokens = 8192 }
            })
            self:log("AIHelper: Sending Gemini request (" .. #request_body .. " bytes)")
            local ok, code, response_text, status = self:makeRequest(url, { ["Content-Type"] = "application/json", ["x-goog-api-key"] = api_key }, request_body)
            local code_num = tonumber(code)
            self:log("AIHelper: [" .. current_model .. "] Response Code: " .. tostring(code_num))
            self:log("AIHelper: [" .. current_model .. "] Response received (" .. (response_text and #response_text or 0) .. " bytes)")
            
            if code_num == 200 and response_text then
                local success, data = pcall(json.decode, response_text)
                if success and data.candidates and data.candidates[1] then
                    local candidate = data.candidates[1]
                    if candidate.content and candidate.content.parts and candidate.content.parts[1] then
                        local ai_text = candidate.content.parts[1].text
                        self:log("AIHelper: [" .. current_model .. "] Raw AI Response (" .. #ai_text .. " bytes): " .. ai_text:sub(1, 500))
                        local parsed_data, err = self:parseAIResponse(ai_text)
                        if parsed_data then
                            return parsed_data
                        else
                            self:log("AIHelper: [" .. current_model .. "] Parse failed, trying fallback: " .. tostring(err))
                        end
                    end
                end
            elseif code_num == 429 then 
                self:log("AIHelper: Quota exceeded (429) - Rotating API key for retry...")
                -- Continuar al siguiente retry con nueva key
            elseif code_num == 503 then 
                self:log("AIHelper: 503 Overload. Waiting before retry..."); 
                socket.sleep(2)
                -- Continuar al siguiente retry con misma key
            elseif code_num == 404 then
                self:log("AIHelper: 404 Model not found: " .. current_model .. " - Skipping to next model...")
                break  -- Salir del loop de keys y pasar al siguiente modelo
            else
                local error_detail = "HTTP " .. tostring(code_num or code or "Unknown")
                if response_text then
                    local s, err_data = pcall(json.decode, response_text)
                    if s and err_data and err_data.error then error_detail = err_data.error.message or error_detail end
                end
                self:log("AIHelper: ERROR - " .. error_detail)
                return nil, "error_api", error_detail
            end
        end
    end
    
    self:log("AIHelper: ERROR - All models and API keys exhausted")
    return nil, "error_parse", "Todos los modelos de Gemini fallaron. Por favor intenta más tarde."
end

function AIHelper:callChatGPT(prompt, config)
    self:log("AIHelper: Starting ChatGPT request")
    self:log("AIHelper: ChatGPT Prompt prepared")
    local request_body = json.encode({ model = config.model or "gpt-4o-mini", messages = {{ role = "user", content = prompt }}, response_format = { type = "json_object" } })
    self:log("AIHelper: Sending ChatGPT request (" .. #request_body .. " bytes)")
    local ok, code, response_text = self:makeRequest(config.endpoint or "https://api.openai.com/v1/chat/completions", { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. config.api_key }, request_body)
    self:log("AIHelper: ChatGPT Response Code: " .. tostring(code))
    self:log("AIHelper: ChatGPT Response received (" .. (response_text and #response_text or 0) .. " bytes)")
    if tonumber(code) == 200 then 
        local data = json.decode(response_text)
        local parsed_data, err = self:parseAIResponse(data.choices[1].message.content)
        if parsed_data then return parsed_data end
    end
    return nil, "error_api", "ChatGPT failed or returned invalid JSON"
end

local function normalizeKeys(t)
    if type(t) ~= "table" then return t end
    local res = {}
    for k, v in pairs(t) do
        local new_k = type(k) == "string" and k:lower():gsub("%s+", "_") or k
        if type(v) == "table" then res[new_k] = normalizeKeys(v) else res[new_k] = v end
    end
    return res
end

local function fixTruncatedJSON(s)
    local stack, in_string, escaped = {}, false, false
    for i = 1, #s do
        local c = s:sub(i,i)
        if escaped then escaped = false
        elseif c == "\\" then escaped = true
        elseif c == '"' then in_string = not in_string
        elseif not in_string then
            if c == "{" or c == "[" then table.insert(stack, c)
            elseif c == "}" then if #stack > 0 and stack[#stack] == "{" then table.remove(stack) end
            elseif c == "]" then if #stack > 0 and stack[#stack] == "[" then table.remove(stack) end end
        end
    end
    local res = s
    if in_string then res = res .. '"' end
    res = res:gsub(",%s*$", "")
    for i = #stack, 1, -1 do if stack[i] == "{" then res = res .. "}" else res = res .. "]" end end
    return res
end

function AIHelper:parseAIResponse(text)
    if not text or #text == 0 then return nil, "Empty response" end
    
    -- Aggressively clean up markdown and find JSON boundaries
    local json_text = text:gsub("^%s+", ""):gsub("%s+$", "")
    
    -- Method 1: Clean markdown code blocks (```json ... ``` with newlines)
    if json_text:find("^```") then
        -- Remove opening markdown (handles ```json\n or ``` \n etc)
        json_text = json_text:gsub("^```[%w-]*%s*\n?", "")
        -- Remove closing markdown
        json_text = json_text:gsub("\n?```%s*$", "")
        -- Clean whitespace again after removing markdown
        json_text = json_text:gsub("^%s+", ""):gsub("%s+$", "")
    end
    
    -- Method 2: Locate first { and last } if decode fails
    local success, data = pcall(json.decode, json_text)
    if not success then
        self:log("AIHelper: JSON repair needed")
        local first = json_text:find("{", 1, true) or json_text:find("[", 1, true)
        local last_brace = json_text:reverse():find("}", 1, true)
        local last_bracket = json_text:reverse():find("]", 1, true)
        local last_rel = math.max(last_brace or 0, last_bracket or 0)
        
        if first and last_rel > 0 then
             local last = #json_text - last_rel + 1
             local extracted = json_text:sub(first, last)
             local fixed = fixTruncatedJSON(extracted)
             
             success, data = pcall(json.decode, fixed)
             if not success and rapidjson_ok then
                 local standard_json = require("json")
                 if standard_json and standard_json ~= json then 
                     success, data = pcall(standard_json.decode, fixed) 
                 end
             end
        end
    end
    
    if success and data then return self:validateAndCleanData(normalizeKeys(data)) end
    self:log("AIHelper: Parse failed. Snippet: " .. tostring(text):sub(1, 150))
    return nil, "Failed to parse JSON"
end

function AIHelper:validateAndCleanData(data)
    if not data then return nil end
    local strings = self:getFallbackStrings()
    local function ensureString(v, d) return (type(v) == "string" and #v > 0) and v or d or "" end
    
    -- Detectar si es una respuesta de autor (author_only)
    if data.author_info then
        -- Preservar la estructura de author_info tal como viene
        -- normalizeKeys() convierte a minúsculas, así que buscamos ambas formas
        return {
            author_info = {
                name = ensureString(data.author_info.name, strings.unknown_author),
                birthDate = ensureString(data.author_info.birthdate or data.author_info.birthDate or data.author_info.birth_date, ""),
                deathDate = ensureString(data.author_info.deathdate or data.author_info.deathDate or data.author_info.death_date, ""),
                description = ensureString(data.author_info.description, strings.no_biography)
            }
        }
    end
    
    -- Detectar si es una respuesta singular (single_entity_search)
    if data.found ~= nil then
        -- Es una respuesta singular - preservar estructura original
        if not data.found then
            return { found = false }
        end
        
        -- Limpiar la respuesta singular según su tipo
        if data.type == "character" then
            return {
                found = true,
                type = "character",
                name = ensureString(data.name, strings.unnamed_character),
                role = ensureString(data.role, strings.not_specified),
                description = ensureString(data.description, strings.no_description),
                gender = ensureString(data.gender, "Desconocido"),
                occupation = ensureString(data.occupation, ""),
                aliases = (type(data.aliases) == "table" and #data.aliases > 0) and data.aliases or nil
            }
        elseif data.type == "location" then
            return {
                found = true,
                type = "location",
                name = ensureString(data.name, "Unknown Place"),
                description = ensureString(data.description, strings.no_description)
            }
        elseif data.type == "historical" then
            return {
                found = true,
                type = "historical",
                name = ensureString(data.name, strings.unnamed_person),
                role = ensureString(data.role, strings.not_specified),
                biography = ensureString(data.biography, strings.no_biography),
                importance_in_book = ensureString(data.importance_in_book, "Mentioned"),
                aliases = (type(data.aliases) == "table" and #data.aliases > 0) and data.aliases or nil
            }
        end
    end
    
    -- Respuesta comprehensiva - convertir a formato estándar
    local chars = data.characters or data.Characters or {}
    local valid_chars = {}
    for _, c in ipairs(chars) do
        if type(c) == "table" then
            table.insert(valid_chars, {
                name = ensureString(c.name or c.full_formal_name or c.Name, strings.unnamed_character),
                role = ensureString(c.role or c.Role, strings.not_specified),
                description = ensureString(c.description or c.bio or c.history or c.desc, strings.no_description),
                gender = ensureString(c.gender or c.Gender, ""),
                occupation = ensureString(c.occupation or c.job or c.Occupation, "")
            })
        end
    end
    data.characters = valid_chars
    
    local hists = data.historical_figures or data.historicalfigures or {}
    local valid_hists = {}
    for _, h in ipairs(hists) do
        if type(h) == "table" then
            table.insert(valid_hists, {
                name = ensureString(h.name or h.Name, strings.unnamed_person),
                biography = ensureString(h.biography or h.bio or h.description, strings.no_biography),
                role = ensureString(h.role or h.historical_role, ""),
                importance_in_book = ensureString(h.importance_in_book or h.significance, "Mentioned"),
                context_in_book = ensureString(h.context_in_book or h.context, "Historical")
            })
        end
    end
    data.historical_figures = valid_hists
    
    local locs = data.locations or data.Locations or {}
    local valid_locs = {}
    for _, l in ipairs(locs) do
        if type(l) == "table" then
            table.insert(valid_locs, {
                name = ensureString(l.name or l.place or l.Lugar, "Unknown Place"),
                description = ensureString(l.description or l.desc or l.short_desc, ""),
                importance = ensureString(l.importance or l.significance, "")
            })
        end
    end
    data.locations = valid_locs
    
    data.timeline = data.timeline or data.Timeline or {}
    
    return data
end

function AIHelper:getFallbackStrings()
    return self.prompts and self.prompts.fallback or {}
end

function AIHelper:setAPIKey(p, k)
    if p == "gemini" then
        -- For Gemini, support multiple keys (can be comma or newline separated)
        if k and #k > 0 then
            local keys = {}
            -- Try splitting by newline first, then by comma
            local delimiter = k:find("\n") and "\n" or ","
            for key in string.gmatch(k, "[^" .. delimiter .. "]+") do
                local clean_key = key:gsub("^%s+", ""):gsub("%s+$", "")
                if #clean_key > 0 then
                    table.insert(keys, clean_key)
                end
            end
            if #keys > 0 then
                self.providers.gemini.api_keys = keys
                self.providers.gemini.current_key_index = 1
                self:saveGeminiKeyIndex()
                self:log("AIHelper: Loaded " .. #keys .. " Gemini API keys")
                return true
            end
        end
    else
        -- For other providers (ChatGPT), use single key
        self.providers[p].api_key = k
        return true
    end
    return false
end
function AIHelper:setDefaultProvider(p) self.default_provider = p; return true end

return AIHelper
