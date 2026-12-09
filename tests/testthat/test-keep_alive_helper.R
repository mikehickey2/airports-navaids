# Diagnostics should identify the workflow layout or fixture that needs repair.

ping_step <- "      - name: Ping Supabase and assert row count floors"
ping_message <- "'Ping Supabase and assert row count floors' in keep-alive.yml"

expect_workflow_error <- function(lines, message) {
  rlang::local_bindings(
    readLines = function(...) lines,
    .env = environment(keep_alive_workflow)
  )
  expect_error(
    keep_alive_workflow(), message,
    fixed = TRUE, class = "rlang_error"
  )
}

test_that("workflow extraction explains a missing or duplicate step", {
  for (lines in list(character(), rep(ping_step, 2))) {
    expect_workflow_error(
      lines, paste0("Expected one step named ", ping_message)
    )
  }
})

test_that("workflow extraction explains an empty run block", {
  expect_workflow_error(
    c(ping_step, "        run: |"),
    paste0("Expected one nonempty 'run: |' block for step ", ping_message)
  )
})

test_that("extraction never borrows a later step's run block", {
  later_step <- c(
    "      - name: Other step", "        run: |", "          echo other"
  )
  later_job <- c("  other:", "    steps:", later_step)
  head <- c(ping_step, "        env:", "          A: b")
  message <- paste0(
    "Expected one nonempty 'run: |' block for step ", ping_message
  )
  expect_workflow_error(c(head, later_step), message)
  expect_workflow_error(c(head, later_job), message)
})

test_that("extraction rejects two run blocks in one step", {
  expect_workflow_error(
    c(
      ping_step, "        run: |", "          echo one",
      "        run: |", "          echo two"
    ),
    paste0("Expected one nonempty 'run: |' block for step ", ping_message)
  )
})

test_that("workflow extraction identifies missing or duplicate limits", {
  original <- readLines(file.path(
    project_root(), ".github/workflows/keep-alive.yml"
  ))
  cases <- list(
    list(job = "ping", field = "MIN_AIRPORTS"),
    list(job = "ping", field = "MIN_NAVAIDS"),
    list(job = "ping", field = "timeout-minutes"),
    list(job = "notify", field = "timeout-minutes")
  )
  for (case in cases) {
    job_start <- which(original == paste0("  ", case$job, ":"))
    in_job <- grep(paste0("^ +", case$field, ": "), original)
    index <- in_job[in_job > job_start][1L]
    variants <- list(
      original[-index], append(original, original[index], after = index)
    )
    for (lines in variants) {
      rlang::local_bindings(
        readLines = function(...) lines,
        .env = environment(keep_alive_workflow)
      )
      expect_error(
        if (case$job == "ping") keep_alive_workflow() else run_keep_alive_notify("out=[]"),
        paste0(
          "Expected one valid ", case$field,
          " setting in the ", case$job, " job of keep-alive.yml"
        ),
        fixed = TRUE, class = "rlang_error"
      )
    }
  }
})

test_that("a setting outside the ping job is ignored", {
  original <- readLines(file.path(
    project_root(), ".github/workflows/keep-alive.yml"
  ))
  lines <- c(original, "  other:", "    timeout-minutes: 99")
  rlang::local_bindings(
    readLines = function(...) lines,
    .env = environment(keep_alive_workflow)
  )
  expect_equal(keep_alive_workflow()$timeout, 480)
})

test_that("fixture setup explains a failed copy", {
  rlang::local_bindings(
    file.copy = function(...) FALSE,
    .env = environment(run_keep_alive)
  )
  expect_error(
    run_keep_alive(c("status=206 count=19411", "status=206 count=1607")),
    "Could not copy the keep-alive curl/sleep fixtures; check fixture paths",
    fixed = TRUE, class = "rlang_error"
  )
})
