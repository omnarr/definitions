-- anidub.lua
-- Lua script for Anidub anime tracker
-- Two-phase parsing: search page → individual show pages → extract torrents

-- Map URL path prefixes to tracker category IDs
local category_map = {
    {"/anime_tv/full",          "14"},
    {"/anime_tv/anime_ongoing", "10"},
    {"/anime_tv/shonen",        "11"},
    {"/anime_tv",               "2"},
    {"/xxx",                    "13"},
    {"/manga",                  "15"},
    {"/ost",                    "16"},
    {"/podcast",                "17"},
    {"/anime_movie",            "3"},
    {"/anime_ova/anime_ona",    "5"},
    {"/anime_ova",              "4"},
    {"/dorama/japan_dorama",    "6"},
    {"/dorama/korea_dorama",    "7"},
    {"/dorama/china_dorama",    "8"},
    {"/dorama",                 "9"},
    {"/anons_ongoing",          "12"},
}

-- Map quality tab IDs to human-readable quality strings
local quality_map = {
    tv720  = "HDTV 720p",
    tv1080 = "HDTV 1080p",
    bd720  = "BDRip 720p",
    bd1080 = "BDRip 1080p",
    hwp    = "SDTV",
}

local function get_category_for_path(path)
    for _, entry in ipairs(category_map) do
        local prefix = entry[1]
        if string.sub(path, 1, #prefix) == prefix then
            return tonumber(entry[2]) or 0
        end
    end
    return 0
end

local function get_quality(quality_id)
    if not quality_id or quality_id == "" then
        return nil
    end
    local q = string.lower(quality_id)
    return quality_map[q] or string.upper(quality_id)
end

function login(http, settings)
    -- GET main page first for cookies
    local resp = http.get("/")
    if not resp then
        return false, "failed to fetch main page"
    end

    -- POST login
    local login_resp = http.post_form("/index.php", {
        login_name     = settings.username,
        login_password = settings.password,
        login          = "submit",
    })

    if not login_resp then
        return false, "login POST failed"
    end

    if login_resp.status >= 400 then
        return false, "login returned HTTP " .. login_resp.status
    end

    -- Check for logout link (indicates successful login)
    local m = re.match("action=logout", login_resp.body)
    if not m then
        local doc = html.parse(login_resp.body)
        local err_el = doc:find("#content .berror .berror_c")
        local err_msg = err_el:text()
        if err_msg and err_msg ~= "" then
            return false, "Anidub: " .. err_msg
        end
        return false, "login failed"
    end

    return true
end

function search(http, query, categories, settings)
    local results = {}

    -- Build request
    local resp
    if query and query ~= "" then
        -- Strip season/episode numbers from search (breaks Anidub search)
        local clean_query = re.replace("[SsEe]?\\d{1,4}$", query, "")
        clean_query = util.trim(clean_query)

        resp = http.post_form("/index.php?do=search", {
            ["do"]           = "search",
            subaction        = "search",
            search_start     = "1",
            full_search      = "1",
            result_from      = "1",
            story            = clean_query,
            titleonly         = "3",
            searchuser       = "",
            replyless        = "0",
            replylimit       = "0",
            searchdate       = "0",
            beforeafter      = "after",
            sortby           = "",
            resorder         = "desc",
            showposts        = "1",
            ["catlist[]"]    = "0",
        })
    else
        -- RSS mode: fetch main page
        resp = http.get("/")
    end

    if not resp or resp.status >= 400 then
        return results
    end

    local doc = html.parse(resp.body)

    -- Find links to individual show pages
    local links = doc:find(".searchitem > h3 > a[href], #dle-content > .story > .story_h > .lcol > h2 > a[href]")

    if links:length() == 0 then
        return results
    end

    -- Visit each show page to extract torrent details
    links:each(function(i, link_el)
        local show_url = link_el:attr("href")
        if not show_url then return end

        -- Extract path for category mapping
        local path_match = re.match("https?://[^/]+(/.+)", show_url)
        local url_path = ""
        if path_match then
            url_path = path_match[2]
        end
        local cat = get_category_for_path(url_path)

        -- Fetch the show page
        local page_resp = http.get(show_url)
        if not page_resp or page_resp.status >= 400 then
            return
        end

        local page_doc = html.parse(page_resp.body)

        -- Get base title
        local title_el = page_doc:find("#news-title")
        local base_title = ""
        if title_el:length() > 0 then
            base_title = util.trim(title_el:text())
        end
        if base_title == "" then return end

        -- Get publish date from .story_inf > li:nth-child(2)
        local date = ""
        local date_el = page_doc:find(".story_inf > li:nth-child(2)")
        if date_el:length() > 0 then
            local date_text = util.trim(date_el:text())
            -- Extract date portion (after label text)
            local date_match = re.match("(\\d{1,2}-\\d{2}-\\d{4})", date_text)
            if date_match then
                date = util.parse_date(date_match[2]) or ""
            end
        end

        -- Each show page can have multiple torrent tabs
        local tabs = page_doc:find("#tabs .torrent_c > div")
        tabs:each(function(j, tab)
            -- Get torrent ID from element ID (format: torrent_{id}_info)
            local tab_id = tab:attr("id")
            if not tab_id then return end
            local id_match = re.match("torrent_(\\d+)_info", tab_id)
            if not id_match then return end
            local torrent_id = id_match[2]

            -- Get quality from parent element ID
            local parent = tab:find(":scope")
            local parent_id = parent:attr("id") or ""
            local quality = get_quality(parent_id)

            -- Build title with quality
            local title = base_title
            if quality then
                title = title .. " [" .. quality .. "]"
            end

            -- Size
            local size = 0
            local size_el = tab:find(".list.down > .red")
            if size_el:length() > 0 then
                size = util.parse_size(size_el:text())
            end

            -- Seeders
            local seeders = 0
            local seed_el = tab:find(".list.down > .li_distribute_m")
            if seed_el:length() > 0 then
                seeders = tonumber(seed_el:text()) or 0
            end

            -- Leechers
            local leechers = 0
            local leech_el = tab:find(".list.down > .li_swing_m")
            if leech_el:length() > 0 then
                leechers = tonumber(leech_el:text()) or 0
            end

            table.insert(results, {
                title    = title,
                details  = show_url,
                download = "/engine/download.php?id=" .. torrent_id,
                size     = size,
                seeders  = seeders,
                leechers = leechers,
                date     = date,
                category = cat,
            })
        end)
    end)

    return results
end
