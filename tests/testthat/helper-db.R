# Build an in-memory (or on-disk) SQLite database matching the schema created by
# inst/python/grobid_ingest.py, populated with a couple of fixture papers.
make_fixture_db <- function(path = ":memory:") {
  con <- DBI::dbConnect(RSQLite::SQLite(), path)

  DBI::dbExecute(con, "
    CREATE TABLE papers (
      id INTEGER PRIMARY KEY,
      filepath TEXT UNIQUE NOT NULL,
      filename TEXT, title TEXT, authors TEXT, year INTEGER,
      abstract TEXT, doi TEXT, journal TEXT,
      file_mtime REAL, grobid_status TEXT, ingested_at TEXT
    )")
  DBI::dbExecute(con, "
    CREATE VIRTUAL TABLE papers_fts USING fts5(
      title, abstract, authors, content='papers', content_rowid='id')")
  DBI::dbExecute(con, "
    CREATE TRIGGER papers_ai AFTER INSERT ON papers BEGIN
      INSERT INTO papers_fts(rowid, title, abstract, authors)
      VALUES (new.id, new.title, new.abstract, new.authors);
    END")

  add <- function(fp, title, authors, year, abstract, journal, ingested) {
    DBI::dbExecute(
      con,
      "INSERT INTO papers(filepath, filename, title, authors, year, abstract,
                          doi, journal, file_mtime, grobid_status, ingested_at)
       VALUES (?,?,?,?,?,?,?,?,?,?,?)",
      params = list(fp, basename(fp), title, authors, year, abstract,
                    NA, journal, 1, "ok", ingested)
    )
  }

  add("/papers/a.pdf", "Absolute methylation inference from MeDIP-seq",
      "Jane Doe; R. Smith", 2019L,
      "We present a method for absolute methylation of CpG islands.",
      "Bioinformatics", "2024-01-01T00:00:00")
  add("/papers/b.pdf", "Deep learning for microscopy imaging",
      "John Roe", 2021L,
      "Neural networks applied to fluorescence microscopy.",
      "Nature Methods", "2024-01-02T00:00:00")

  con
}
