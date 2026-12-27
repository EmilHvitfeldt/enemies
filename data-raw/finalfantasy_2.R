library(tidyverse)
library(rvest)

source("data-raw/ff_fandom.R")

folder <- "data-raw/finalfantasy_2"

base <- "https://finalfantasy.fandom.com"

## Download Sources ------------------------------------------------------------

if (FALSE) {
  all_links <- base |>
    paste0("/wiki/Bestiary_(Final_Fantasy_II)") |>
    read_html() |>
    html_element("div.multicolumn") |>
    html_elements("a") |>
    html_attr("href") |>
    unique()

  names <- basename(all_links)
  all_links <- paste0(base, all_links)

  fs::dir_create(folder)

  walk2(all_links, names, ff_fandom_source, folder = folder, .progress = TRUE)
}

## Parse Sources ---------------------------------------------------------------

# Roundworm is a disambiguation page, not an enemy page
all_files <- fs::dir_ls(folder)
all_files <- all_files[basename(all_files) != "Roundworm"]

# The GBA version is the only one with stats on every page, so it is used
# throughout. Some pages also have a second block of numbered fields ("2 gba")
# for Soul of Rebirth, which are ignored.
get_all_info <- function(file) {
  info <- get_enemy(file)
  stats <- get_enemy_stats(file)

  stats <- stats[str_detect(names(stats), "^gba( |$)")]
  names(stats) <- str_remove(names(stats), "^gba *")
  names(stats)[names(stats) == ""] <- "name"

  res <- tibble(
    name = stats$name,
    type = info[["type"]] %||% NA_character_
  )
  res <- vctrs::vec_cbind(res, stats[names(stats) != "name"])
  res$url <- basename(file)
  res
}

all_stats <- map(all_files, get_all_info) |>
  purrr::list_rbind() |>
  select(
    -prev,
    -`next`,
    -ends_with(" no")
  ) |>
  mutate(
    bestiary = as.integer(bestiary),
    url = paste0(base, "/wiki/", url)
  ) |>
  janitor::clean_names() |>
  arrange(bestiary)

# Both Emperor pages share a name
all_stats <- all_stats |>
  mutate(
    name = if_else(
      str_detect(url, "Emperor_\\(final_boss\\)"),
      "Emperor (Hell)",
      name
    )
  )

clean_numerics <- function(x) {
  x |>
    str_remove_all(",") |>
    str_extract("^[0-9]+") |>
    as.integer()
}

# Values like "3 - 50" are a count and a percentage, "9 - 75" is a range.
# A single value is used for both parts.
split_pair <- function(x, i) {
  x |>
    str_remove_all("[,%]") |>
    str_split(" *- *") |>
    map_int(\(x) as.integer(x[min(i, length(x))]))
}

clean_affinities <- function(x) {
  case_when(
    is.na(x) ~ "None",
    x == "" ~ "None",
    x == "-" ~ "None",
    x == "Resistant" ~ "Resist",
    .default = x
  )
}

finalfantasy_2 <- all_stats |>
  mutate(
    gil = if_else(gil == "None", "0", gil),
    magic_defense_pct = split_pair(magic_defense, 2),
    magic_defense = split_pair(magic_defense, 1),
    accuracy_pct = split_pair(accuracy, 2),
    accuracy = split_pair(accuracy, 1),
    evasion_pct = split_pair(evasion, 2),
    evasion = split_pair(evasion, 1),
    gil_min = split_pair(gil, 1),
    gil_max = split_pair(gil, 2),
    gil = floor((gil_min + gil_max) / 2)
  ) |>
  select(
    name,
    bestiary,
    rank,
    hp,
    mp,
    attack,
    defense,
    magic_defense,
    magic_defense_pct,
    accuracy,
    accuracy_pct,
    evasion,
    evasion_pct,
    gil,

    fire,
    ice,
    lightning,
    poison,
    body,
    death,
    matter,
    mind
  ) |>
  mutate(
    across(c(rank, hp, mp, attack, defense), clean_numerics),
    across(fire:mind, clean_affinities)
  )

# Strip wiki markup: [[target|label]] -> label, [[label]] -> label
clean_wiki <- function(x) {
  x |>
    str_remove_all("'''") |>
    str_replace_all("\\[\\[[^\\]|]*\\|([^\\]]*)\\]\\]", "\\1") |>
    str_remove_all("\\[\\[|\\]\\]") |>
    str_replace_all("< *br */? *>", ", ") |>
    str_remove_all("<[^>]*>") |>
    str_replace_all(" *, *(, *)+", ", ") |>
    str_replace_all(", *$", "") |>
    str_squish()
}

finalfantasy_2_info <- all_stats |>
  select(
    name,
    bestiary,
    type,
    location,
    drop,
    abilities,
    url
  ) |>
  mutate(
    type = case_when(
      is.na(type) | type == "" ~ "Enemy",
      .default = clean_wiki(type)
    ),
    across(c(location, drop, abilities), clean_wiki),
    drop = if_else(drop %in% c("", "None", "Nothing", "N/A"), NA, drop),
    abilities = if_else(abilities %in% c("", "None", "N/A"), NA, abilities)
  )

usethis::use_data(finalfantasy_2, overwrite = TRUE)
usethis::use_data(finalfantasy_2_info, overwrite = TRUE)
