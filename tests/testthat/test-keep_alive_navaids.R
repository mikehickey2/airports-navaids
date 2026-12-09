# Navaids is the second table probed; failures on airports never reach it.

airports_ok <- "status=206 count=19411"

test_that("navaids floor boundary passes at 1500", {
  result <- run_keep_alive(c(airports_ok, "status=206 count=1500"))
  expect_equal(result$status, 0L, info = paste(result$stdout, result$stderr))
  expect_identical(result$events, c("curl", "curl"))
  expect_length(result$waits, 0L)
})

test_that("navaids below the floor triggers one recheck", {
  result <- run_keep_alive(c(
    airports_ok, "status=206 count=1499", "status=206 count=1607"
  ))
  expect_equal(result$status, 0L, info = paste(result$stdout, result$stderr))
  expect_equal(result$waits, 60)
  expect_length(result$args, 3L)
})

test_that("persistent low navaids count fails after one recheck", {
  result <- run_keep_alive(c(
    airports_ok, "status=206 count=1499", "status=206 count=0"
  ))
  expect_false(result$status == 0L)
  expect_match(
    result$stdout, "navaids=0 still below floor 1500 after retry",
    fixed = TRUE
  )
})

test_that("invalid navaids counts fail without retry", {
  for (response in c(
    "status=206", "status=206 count=*", "status=206 count=",
    "status=206 count=-1", "status=206 count=abc"
  )) {
    result <- run_keep_alive(c(airports_ok, response))
    expect_false(result$status == 0L, info = response)
    expect_length(result$args, 2L)
    expect_match(result$stdout, "not a number", fixed = TRUE, info = response)
  }
})

test_that("navaids cannot reuse the airports count", {
  result <- run_keep_alive(c(airports_ok, "status=206"))
  expect_false(result$status == 0L)
  expect_match(result$stdout, "not a number", fixed = TRUE)
  expect_no_match(result$stdout, "navaids rows", fixed = TRUE)
})

test_that("transport budget is shared across tables", {
  result <- run_keep_alive(c("exit=35", airports_ok, "exit=35", "exit=35"))
  expect_equal(result$status, 35L)
  expect_length(result$args, 4L)
  expect_equal(result$waits, c(60, 60))
  expect_match(result$stdout, "Transport retry budget exhausted", fixed = TRUE)
})

test_that("worst case ending in failure fits the job timeout", {
  result <- run_keep_alive(c(
    "exit=35", "status=206 count=0", "exit=28", airports_ok,
    "status=206 count=0", "exit=35"
  ))
  expect_equal(result$status, 35L)
  expect_length(result$args, 6L)
  expect_length(result$waits, 4L)
  seconds <- sum(result$waits) + sum(vapply(
    result$args, keep_alive_option, numeric(1),
    name = "--max-time"
  ))
  expect_lte(seconds, keep_alive_workflow()$timeout - 60)
})

test_that("navaids HTTP error fails without transport retry", {
  result <- run_keep_alive(c(airports_ok, "status=503"))
  expect_false(result$status == 0L)
  expect_length(result$args, 2L)
  expect_match(result$stdout, "Supabase returned HTTP 503", fixed = TRUE)
})
