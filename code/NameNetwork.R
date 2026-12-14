# Network of who names whom: a directed edge runs from a respondent to each
# ARS collaborator they listed.  Nodes are canonical names, as settled in
# output/SpecificObjectives Name Near Matches.csv by CurateNames.R.

library(tidyverse)

here::i_am("code/NameNetwork.R")

source(here::here("code", "CurateNames.R"))

# CurateNames.R has already settled the spellings in the long file and
# stripped the fields of anything that is not a person, so the collaborators
# only need splitting on their separator
edgesAll <- surveyLongCurated |>
  filter(!is.na(arsCollaborators)) |>
  transmute(from = name,
            to = str_split(arsCollaborators, ", "),
            setNumber) |>
  unnest(to) |>
  filter(!is.na(from), !is.na(to))

selfLoops <- sum(edgesAll$from == edgesAll$to)
cat("Mentions of a collaborator:", nrow(edgesAll), "\n")
cat("Respondents who listed themselves (self loops dropped):", selfLoops, "\n")

# Weight: how many Discovery Goals the respondent named that collaborator in
arsEdges <- edgesAll |>
  filter(from != to) |>
  count(from, to, name = "nGoals") |>
  arrange(desc(nGoals), from, to)

# Every person named anywhere is a node, so a respondent who listed no
# collaborators and was named by nobody still appears, unconnected
allPeople <- c(surveyLongCurated$name,
               surveyLongCurated$arsCollaborators |>
                 str_split(", ") |> unlist()) |>
  na.omit() |> unique() |> sort()

arsNodes <- tibble(name = allPeople) |>
  mutate(
    isRespondent = name %in% surveyLongCurated$name,
    # Out: people this person named.  In: people who named this person.
    namesGiven = map_int(name, \(x) sum(arsEdges$from == x)),
    timesNamed = map_int(name, \(x) sum(arsEdges$to == x))
  ) |>
  arrange(desc(timesNamed), desc(namesGiven), name)

cat("Nodes:", nrow(arsNodes), "of which respondents:",
    sum(arsNodes$isRespondent), "\n")
cat("Directed edges:", nrow(arsEdges), "\n")

write_csv(arsEdges, here::here("output", "SpecificObjectives Network Edges.csv"))
write_csv(arsNodes, here::here("output", "SpecificObjectives Network Nodes.csv"))

################################################################################
# Plot
################################################################################

if (!requireNamespace("igraph", quietly = TRUE))
  install.packages("igraph")
if (!requireNamespace("ggraph", quietly = TRUE))
  install.packages("ggraph")
if (!requireNamespace("tidygraph", quietly = TRUE))
  install.packages("tidygraph")

arsGraph <- tidygraph::tbl_graph(nodes = arsNodes, edges = arsEdges,
                                 directed = TRUE, node_key = "name")

set.seed(20250123)  # the project seed, so the layout is reproducible
ggraph::ggraph(arsGraph, layout = "fr") +
  ggraph::geom_edge_fan(
    aes(edge_width = nGoals),
    colour = "grey60", alpha = 0.6,
    arrow = grid::arrow(length = unit(2.5, "mm"), type = "closed"),
    start_cap = ggraph::circle(3, "mm"),
    end_cap = ggraph::circle(3, "mm")) +
  ggraph::scale_edge_width(range = c(0.3, 2), breaks = scales::breaks_pretty()) +
  ggraph::geom_node_point(aes(size = timesNamed + 1, colour = isRespondent)) +
  ggraph::geom_node_text(aes(label = name), size = 2.5, repel = TRUE,
                         max.overlaps = 20) +
  scale_colour_manual(values = c(`TRUE` = "steelblue", `FALSE` = "grey70"),
                      labels = c(`TRUE` = "Responded to the survey",
                                 `FALSE` = "Named only as a collaborator"),
                      name = NULL) +
  scale_size_area(max_size = 8, guide = "none") +
  labs(title = "ARS Specific Objectives: who names whom as a collaborator",
       subtitle = str_c(nrow(arsNodes), " people, ", nrow(arsEdges),
                        " directed edges; edge width is the number of ",
                        "Discovery Goals"),
       edge_width = "Discovery Goals") +
  theme_void() +
  theme(legend.position = "bottom")

ggsave(here::here("output", "SpecificObjectives Network.pdf"),
       width = 17, height = 17)
