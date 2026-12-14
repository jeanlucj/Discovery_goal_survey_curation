# This is the crop-neutral version of the script.  Every place where a
# judgement has to be made by hand is present but empty, with a comment saying
# what that judgement has to achieve.
#
# Pull every person's name out of the Specific Objectives long file (the
# respondent's own name and the ARS Collaborators they listed), group
# near-matching variants so that the true matches can be decided by hand, and
# write the settled spellings back into the long file.

library(tidyverse)

here::i_am("code/CurateNames.R")

# Rebuild the long file from the raw responses first.  This script rewrites
# that file at the end, so starting from the raw data each time is what makes
# running it twice in a row give the same answer.
source(here::here("code", "CurateSpecificObjectives.R"))

# Collaborators are free text: commas, semicolons, "and" and line breaks all
# turn up as separators between names
splitNames <- function(x){
  x |>
    str_replace_all("\\s+and\\s+", ", ") |>
    str_split("[,;\\n]") |>
    map(str_squish)
}

nameOccurrences <- bind_rows(
  surveyLong |>
    distinct(email, name) |>
    transmute(source = "Name", nameAsGiven = name),
  surveyLong |>
    filter(!is.na(arsCollaborators)) |>
    transmute(source = "Collaborators", nameAsGiven = splitNames(arsCollaborators)) |>
    unnest(nameAsGiven)
) |>
  filter(nameAsGiven != "")

# Normalized form used for matching: no punctuation, no middle initials
normalizeName <- function(x){
  x |>
    str_remove_all("\\(.*?\\)") |>
    str_to_lower() |>
    str_replace_all("[-.]", " ") |>
    str_remove_all("[^a-z ]") |>
    str_squish() |>
    # drop single-letter words, which are middle (or first) initials
    str_split(" ") |>
    map_chr(\(w) str_c(w[str_length(w) > 1], collapse = " "))
}

# Entries that are places, groups or whole sentences rather than people.  What
# this has to achieve: recognise the collaborator entries that name a lab, a
# unit, a location or a crowd instead of a person.  Read
# output/SpecificObjectives All Names.csv after a run and add whatever your own
# respondents wrote; the state abbreviations below are the ones that turned up
# as shorthand for an ARS location.
notPeopleWords <- c("scientists?", "genotyping", "lab", "unit", "everyone",
                    "anyone", "interested", "many", "geneticist", "breeder",
                    "program", "team", "university", "center", "usda", "ars",
                    "nc", "ks", "ca", "nd", "id", "wa", "mn")
notPeople <- regex(str_c("\\b(", str_c(notPeopleWords, collapse = "|"), ")\\b"),
                   ignore_case = TRUE)

nameList <- nameOccurrences |>
  mutate(nameNorm = normalizeName(nameAsGiven),
         nWords = str_count(nameNorm, " ") + 1) |>
  filter(nameNorm != "") |>
  mutate(nameType = case_when(
    str_detect(nameAsGiven, notPeople) ~ "not a person",
    nWords > 4 | str_length(nameNorm) > 40 ~ "not a person",
    nWords == 1 ~ "single word",
    .default = "person"
  ))

cat("Name mentions found:", nrow(nameList), "\n")
print(count(nameList, nameType))

# Count how often each distinct spelling appears and where it came from
nameVariants <- nameList |>
  filter(nameType != "not a person") |>
  summarize(nMentions = n(),
            sources = str_c(sort(unique(source)), collapse = "; "),
            nameType = first(nameType),
            .by = c(nameAsGiven, nameNorm)) |>
  arrange(nameNorm)

cat("Distinct spellings of a person's name:", nrow(nameVariants), "\n")

################################################################################
# Group near matches
################################################################################

# Two spellings are near matches if the whole name is close (Jaro-Winkler, the
# method used elsewhere in this project) or if they share a surname and a first
# initial, which is what catches Katie / Katherine and Kim / Kimberly.  Lower
# jwThreshold to propose fewer matches and look at them more carefully.
jwThreshold <- 0.15

lastWord <- function(x) str_extract(x, "\\S+$")
firstInitial <- function(x) str_sub(x, 1, 1)

uniqueNorm <- unique(nameVariants$nameNorm)
nNames <- length(uniqueNorm)

jwClose <- stringdist::stringdistmatrix(uniqueNorm, uniqueNorm,
                                        method = "jw", p = 0.1) <= jwThreshold
surnameMatch <- outer(lastWord(uniqueNorm), lastWord(uniqueNorm), "==") &
  outer(firstInitial(uniqueNorm), firstInitial(uniqueNorm), "==")
isNearMatch <- jwClose | surnameMatch

# Connected components: names chain together through shared near matches
groupOf <- seq_len(nNames)
repeat {
  updated <- apply(isNearMatch, 1, \(nbr) min(groupOf[nbr]))
  if (identical(updated, groupOf)) break
  groupOf <- updated
}

nameVariants <- nameVariants |>
  mutate(groupID = groupOf[match(nameNorm, uniqueNorm)]) |>
  mutate(nVariants = n_distinct(nameAsGiven), .by = groupID)

nearMatches <- nameVariants |>
  filter(nVariants > 1) |>
  arrange(desc(nVariants), groupID, desc(nMentions)) |>
  mutate(groupID = as.character(consecutive_id(groupID))) |>
  # Blank column for the hand decision: which variants are the same person
  mutate(curatedName = NA_character_) |>
  select(groupID, nVariants, nameAsGiven, nMentions, sources, nameType,
         curatedName)

cat("Groups of near-matching names proposed:", n_distinct(nearMatches$groupID),
    "\n")
cat("Spellings in those groups:", nrow(nearMatches), "\n")


################################################################################
# Apply the hand decisions
################################################################################

# The proposed groups above are only candidates.  The decision file in data/
# is the hand-edited version of them and is never written to by this script
# once it exists.  To split a proposed group, give its rows new groupID values
# (any text: 2a, 2b, 101, ...); to merge groups, give their rows the same
# groupID.  A groupID is just a label, so renumbering freely is safe.  Rows
# may also be added for spellings that were never proposed as near matches, as
# long as nameAsGiven matches the data exactly.  Within a group, a curatedName
# typed on any row wins for that row; rows left blank take the group's
# most-mentioned spelling as their curated name.
# Change this alongside inFile in CurateSpecificObjectives.R when you move
# from the example data to your own: it ships pointing at the worked example
# decision file, which is already filled in and so is never written to.  For
# your own survey, name a file in data/; it does not have to exist yet.
decisionsFile <- here::here("data", "example",
                            "SpecificObjectives Name Near Matches Decision.csv")

if (!file.exists(decisionsFile)) {
  write_csv(nearMatches, decisionsFile, na = "")
  cat("Started a decision file of proposed groups for hand curation:\n  ",
      decisionsFile, "\n")
}

decisionsFull <- read_csv(decisionsFile,
                          col_types = cols(.default = col_character()))

decisions <- decisionsFull |>
  select(groupID, nameAsGiven, curatedName) |>
  filter(!is.na(nameAsGiven), nameAsGiven != "")

# A spelling must not be sent to two different curated names
conflicting <- decisions |>
  summarize(nNames = n_distinct(curatedName), nGroups = n_distinct(groupID),
            .by = nameAsGiven) |>
  filter(nNames > 1 | nGroups > 1)
if (nrow(conflicting) > 0) {
  warning("Spellings given more than one decision: ",
          str_c(conflicting$nameAsGiven, collapse = "; "))
}

# A decision for a spelling that is not in the data means a typo while editing
unmatched <- setdiff(decisions$nameAsGiven, nameList$nameAsGiven)
if (length(unmatched) > 0) {
  warning("Decisions whose nameAsGiven is not in the survey data: ",
          str_c(unmatched, collapse = "; "))
}

# Fill the blanks: within a group, the most-mentioned of the undecided
# spellings becomes the curated name for all of them
nameCuration <- decisions |>
  distinct(groupID, nameAsGiven, .keep_all = TRUE) |>
  left_join(nameVariants |> select(nameAsGiven, nMentions),
            by = "nameAsGiven") |>
  mutate(nMentions = replace_na(nMentions, 0)) |>
  mutate(curatedName = if_else(
    is.na(curatedName),
    nameAsGiven[which.max(replace(nMentions, !is.na(curatedName), -1))],
    curatedName),
    .by = groupID) |>
  select(groupID, nameAsGiven, curatedName)

# Every spelling in the data, curated where a decision covers it
namesCurated <- nameList |>
  summarize(nMentions = n(),
            sources = str_c(sort(unique(source)), collapse = "; "),
            .by = c(nameAsGiven, nameType)) |>
  left_join(nameCuration, by = "nameAsGiven") |>
  mutate(decided = !is.na(curatedName),
         curatedName = coalesce(curatedName, nameAsGiven)) |>
  arrange(curatedName, nameAsGiven) |>
  select(curatedName, nameAsGiven, nMentions, sources, nameType, groupID,
         decided)

write_csv(namesCurated,
          here::here("output", "SpecificObjectives Names Curated.csv"),
          na = "")

################################################################################
# Report only where the newly proposed groups disagree with the decision file
################################################################################

# groupID and nVariants are left out of the comparison: they are the columns
# that get rewritten by hand to split and merge groups, so they are expected
# to differ from whatever the machine proposes.  Everything else is checked.
comparedCols <- c("nMentions", "sources", "nameType")

proposedNow <- nearMatches |>
  select(groupID, nVariants, nameAsGiven, all_of(comparedCols)) |>
  mutate(across(everything(), as.character))

decidedBefore <- decisionsFull |>
  select(nameAsGiven, curatedName, any_of(comparedCols))

# Spellings the decision file has not seen, and spellings it has decided on
# that the data no longer offers
newToDecide <- proposedNow |>
  filter(!(nameAsGiven %in% decidedBefore$nameAsGiven)) |>
  mutate(curatedName = NA_character_,
         discrepancy = "not in the decision file")

goneFromData <- decidedBefore |>
  filter(!(nameAsGiven %in% nameVariants$nameAsGiven)) |>
  mutate(groupID = NA_character_, nVariants = NA_character_,
         discrepancy = "no longer in the data")

# Spellings in both, where a compared column has changed
describeChange <- function(was, now, column){
  if_else(!is.na(was) & !is.na(now) & was != now,
          str_c(column, ": was ", was, ", now ", now), NA_character_)
}

inBoth <- proposedNow |>
  inner_join(decidedBefore, by = "nameAsGiven", suffix = c("", ".was"))

changed <- inBoth |>
  mutate(discrepancy = comparedCols |>
           map(\(cl) describeChange(inBoth[[str_c(cl, ".was")]],
                                    inBoth[[cl]], cl)) |>
           pmap_chr(\(...) str_c(na.omit(c(...)), collapse = "; "))) |>
  filter(discrepancy != "") |>
  select(groupID, nVariants, nameAsGiven, all_of(comparedCols), curatedName,
         discrepancy)

discrepancies <- bind_rows(newToDecide, goneFromData, changed) |>
  select(groupID, nVariants, nameAsGiven, all_of(comparedCols), curatedName,
         discrepancy) |>
  arrange(discrepancy, nameAsGiven)

nearMatchFile <- here::here("output",
                            "SpecificObjectives Name Near Matches.csv")

if (nrow(discrepancies) > 0) {
  write_csv(discrepancies, nearMatchFile, na = "")
  cat("NOTE:", nrow(discrepancies),
      "proposed near matches disagree with the decision file; see\n  ",
      nearMatchFile, "\n")
} else {
  # No file rather than an empty one, and no stale file from an earlier run
  if (file.exists(nearMatchFile)) file.remove(nearMatchFile)
  cat("Proposed near matches all agree with the decision file.\n")
}

cat("Spellings covered by a hand decision:", sum(namesCurated$decided), "\n")
cat("Distinct curated names:", n_distinct(namesCurated$curatedName), "\n")

# Every distinct spelling, including the entries judged not to be people, so
# that nothing is hidden by the filters above
nameList |>
  summarize(nMentions = n(),
            sources = str_c(sort(unique(source)), collapse = "; "),
            .by = c(nameAsGiven, nameNorm, nameType)) |>
  left_join(nameVariants |> distinct(nameNorm, groupID), by = "nameNorm") |>
  arrange(nameType, nameNorm) |>
  write_csv(here::here("output", "SpecificObjectives All Names.csv"), na = "")

################################################################################
# Write the settled names back into the long file
################################################################################

# A spelling is kept if a hand decision covers it, whatever this script made of
# it, or if it was judged to be a person and no decision was needed.  Anything
# else - places, groups, sentence fragments - is dropped from the field.
keepName <- namesCurated |>
  filter(decided | nameType == "person") |>
  select(nameAsGiven, curatedName) |>
  deframe()

# Curated collaborators, separated by ", ", with no repeats within one field
curateCollaborators <- function(x){
  splitNames(x) |>
    map_chr(\(nms) {
      nms <- unname(keepName[nms])
      nms <- unique(nms[!is.na(nms)])
      if (length(nms) == 0) NA_character_ else str_c(nms, collapse = ", ")
    })
}

surveyLongCurated <- surveyLong |>
  mutate(name = unname(keepName[name]),
         arsCollaborators = curateCollaborators(arsCollaborators))

# A respondent may name a group rather than individuals ("the entire CDL
# team").  What this has to achieve: replace that with the curated names of the
# people meant by it -- in the wheat survey, the other respondents who gave the
# same research unit -- so that the collaborator network has edges to people
# rather than losing the mention altogether.  The respondent's own name is left
# out, since a collaborator list is other people:
#
#   teamText <- "the entire CDL team"
#   teamUnits <- regex("^Cereal Disease (Laboratory|Research Unit)$",
#                      ignore_case = TRUE)
#   teamRows <- replace_na(surveyLong$arsCollaborators == teamText, FALSE)
#   if (sum(teamRows) != 1) {
#     warning("\"", teamText, "\" matched ", sum(teamRows),
#             " collaborator fields, expected 1")
#   }
#   teamNames <- surveyLongCurated |>
#     filter(str_detect(researchUnit, teamUnits),
#            !(name %in% surveyLongCurated$name[teamRows])) |>
#     distinct(name) |> arrange(name) |> pull(name) |> str_c(collapse = ", ")
#   surveyLongCurated <- surveyLongCurated |>
#     mutate(arsCollaborators = if_else(teamRows, teamNames, arsCollaborators))

droppedText <- sum(!is.na(surveyLong$arsCollaborators) &
                   is.na(surveyLongCurated$arsCollaborators))
cat("Collaborator fields emptied because they held no name:", droppedText, "\n")
cat("Collaborator fields rewritten:",
    sum(!is.na(surveyLongCurated$arsCollaborators) &
        surveyLongCurated$arsCollaborators != surveyLong$arsCollaborators,
        na.rm = TRUE), "\n")

write_csv(surveyLongCurated,
          here::here("output", "SpecificObjectives Long.csv"), na = "")
