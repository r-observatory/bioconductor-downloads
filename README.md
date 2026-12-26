# Bioconductor Downloads

Monthly download statistics for [Bioconductor](https://bioconductor.org/) packages, covering all four package categories (software, data-annotation, data-experiment, and workflows). The history begins in January 2009. Counts are sourced from the per-category aggregate `.tab` files that Bioconductor publishes under [`/packages/stats/`](https://bioconductor.org/packages/stats/). Data is published as a set of SQLite shard files attached to a single rolling GitHub release tag (`current`).

> [!IMPORTANT]
> **What these numbers mean, and what they do not.**
>
> - **Monthly only.** Bioconductor publishes no daily per-package counts. This is a source constraint, not a pipeline choice. Every row in `bioc_downloads_monthly` represents one calendar month.
> - **Two metrics, one non-additive.** Each month carries `n_downloads` (raw hit count, additive across months) and `n_distinct_ips` (unique source IPs, a bot dampener). Distinct IPs are **not additive across time**: the yearly `all` row is de-duplicated across the whole year and is smaller than the sum of the monthly figures. Never sum `n_distinct_ips` across periods; use the yearly row or the `download_score`.
> - **Download score definition.** Bioconductor's headline metric, `download_score`, is the average number of distinct IPs per month over the trailing 12 complete months, excluding the current (partial) month. Ranks in `bioc_downloads_summary` are computed **within each category** (software, data-annotation, data-experiment, workflows), not across all packages.
> - **Not comparable to `cran-downloads` or `r2u-downloads`.** CRAN counts are daily and from a single mirror. r2u counts are raw apt fetches of `.deb` binaries. Bioconductor stats are monthly, version-agnostic, and cover all package file types combined with no OS, architecture, or country breakdown. Different populations, different methods: do not compare magnitudes.
> - **The current month is partial, and only the year shard holds it.** `bioconductor-recent.db` and the summary stop at the latest complete month, `data_through.monthly` in `manifest.json`. The newest month in the current `bioconductor-YYYY.db`, and that year's row in `bioc_downloads_yearly`, are still counting.
> - **Old months can change.** Bioconductor recomputes its files, and each run that finds a changed file replaces the whole history with what the files say now. To keep the figures you used, keep the file you used.
> - **Canonical package names.** Package names use the canonical Bioconductor case (`DESeq2`, `limma`, `a4Base`). The helper column `package_lower` in the summary table facilitates case-insensitive joins.

## Data Access

All shards live as assets on the [`current` release](https://github.com/r-observatory/bioconductor-downloads/releases/tag/current). Each run uploads only the shards that changed; the rest remain unchanged. The files are plain SQLite databases, not compressed.

### Recent data (last 36 months)

For most use cases this is the only file you need. It contains the rolling 36-month window of `bioc_downloads_monthly` plus the full `bioc_downloads_summary` table.

```bash
gh release download current \
  --repo r-observatory/bioconductor-downloads \
  --pattern "bioconductor-recent.db"
```

```r
url <- "https://github.com/r-observatory/bioconductor-downloads/releases/download/current/bioconductor-recent.db"
download.file(url, "bioconductor-recent.db", mode = "wb")

library(RSQLite)
con <- dbConnect(SQLite(), "bioconductor-recent.db")

# Monthly download series for DESeq2 over the last 12 months
dbGetQuery(con, "
  SELECT date, n_distinct_ips, n_downloads
  FROM bioc_downloads_monthly
  WHERE package = 'DESeq2'
    AND category = 'software'
  ORDER BY date DESC LIMIT 12
")

# Top 20 software packages by download score
dbGetQuery(con, "
  SELECT package, download_score, total_12mo, rank_score
  FROM bioc_downloads_summary
  WHERE category = 'software'
  ORDER BY rank_score LIMIT 20
")

dbDisconnect(con)
```

```python
import urllib.request, sqlite3
url = "https://github.com/r-observatory/bioconductor-downloads/releases/download/current/bioconductor-recent.db"
urllib.request.urlretrieve(url, "bioconductor-recent.db")

con = sqlite3.connect("bioconductor-recent.db")
for row in con.execute("""
    SELECT package, download_score, total_12mo, rank_score
    FROM bioc_downloads_summary
    WHERE category = 'software'
    ORDER BY rank_score LIMIT 10"""):
    print(row)
con.close()
```

### Per-year archives

Each calendar year from 2009 has its own shard:

```bash
gh release download current \
  --repo r-observatory/bioconductor-downloads \
  --pattern "bioconductor-2024.db"
```

### Full history (all years)

```bash
gh release download current \
  --repo r-observatory/bioconductor-downloads \
  --pattern "bioconductor-20*.db"
```

The `package` and `category` keys are consistent across shards, so the years can be stacked. SQLite attaches at most 10 databases at once by default, so read them one after another:

```r
library(RSQLite)
shards <- sort(Sys.glob("bioconductor-20*.db"))
history <- do.call(rbind, lapply(shards, function(shard) {
  con <- dbConnect(SQLite(), shard)
  on.exit(dbDisconnect(con))
  dbGetQuery(con, "
    SELECT date, n_distinct_ips, n_downloads
    FROM bioc_downloads_monthly
    WHERE package = 'limma' AND category = 'software'
    ORDER BY date
  ")
}))
```

### Summary only

For top-package lists, ranks, and trends with the smallest download:

```bash
gh release download current \
  --repo r-observatory/bioconductor-downloads \
  --pattern "bioconductor-summary.db"
```

### Frozen historical archive (bioconductor-oldstats.db)

`bioconductor-oldstats.db` (about 160 MB) is a one-time frozen archive of Bioconductor mirror download logs from 2014 through April 2025, as originally published. It is built once and never updated: the daily pipeline carries its manifest block forward unchanged on every run. The archive covers all four package categories and is stored in three tables described below.

```bash
gh release download current \
  --repo r-observatory/bioconductor-downloads \
  --pattern "bioconductor-oldstats.db"
```

```sql
-- CRAN packages fetched most often through the Bioconductor mirror
SELECT package, total_downloads
  FROM bioc_oldstats_summary
 WHERE origin = 'cran'
 ORDER BY total_downloads DESC
 LIMIT 20;
```

#### `bioc_oldstats_monthly`

Monthly download counts from the oldstats mirror logs. Key `package`, `category`, `date`. Columns: `package` (TEXT), `category` (TEXT), `date` (TEXT, `YYYY-MM-01`), `n_distinct_ips` (INTEGER), `n_downloads` (INTEGER), `origin` (TEXT, `bioc` or `cran`).

#### `bioc_oldstats_yearly`

Yearly aggregates from the oldstats `all` rows. Key `package`, `category`, `year`. Columns: `package` (TEXT), `category` (TEXT), `year` (INTEGER), `n_distinct_ips_year` (INTEGER), `n_downloads_year` (INTEGER), `origin` (TEXT).

#### `bioc_oldstats_summary`

One row per package and category, rolled up over all available years. Key `package`, `category`. Columns: `package` (TEXT), `category` (TEXT), `origin` (TEXT), `total_downloads` (INTEGER), `months_active` (INTEGER), `first_month` (TEXT), `last_month` (TEXT).

#### The `origin` column

Each row carries an `origin` tag of either `bioc` or `cran`. The distinction matters:

`origin = cran` rows are CRAN packages fetched through the Bioconductor mirror. This is a separate measurement from the cranlogs service and from `r-observatory/cran-downloads`: cranlogs counts downloads from the Posit (formerly RStudio) CRAN mirror, while Bioconductor's oldstats records downloads from its own mirror infrastructure. The two counts cover different populations of users and are not duplicates of each other; do not add them together or treat one as a subset of the other.

`origin = bioc` rows include both current Bioconductor packages and packages that have been removed or deprecated since the data was recorded. This means you can query historical download figures for packages that no longer appear in the live Bioconductor roster. The tag is best-effort: roster membership is determined from the Bioconductor VIEWS file and the removed-packages listing at the time the archive was built.

#### Caveat on historical revisions

After this archive was frozen, the live Bioconductor stats source revised approximately 11% of the overlapping historical rows (mostly upward). For packages that are still active in Bioconductor, the live `bioc_downloads_monthly` and `bioc_downloads_yearly` tables are authoritative and should be preferred for any analysis of retained packages. This archive preserves the original figures as published through April 2025, which is the appropriate source when you specifically need the numbers that were originally reported or when you are analyzing packages that have since been removed.

### Manifest

`manifest.json` lists which shards changed in the most recent run, the source kind (`live`, `wayback`, or `frozen`), granularities present, data coverage through date, and freshness timestamps (`last_checked`, `last_changed`). It is the authoritative record of what data is present and where it came from.

```bash
gh release download current \
  --pattern manifest.json \
  --repo r-observatory/bioconductor-downloads
cat manifest.json
```

## Example Queries

### Monthly download series for a package

```sql
SELECT date, n_distinct_ips, n_downloads
  FROM bioc_downloads_monthly
 WHERE package = 'limma'
   AND category = 'software'
 ORDER BY date DESC
 LIMIT 24;
```

### Top packages by download score, within a category

Note that `rank_score` is ranked within each category separately. To compare across categories, sort by `download_score` directly and filter as needed.

```sql
SELECT package, download_score, total_12mo, rank_score, trend
  FROM bioc_downloads_summary
 WHERE category = 'software'
 ORDER BY rank_score
 LIMIT 50;
```

### Trend comparison: faster-growing packages

```sql
SELECT package, download_score, trend
  FROM bioc_downloads_summary
 WHERE category = 'software'
   AND trend IS NOT NULL
 ORDER BY trend DESC
 LIMIT 20;
```

### A note on CRAN vs Bioconductor comparisons

The `n_downloads` figures in this dataset are **not comparable** to CRAN download counts from `r-observatory/cran-downloads`. CRAN's cranlogs are daily counts from a single mirror (the Posit mirror). Bioconductor's counts are monthly, version-agnostic, and reflect all access methods combined.

## Updates

The pipeline looks at Bioconductor's files daily at 06:00 UTC. A new month is complete in the data shortly after it ends. In `manifest.json`:

- `data_through.monthly` is the latest complete month.
- `last_changed` is the last run that found new files, `last_checked` the last run.
- `source_kind` is `live` when the counts came from Bioconductor itself.

The dated releases `2009` to `2026` are single year shards as they stood when they were made. Use `current`.

## Schema

### `bioc_downloads_monthly`

Monthly download counts per package and category. Present in `bioconductor-recent.db` (last 36 months) and in each `bioconductor-YYYY.db` archive. Dates use the first-of-month convention (`YYYY-MM-01`). Future-month zero placeholders are dropped; genuine past zeros are retained.

| Column | Type | Description |
|---|---|---|
| `package` | TEXT | Canonical Bioconductor package name (PK part 1) |
| `category` | TEXT | `software`, `data-annotation`, `data-experiment`, or `workflows` (PK part 2) |
| `date` | TEXT | `YYYY-MM-01`, first of month (PK part 3) |
| `n_distinct_ips` | INTEGER | Unique source IPs that month (non-additive across months) |
| `n_downloads` | INTEGER | Raw download count that month (additive across months) |

### `bioc_downloads_yearly`

Yearly aggregates taken verbatim from the source `all` rows, never recomputed from the monthly figures. Present in each `bioconductor-YYYY.db`. The `n_distinct_ips_year` column reflects year-level de-duplication by Bioconductor; it is smaller than the sum of the monthly `n_distinct_ips` values.

| Column | Type | Description |
|---|---|---|
| `package` | TEXT | Canonical Bioconductor package name (PK part 1) |
| `category` | TEXT | Package category (PK part 2) |
| `year` | INTEGER | Calendar year (PK part 3) |
| `n_distinct_ips_year` | INTEGER | Year-unique distinct IPs from the `all` row; do not sum monthly values |
| `n_downloads_year` | INTEGER | Total downloads for the year from the `all` row; equals the sum of the monthly values |

### `bioc_downloads_summary`

Aggregated statistics per package and category, rebuilt each run. Present in `bioconductor-recent.db` and `bioconductor-summary.db`. All windows are anchored to the latest complete month in the data (not the current calendar date), because the source lags and the current month is partial.

| Column | Type | Description |
|---|---|---|
| `package` | TEXT | Canonical Bioconductor package name (PK part 1) |
| `package_lower` | TEXT | Lowercased helper column for case-insensitive joins |
| `category` | TEXT | Package category (PK part 2) |
| `download_score` | REAL | Mean monthly `n_distinct_ips` over the trailing 12 complete months, excluding the current partial month; Bioconductor's headline metric |
| `total_last_month` | INTEGER | `n_downloads` in the latest complete month |
| `total_12mo` | INTEGER | `n_downloads` summed over the trailing 12 complete months (additive) |
| `rank_score` | INTEGER | Rank by `download_score` within `category` |
| `rank_downloads_12mo` | INTEGER | Rank by `total_12mo` within `category` |
| `trend` | REAL | Percent change: last-3-complete-months downloads vs prior 3 months; `NULL` when the prior window is empty |

### `data_dictionary`

What each table and column means. In `bioconductor-summary.db`, which also goes up again when a description changed, and in the other files from their next rebuild on. The frozen `bioconductor-oldstats.db` gets it only if it is ever built again; its tables are described in the other files.

## How it works

A daily GitHub Actions job (06:00 UTC) probes the canonical Bioconductor stats endpoint and compares per-file content identity against the last run recorded in `manifest.json`. For a live source, identity is the `ETag` and `Last-Modified` HTTP response headers from a HEAD request concatenated as `ETag|Last-Modified`. For a Wayback source, identity is the pinned snapshot timestamp string `wayback:<timestamp>`. When the source is unavailable and a release already exists, the run is a cheap heartbeat that refreshes `last_checked` only. When the source is unavailable and no release exists, the pipeline bootstraps history from pinned Internet Archive snapshots, as it did for the first release during an outage of Bioconductor's stats in 2026. When the source returns and any file changed, the pipeline runs a full rebuild: it fetches all four category files, parses them with base R, splits monthly rows from yearly `all` rows, drops future-month zero placeholders, maps month tokens to `YYYY-MM-01` dates, assembles per-year shards, assembles the rolling 36-month `bioconductor-recent.db`, computes the summary table in SQL, and uploads only the changed shards to the `current` release (with `manifest.json` uploaded last so a crash leaves the prior state intact).

## Attribution

Download statistics are sourced from Bioconductor's published per-category aggregate `.tab` files, produced by the [`Bioconductor/download_stats`](https://github.com/Bioconductor/download_stats) pipeline. This repository provides only the aggregation and packaging into SQLite; the underlying data originates from Bioconductor infrastructure. Please credit the Bioconductor project when using these numbers.

## License

The pipeline code in this repository is proprietary. Copyright (c) 2026 HJJB, LLC. All rights reserved; see [LICENSE](LICENSE). The underlying download statistics originate from Bioconductor; please respect Bioconductor's terms when redistributing.

## Feedback

Found a bug, a wrong number, or a missing package? Report it at [r-observatory/feedback](https://github.com/r-observatory/feedback/issues/new/choose). All feedback about R Observatory, the site, the data, and the pipelines, is tracked in one place.
