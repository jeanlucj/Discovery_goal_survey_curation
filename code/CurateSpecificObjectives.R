# Curate the ARS Specific Objectives Discovery Goals survey responses: drop
# responses submitted before the survey really opened and split out duplicate
# respondents (identified by e-mail address) for manual examination.
#
# This is the crop-neutral version of the script.  Every place where a
# judgement has to be made by hand is present but empty, with a comment saying
# what that judgement has to achieve.  Fill them in as you work through your
# own survey; they are what makes a re-run after a new batch of responses give
# the same answers as before.

library(tidyverse)

here::i_am("code/CurateSpecificObjectives.R")

# Point this at your own Google Form export in data/.  It ships pointing at
# the dummy example file so that the curation runs on a fresh clone.
inFile <- here::here("data", "example",
  "ARS_Example Specific Objectives Discovery Goals (Responses) - Form Responses 1.csv")

# The Google Form repeats question blocks, so column names are not unique.
# Keep the original header to write back out, but work with unique names.
origNames <- read_csv(inFile, n_max = 0, show_col_types = FALSE,
                      name_repair = "minimal") |> colnames()
surveyRaw <- read_csv(inFile, show_col_types = FALSE,
                      col_types = cols(.default = col_character()),
                      name_repair = "unique_quiet")

# The date the survey really opened.  Anything before it is a pilot run or a
# test submission and is dropped.  Set it to your own date.
cutoffDate <- lubridate::ymd("2026-08-01")

# E-mail addresses are case insensitive, and one respondent gave his address
# with two different capitalizations, so they are lower cased in the output as
# well as in the duplicate check below: one address is then one value
# everywhere downstream.
survey <- surveyRaw |>
  mutate(
    timestamp = lubridate::mdy_hms(Timestamp),
    `Email Address` = str_to_lower(str_trim(`Email Address`)),
    emailClean = `Email Address`
  )

# Responses with an unparseable timestamp would be dropped silently otherwise
if (any(is.na(survey$timestamp))) {
  warning("Unparsed timestamps in rows: ",
          str_c(which(is.na(survey$timestamp)), collapse = ", "))
}

surveyRecent <- survey |>
  filter(!is.na(timestamp), timestamp >= cutoffDate)

cat("Entries read:", nrow(survey), "\n")
cat("Entries on or after", format(cutoffDate), ":", nrow(surveyRecent), "\n")

################################################################################
# Fixes made by hand after examining the responses
################################################################################

# Entries to remove outright, keyed on the (lower-cased) e-mail address and
# the timestamp exactly as the form wrote it.  What this has to achieve: catch
# the duplicates that the e-mail check below cannot see, which in practice
# means a respondent who answered twice under two different addresses because
# one of them was mistyped.  Also the place for a response that should not be
# in the analysis at all.  Add a row per entry to drop:
#
#   dropEntries <- tribble(
#     ~emailClean,              ~Timestamp,
#     "mistyped@example.gov",   "10/15/2026 5:14:31"
#   )
dropEntries <- tibble(emailClean = character(), Timestamp = character())

nBeforeDrop <- nrow(surveyRecent)
surveyRecent <- surveyRecent |> anti_join(dropEntries,
                                          by = c("emailClean", "Timestamp"))
if (nrow(surveyRecent) != nBeforeDrop - nrow(dropEntries)) {
  warning("Not every entry listed in dropEntries was found")
}
cat("Entries dropped by hand:", nBeforeDrop - nrow(surveyRecent), "\n")

# The ARS Collaborator field of each answer set, by column position.  Derive
# these from the header of your own export: the Google Form repeats its
# question blocks, so the column names are not unique and positions are the
# only reliable way to address them.
collaboratorCols <- c(24, 30, 36, 42, 48, 54)

# What this has to achieve: clear the collaborator fields of text that is not a
# collaborator.  Respondents put qualifiers in front of names ("potentially
# Jane Doe"), and occasionally type a whole Discovery Goal into the
# collaborator box.  Read the fields, then write one fix per problem so that a
# re-run applies them all again:
#
# surveyRecent <- surveyRecent |>
#   mutate(across(all_of(collaboratorCols), \(x) {
#     x <- str_remove_all(x, regex("\\bpotentially\\s+", ignore_case = TRUE))
#     if_else(str_starts(x, "<first words of the misplaced text>"),
#             NA_character_, x)
#   }))

# Duplicates already examined: for these respondents keep the last entry.
# Add an e-mail here once its duplicates have been resolved by hand; any
# e-mail NOT listed here that has duplicates goes to the duplicates file.
# This is the usual case: the respondent answered again to revise an earlier
# answer, so the most recent submission supersedes the rest.
keepLastEmails <- c(
  # "someone@example.gov",
) |> str_to_lower()

# Duplicates already examined where every entry is a real response: a
# respondent who deliberately answered twice, for instance once under each of
# two Strategic Outcomes, so all of their rows are kept rather than only the
# last one.  Their Discovery Goals are numbered consecutively across both
# submissions further down, so that (email, setNumber) stays a unique key.
keepAllEmails <- c(
  # "someone.else@example.gov",
) |> str_to_lower()

surveyDup <- surveyRecent |>
  group_by(emailClean) |>
  filter(n() > 1) |>
  ungroup()

# Resolved duplicates: keep the most recent entry per respondent
surveyResolved <- surveyDup |>
  filter(emailClean %in% keepLastEmails) |>
  group_by(emailClean) |>
  slice_max(timestamp, n = 1, with_ties = FALSE) |>
  ungroup()

# Resolved duplicates where every entry is kept
surveyKeepAll <- surveyDup |>
  filter(emailClean %in% keepAllEmails)

# Unresolved duplicates: all their rows go out for examination
surveyDuplicates <- surveyDup |>
  filter(!(emailClean %in% c(keepLastEmails, keepAllEmails))) |>
  arrange(emailClean, timestamp)

surveyUnique <- surveyRecent |>
  group_by(emailClean) |>
  filter(n() == 1) |>
  ungroup() |>
  bind_rows(surveyResolved, surveyKeepAll) |>
  arrange(timestamp)

resolvedNotFound <- setdiff(c(keepLastEmails, keepAllEmails),
                            surveyDup$emailClean)
if (length(resolvedNotFound) > 0) {
  warning("Listed in keepLastEmails or keepAllEmails but no duplicates found: ",
          str_c(resolvedNotFound, collapse = ", "))
}

cat("Previously resolved duplicates (last entry kept):",
    n_distinct(surveyResolved$emailClean), "\n")
cat("Previously resolved duplicates (all entries kept):",
    n_distinct(surveyKeepAll$emailClean), "\n")
cat("E-mail addresses with duplicate entries to examine:",
    n_distinct(surveyDuplicates$emailClean), "\n")
cat("Rows in duplicate file:", nrow(surveyDuplicates), "\n")
cat("Rows in curated file:", nrow(surveyUnique), "\n")

# Drop the working columns and restore the original (non-unique) header
writeCurated <- function(dat, fileName){
  out <- dat |> select(-timestamp, -emailClean)
  colnames(out) <- origNames
  write_csv(out, here::here("output", fileName), na = "")
}

writeCurated(surveyUnique, "SpecificObjectives Curated.csv")
writeCurated(surveyDuplicates, "SpecificObjectives Duplicate Entries.csv")
if (nrow(surveyDuplicates) > 0) {
  cat("NOTE: new duplicate entries need examination; see",
      "output/SpecificObjectives Duplicate Entries.csv\n")
}

################################################################################
# Check the numeric wheat effort against the Yes/No effort threshold questions
################################################################################

curated <- read_csv(here::here("output", "SpecificObjectives Curated.csv"),
                    col_types = cols(.default = col_character()),
                    name_repair = "unique_quiet")

# The form branches: a "No" stops the chain, so later thresholds are left NA
# and only the thresholds a respondent actually answered can be checked.
effortThresholds <- c(30, 50, 60, 80, 100) |> set_names(str_c("effort", c(30, 50, 60, 80, 100)))
effortCols <- 56:60
effortPercentCol <- 61

effort <- curated |>
  select(all_of(c(1:3, effortCols, effortPercentCol))) |>
  set_names(c("timestamp", "email", "name", names(effortThresholds),
              "percentAsGiven")) |>
  mutate(effortPercent = parse_number(percentAsGiven))

# A threshold answered "Yes" implies the percentage reaches it, "No" that it
# does not.  The last question asks for 100% exactly rather than 100% or more.
checkThreshold <- function(answer, percent, threshold){
  reaches <- if (threshold == 100) percent == 100 else percent >= threshold
  question <- if (threshold == 100) "100%" else str_c(threshold, "%+")
  case_when(
    is.na(answer) | is.na(percent) ~ NA_character_,
    answer == "Yes" & !reaches ~ str_c(question, " = Yes but effort is ",
                                       percent, "%"),
    answer == "No" & reaches ~ str_c(question, " = No but effort is ",
                                     percent, "%"),
    .default = NA_character_
  )
}

# One column of problem strings per threshold, then collapsed to one per row
thresholdProblems <- imap(effortThresholds,
                          \(threshold, col) checkThreshold(effort[[col]],
                                                           effort$effortPercent,
                                                           threshold))

effortChecked <- effort |>
  mutate(
    problem = pmap_chr(thresholdProblems,
                       \(...) str_c(na.omit(c(...)), collapse = "; ")),
    problem = if_else(is.na(effortPercent),
                      "Percent of effort not given; cannot check", problem)
  )

effortProblems <- effortChecked |>
  filter(problem != "") |>
  select(timestamp, email, name, all_of(names(effortThresholds)),
         percentAsGiven, effortPercent, problem)

cat("Entries whose numeric effort disagrees with the threshold answers:",
    sum(effortProblems$problem != "Percent of effort not given; cannot check"),
    "\n")
cat("Entries with no numeric effort given:",
    sum(effortProblems$problem == "Percent of effort not given; cannot check"),
    "\n")

write_csv(effortProblems,
          here::here("output", "SpecificObjectives Effort Inconsistent.csv"),
          na = "")

effortPercent <- effortChecked$effortPercent

################################################################################
# Long format: one row per set of answers, identifying metadata repeated
################################################################################

# The form changed over time, so the answer sets are not all laid out the same
# way.  Sets are given as column positions in the curated file:
# Risk Level, Strategic Outcome, Market Class, Discovery Goal,
# ARS Collaborators, Other Expertise.
# The wheat form changed shape partway through its run; a form that never
# changed is a plain series of six-column blocks.
# In the first version of the form (columns 5-25) a respondent gave one
# Strategic Outcome / Market Class / Discovery Goal triple followed by a single
# Research Investment Category (the Risk Level question under its older name),
# ARS Collaborators and Needed Expertise, so columns 23-25 complete that set.
# Columns 8-22 held five further triples, used only by the three 7/23/2026
# respondents, who are always removed by the August 2026 cutoff: not mapped.
# In the later version (columns 26-55) each set carries its own six columns.
answerSets <- list(
  c(23,  5,  6,  7, 24, 25),
  c(26, 27, 28, 29, 30, 31),
  c(32, 33, 34, 35, 36, 37),
  c(38, 39, 40, 41, 42, 43),
  c(44, 45, 46, 47, 48, 49),
  c(50, 51, 52, 53, 54, 55)
)

answerNames <- c("riskLevel", "strategicOutcome", "marketClass",
                 "discoveryGoal", "arsCollaborators", "otherExpertise")

# Respondent-level columns repeated on every row of a respondent's sets.  The
# wheatEffortXXplus columns are redundant with the numeric effort (checked
# above), so only the numeric value is carried over.
metaCols <- c(1:4)
metaNames <- c("timestamp", "email", "name", "researchUnit")

# A respondent who answered twice (keepAllEmails) has two rows here.  Sets are
# numbered consecutively within an e-mail, in submission order, so that
# (email, setNumber) stays a unique key: triage_diff.py and goalCorrections rely
# on it.  Numbering within a response instead would give such a respondent two
# answers numbered 1.
surveyMeta <- curated |>
  select(all_of(metaCols)) |>
  set_names(metaNames) |>
  mutate(wheatEffortPercent = effortPercent,
         responseID = row_number())

surveyLong <- answerSets |>
  imap(\(cols, setNum){
    bind_cols(
      surveyMeta,
      setNumber = setNum,
      curated |> select(all_of(cols)) |> set_names(answerNames)
    )
  }) |>
  list_rbind() |>
  # A respondent gave fewer sets than the form allowed: drop the empty ones
  filter(if_any(all_of(answerNames[2:4]), \(x) !is.na(x))) |>
  arrange(responseID, setNumber) |>
  # Renumber consecutively within e-mail now that empty sets are gone
  # (responseID follows submission order, so a second answer continues on)
  group_by(email) |>
  mutate(setNumber = row_number()) |>
  ungroup() |>
  arrange(timestamp, setNumber) |>
  select(-responseID)

################################################################################
# Corrections to individual answers, made by hand after reading the responses
################################################################################

# Replacement Discovery Goals, keyed on the respondent's name as given and the
# set number.  Each one must match exactly one row: a correction that matches
# none, or more than one once the survey grows, is a warning rather than a
# silent change.
# Replacement Discovery Goals, keyed on the respondent's name as given and the
# set number.  What this has to achieve: carry the corrections a respondent
# asked for by e-mail, or that were settled in a meeting, without editing the
# raw export.  Each correction must match exactly one row -- a correction that
# matches none, or more than one once the survey grows, warns rather than
# changing something silently.
#
#   goalCorrections <- tribble(
#     ~name,          ~setNumber, ~newGoal,
#     "Jane Doe",     2,          str_c("What: ... ", "Impact: ...")
#   ) |>
#     mutate(setNumber = as.integer(setNumber))
goalCorrections <- tibble(name = character(), setNumber = integer(),
                          newGoal = character())

nMatched <- goalCorrections |>
  mutate(nRows = map2_int(name, setNumber, \(nm, st)
                          sum(surveyLong$name == nm & surveyLong$setNumber == st)))
if (any(nMatched$nRows != 1)) {
  warning("Discovery Goal corrections not matching exactly one row: ",
          nMatched |> filter(nRows != 1) |>
            mutate(what = str_c(name, " set ", setNumber, ": ", nRows,
                                " rows")) |>
            pull(what) |> str_c(collapse = "; "))
}

# Respondents also file Discovery Goals under the wrong Strategic Outcome.
# What this has to achieve: move them, with a count of the rows the move is
# expected to touch, so that the correction fails loudly if the underlying
# answers change.  One block per respondent whose Outcome has to be moved:
#
#   oldOutcome <- "3.1.1 ..."
#   newOutcome <- "3.1.5 ..."
#   movedRows <- with(surveyLong,
#                     replace_na(name == "Jane Doe" &
#                                  strategicOutcome == oldOutcome, FALSE))
#   if (sum(movedRows) != 4) {
#     warning("Strategic Outcome correction matched ", sum(movedRows),
#             " rows, expected 4")
#   }
#   surveyLong <- surveyLong |>
#     mutate(strategicOutcome = if_else(movedRows, newOutcome,
#                                       strategicOutcome))

surveyLong <- surveyLong |>
  left_join(goalCorrections, by = c("name", "setNumber")) |>
  mutate(discoveryGoal = coalesce(newGoal, discoveryGoal)) |>
  select(-newGoal)

cat("Answers corrected by hand:", sum(nMatched$nRows), "\n")

cat("Rows in long format file:", nrow(surveyLong), "\n")
cat("Discovery Goals per respondent: ",
    str_c(range(table(surveyLong$email)), collapse = " to "), "\n")

write_csv(surveyLong, here::here("output", "SpecificObjectives Long.csv"),
          na = "")
