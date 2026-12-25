test_that("run_oldstats_bootstrap builds the archive DB and tags origin", {
  tmp <- withr::local_tempdir(); out <- file.path(tmp, "out")
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  block <- run_oldstats_bootstrap(fake_oldstats_io(tmp), out)

  path <- file.path(out, "bioconductor-oldstats.db")
  expect_true(file.exists(path))
  con <- DBI::dbConnect(RSQLite::SQLite(), path); on.exit(DBI::dbDisconnect(con))
  m <- DBI::dbGetQuery(con, "SELECT DISTINCT package, origin FROM bioc_oldstats_monthly ORDER BY package")
  expect_equal(m$origin[m$package == "limma"][1], "bioc")
  expect_equal(m$origin[m$package == "reticulate"][1], "cran")
  # The 2025-05 zero placeholder was dropped; only 2015-01 remains per package.
  dates <- DBI::dbGetQuery(con, "SELECT DISTINCT date FROM bioc_oldstats_monthly")$date
  expect_equal(dates, "2015-01-01")

  expect_equal(block$frozen_through, "2015-01-01")
  expect_true(block$origin_counts$bioc >= 1)
  expect_true(block$origin_counts$cran >= 1)
})
