# Auto-sourced by testthat before tests run. Sources the pipeline code so tests
# can call the helpers and the orchestrator directly. During test_dir() the
# working directory is tests/testthat, so the repo root is two levels up.
.bioc_root <- normalizePath(file.path(getwd(), "..", ".."))

source(file.path(.bioc_root, "scripts", "config.R"))
source(file.path(.bioc_root, "scripts", "dictionary.R"))
source(file.path(.bioc_root, "scripts", "helpers.R"))

.bioc_update <- file.path(.bioc_root, "scripts", "update.R")
if (file.exists(.bioc_update)) source(.bioc_update)

.bioc_bootstrap <- file.path(.bioc_root, "scripts", "bootstrap-from-oldstats.R")
if (file.exists(.bioc_bootstrap)) source(.bioc_bootstrap)

# The descriptions the scripts write unless a test names others, so that a fault
# in the real dictionary.csv cannot reach these tests.
assign("DICTIONARY_CSV", tempfile(fileext = ".csv"), envir = globalenv())
writeLines(c('"table_name","column_name","description","unit","null_means","source"',
             '"bioc_downloads_summary","","One row per package.","","",""'), DICTIONARY_CSV)

fixture_path <- function(...) {
  file.path(.bioc_root, "tests", "testthat", "fixtures", ...)
}

# Shared test fixtures live in a helper-*.R file so they are visible to EVERY
# test file (top-level defs in a test-*.R file are not shared across files).
mk_con <- function(rows) {
  con <- DBI::dbConnect(RSQLite::SQLite(), ":memory:")
  DBI::dbExecute(con, "CREATE TABLE bioc_downloads_monthly
    (package TEXT, category TEXT, date TEXT, n_distinct_ips INTEGER, n_downloads INTEGER)")
  DBI::dbWriteTable(con, "bioc_downloads_monthly", rows, append = TRUE)
  con
}
mk_monthly <- function(date, ips, dl) {
  data.frame(package = "p", category = "software", date = date,
             n_distinct_ips = ips, n_downloads = dl, stringsAsFactors = FALSE)
}

# A fake io backed by local fixture .tab files, exercising the wayback path.
fake_io <- function(tmp, now = as.POSIXct("2026-06-29 06:00:00", tz = "UTC")) {
  cts <- category_tuples()
  # Write one tiny aggregate file per category into tmp/src.
  src <- file.path(tmp, "src"); dir.create(src, recursive = TRUE, showWarnings = FALSE)
  files <- list()
  for (ct in cts) {
    body <- paste(
      "Package\tYear\tMonth\tNb_of_distinct_IPs\tNb_of_downloads",
      "pkgA\t2025\tNov\t10\t100",
      "pkgA\t2025\tDec\t12\t120",
      "pkgA\t2025\tall\t20\t220",
      "pkgA\t2026\tJan\t5\t40",
      "pkgA\t2026\tFeb\t0\t0",     # future placeholder, must be dropped
      "pkgA\t2026\tall\t5\t40",
      sep = "\n")
    f <- file.path(src, gsub("/", "_", category_file(ct)))
    writeLines(body, f)
    files[[category_file(ct)]] <- f
  }
  list(
    release_exists   = function() FALSE,
    release_download = function(pattern, dir) 1L,
    resolve_source   = function() list(
      kind = "wayback",
      capture_month = "2026-02",   # the in-progress month for this snapshot
      source_files = stats::setNames(
        lapply(names(files), function(p) list(hash = "snap1", via = "wayback:snap1")),
        names(files))),
    fetch_sources    = function(paths, dir) stats::setNames(unlist(files[paths]), paths),
    now              = function() now)
}

# A fake io of the oldstats builder.
fake_oldstats_io <- function(tmp, now = as.POSIXct("2026-07-06 12:00:00", tz = "UTC")) {
  cts <- category_tuples()
  src <- file.path(tmp, "src"); dir.create(src, recursive = TRUE, showWarnings = FALSE)
  files <- list()
  for (ct in cts) {
    body <- paste(
      "Package\tYear\tMonth\tNb_of_distinct_IPs\tNb_of_downloads",
      "limma\t2015\tJan\t50\t120",          # a real Bioc package (in roster)
      "limma\t2015\tall\t50\t120",
      "reticulate\t2015\tJan\t900\t4000",   # a CRAN package via the mirror (not in roster)
      "reticulate\t2015\tall\t900\t4000",
      "reticulate\t2025\tMay\t0\t0",        # post-freeze zero placeholder, dropped
      sep = "\n")
    f <- file.path(src, paste0(ct$dir, "_", ct$prefix, "pkg_stats.tab"))
    writeLines(body, f); files[[paste0(ct$dir, "|", ct$prefix)]] <- f
  }
  list(
    bioc_roster    = function() c("limma", "DESeq2", "org.Hs.eg.db"),
    fetch_oldstats = function(dir, file) {
      key <- paste0(dir, "|", sub("pkg_stats.tab$", "", file)); files[[key]]
    },
    now = function() now)
}
