test_that("grobid_alive reports TRUE when the server responds 'true'", {
  testthat::local_mocked_bindings(.http_get = function(url) "true")
  expect_true(grobid_alive("http://localhost:8070"))
})

test_that("grobid_alive reports FALSE on a non-affirmative or failed response", {
  testthat::local_mocked_bindings(.http_get = function(url) "false")
  expect_false(grobid_alive())

  testthat::local_mocked_bindings(
    .http_get = function(url) stop("connection refused")
  )
  expect_false(grobid_alive())
})

test_that("grobid_alive builds the /api/isalive endpoint (trailing slash safe)", {
  seen <- NULL
  testthat::local_mocked_bindings(
    .http_get = function(url) {
      seen <<- url
      "true"
    }
  )
  grobid_alive("http://localhost:8070/")
  expect_equal(seen, "http://localhost:8070/api/isalive")
})

test_that("build_database assembles the correct python invocation", {
  captured <- NULL
  testthat::local_mocked_bindings(
    .run_python = function(python, args) {
      captured <<- list(python = python, args = args)
      0L
    }
  )

  status <- build_database(
    pdf_dir = tempdir(), db_path = "papers.db",
    grobid_url = "http://localhost:8070", python = "python3",
    n = 8, reprocess = TRUE
  )

  expect_equal(status, 0L)
  expect_equal(captured$python, "python3")

  joined <- paste(captured$args, collapse = " ")
  expect_match(joined, "grobid_ingest.py")
  expect_match(joined, "--pdf-dir")
  expect_match(joined, "--db")
  expect_match(joined, "papers.db")
  expect_match(joined, "--grobid-url")
  expect_match(joined, "--n 8")
  expect_match(joined, "--reprocess")
})

test_that("build_database passes optional flags only when supplied", {
  captured <- NULL
  testthat::local_mocked_bindings(
    .run_python = function(python, args) {
      captured <<- paste(args, collapse = " ")
      0L
    }
  )

  build_database(tempdir(), "papers.db")  # defaults: no reprocess/skip/config
  expect_no_match(captured, "--reprocess")
  expect_no_match(captured, "--skip-grobid")
  expect_no_match(captured, "--config")
})
