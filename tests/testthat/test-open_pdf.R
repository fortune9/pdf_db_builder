test_that(".open_command maps each OS to the right launcher", {
  win <- pdf.db.builder:::.open_command("C:/x/paper.pdf", os = "windows")
  expect_equal(win$command, "cmd")
  expect_true("start" %in% win$args)

  mac <- pdf.db.builder:::.open_command("/x/paper.pdf",
                                        os = "unix", sysname = "Darwin")
  expect_equal(mac$command, "open")

  lin <- pdf.db.builder:::.open_command("/x/paper.pdf",
                                        os = "unix", sysname = "Linux")
  expect_equal(lin$command, "xdg-open")
})

test_that("open_pdf errors when the file does not exist", {
  expect_error(open_pdf(tempfile(fileext = ".pdf")), "PDF not found")
})

test_that("open_pdf dispatches to the launcher without opening a viewer", {
  f <- tempfile(fileext = ".pdf")
  file.create(f)

  captured <- NULL
  testthat::local_mocked_bindings(
    .run_open = function(command, args) {
      captured <<- list(command = command, args = args)
      0L
    }
  )

  expect_true(open_pdf(f))
  expect_false(is.null(captured))
  # On this test host the command is the platform default (open/xdg-open/cmd).
  expect_true(nzchar(captured$command))
})
