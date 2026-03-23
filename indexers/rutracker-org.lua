-- rutracker-org.lua
-- Lua script for RuTracker.org indexer
-- Handles: windows-1251 encoding, form-based login, HTML parsing

-- Encode a form table as application/x-www-form-urlencoded in a specific charset.
-- RuTracker requires windows-1251 encoded form data.
local function encode_form(params, charset)
    local parts = {}
    for k, v in pairs(params) do
        -- Encode key and value to target charset, then URL-encode
        local enc_k = encoding.encode(k, charset)
        local enc_v = encoding.encode(v, charset)
        table.insert(parts, url.encode(enc_k) .. "=" .. url.encode(enc_v))
    end
    return table.concat(parts, "&")
end

function login(http, settings)
    -- GET login page first (for cookies)
    local resp = http.get("/forum/login.php")
    if not resp then
        return false, "failed to fetch login page"
    end

    -- POST credentials encoded in windows-1251 (RuTracker requirement)
    local form_body = encode_form({
        login_username = settings.username,
        login_password = settings.password,
        login          = "Login",
        redirect       = "index.php",
    }, "windows-1251")

    local login_resp = http.post_raw(
        "/forum/login.php",
        form_body,
        "application/x-www-form-urlencoded",
        { Referer = "https://rutracker.org/forum/login.php" }
    )

    if not login_resp then
        return false, "login POST failed"
    end

    if login_resp.status >= 400 then
        return false, "login returned HTTP " .. login_resp.status
    end

    -- Decode response to check for logged-in indicator
    local body = encoding.decode(login_resp.body, "windows-1251")
    if not body then
        body = login_resp.body
    end

    local body_len = string.len(body)

    -- Check for successful login
    local m = re.match('logged-in-username', body)
    if not m then
        -- Try to extract error message from RuTracker
        local err_doc = html.parse(body)
        local err_el = err_doc:find("h4.warnColor1, div.msg-main")
        local err_msg = err_el:text()
        if err_msg and err_msg ~= "" then
            return false, "RuTracker: " .. err_msg
        end

        return false, "login failed (status=" .. login_resp.status .. ")"
    end

    return true
end

function search(http, query, categories, settings)
    local results = {}

    -- Build search URL
    local search_url = "/forum/tracker.php"
    local params = {}

    -- Process search term: replace non-alphanumeric with %
    local search_term = query
    if search_term and search_term ~= "" then
        search_term = re.replace("[^a-zA-Zа-яА-ЯёЁ0-9]+", search_term, "%")
    end

    -- RuTracker requires windows-1251 encoded search terms in the URL
    if search_term and search_term ~= "" then
        local encoded_term = encoding.encode(search_term, "windows-1251")
        table.insert(params, "nm=" .. url.encode(encoded_term))
    else
        table.insert(params, "nm=")
    end

    -- Add category filters
    if categories and #categories > 0 then
        local cat_parts = {}
        for _, cat in ipairs(categories) do
            table.insert(cat_parts, tostring(cat))
        end
        -- RuTracker uses f= with comma-separated category IDs
        table.insert(params, "f=" .. table.concat(cat_parts, ","))
    end

    local full_url = search_url .. "?" .. table.concat(params, "&")

    local resp = http.get(full_url)
    if not resp then
        return results
    end

    if resp.status >= 400 then
        return results
    end

    -- Decode windows-1251 response to UTF-8
    local body = encoding.decode(resp.body, "windows-1251")
    if not body then
        body = resp.body
    end

    -- Parse HTML
    local doc = html.parse(body)
    local rows = doc:find("table#tor-tbl > tbody > tr")

    rows:each(function(i, row)
        -- Skip rows without download link (awaiting moderation)
        local dl_link = row:find("td.tor-size > a.tr-dl")
        if dl_link:length() == 0 then
            return
        end

        -- Title and details link
        local title_el = row:find("td.t-title-col > div.t-title > a.tLink")
        if title_el:length() == 0 then
            return
        end

        local title = util.trim(title_el:text())
        local details_href = title_el:attr("href") or ""

        -- Download URL
        local dl_href = dl_link:attr("href") or ""

        -- Size (from data attribute, in bytes)
        local size_el = row:find("td.tor-size")
        local size = 0
        if size_el:length() > 0 then
            local size_attr = size_el:attr("data-ts_text")
            if size_attr then
                size = tonumber(size_attr) or 0
            end
        end

        -- Seeders
        local seeders = 0
        local seed_el = row:find("td:nth-child(7) b")
        if seed_el:length() > 0 then
            local seed_text = seed_el:text()
            if seed_text and not string.find(seed_text, "дн") then
                seeders = tonumber(seed_text) or 0
            end
        end

        -- Leechers
        local leechers = 0
        local leech_el = row:find("td:nth-child(8)")
        if leech_el:length() > 0 then
            leechers = tonumber(leech_el:text()) or 0
        end

        -- Publish date (unix timestamp from data attribute)
        local date = ""
        local date_el = row:find("td:nth-child(10)")
        if date_el:length() > 0 then
            local ts = date_el:attr("data-ts_text")
            if ts then
                date = util.parse_date(ts)
                if not date then
                    date = ""
                end
            end
        end

        -- Category
        local cat = 0
        local forum_el = row:find("td.f-name-col > div.f-name > a")
        if forum_el:length() > 0 then
            local forum_href = forum_el:attr("href") or ""
            local cat_match = re.match("[?&]f=(%d+)", forum_href)
            if cat_match then
                cat = tonumber(cat_match[2]) or 0
            end
        end

        -- Apply cyrillic stripping if configured
        if settings.stripcyrillic == "true" then
            title = re.replace("[а-яА-ЯёЁ]+", title, "")
            title = re.replace("\\s+", util.trim(title), " ")
        end

        -- Add RUS suffix if configured
        if settings.addrussiantotitle == "true" then
            title = title .. " RUS"
        end

        table.insert(results, {
            title    = title,
            details  = "/forum/" .. details_href,
            download = "/forum/" .. dl_href,
            size     = size,
            seeders  = seeders,
            leechers = leechers,
            date     = date,
            category = cat,
        })
    end)

    return results
end
