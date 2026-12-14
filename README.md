# Discovery_goal_survey_curation

Curation of the USDA-ARS **Specific Objectives Discovery Goals** survey.

The survey asks every scientist in a crop's National Program for one or more
*Discovery Goals*: a two-sentence statement of what they intend to find out and
how the outcome will reach stakeholders, each filed under a Strategic Outcome,
a Risk Level, a set of Market Classes, the ARS collaborators involved and the
complementary expertise needed.  It was run first for wheat, then replicated
for barley, and will be run for oats.

The scripts here turn the raw Google Form export into a table with one row per
Discovery Goal, fit to be read, grouped and counted.  Getting there is mostly a
matter of two problems:

1. **One scientist, several responses.**  People answer the form more than
   once: to revise an earlier answer, to add a Discovery Goal under a second
   Strategic Outcome, or because they forgot they had already answered.  The
   curation finds those cases and keeps a record of which response (or
   responses) to use.
2. **One scientist, several spellings.**  Respondents name their collaborators
   as free text, so the same person turns up as `Katie Jordan` and
   `Katherine Jordan`, with and without a middle initial, and with the lab or
   the whole team named in place of a person.  The curation groups the
   near-matching spellings, asks for a decision on each group, and writes one
   primary name per scientist back into the data.

Along the way it also drops responses submitted before the survey's real start
date, applies corrections made by hand after reading the responses, checks the
numeric percent-effort answer against the Yes/No effort questions, and builds
the collaborator network from the curated names.

Nothing here is automatic end to end.  Every judgement — which duplicate to
keep, which spellings are the same person, which text is not a collaborator —
is recorded in the script or in a decision file, so that running the curation
again after a new batch of responses gives the same answers as before plus a
short list of the new cases that need a human.

The scripts in `code/` are **templates**: every place where such a judgement
goes is there, empty, with a comment saying what that judgement has to achieve.
They run as they stand, against the dummy example data, and you fill them in as
you work through your own survey's responses.  The wheat survey's filled-in
copies are not in this repository: they hold respondents' e-mail addresses and
verbatim answers, so they are kept locally only (see the bottom of this file).

---

## What you need

- R, with `tidyverse`, `here` and `stringdist`.  The network script also needs
  `igraph`, `ggraph` and `tidygraph`, and installs them if they are missing.
- Python 3 (standard library only) for the optional triage tool.

Open `Discovery_goal_survey_curation.Rproj` in RStudio, or run the scripts from
the repo root.  Paths are resolved with `here::here()`, so the working
directory must be the repo root either way.

## Layout

```
code/          the curation scripts
data/          the Google Form export and the hand decisions (not committed)
data/example/  a dummy response file in the real format, and a worked decision file
output/        everything the scripts write (not committed; rebuilt by re-running)
```

Out of the box the scripts read the example data, so a fresh clone runs
straight away.  To work on your own survey, put the export in `data/` and
change two lines:

- `inFile` at the top of `code/CurateSpecificObjectives.R` — the name of your
  export
- `decisionsFile` in `code/CurateNames.R` — where the name decisions are kept;
  name a file in `data/`, which does not have to exist yet

## Running it

The three R scripts form a chain: each one `source()`s the one before it, so
running the last runs all three.  Run them from the repo root:

```r
source(here::here("code", "CurateSpecificObjectives.R"))  # responses -> long format
source(here::here("code", "CurateNames.R"))               # + name curation
source(here::here("code", "NameNetwork.R"))               # + collaborator network
```

Re-running always starts from the raw export, so it is safe to run as often as
you like; `CurateNames.R` rewrites the long file that `CurateSpecificObjectives.R`
produced, which is why starting over each time is what makes two runs in a row
agree.

Each script prints counts as it goes — entries read, entries kept, duplicates
found, names grouped, fields rewritten.  Read them.  They are how you notice
that a new batch of responses has introduced something the curation has not
seen before.

### What gets written

| File in `output/` | Written by | What it is |
| --- | --- | --- |
| `SpecificObjectives Curated.csv` | `CurateSpecificObjectives.R` | the responses that survive the date cutoff and the duplicate resolution, with the form's original header |
| `SpecificObjectives Duplicate Entries.csv` | `CurateSpecificObjectives.R` | **every row** of each respondent whose duplicates have not yet been decided — the worklist for step 1 below |
| `SpecificObjectives Effort Inconsistent.csv` | `CurateSpecificObjectives.R` | respondents whose numeric percent effort disagrees with their Yes/No effort answers, or who gave no number |
| `SpecificObjectives Long.csv` | `CurateSpecificObjectives.R`, rewritten by `CurateNames.R` | **the main product**: one row per Discovery Goal, with the respondent's details repeated on each of their rows and the names curated |
| `SpecificObjectives Name Near Matches.csv` | `CurateNames.R` | only where the proposed name groups disagree with the decision file — the worklist for step 2 below.  Absent when they agree |
| `SpecificObjectives Names Curated.csv` | `CurateNames.R` | every spelling found and the primary name it was mapped to |
| `SpecificObjectives All Names.csv` | `CurateNames.R` | every spelling, including the entries judged not to be people, so nothing is hidden by the filters |
| `SpecificObjectives Network Edges.csv`, `... Nodes.csv`, `... Network.pdf` | `NameNetwork.R` | who names whom as a collaborator: a directed edge per respondent-collaborator pair, weighted by the number of Discovery Goals |

---

## The two decisions you have to make

### 1. Which response to use when a scientist answered more than once

Duplicates are found on the e-mail address, lower-cased and trimmed first, so
one address is one respondent however it was typed.  Every respondent with more
than one row goes to `output/SpecificObjectives Duplicate Entries.csv` until
you tell the script what to do with them, by adding the address to one of two
lists in the hand-fixes section of `code/CurateSpecificObjectives.R`:

```r
keepLastEmails <- c(      # the later response supersedes the earlier one
  "someone@example.gov",
  ...
)

keepAllEmails <- c(       # both responses are real; keep every row
  "someone.else@example.gov"
)
```

- **`keepLastEmails`** is the usual case: the respondent revised their answer,
  so only the most recent submission is kept.
- **`keepAllEmails`** is for a respondent who deliberately answered twice, for
  instance once under each of two Strategic Outcomes.  All of their rows are
  kept, and their Discovery Goals are numbered consecutively across both
  submissions so that `(email, setNumber)` stays a unique key.

Read the duplicate file, decide, add the address, re-run.  When the duplicate
file comes out empty, every duplicate has been accounted for.  An address
listed in either vector that no longer has duplicates raises a warning rather
than passing silently, so a stale decision does not go unnoticed.

Two cases the e-mail check cannot catch, handled by hand in the same script:

- a respondent who answered twice under **two different addresses** (a typo in
  one of them).  Add the row to drop to the `dropEntries` table, keyed on the
  address and the timestamp.
- a response that should not be in the analysis at all, for whatever reason.
  Same table.

### 2. Which spellings are the same scientist

`CurateNames.R` pulls every person's name out of the long file — the
respondent's own name and every ARS collaborator they listed — and splits the
free-text collaborator fields on commas, semicolons, line breaks and the word
"and".

It then throws out the entries that are not people at all (a lab, a unit, a
state, "anyone interested", a whole sentence typed into the wrong box; see
`notPeopleWords`), and groups the rest.  Two spellings are proposed as the same
person if the normalised names are close by Jaro-Winkler distance **or** if
they share a surname and a first initial — which is what catches
`Katie` / `Katherine` and `Kim` / `Kimberly`.  Groups chain: names linked
through a shared near match land in the same group.

**Those groups are only candidates.**  The decision is yours, and it is
recorded in

```
data/SpecificObjectives Name Near Matches Decision.csv
```

When that file does not exist the script writes the proposed groups into it and
then carries straight on, applying them as they stand — so a first run gives you
the machine's best guess, not nothing.  From then on the file is yours: edit it
by hand, and the script never writes to it again.  (The example decision file
shipped in `data/example/` is already filled in, so a fresh clone starts from a
worked version rather than creating one.)

```csv
groupID,nVariants,nameAsGiven,nMentions,sources,nameType,curatedName
1,2,Katherine Oyelaran,1,Name,person,
1,2,Katie Oyelaran,1,Collaborators,person,Katherine Oyelaran
```

- **To split a group** the script got wrong — two different people who share a
  surname and an initial — give their rows different `groupID` values.  Any
  text will do: `2a`, `2b`, `101`.  A `groupID` is only a label, so renumbering
  freely is safe.
- **To merge groups** the script did not propose, give their rows the same
  `groupID`.  You may add rows for spellings that were never proposed at all,
  as long as `nameAsGiven` matches the data exactly.
- **`curatedName` is the primary name.**  Typed on a row, it wins for that row.
  Left blank, the row takes the group's most-mentioned undecided spelling — so
  the common case, where the most frequent spelling is the one you want, needs
  no typing at all.

Two mistakes are caught for you: a spelling sent to two different primary names
(or placed in two groups) raises a warning, and so does a `nameAsGiven` that
matches nothing in the data, which is almost always a typo made while editing.

On later runs the script compares what it now proposes against your decisions
and reports **only the disagreements**, in
`output/SpecificObjectives Name Near Matches.csv`: spellings the decision file
has never seen, spellings it decided on that the data no longer contains, and
spellings whose mention counts or sources have changed.  When there is nothing
to report the file is deleted rather than left stale.  So a new batch of
responses costs you a look at a handful of rows, not a re-reading of the whole
list.

Finally the settled names are written back into
`output/SpecificObjectives Long.csv`: the respondent's name and every
collaborator field is replaced by primary names, de-duplicated within the
field, with anything that is not a person dropped.  A spelling survives if a
decision covers it or if the script judged it a person and no decision was
needed.

---

## The example data

`data/example/` holds a dummy response file with the real column layout and a
worked decision file for it.  Every person in it is invented.  The scripts read
it as shipped, so running them on a fresh clone shows you the whole workflow
before you touch your own data.

Between them the seven responses exercise each part of the curation: a
pre-cutoff submission in the form's older layout, a clean response with three
Discovery Goals, two unresolved duplicates, the same address typed in two
capitalisations, a response with no percent effort at all, collaborator fields
that need splitting on `,` `;` and "and", two entries that are not people, and
three pairs of name variants — one of which the near-match grouping does not
propose, so the worked decision file shows a pair added by hand.

A first run leaves four rows in the duplicates file.  Resolve them the way the
real thing is resolved — add both addresses to `keepLastEmails` — and re-run:
the duplicates file empties, two more responses enter the curated file, and one
of them turns out to answer "Yes" to *effort 60% or greater* while giving 55%,
which now appears in the effort-inconsistent file.  That order is not an
accident; the consistency check only ever sees the responses you have kept.

---

## Filling in the curation for your crop

Each of the following is present in the scripts and empty, with a comment
saying what it has to achieve.  None of them has to be filled in before the
first run; you fill them in as the responses tell you to.

**`code/CurateSpecificObjectives.R`**

| What | What goes in it |
| --- | --- |
| `inFile` | the name of your response export in `data/` |
| `cutoffDate` | the date your survey really opened.  Responses before it — pilot runs, test submissions — are dropped |
| `dropEntries` | entries to remove outright, keyed on address and timestamp: a respondent who answered twice under two addresses because one was mistyped, which the e-mail check cannot see, or a response that does not belong in the analysis at all |
| `keepLastEmails`, `keepAllEmails` | the duplicate decisions, filled from your own duplicate file as described above |
| the collaborator-field text fixes | the field holds text that is not a collaborator: a qualifier in front of a name, or a whole Discovery Goal typed into the wrong box.  A commented example shows the shape |
| `goalCorrections`, and the Strategic Outcome correction below it | replacement Discovery Goals, and goals filed under the wrong Strategic Outcome, keyed on name and set number.  Each correction must match exactly one row or it warns, so the table cannot drift unnoticed |

**Column positions.**  The script addresses the form's columns by number, not
by name, because the Google Form repeats its question blocks and so the header
is not unique.  If your form differs from wheat's, these have to be re-derived
by reading the header of your own export:

- `collaboratorCols` — the ARS Collaborators field of each answer set
- `effortCols`, `effortPercentCol`, `effortThresholds` — the Yes/No effort
  questions and the numeric percentage.  Wheat asked at 30, 50, 60, 80 and
  100%; the last asks for 100% exactly rather than 100% or more, which the
  consistency check treats accordingly
- `answerSets` — the six columns of each answer set, in the order Risk Level,
  Strategic Outcome, Market Class, Discovery Goal, ARS Collaborators, Other
  Expertise.  The wheat form changed shape partway through its run, so its
  first answer set is assembled from columns scattered across the older layout
  while the later five are regular blocks of six.  A form that never changed
  shape is simpler than wheat's
- `metaCols` — the respondent-level columns repeated on every one of their rows

**`code/CurateNames.R`**

| What | What goes in it |
| --- | --- |
| `decisionsFile` | where your name decisions are kept |
| `notPeopleWords` | the words that mark an entry as a place, a group or a sentence rather than a person.  It ships with the ARS location shorthands that wheat's respondents used; read `output/SpecificObjectives All Names.csv` after a run and add your own |
| `jwThreshold` | how close two spellings must be to be proposed as a match.  Lower it to propose fewer and look at them more carefully |
| the group-mention block at the end | a respondent who wrote "the entire CDL team" rather than naming people.  A commented example shows how wheat replaced that with the names of the other respondents from that unit |

**`code/NameNetwork.R`** needs nothing; it reads only what the two scripts
before it have settled.

The Strategic Outcome, Risk Level and Market Class values are the wheat form's
own wording and are only ever carried through as text, never matched against a
list, so a different crop's vocabulary needs no change.

---

## Triaging Discovery Goals between rounds (optional)

`code/triage_diff.py` is a separate, later step, used when the survey is
re-opened and respondents are asked to sharpen Discovery Goals that came back
too broad.  It scores each goal 0/1 on five rubric items — does it name a
specific target, a specific material or system, a concrete deliverable, a scope
that can be finished in five years, and is it phrased as a goal rather than a
question or a "continue to..." — and calls a goal *very broad* if it scores 2 or
less, or if it names neither a target nor a material.

The point of the tool is not the scoring, which is done by hand, but the
bookkeeping: it matches the current goals against a dated baseline on
`(email, setNumber)`, carries over the calls on goals that have not changed,
and hands you a worklist of only the changed and new ones.

```sh
python3 code/triage_diff.py prepare  --baseline "output/baseline/SpecificObjectives Long_20261021.csv" \
                                     --current  "output/SpecificObjectives Long.csv" \
                                     --worklist "output/worklist.csv"
# score the r1..r5 columns of the worklist by hand, then
python3 code/triage_diff.py finalize --baseline "output/baseline/SpecificObjectives Long_20261021.csv" \
                                     --current  "output/SpecificObjectives Long.csv" \
                                     --worklist "output/worklist.csv"
```

`finalize` writes a new dated baseline and a diff that sorts every goal into
*changed and good now*, *changed and still very broad*, *unchanged*, *new and
good* or *new and very broad*, and refuses to overwrite the baseline it was
compared against.  `annotate` is for the one-off job of adding triage columns to
a baseline that has none yet.

The dated baselines hold hand-scored triage, so they are worth keeping even
though they are not committed: like everything else under `output/`, they carry
respondents' names and e-mail addresses.

The rubric wording is wheat's; the matching and bookkeeping are not, and work
for any crop whose long file has `email`, `setNumber` and `discoveryGoal`
columns.

---

## Where this came from, and where the wheat curation lives

These scripts were developed in the `WheatEC_Survey` workflowr project and
moved here so that the barley and oats surveys can use and extend them without
carrying the wheat analysis along.

The wheat survey's filled-in copies live in `code/wheat/`, which `.gitignore`
excludes: they carry respondents' e-mail addresses, their names and the
verbatim text of Discovery Goals, none of which belongs in a public repository.
They are otherwise identical to the templates in `code/`, and run the same way:

```r
source(here::here("code", "wheat", "NameNetwork.R"))
```

If you clone this repository, `code/wheat/` will not be there, and nothing
needs it.  When you change a template in `code/`, make the same change in your
own filled-in copy, or you will quietly be running two different curations.
