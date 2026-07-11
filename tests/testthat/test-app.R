skip_if_not_installed("RSQLite")

test_that("run_app errors when the database file does not exist", {
  expect_error(run_app(tempfile(fileext = ".db")), "Database not found")
})

test_that("run_app sets the db path option and launches the packaged app", {
  path <- tempfile(fileext = ".db")
  con <- make_fixture_db(path)
  DBI::dbDisconnect(con)

  seen <- list()
  testthat::local_mocked_bindings(
    .run_shiny = function(app_dir, ...) {
      seen$app_dir <<- app_dir
      seen$opt <<- getOption("pdf.db.builder.db")
      seen$env <<- Sys.getenv("PDF_DB_BUILDER_DB")
      invisible(NULL)
    }
  )

  run_app(path)

  expect_true(grepl("shiny$", seen$app_dir))
  expect_equal(normalizePath(seen$opt), normalizePath(path))
  expect_equal(normalizePath(seen$env), normalizePath(path))
})

test_that("run_app restores the option and env var afterwards", {
  path <- tempfile(fileext = ".db")
  con <- make_fixture_db(path)
  DBI::dbDisconnect(con)

  testthat::local_mocked_bindings(.run_shiny = function(app_dir, ...) NULL)

  expect_null(getOption("pdf.db.builder.db"))
  run_app(path)
  expect_null(getOption("pdf.db.builder.db"))
  expect_equal(Sys.getenv("PDF_DB_BUILDER_DB"), "")
})
