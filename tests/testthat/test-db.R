skip_if_not_installed("RSQLite")

test_that("pdfdb_connect errors on a missing database file", {
  expect_error(pdfdb_connect(tempfile(fileext = ".db")), "Database not found")
})

test_that("pdfdb_connect opens an existing database file", {
  path <- tempfile(fileext = ".db")
  con <- make_fixture_db(path)
  DBI::dbDisconnect(con)

  con2 <- pdfdb_connect(path)
  on.exit(DBI::dbDisconnect(con2))
  expect_s4_class(con2, "SQLiteConnection")
  expect_equal(DBI::dbGetQuery(con2, "SELECT COUNT(*) n FROM papers")$n, 2L)
})

test_that("search_papers returns ranked full-text matches", {
  con <- make_fixture_db()
  on.exit(DBI::dbDisconnect(con))

  res <- search_papers(con, "methylation")
  expect_equal(nrow(res), 1L)
  expect_match(res$title, "methylation", ignore.case = TRUE)
  expect_true(all(c("id", "title", "authors", "year", "journal",
                    "filepath", "snippet") %in% names(res)))
})

test_that("search_papers matches on abstract and authors too", {
  con <- make_fixture_db()
  on.exit(DBI::dbDisconnect(con))

  expect_equal(nrow(search_papers(con, "microscopy")), 1L)  # abstract + title
  expect_equal(nrow(search_papers(con, "Roe")), 1L)          # authors
})

test_that("search_papers returns no rows for a non-matching query", {
  con <- make_fixture_db()
  on.exit(DBI::dbDisconnect(con))

  expect_equal(nrow(search_papers(con, "proteomics")), 0L)
})

test_that("empty or punctuation-only queries fall back to list_all", {
  con <- make_fixture_db()
  on.exit(DBI::dbDisconnect(con))

  expect_equal(nrow(search_papers(con, "")), 2L)
  expect_equal(nrow(search_papers(con, "   ")), 2L)
  expect_equal(nrow(search_papers(con, "!!!")), 2L)  # would break raw MATCH
})

test_that("list_all orders by most recently ingested", {
  con <- make_fixture_db()
  on.exit(DBI::dbDisconnect(con))

  res <- list_all(con)
  expect_equal(res$filepath[1], "/papers/b.pdf")  # ingested 2024-01-02
})
