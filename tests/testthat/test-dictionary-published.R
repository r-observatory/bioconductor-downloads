# dictionary.csv against the files run_update() and the oldstats builder write.
.dictionary_csv <- file.path(.bioc_root, "dictionary.csv")

# fake_io() with a published release in the folder `store`, or none yet.
# Bioconductor answers, unless `live` is FALSE.
.run <- function(out, store = NULL, dictionary, now = "2026-06-29 06:00:00", live = TRUE, ...) {
  io <- fake_io(withr::local_tempdir(), as.POSIXct(now, tz = "UTC"))
  if (live) {
    source <- io$resolve_source()
    source$kind <- "live"
    io$resolve_source <- function() source
  }
  if (!is.null(store)) {
    io$release_exists <- function() TRUE
    io$release_download <- function(pattern, dir) {
      if (!file.exists(file.path(store, pattern))) return(1L)
      if (file.copy(file.path(store, pattern), dir, overwrite = TRUE)) 0L else 1L
    }
  }
  run_update(io, out, dictionary = dictionary, ...)
}

# A dictionary.csv with one row about the summary table.
.small_dictionary <- function(text, env = parent.frame()) {
  path <- withr::local_tempfile(fileext = ".csv", .local_envir = env)
  writeLines(c('"table_name","column_name","description","unit","null_means","source"',
               sprintf('"bioc_downloads_summary","","%s","","",""', text)), path)
  path
}

# The tables are spread over several files, so each file is compared with the
# rows about its own tables.
.undescribed <- function(files, rows) {
  found <- character()
  problems <- character()
  for (file in files) {
    con <- DBI::dbConnect(RSQLite::SQLite(), file)
    tables <- DBI::dbListTables(con)
    problems <- c(problems, dictionary_problems(con, rows[rows$table_name %in% tables, ]))
    DBI::dbDisconnect(con)
    found <- c(found, tables)
  }
  c(unique(problems), sprintf("%s is described but in no file", setdiff(rows$table_name, found)))
}

.dictionary_of <- function(file) {
  con <- DBI::dbConnect(RSQLite::SQLite(), file)
  on.exit(DBI::dbDisconnect(con))
  if (DBI::dbExistsTable(con, "data_dictionary")) DBI::dbReadTable(con, "data_dictionary")
}

.manifest <- function(dir) jsonlite::read_json(file.path(dir, "manifest.json"))

test_that("every published file describes every table and column", {
  # The daily job sets this: a missing description must not cost the day.
  skip_if(nzchar(Sys.getenv("SKIP_DICTIONARY_TEST")), "SKIP_DICTIONARY_TEST is set")
  out <- withr::local_tempdir()
  changed <- .run(out, dictionary = .dictionary_csv)$changed_shards
  expect_setequal(changed, sprintf("bioconductor-%s.db", c("2025", "2026", "recent", "summary")))
  run_oldstats_bootstrap(fake_oldstats_io(withr::local_tempdir()), out, .dictionary_csv)
  files <- file.path(out, c(changed, "bioconductor-oldstats.db"))
  rows <- read_dictionary(.dictionary_csv)
  expect_equal(.undescribed(files, rows), character(0))
  for (file in files) expect_equal(.dictionary_of(file), rows, info = basename(file))
  expect_equal(.manifest(out)$tables$data_dictionary, nrow(rows))
  expect_equal(.manifest(out)$db_sha256, file_sha256(file.path(out, "bioconductor-summary.db")))
})

test_that("a dictionary that cannot be read is a warning, and the day is published without it", {
  bad <- withr::local_tempfile(fileext = ".csv", lines = '"table_name","description"')
  out <- withr::local_tempdir()
  expect_output(res <- .run(out, dictionary = bad),
                "::warning::data_dictionary not written: .*no column")
  expect_length(res$changed_shards, 4L)
  for (file in res$changed_shards) expect_null(.dictionary_of(file.path(out, file)), info = file)
  expect_named(.manifest(out)$tables, "bioc_downloads_summary")
})

test_that("without new source files, the summary goes up again only when a description changed", {
  store <- withr::local_tempdir()
  first <- .small_dictionary("One row per package.")
  .run(store, dictionary = first)
  before <- .manifest(store)

  out <- withr::local_tempdir()
  res <- .run(out, store, first, now = "2026-06-30 06:00:00")
  expect_length(res$changed_shards, 0L)
  expect_equal(.manifest(out)$db_sha256, before$db_sha256)
  expect_equal(list.files(out, "\\.db$"), character(0))

  # Also on a day when Bioconductor does not answer.
  for (live in c(TRUE, FALSE)) {
    out <- withr::local_tempdir()
    res <- .run(out, store, .small_dictionary("Another text."), now = "2026-07-01 06:00:00", live = live)
    expect_equal(res$changed_shards, "bioconductor-summary.db")
    after <- .manifest(out)
    summary <- file.path(out, "bioconductor-summary.db")
    expect_equal(.dictionary_of(summary)$description, "Another text.")
    expect_equal(after$changed_shards, list("bioconductor-summary.db"))
    expect_equal(after$db_sha256, file_sha256(summary))
    expect_equal(after$db_bytes, file.size(summary))
    expect_equal(after$tables, list(bioc_downloads_summary = 4L, data_dictionary = 1L))
    expect_equal(after$last_checked, "2026-07-01T06:00:00Z")
    expect_equal(after$source_kind, if (live) "live" else "frozen")
    expect_equal(after$live_available, live)
    # No new source files, so the data did not change.
    own <- c("last_checked", "changed_shards", "db_bytes", "db_sha256", "tables",
             "source_kind", "live_available")
    expect_equal(after[setdiff(names(after), own)], before[setdiff(names(before), own)])
  }
})

test_that("a summary that went up without its manifest gets one on the next run", {
  store <- withr::local_tempdir()
  csv <- .small_dictionary("One row per package.")
  .run(store, dictionary = csv)
  manifest <- .manifest(store)
  manifest$db_sha256 <- "old"
  write_manifest(file.path(store, "manifest.json"), manifest)
  out <- withr::local_tempdir()
  expect_equal(.run(out, store, csv)$changed_shards, "bioconductor-summary.db")
  expect_equal(.manifest(out)$db_sha256, file_sha256(file.path(store, "bioconductor-summary.db")))
})

test_that("a run without new source files ends as before when the summary or the dictionary cannot be read", {
  store <- withr::local_tempdir()
  csv <- .small_dictionary("One row per package.")
  .run(store, dictionary = csv)
  before <- .manifest(store)
  bad <- withr::local_tempfile(fileext = ".csv", lines = '"table_name","description"')
  out <- withr::local_tempdir()
  expect_output(res <- .run(out, store, bad), "::warning::data_dictionary not written: .*no column")
  expect_length(res$changed_shards, 0L)
  expect_equal(.manifest(out)$db_sha256, before$db_sha256)

  file.remove(file.path(store, "bioconductor-summary.db"))
  out <- withr::local_tempdir()
  expect_output(res <- .run(out, store, csv),
                "::warning::data_dictionary not written: bioconductor-summary.db could not be downloaded")
  expect_length(res$changed_shards, 0L)
  expect_equal(.manifest(out)$db_sha256, before$db_sha256)
})
