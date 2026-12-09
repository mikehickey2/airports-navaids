wiring_lines <- function() {
  readLines(file.path(project_root(), ".github/workflows/keep-alive.yml"))
}

only_index <- function(lines, text) {
  index <- which(lines == text)
  testthat::expect_length(index, 1L)
  index
}

replace_line <- function(lines, old, new) {
  lines[only_index(lines, old)] <- new
  lines
}

insert_after <- function(lines, after, new) {
  append(lines, new, after = only_index(lines, after))
}

drop_line <- function(lines, text) {
  lines[-only_index(lines, text)]
}

notify_start <- function(lines) only_index(lines, "  notify:")

notify_line <- function(lines, text) {
  index <- which(lines == text)
  index[index > notify_start(lines)]
}

concurrency_removed <- function(lines) {
  start <- only_index(lines, "concurrency:")
  lines[-(start:(start + 2L))]
}

cron <- "    - cron: '17 */4 * * *'"
condition <- "    if: ${{ always() && needs.ping.result != 'success' }}"
step <- "      - name: Open or update the keep-alive failure issue"

test_that("the real workflow passes the wiring check", {
  expect_invisible(check_keep_alive_wiring(keep_alive_workflow()$lines))
})

test_that("each wiring mutation fails with its message", {
  lines <- wiring_lines()
  messages <- c(
    trigger = "workflow must trigger on cron '17 */4 * * *' and workflow_dispatch",
    needs = "notify job must declare needs: ping",
    cond = "notify job must run if: ${{ always() && needs.ping.result != 'success' }}",
    concurrency = "workflow must set concurrency group keep-alive with cancel-in-progress: false",
    ping_perm = "ping job must grant only contents: read",
    notify_perm = "notify job must grant only issues: write",
    env = "notify job must set GH_REPO and GH_TOKEN from the github context",
    timeout = "ping job timeout must be 8 minutes and notify job timeout must be 3 minutes",
    concurrency_block = "Expected one 'concurrency:' block at indent 0 in keep-alive.yml",
    permissions_block = "Expected one 'permissions:' block at indent 4 in keep-alive.yml"
  )
  block <- only_index(lines, "concurrency:") + 0:2
  moved <- paste0("    ", lines[block])
  cases <- list(
    list(replace_line(lines, cron, "    - cron: '0 12 * * *'"), "trigger"),
    list(insert_after(lines, cron, "    - cron: '0 12 * * *'"), "trigger"),
    list(drop_line(lines, "  workflow_dispatch: # Allow manual trigger"), "trigger"),
    list(drop_line(lines, "    needs: ping"), "needs"),
    list(drop_line(lines, condition), "cond"),
    list(
      insert_after(drop_line(lines, condition), step, sub("^ {4}", "        ", condition)),
      "cond"
    ),
    list(
      replace_line(lines, condition, sub("always() && ", "", condition, fixed = TRUE)),
      "cond"
    ),
    list(
      replace_line(lines, condition, sub("!= 'success'", "== 'failure'", condition, fixed = TRUE)),
      "cond"
    ),
    list(concurrency_removed(lines), "concurrency_block"),
    list(
      insert_after(concurrency_removed(lines), "  ping:", moved),
      "concurrency_block"
    ),
    list(drop_line(lines, "concurrency:"), "concurrency_block"),
    list(
      {
        index <- notify_line(lines, "    permissions:")
        lines[-c(index, index + 1L)]
      },
      "permissions_block"
    ),
    list(
      replace_line(lines, "  cancel-in-progress: false", "  cancel-in-progress: true"),
      "concurrency"
    ),
    list(insert_after(lines, "      contents: read", "      issues: write"), "ping_perm"),
    list(
      insert_after(
        lines, "      contents: read",
        c("    # also file issues", "      issues: write")
      ),
      "ping_perm"
    ),
    list(
      replace_line(lines, "      issues: write", "      issues: read"),
      "notify_perm"
    ),
    list(drop_line(lines, "      GH_REPO: ${{ github.repository }}"), "env"),
    list(
      insert_after(lines, "      GH_TOKEN: ${{ github.token }}", "      GH_TOKEN: ${{ github.token }}"),
      "env"
    ),
    list(replace_line(lines, "    timeout-minutes: 8", "    timeout-minutes: 5"), "timeout"),
    list(
      insert_after(lines, "    timeout-minutes: 8", "    timeout-minutes: 8"),
      "timeout"
    ),
    list(drop_line(lines, "    timeout-minutes: 3"), "timeout")
  )
  for (case in cases) {
    expect_error(
      check_keep_alive_wiring(case[[1L]]),
      messages[[case[[2L]]]],
      fixed = TRUE, class = "rlang_error"
    )
  }
})

test_that("a missing job is named", {
  expect_error(
    check_keep_alive_wiring(drop_line(wiring_lines(), "  notify:")),
    "Expected one notify job in keep-alive.yml",
    fixed = TRUE, class = "rlang_error"
  )
})

test_that("a duplicated job is named", {
  lines <- wiring_lines()
  notify <- lines[notify_start(lines):length(lines)]
  expect_error(
    check_keep_alive_wiring(c(lines, notify)),
    "Expected one notify job in keep-alive.yml",
    fixed = TRUE, class = "rlang_error"
  )
})

test_that("comment lines do not trip the cron check", {
  lines <- insert_after(
    wiring_lines(), cron, "    # cron: was '0 12 * * *' before 2026-12"
  )
  expect_invisible(check_keep_alive_wiring(lines))
})

test_that("comment lines do not trip the timeout check", {
  lines <- insert_after(
    wiring_lines(), "    timeout-minutes: 8",
    "    # timeout-minutes: raised from 5"
  )
  expect_invisible(check_keep_alive_wiring(lines))
})

test_that("a step-level timeout-minutes still fails the timeout check", {
  lines <- insert_after(
    wiring_lines(),
    "      - name: Ping Supabase and assert row count floors",
    "        timeout-minutes: 2"
  )
  expect_error(
    check_keep_alive_wiring(lines),
    "ping job timeout must be 8 minutes and notify job timeout must be 3 minutes",
    fixed = TRUE, class = "rlang_error"
  )
})
