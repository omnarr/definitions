# Omnarr Indexers

Community-maintained indexer definitions and parsing rules for [Omnarr](https://github.com/omnarr/omnarr).

Custom formats and quality profiles are **not** kept here. Omnarr reads those straight from
[TRaSH-Guides/Guides](https://github.com/TRaSH-Guides/Guides), which is registered as a
repository out of the box — a vendored copy would only go stale.

Omnarr syncs this repository automatically on startup and every 6 hours. You can also trigger a manual sync from **Settings → Repositories**.

---

## Repository Layout

```
indexers/                      # Cardigann indexer definitions (YAML)
parsing/
  episode-numbering.yml        # reading season/episode numbers out of filenames
  release-attributes.yml       # resolution, source, codec, audio, HDR, group, flags
  quality-tiers.yml            # how those attributes rank against each other
  scoring.yml                  # weights, modifiers, thresholds
  media-files.yml              # importable containers and the sample-size floor
naming/
  templates.yml                # library layout templates
```

---

## Indexer Definitions

Each `.yml` file in `definitions/` is a [Cardigann](https://github.com/cardigann/cardigann)-compatible indexer definition. These describe how Omnarr communicates with torrent trackers — login flows, search queries, and result parsing.

### Definition Format

```yaml
id: example-tracker
name: Example Tracker
description: "A sample tracker definition"
language: en-US
type: private            # private | public | semi-private
links:
  - https://example.com

settings:
  - name: username
    type: text
    label: Username
  - name: password
    type: password
    label: Password

caps:
  categorymappings:
    - { id: 1, cat: Movies, desc: "Movies" }
  modes:
    search: [q]
    movie-search: [q, imdbid]

login:
  path: login.php
  method: post
  inputs:
    username: "{{ .Config.username }}"
    password: "{{ .Config.password }}"

search:
  paths:
    - path: browse.php
  rows:
    selector: table.torrents > tbody > tr
  fields:
    title:
      selector: a.torrent-name
    download:
      selector: a[href*="download"]
      attribute: href
    size:
      selector: td:nth-child(5)
    seeders:
      selector: td:nth-child(6)
    leechers:
      selector: td:nth-child(7)
```

### Lua Scripting

For trackers that need logic beyond what YAML selectors can express, definitions can embed a Lua script via the `script` field. The Lua engine has access to HTTP helpers, DOM parsing, and the tracker's configuration — useful for API-based trackers, custom authentication flows, or complex result extraction.

```yaml
id: api-tracker
name: API Tracker
script: |
  function search(query, categories)
    local resp = http.get(config.links[1] .. "/api/search", {
      query = { q = query.q, apikey = config.apikey }
    })
    local data = json.decode(resp.body)
    local results = {}
    for _, item in ipairs(data.results) do
      table.insert(results, {
        title    = item.name,
        download = item.download_url,
        size     = item.size,
        seeders  = item.seeders,
        leechers = item.leechers,
      })
    end
    return results
  end
```

---

## TRaSH Guide Presets

The `docs/json/` directory contains quality profile presets and custom format definitions sourced from [TRaSH Guides](https://trash-guides.info). These let you apply curated quality profiles to Omnarr with a single click.

### Custom Formats (`docs/json/radarr/cf/`)

Each JSON file defines a custom format with scoring rules:

```json
{
  "trash_id": "820b09bb9acbfde9c35c71e0e565dad8",
  "trash_scores": { "default": 50 },
  "name": "1080p",
  "specifications": [
    {
      "name": "1080p",
      "implementation": "ResolutionSpecification",
      "negate": false,
      "required": true,
      "fields": { "value": 1080 }
    }
  ]
}
```

Supported specification types:

| Implementation | Matches on |
|---|---|
| `ReleaseTitleSpecification` | Release title regex |
| `ResolutionSpecification` | Video resolution |
| `SourceSpecification` | Media source (BluRay, WEB-DL, etc.) |
| `QualityModifierSpecification` | Quality modifier (Remux, etc.) |
| `ReleaseGroupSpecification` | Release group name |
| `IndexerFlagSpecification` | Indexer flags |

### Quality Profiles (`docs/json/radarr/quality-profiles/`)

Each JSON file defines a complete quality profile preset — quality tier ordering, cutoff, upgrade rules, and which custom formats to apply with their scores. Apply these from **Settings → Quality Profiles → Import Preset** in the Omnarr UI.

Available presets include:

- **HD Bluray + WEB** — 720p/1080p Bluray and WEB sources
- **Remux + WEB 1080p / 2160p** — highest quality at each resolution
- **UHD Bluray + WEB** — 4K Bluray and WEB sources
- **SQP 1–5** — Size Quality Profiles (bandwidth-conscious tiers)
- **Anime Remux 1080p** — anime-optimised profile
- Language-specific variants (French, German)

---

## Adding Custom Repositories

Omnarr supports multiple definition repositories. Add your own via **Settings → Repositories → Add Repository** with any Git URL. Definitions from later repositories override earlier ones by ID, so you can fork this repo and customise specific trackers without losing upstream updates.

---

## Contributing

1. Fork this repository
2. Add or modify definitions/presets
3. Submit a pull request

For indexer definitions, test against the target tracker before submitting. For TRaSH presets, follow the [TRaSH Guides JSON schema](https://trash-guides.info).

## License

[MIT](LICENSE)
