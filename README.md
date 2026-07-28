# Omnarr Definitions

Indexer definitions and parsing rules for [Omnarr](https://github.com/omnarr/omnarr).

Omnarr syncs this repository on startup and every 6 hours. You can also trigger a sync from
**Settings → Repositories**.

Everything here is data, not code: adding a tracker, teaching the parser a naming convention a
release group invented last week, or retuning how releases are ranked all happen by editing a file
in this repository and waiting for the next sync. No new Omnarr build required.

---

## Repository Layout

```
indexers/                      # Cardigann indexer definitions (YAML)
parsing/
  episode-numbering.yml        # reading season/episode numbers out of filenames
  release-attributes.yml       # resolution, source, codec, audio, HDR, group, flags
  quality-tiers.yml            # how those attributes rank against each other
  scoring.yml                  # weights, modifiers, thresholds, size bounds
  media-files.yml              # importable containers and the sample-size floor
  custom-format-vocabulary.yml # what the numeric ids in TRaSH custom formats mean
naming/
  templates.yml                # library layout templates
```

### What is *not* here

Custom formats and quality profiles. Omnarr reads those straight from
[TRaSH-Guides/Guides](https://github.com/TRaSH-Guides/Guides), which it registers as a repository
out of the box (disabled until you switch it on). A copy kept here would only go stale.

---

## Indexer Definitions

Each `.yml` file in `indexers/` is a [Cardigann](https://github.com/cardigann/cardigann)-compatible
indexer definition, describing how Omnarr talks to a tracker — login flow, search queries, and how
to read results out of the response.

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
    tv-search: [q, season, ep]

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

For trackers that need logic beyond what YAML selectors can express, a definition can embed a Lua
script via the `script` field. The Lua engine has HTTP helpers, DOM parsing and access to the
tracker's configuration — useful for API-based trackers, unusual authentication, or result
extraction that selectors can't reach.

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

## Parsing Rules

The files under `parsing/` and `naming/` hold everything Omnarr needs to read a release name, decide
how good it is, and file it in the library. Each is documented inline; the short version:

| File | Decides |
|---|---|
| `episode-numbering.yml` | which episode a downloaded file is — `SxxExx`, `1x05`, and the bare running numbers anime releases use |
| `release-attributes.yml` | what a release *is* — resolution, source, codec, audio, HDR, group, PROPER/REPACK/… |
| `quality-tiers.yml` | how much better BluRay is than WEBRip, 2160p than 1080p, Atmos than AAC |
| `scoring.yml` | how those combine into one number, plus penalties and plausible size ranges |
| `media-files.yml` | which containers count as video, and the floor that separates an episode from a sample |
| `custom-format-vocabulary.yml` | what the numeric source, modifier, release-type and language ids in TRaSH Guides custom formats refer to |
| `naming/templates.yml` | the folder and file names written into the library |

### Movies and series

The rules cover both. Where the two differ, the file says so explicitly rather than assuming a film:

- **`scoring.yml`** gives separate size bounds for a film, a single episode and a season pack.
  Omnarr picks the range from the library's media type and the release title — a season pack is a
  series release naming a season with no episode, or one marked `COMPLETE`. Judging a 200 MB episode
  against a film's floor would penalise it for being exactly the size an episode should be.
- **`episode-numbering.yml`** is series-only by nature, and covers both the scene convention
  (`S02E05`) and the anime one (`Show II - 13`), including numbering that runs within a season and
  numbering that runs across the whole series.
- **`naming/templates.yml`** has separate templates for films and for series folders, seasons and
  episodes.

### Validation

Every file is checked when it loads. A pattern that won't compile, a value the application doesn't
recognise, weights that can't produce a usable score, an empty container list — each is rejected
with the previously loaded rules left in force. A broken definition can't disarm a stage of the
pipeline; it just doesn't take effect, and the reason is logged.

A rule file is the **whole** rule set for its area, not a patch over the defaults. Ship a
`scoring.yml` and it replaces scoring entirely, so include every section.

### A trap worth knowing

Go's regexp `\b` is an **ASCII** word boundary — it never matches next to a non-ASCII letter. A
pattern like `\bБлюрей\b` will silently never match. Anchor non-Latin tokens some other way, or
leave them unanchored. The `tv-dash-number` pattern in `episode-numbering.yml` anchors on the dash
for exactly this reason.

---

## Adding Your Own Repository

Omnarr supports multiple definition repositories. Add one via **Settings → Repositories → Add
Repository** with any Git URL. Later repositories override earlier ones by ID, so you can fork this
one and change specific trackers or rules without losing upstream updates to the rest.

Repositories that carry far more than Omnarr reads can restrict their checkout to the paths that
matter, which is how the TRaSH Guides repository is fetched as 2 MB rather than 72 MB.

---

## Contributing

1. Fork this repository
2. Add or modify a definition or rule file
3. Submit a pull request

Test an indexer definition against the tracker before submitting. For parsing rules, check the
change against real release names — these run against every release Omnarr sees, and a pattern that
fires wrongly is worse than one that doesn't fire at all.

## License

[MIT](LICENSE)
