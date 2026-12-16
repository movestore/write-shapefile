library('move2')
library('sf')
library('dplyr')
library('zip')

## geom:   "pts", "seg", "lins" or "all"  -> which data types to export
## format: "shp", "gpkg" or "both"        -> which file format(s) to write
rFunction <- function(data, geom = "all", format = "shp", ...) {
  layerNames <- list(pts = "points", seg = "segments", lins = "lines",
                     all = c("points", "segments", "lines"))[[geom]]
  if (is.null(layerNames)) stop("Unknown value for setting 'Data to export': ", geom)
  if (!format %in% c("shp", "gpkg", "both")) stop("Unknown value for setting 'Output format': ", format)

  outDir <- Sys.getenv("APP_ARTIFACTS_DIR", "artefact-mock")
  dir.create(outDir, showWarnings = FALSE, recursive = TRUE)

  layers <- makeLayers(data, layerNames)
  if (format %in% c("shp", "both"))  writeShapefiles(layers, outDir)
  if (format %in% c("gpkg", "both")) writeGeoPackage(layers, outDir)

  return(data)
}

## Builds the requested layers as plain sf objects with the original column names.
makeLayers <- function(data, layerNames) {
  ## all track attributes are added to the locations
  events <- mt_as_event_attribute(data, names(mt_track_data(data)))
  points <- toPlainSf(events)
  layers <- list()

  if ("points" %in% layerNames) layers$points <- points

  if ("segments" %in% layerNames) {
    ## mt_segments() gives a line to the next location of the same track,
    ## or a point for the last location of a track: only the lines are kept
    segments <- st_set_geometry(points, mt_segments(events))
    layers$segments <- segments[st_geometry_type(segments) == "LINESTRING" & !st_is_empty(segments), ]
  }

  if ("lines" %in% layerNames) {
    ## one line per track with the track attributes
    layers$lines <- toPlainSf(mt_track_lines(data[!st_is_empty(data), ]))
  }
  layers
}

## Turns a move2 object into a plain sf object. A layer can hold only one geometry, so other
## location columns (e.g. deploy_on_location) are kept as text (WKT). Columns that are all NA are dropped.
toPlainSf <- function(x) {
  x <- st_sf(as.data.frame(x))
  for (col in setdiff(names(x), attr(x, "sf_column"))) {
    if (inherits(x[[col]], "sfc")) x[[col]] <- ifelse(st_is_empty(x[[col]]), NA, st_as_text(x[[col]]))
  }
  x %>% select(where(~ !all(is.na(.x))))
}

## Shapefile: all layers in one zip file, column names shortened to max. 10 characters.
writeShapefiles <- function(layers, outDir) {
  vocab <- read.csv(getAuxiliaryFilePath("vocab")) # MovebankVocab_ShapefileNamesF.csv
  shpDir <- file.path(tempdir(), "shapefiles")
  unlink(shpDir, recursive = TRUE)
  dir.create(shpDir)

  renamed <- character()
  for (lyr in names(layers)) {
    x <- shapefileValues(layers[[lyr]])
    old <- setdiff(names(x), attr(x, "sf_column"))
    new <- shortNames(old, vocab)
    names(x)[match(old, names(x))] <- new
    renamed <- union(renamed, paste(old, new, sep = " -> ")[old != new])
    st_write(x, file.path(shpDir, paste0(lyr, ".shp")), quiet = TRUE)
  }
  if (length(renamed) > 0) logger.info("Shapefile column names shortened: %s", paste(renamed, collapse = ", "))

  zip::zip(file.path(outDir, "shapefiles.zip"), list.files(shpDir, full.names = TRUE), mode = "cherry-pick")
  logger.info("Shapefile(s) for %s written to shapefiles.zip.", paste(names(layers), collapse = ", "))
}

## GeoPackage: one file with one layer per data type, original column names and types kept.
writeGeoPackage <- function(layers, outDir) {
  gpkgFile <- file.path(outDir, "tracks.gpkg")
  for (lyr in names(layers)) {
    st_write(layers[[lyr]], gpkgFile, layer = lyr, driver = "GPKG", quiet = TRUE)
  }
  logger.info("GeoPackage layer(s) %s written to tracks.gpkg.", paste(names(layers), collapse = ", "))
}

## Shapefiles cannot store date-times (only dates) nor large whole numbers such as Movebank IDs.
## These are written as text, so the time of day and the exact IDs are kept.
shapefileValues <- function(x) {
  for (col in setdiff(names(x), attr(x, "sf_column"))) {
    v <- x[[col]]
    bigWhole <- is.double(v) && !is.object(v) && any(abs(v) > .Machine$integer.max, na.rm = TRUE) && all(v == round(v), na.rm = TRUE)
    if (inherits(v, "POSIXt")) {
      x[[col]] <- format(v, "%Y-%m-%d %H:%M:%OS3", tz = "UTC")
    } else if (inherits(v, "integer64")) {
      x[[col]] <- as.character(v)
    } else if (bigWhole) {
      txt <- format(v, scientific = FALSE, trim = TRUE)
      txt[is.na(v)] <- NA
      x[[col]] <- txt
    }
  }
  x
}

## Shortens names to max. 10 characters (shapefile limit): lower case, only letters, digits and "_".
## Movebank attributes use the vocabulary file, other long names keep their consonants.
## Duplicates get a number at the end; the first occurrence keeps its name.
shortNames <- function(names, vocab) {
  clean <- function(s) gsub("^_|_$", "", gsub("[^a-z0-9]+", "_", tolower(s)))

  nms <- clean(names)
  long <- nchar(nms) > 10
  ix <- match(nms, clean(vocab$name))
  inVocab <- long & !is.na(ix)
  nms[inVocab] <- clean(vocab$shortname_mx10)[ix[inVocab]]
  nms[long & !inVocab] <- gsub("[aeiou]", "", nms[long & !inVocab])
  nms <- clean(substr(nms, 1, 10))

  for (i in seq_along(nms)) {
    base <- nms[i]
    k <- 0
    while (nms[i] %in% nms[seq_len(i - 1)]) {
      k <- k + 1
      nms[i] <- paste0(substr(base, 1, 10 - nchar(k)), k)
    }
  }
  nms
}
