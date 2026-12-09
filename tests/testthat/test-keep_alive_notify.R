created_url <- "https://github.com/example/airports-navaids/issues/9"
run_url <- "https://github.com/example/airports-navaids/actions/runs/123"
close_line <-
  "Close this issue manually after a successful scheduled keep-alive run."

body_text <- function(args) {
  paste(args[seq_along(args) > match("--body", args)], collapse = "\n")
}

test_that("no open issue creates one", {
  result <- run_keep_alive_notify(c("out=[]", paste0("out=", created_url)))
  expect_equal(result$status, 0L)
  expect_length(result$args, 2L)
  expect_identical(
    result$args[[1]],
    c(
      "issue", "list", "--state", "open", "--label", "pipeline-failure",
      "--limit", "1000", "--json", "number,title"
    )
  )
  args <- result$args[[2]]
  expect_true(all(c("issue", "create", "--label", "pipeline-failure") %in% args))
  expect_equal(
    args[match("--title", args) + 1L], "Keep-alive FAILED: 2026-12-08"
  )
  body <- body_text(args)
  expect_match(body, run_url, fixed = TRUE)
  expect_match(body, "failure", fixed = TRUE)
  expect_match(body, "2026-12-08T12:00:00Z", fixed = TRUE)
  expect_match(body, close_line, fixed = TRUE)
})

test_that("a matching open issue gets a comment", {
  result <- run_keep_alive_notify(c(
    paste0("out=", issue_json(12, "Keep-alive FAILED: 2026-12-08")), "out="
  ))
  expect_equal(result$status, 0L)
  expect_length(result$args, 2L)
  expect_equal(result$args[[2]][1:3], c("issue", "comment", "12"))
  body <- body_text(result$args[[2]])
  expect_match(body, run_url, fixed = TRUE)
  expect_match(body, "2026-12-08T12:00:00Z", fixed = TRUE)
  expect_false("create" %in% unlist(result$args))
})

test_that("unrelated issues are not matched", {
  listing <- issue_json(
    c(5, 6), c("NASR Pipeline FAILED: 2026-12-24", "Keep alive failed")
  )
  result <- run_keep_alive_notify(
    c(paste0("out=", listing), paste0("out=", created_url))
  )
  expect_equal(result$status, 0L)
  expect_equal(result$args[[2]][1:2], c("issue", "create"))
})

test_that("several matches use the lowest number", {
  listing <- issue_json(c(30, 14, 22), rep("Keep-alive FAILED: x", 3))
  result <- run_keep_alive_notify(c(paste0("out=", listing), "out="))
  expect_equal(result$status, 0L)
  expect_equal(result$args[[2]][1:3], c("issue", "comment", "14"))
})

test_that("lookup failure never creates", {
  for (code in c(1, 124)) {
    result <- run_keep_alive_notify(paste0("exit=", code))
    expect_false(result$status == 0L)
    expect_length(result$args, 1L)
    expect_match(
      result$stdout, paste0("Issue lookup failed (exit ", code, ")"),
      fixed = TRUE
    )
  }
})

test_that("invalid lookup output never creates", {
  for (response in c("out=not json", 'out={"number":1}', "out=[] []")) {
    result <- run_keep_alive_notify(response)
    expect_false(result$status == 0L)
    expect_length(result$args, 1L)
    expect_match(result$stdout, "invalid JSON", fixed = TRUE)
  }
})

test_that("saturated lookup never creates or comments", {
  listing <- issue_json(1:1000, c("Keep-alive FAILED: x", rep("other", 999)))
  result <- run_keep_alive_notify(paste0("out=", listing))
  expect_false(result$status == 0L)
  expect_length(result$args, 1L)
  expect_match(result$stdout, "returned 1000 issues (limit 1000)", fixed = TRUE)
})

test_that("create failure fails the step", {
  result <- run_keep_alive_notify(c("out=[]", "exit=1"))
  expect_false(result$status == 0L)
  expect_match(
    result$stdout,
    "Could not create the keep-alive failure issue (exit 1)",
    fixed = TRUE
  )
})

test_that("comment failure fails the step", {
  result <- run_keep_alive_notify(c(
    paste0("out=", issue_json(12, "Keep-alive FAILED: x")), "exit=1"
  ))
  expect_false(result$status == 0L)
  expect_match(
    result$stdout, "Could not comment on issue #12 (exit 1)",
    fixed = TRUE
  )
})

test_that("every gh call targets GH_REPO within the time budget", {
  result <- run_keep_alive_notify(c("out=[]", paste0("out=", created_url)))
  expect_equal(result$status, 0L)
  expect_true(all(result$repos == "example/airports-navaids"))
  expect_equal(result$events, c("timeout", "gh", "timeout", "gh"))
  expect_true(all(result$durations == 30))
  expect_lte(sum(result$durations), result$budget - 60)
})

test_that("a cancelled probe result is written into the issue body", {
  result <- run_keep_alive_notify(
    c("out=[]", paste0("out=", created_url)),
    probe_result = "cancelled"
  )
  expect_equal(result$status, 0L)
  expect_match(body_text(result$args[[2]]), "cancelled", fixed = TRUE)
})
