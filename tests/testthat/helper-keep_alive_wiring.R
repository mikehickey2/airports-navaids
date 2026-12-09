# Line-based checks of keep-alive.yml wiring (no YAML parser is locked).

indent_of <- function(lines) {
  nchar(lines) - nchar(sub("^ +", "", lines))
}

yaml_block <- function(lines, header) {
  indent <- indent_of(header)
  start <- which(lines == header)
  if (length(start) != 1L) {
    rlang::abort(paste0(
      "Expected one '", trimws(header), "' block at indent ", indent,
      " in keep-alive.yml"
    ))
  }
  rest <- lines[seq_along(lines) > start]
  keys <- nzchar(trimws(rest)) & !grepl("^ *#", rest)
  ends <- which(keys & indent_of(rest) <= indent)
  rest[seq_len(if (length(ends)) ends[1L] - 1L else length(rest))]
}

workflow_job_lines <- function(lines, job) {
  jobs <- yaml_block(lines, "jobs:")
  header <- paste0("  ", job, ":")
  if (sum(jobs == header) != 1L) {
    rlang::abort(paste0("Expected one ", job, " job in keep-alive.yml"))
  }
  yaml_block(jobs, header)
}

setting_lines <- function(block) {
  block[nzchar(trimws(block)) & !grepl("^ *#", block)]
}

count_of <- function(block, text) sum(block == text)

check_trigger <- function(lines) {
  on <- yaml_block(lines, "on:")
  schedule <- yaml_block(on, "  schedule:")
  crons <- grep("^ *- cron:", setting_lines(schedule), value = TRUE)
  dispatch <- grep("^  workflow_dispatch:( #.*)?$", on)
  cron_ok <- identical(crons, "    - cron: '17 */4 * * *'")
  if (!cron_ok || length(dispatch) != 1L) {
    rlang::abort(
      "workflow must trigger on cron '17 */4 * * *' and workflow_dispatch"
    )
  }
}

check_notify_condition <- function(notify) {
  if (count_of(notify, "    needs: ping") != 1L) {
    rlang::abort("notify job must declare needs: ping")
  }
  condition <- "    if: ${{ always() && needs.ping.result != 'success' }}"
  if (count_of(notify, condition) != 1L || sum(grepl("^ {4}if:", notify)) != 1L) {
    rlang::abort(paste0(
      "notify job must run if: ",
      "${{ always() && needs.ping.result != 'success' }}"
    ))
  }
}

check_concurrency <- function(lines) {
  block <- setting_lines(yaml_block(lines, "concurrency:"))
  expected <- c("  group: keep-alive", "  cancel-in-progress: false")
  if (!identical(sort(block), sort(expected))) {
    rlang::abort(paste0(
      "workflow must set concurrency group keep-alive ",
      "with cancel-in-progress: false"
    ))
  }
}

check_permissions <- function(ping, notify) {
  ping_perm <- setting_lines(yaml_block(ping, "    permissions:"))
  if (!identical(ping_perm, "      contents: read")) {
    rlang::abort("ping job must grant only contents: read")
  }
  notify_perm <- setting_lines(yaml_block(notify, "    permissions:"))
  if (!identical(notify_perm, "      issues: write")) {
    rlang::abort("notify job must grant only issues: write")
  }
}

check_notify_env <- function(notify) {
  env <- yaml_block(notify, "    env:")
  repo <- count_of(env, "      GH_REPO: ${{ github.repository }}")
  token <- count_of(env, "      GH_TOKEN: ${{ github.token }}")
  if (repo != 1L || token != 1L) {
    rlang::abort(
      "notify job must set GH_REPO and GH_TOKEN from the github context"
    )
  }
}

check_timeouts <- function(ping, notify) {
  ok <- function(block, text) {
    keys <- grep("^ +timeout-minutes:", setting_lines(block))
    count_of(block, text) == 1L && length(keys) == 1L
  }
  ping_ok <- ok(ping, "    timeout-minutes: 8")
  if (!ping_ok || !ok(notify, "    timeout-minutes: 3")) {
    rlang::abort(paste0(
      "ping job timeout must be 8 minutes and ",
      "notify job timeout must be 3 minutes"
    ))
  }
}

check_keep_alive_wiring <- function(lines) {
  check_trigger(lines)
  notify <- workflow_job_lines(lines, "notify")
  check_notify_condition(notify)
  check_concurrency(lines)
  ping <- workflow_job_lines(lines, "ping")
  check_permissions(ping, notify)
  check_notify_env(notify)
  check_timeouts(ping, notify)
  invisible(TRUE)
}
