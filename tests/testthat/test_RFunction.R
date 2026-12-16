library('move2')
library('sf')
library('zip')

test_data <- test_data("input3_move2loc_LatLon.rds")

## runs rFunction with a fresh, empty artefact directory and returns the result and that directory
run_app <- function(...) {
  dir <- tempfile("artefacts-")
  dir.create(dir)
  withr::local_envvar(APP_ARTIFACTS_DIR = dir)
  result <- rFunction(data = test_data, ...)
  list(result = result, dir = dir)
}

## unzips shapefiles.zip from an artefact directory and returns the folder
unzip_shapefiles <- function(dir) {
  out <- tempfile("shp-")
  zip::unzip(file.path(dir, "shapefiles.zip"), exdir = out)
  out
}

## a small sf object with one numeric column "value"
make_sf <- function() {
  sf::st_sf(value = c(1, 2), geometry = sf::st_sfc(sf::st_point(c(0, 0)), sf::st_point(c(1, 1)), crs = 4326))
}

test_vocab <- data.frame(name = "acceleration raw x", shortname_mx10 = "acc_raw_x")


## ---- shortNames ----

test_that("short names are kept (lower case), long names use the vocabulary or consonants", {
  expect_equal(shortNames(c("timestamp", "Height", "acceleration_raw_x", "some_long_attribute"), test_vocab),
               c("timestamp", "height", "acc_raw_x", "sm_lng_ttr"))
})

test_that("duplicate short names are numbered, first occurrence is kept", {
  expect_equal(shortNames(c("sensor_type_id", "sensor_type_ids"), test_vocab),
               c("snsr_typ_d", "snsr_typ_1"))
})

test_that("short names contain only letters, digits and '_' and do not end with '_'", {
  expect_equal(shortNames(c("tag_number_of_deployments", "study.number.of.deployments", "a-b c"), test_vocab),
               c("tg_nmbr_f", "stdy_nmbr", "a_b_c"))
})

test_that("many duplicates stay unique and max. 10 characters", {
  actual <- shortNames(paste0("measurement_value_", letters[1:12]), test_vocab)
  expect_false(anyDuplicated(actual) > 0)
  expect_true(all(nchar(actual) <= 10))
})


## ---- shapefileValues ----

test_that("date-times become text with the time of day", {
  x <- make_sf()
  x$timestamp <- as.POSIXct(c("2021-07-01 19:19:59", "2021-07-02 06:00:00"), tz = "UTC")
  actual <- shapefileValues(x)
  expect_equal(actual$timestamp, c("2021-07-01 19:19:59.000", "2021-07-02 06:00:00.000"))
  expect_equal(actual$value, x$value)
})

test_that("large whole numbers (IDs) become text, other numbers stay numeric", {
  x <- make_sf()
  x$event_id <- c(19196328498, NA)
  x$speed <- c(1.5, 1e10 + 0.5)
  x$tag_id <- bit64::as.integer64(c(1600779812, 1600779813))
  x$tag_voltage <- units::set_units(c(3.8, 3.9), "V")
  actual <- shapefileValues(x)
  expect_equal(actual$tag_voltage, x$tag_voltage)
  expect_equal(actual$event_id, c("19196328498", NA))
  expect_equal(actual$tag_id, c("1600779812", "1600779813"))
  expect_true(is.numeric(actual$value))
  expect_true(is.numeric(actual$speed))
})


## ---- toPlainSf ----

test_that("extra geometry columns become WKT text, empty ones NA, all-empty ones are dropped", {
  x <- make_sf()
  x$deploy_on_location <- sf::st_sfc(sf::st_point(c(14.99, 37.75)), sf::st_point(), crs = 4326)
  x$capture_location <- sf::st_sfc(sf::st_point(), sf::st_point(), crs = 4326)
  actual <- toPlainSf(x)
  expect_equal(actual$deploy_on_location, c("POINT (14.99 37.75)", NA))
  expect_false("capture_location" %in% names(actual))
  expect_equal(attr(actual, "sf_column"), "geometry")
})


## ---- rFunction ----

test_that("writing the shapefile gives no GDAL warnings", {
  expect_no_warning(run_app(geom = "all", format = "shp"))
})

test_that("input data are returned unchanged", {
  run <- run_app(geom = "pts", format = "shp")
  expect_identical(run$result, test_data)
})

test_that("default settings write all three shapefiles into one zip and no GeoPackage", {
  run <- run_app()
  expect_true(file.exists(file.path(run$dir, "shapefiles.zip")))
  expect_false(file.exists(file.path(run$dir, "tracks.gpkg")))
  files <- zip::zip_list(file.path(run$dir, "shapefiles.zip"))$filename
  for (lyr in c("points", "segments", "lines")) {
    expect_true(all(paste0(lyr, c(".shp", ".shx", ".dbf", ".prj")) %in% files), info = lyr)
  }
})

test_that("only the selected data type is written", {
  run <- run_app(geom = "seg", format = "shp")
  files <- zip::zip_list(file.path(run$dir, "shapefiles.zip"))$filename
  expect_true("segments.shp" %in% files)
  expect_false(any(c("points.shp", "lines.shp") %in% files))
})

test_that("shapefile column names are unique and max. 10 characters", {
  run <- run_app(geom = "all", format = "shp")
  shpDir <- unzip_shapefiles(run$dir)
  for (lyr in c("points", "segments", "lines")) {
    shp <- sf::st_read(file.path(shpDir, paste0(lyr, ".shp")), quiet = TRUE)
    attr_names <- setdiff(names(shp), attr(shp, "sf_column"))
    expect_true(all(nchar(attr_names) <= 10), info = lyr)
    expect_false(anyDuplicated(tolower(attr_names)) > 0, info = lyr)
  }
})

test_that("points shapefile has one row per location, lines shapefile one row per track", {
  run <- run_app(geom = "all", format = "shp")
  shpDir <- unzip_shapefiles(run$dir)
  pts <- sf::st_read(file.path(shpDir, "points.shp"), quiet = TRUE)
  lns <- sf::st_read(file.path(shpDir, "lines.shp"), quiet = TRUE)
  nonempty <- test_data[!sf::st_is_empty(test_data), ]
  expect_equal(nrow(pts), nrow(test_data))
  expect_equal(nrow(lns), length(unique(mt_track_id(nonempty))))
})

test_that("timestamps in the shapefile keep the time of day", {
  run <- run_app(geom = "pts", format = "shp")
  pts <- sf::st_read(file.path(unzip_shapefiles(run$dir), "points.shp"), quiet = TRUE)
  expect_equal(pts$timestamp, format(mt_time(test_data), "%Y-%m-%d %H:%M:%OS3", tz = "UTC"))
})

test_that("GeoPackage only: one file with the selected layer, no zip", {
  run <- run_app(geom = "pts", format = "gpkg")
  gpkg <- file.path(run$dir, "tracks.gpkg")
  expect_true(file.exists(gpkg))
  expect_false(file.exists(file.path(run$dir, "shapefiles.zip")))
  expect_equal(sf::st_layers(gpkg)$name, "points")
})

test_that("both formats with all data types: zip and GeoPackage with three layers", {
  run <- run_app(geom = "all", format = "both")
  gpkg <- file.path(run$dir, "tracks.gpkg")
  expect_true(file.exists(file.path(run$dir, "shapefiles.zip")))
  expect_setequal(sf::st_layers(gpkg)$name, c("points", "segments", "lines"))
})

test_that("GeoPackage keeps the original column names", {
  run <- run_app(geom = "pts", format = "gpkg")
  pts <- sf::st_read(file.path(run$dir, "tracks.gpkg"), layer = "points", quiet = TRUE)
  expect_true(mt_time_column(test_data) %in% names(pts))
  expect_true(mt_track_id_column(test_data) %in% names(pts))
})

test_that("segments are lines only", {
  run <- run_app(geom = "seg", format = "gpkg")
  seg <- sf::st_read(file.path(run$dir, "tracks.gpkg"), layer = "segments", quiet = TRUE)
  expect_true(nrow(seg) > 0)
  expect_true(all(sf::st_geometry_type(seg) == "LINESTRING"))
})

test_that("unknown setting values give an error", {
  expect_error(run_app(geom = "xyz"))
  expect_error(run_app(format = "kml"))
})
