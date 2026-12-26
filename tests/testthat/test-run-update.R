test_that("run_update bootstraps shards, recent, summary, and manifest from source", {
  tmp <- withr::local_tempdir(); out <- file.path(tmp, "out")
  res <- run_update(fake_io(tmp), out)

  expect_true(file.exists(file.path(out, "bioconductor-2025.db")))
  expect_true(file.exists(file.path(out, "bioconductor-2026.db")))
  expect_true(file.exists(file.path(out, "bioconductor-recent.db")))
  expect_true(file.exists(file.path(out, "bioconductor-summary.db")))
  expect_true(file.exists(file.path(out, "manifest.json")))

  con <- DBI::dbConnect(RSQLite::SQLite(), file.path(out, "bioconductor-2026.db"))
  on.exit(DBI::dbDisconnect(con))
  m <- DBI::dbGetQuery(con, "SELECT * FROM bioc_downloads_monthly ORDER BY date")
  # 2026-02 future placeholder dropped, only 2026-01 remains per category.
  expect_equal(unique(m$date), "2026-01-01")
  expect_equal(length(unique(m$category)), 4L)

  man <- jsonlite::fromJSON(file.path(out, "manifest.json"), simplifyVector = FALSE)
  expect_equal(man$source_kind, "wayback")
  expect_equal(man$granularities[[1]], "monthly")
  expect_equal(man$data_through$monthly, "2026-01")
  expect_true("bioconductor-summary.db" %in% unlist(man$changed_shards))
})

test_that("run_update heartbeats when nothing changed", {
  tmp <- withr::local_tempdir(); out <- file.path(tmp, "out")
  io <- fake_io(tmp)
  run_update(io, out)                       # first run builds
  res2 <- run_update(io, out)               # second run: same hashes -> heartbeat
  expect_length(res2$changed_shards, 0L)
  man <- jsonlite::fromJSON(file.path(out, "manifest.json"), simplifyVector = FALSE)
  expect_equal(length(man$changed_shards), 0L)
})

test_that("run_update carries forward a prior oldstats manifest block", {
  tmp <- withr::local_tempdir(); out <- file.path(tmp, "out")
  io <- fake_io(tmp)
  run_update(io, out)  # first build writes manifest.json
  # Simulate a prior oldstats block on the release manifest.
  man_path <- file.path(out, "manifest.json")
  man <- jsonlite::fromJSON(man_path, simplifyVector = FALSE)
  man$oldstats <- list(frozen_through = "2025-04-01", rows = 999L)
  write_manifest(man_path, man)
  # A second run (forced full rebuild) must preserve the oldstats block.
  run_update(io, out, force_full = TRUE)
  man2 <- jsonlite::fromJSON(man_path, simplifyVector = FALSE)
  expect_equal(man2$oldstats$frozen_through, "2025-04-01")
  expect_equal(man2$oldstats$rows, 999L)
})

test_that("the pinned copies start a history and never replace one", {
  tmp <- withr::local_tempdir(); out <- file.path(tmp, "out")
  live <- fake_io(tmp)
  copies <- live$resolve_source()
  live$resolve_source <- function() list(kind = "live", capture_month = "2026-02",
    source_files = lapply(copies$source_files, function(s) list(hash = "etag|date", via = "live")))
  run_update(live, out)
  before <- jsonlite::fromJSON(file.path(out, "manifest.json"), simplifyVector = FALSE)

  outage <- fake_io(tmp)
  outage$release_exists <- function() TRUE
  outage$release_download <- function(...) 0L
  outage$fetch_sources <- function(...) stop("nothing may be fetched")
  res <- run_update(outage, out)
  expect_length(res$changed_shards, 0L)
  expect_equal(res$manifest$source_kind, "frozen")
  expect_false(res$manifest$live_available)
  # The next run that reaches Bioconductor compares with what is published.
  expect_equal(res$manifest$source_files, before$source_files)
  expect_equal(res$manifest$shards, before$shards)
  expect_match(readLines(file.path(out, "release_notes.md")), "source unreachable", all = FALSE)

  expect_error(run_update(outage, out, force_full = TRUE), "no address answers")
})
