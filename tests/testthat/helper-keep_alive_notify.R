# Offline harness that executes the keep-alive notify job's shell.

issue_json <- function(numbers, titles) {
  items <- sprintf('{"number":%d,"title":"%s"}', as.integer(numbers), titles)
  paste0("[", paste(items, collapse = ","), "]")
}

run_keep_alive_notify <- function(responses, probe_result = "failure") {
  lines <- keep_alive_workflow()$lines
  script_text <- workflow_step_script(
    lines, "Open or update the keep-alive failure issue"
  )
  limit <- workflow_job_scalar(
    lines, "notify", "^      ISSUE_LOOKUP_LIMIT: '([0-9]+)'$",
    "ISSUE_LOOKUP_LIMIT"
  )
  budget <- as.numeric(workflow_job_scalar(
    lines, "notify", "^    timeout-minutes: ([0-9]+)$", "timeout-minutes"
  )) * 60
  root <- withr::local_tempdir(pattern = "keep-alive-notify-test-")
  writeLines(responses, file.path(root, "gh-responses"))
  script <- file.path(root, "notify.sh")
  writeLines(script_text, script)
  names <- c("gh", "timeout", "date")
  fixtures <- file.path(project_root(), "tests/testthat/fixtures/keep-alive")
  tools <- file.path(root, names)
  if (!all(file.copy(file.path(fixtures, names), tools))) {
    rlang::abort(
      "Could not copy the keep-alive gh/timeout/date fixtures; check fixture paths"
    )
  }
  Sys.chmod(tools, mode = "0700")
  result <- processx::run(
    "bash", c("-e", script),
    wd = root,
    env = c(
      PATH = paste(root, Sys.getenv("PATH"), sep = .Platform$path.sep),
      HOME = root, TMPDIR = root, SCENARIO_DIR = root,
      GH_REPO = "example/airports-navaids", GH_TOKEN = "test-token",
      PROBE_RESULT = probe_result,
      RUN_URL = "https://github.com/example/airports-navaids/actions/runs/123",
      ISSUE_LOOKUP_LIMIT = limit
    ),
    error_on_status = FALSE, timeout = 10
  )
  trace <- file.path(root, "trace")
  events <- if (file.exists(trace)) readLines(trace) else character()
  calls <- sum(startsWith(events, "gh\t"))
  result$events <- sub("\t.*$", "", events)
  durations <- events[startsWith(events, "timeout\t")]
  result$durations <- as.numeric(sub("^timeout\t", "", durations))
  result$budget <- budget
  result$args <- lapply(seq_len(calls), function(i) {
    readLines(file.path(root, paste0("gh-args-", i)))
  })
  result$repos <- vapply(seq_len(calls), function(i) {
    readLines(file.path(root, paste0("gh-repo-", i)))
  }, character(1))
  result
}
