# Shiny app for pdf.db.builder. Launched by pdf.db.builder::run_app(), which
# sets the database path via the `pdf.db.builder.db` option (falling back to the
# PDF_DB_BUILDER_DB environment variable for direct/development launches).

library(shiny)
library(DT)

db_path <- getOption("pdf.db.builder.db", Sys.getenv("PDF_DB_BUILDER_DB", ""))
if (!nzchar(db_path)) {
  stop("No database configured. Launch with pdf.db.builder::run_app('papers.db').")
}

con <- pdf.db.builder::pdfdb_connect(db_path)
onStop(function() DBI::dbDisconnect(con))

ui <- fluidPage(
  titlePanel("PDF paper search"),
  fluidRow(
    column(
      9,
      textInput(
        "q", NULL,
        placeholder = "Search title, abstract or authors…",
        width = "100%"
      )
    ),
    column(
      3,
      actionButton(
        "open", "Open selected PDF",
        class = "btn-primary", width = "100%"
      )
    )
  ),
  DT::DTOutput("results"),
  tags$h4("Abstract / match"),
  tags$div(
    style = "white-space: pre-wrap; padding: 8px; background: #f7f7f7; border-radius: 4px;",
    textOutput("abstract")
  )
)

server <- function(input, output, session) {
  results <- reactive({
    pdf.db.builder::search_papers(con, input$q, limit = 200)
  })

  output$results <- DT::renderDT(
    {
      df <- results()
      df[, c("title", "year", "authors", "journal"), drop = FALSE]
    },
    selection = "single",
    rownames = FALSE,
    options = list(pageLength = 15, scrollX = TRUE),
    colnames = c("Title", "Year", "Authors", "Journal")
  )

  selected_row <- reactive({
    i <- input$results_rows_selected
    if (length(i) == 0) {
      return(NULL)
    }
    results()[i, , drop = FALSE]
  })

  output$abstract <- renderText({
    row <- selected_row()
    if (is.null(row)) {
      return("Select a row to see its abstract / match snippet.")
    }
    snippet <- row$snippet
    if (is.null(snippet) || is.na(snippet) || !nzchar(snippet)) {
      "(No abstract captured for this paper.)"
    } else {
      snippet
    }
  })

  observeEvent(input$open, {
    row <- selected_row()
    if (is.null(row)) {
      showNotification("Select a paper first.", type = "warning")
      return()
    }
    tryCatch(
      pdf.db.builder::open_pdf(row$filepath),
      error = function(e) showNotification(conditionMessage(e), type = "error")
    )
  })
}

shinyApp(ui, server)
