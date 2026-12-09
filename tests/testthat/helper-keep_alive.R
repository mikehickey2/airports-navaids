# Offline harness that executes the actual keep-alive workflow shell.

workflow_step_script <- function(lines, step) {
  header <- paste0("      - name: ", step)
  start <- which(lines == header)
  if (length(start) != 1L) {
    rlang::abort(paste0("Expected one step named '", step, "' in keep-alive.yml"))
  }
  rest <- lines[seq_along(lines) > start]
  boundary <- grep("^      - |^  [A-Za-z0-9_-]+:|^[A-Za-z]", rest)
  section <- rest[seq_len(if (length(boundary)) boundary[1L] - 1L else length(rest))]
  run <- which(section == "        run: |")
  body <- character()
  if (length(run) == 1L) {
    after <- section[seq_along(section) > run]
    indented <- !nzchar(after) | startsWith(after, "          ")
    body <- after[seq_len(if (all(indented)) length(after) else which(!indented)[1L] - 1L)]
    while (length(body) && !nzchar(body[length(body)])) {
      body <- body[-length(body)]
    }
  }
  if (length(body) == 0L) {
    rlang::abort(paste0(
      "Expected one nonempty 'run: |' block for step '", step,
      "' in keep-alive.yml"
    ))
  }
  sub("^          ", "", body)
}

workflow_job_scalar <- function(lines, job, pattern, field) {
  start <- which(lines == paste0("  ", job, ":"))
  rest <- lines[seq_along(lines) >= start[1L]][-1L]
  boundary <- grep("^  [a-z_-]+:$", rest)
  job_lines <- rest[seq_len(if (length(boundary)) boundary[1L] - 1L else length(rest))]
  value <- grep(pattern, job_lines, value = TRUE)
  if (length(start) != 1L || length(value) != 1L) {
    rlang::abort(paste0(
      "Expected one valid ", field, " setting in the ", job,
      " job of keep-alive.yml"
    ))
  }
  sub(pattern, "\\1", value)
}

keep_alive_workflow <- function() {
  path <- file.path(project_root(), ".github/workflows/keep-alive.yml")
  lines <- readLines(path)
  script <- workflow_step_script(
    lines, "Ping Supabase and assert row count floors"
  )
  scalar <- function(pattern, field) {
    workflow_job_scalar(lines, "ping", pattern, field)
  }
  list(
    script = script,
    floors = c(
      airports = scalar("^      MIN_AIRPORTS: '([0-9]+)'$", "MIN_AIRPORTS"),
      navaids = scalar("^      MIN_NAVAIDS: '([0-9]+)'$", "MIN_NAVAIDS")
    ),
    timeout = as.numeric(scalar(
      "^    timeout-minutes: ([0-9]+)$", "timeout-minutes"
    )) * 60,
    lines = lines
  )
}

run_keep_alive <- function(responses, key = "test-key") {
  workflow <- keep_alive_workflow()
  root <- withr::local_tempdir(pattern = "keep-alive-test-")
  writeLines(responses, file.path(root, "responses"))
  script <- file.path(root, "probe.sh")
  writeLines(workflow$script, script)
  fixtures <- file.path(project_root(), "tests/testthat/fixtures/keep-alive")
  tools <- file.path(root, c("curl", "sleep"))
  if (!all(file.copy(file.path(fixtures, c("curl", "sleep")), tools))) {
    rlang::abort(
      "Could not copy the keep-alive curl/sleep fixtures; check fixture paths"
    )
  }
  Sys.chmod(tools, mode = "0700")
  result <- processx::run(
    "bash", c("-e", script),
    wd = root,
    env = c(
      PATH = paste(root, Sys.getenv("PATH"), sep = .Platform$path.sep),
      HOME = root, TMPDIR = root, RUNNER_TEMP = root, SCENARIO_DIR = root,
      SUPABASE_KEY = key,
      AIRPORTS_URL = "https://supabase.invalid/rest/v1/airports",
      NAVAIDS_URL = "https://supabase.invalid/rest/v1/navaids",
      MIN_AIRPORTS = workflow$floors[["airports"]],
      MIN_NAVAIDS = workflow$floors[["navaids"]]
    ),
    error_on_status = FALSE, timeout = 10
  )
  trace <- file.path(root, "trace")
  events <- if (file.exists(trace)) readLines(trace) else character()
  calls <- sum(startsWith(events, "curl\t"))
  result$events <- sub("\t.*$", "", events)
  waits <- events[startsWith(events, "sleep\t")]
  result$waits <- as.numeric(sub("^sleep\t", "", waits))
  result$args <- lapply(seq_len(calls), function(i) {
    readLines(file.path(root, paste0("args-", i)))
  })
  testthat::expect_length(list.files(root, pattern = "^keep-alive\\."), 0L)
  result
}

keep_alive_option <- function(args, name) {
  testthat::expect_true(name %in% args, info = name)
  as.numeric(args[match(name, args) + 1L])
}
