# Write Shapefile
MoveApps

Github repository: *github.com/movestore/write-shapefile*

## Description
This App writes the input data as points, line segments and/or track lines to a zipped set of shapefiles and/or a GeoPackage, ready to open in GIS software such as QGIS or ArcGIS.

## Documentation
All track attributes of the input move2 data set are added to the locations, so all information is written to the output files. Attributes that are NA for all locations are dropped. According to the user's selection, the following data types are created:

- **Points**: all locations with all location and track attributes.
- **Line segments**: one line between each pair of consecutive locations of a track. Each segment carries the attributes of its start location; the last location of each track therefore has no segment.
- **Track lines**: one line per track with the track attributes. Locations without coordinates are left out.

The data are written with `st_write()` from the sf package: as shapefiles (all selected data types together in one zip file), as a GeoPackage (one file with one layer per selected data type), or both. The coordinate reference system of the input data is kept. The input data set is passed on unchanged to a possible next App.

**GeoPackage or shapefile?** The GeoPackage keeps all column names, timestamps and numbers exactly as they are in the input data. Shapefiles are an older format with some limitations; the App handles them as follows:

- **Column names** may have max. 10 characters. Longer names are shortened: Movebank attributes are renamed systematically (see the provided vocabulary file `MovebankVocab_ShapefileNamesF.csv`), other attributes keep their (up to) first 10 consonants. If this leaves duplicate names, a number is added at the end. Shortened names contain only lower case letters, digits and "_". All renamed columns are listed in the App logs. If you need the original names, choose the GeoPackage or use the [Write CSV App](https://www.moveapps.org/apps/browser/4433bb0b-f603-413b-bf79-8e2483825d9c).
- **Timestamps** can only be stored as dates without time. To keep the time of day, all timestamp columns are written as text in the format `YYYY-MM-DD HH:MM:SS.sss` (UTC).
- **Large whole numbers** such as Movebank IDs (`event_id`, `deployment_id`, `tag_id`, `individual_id`, `study_id`) do not fit into shapefile number fields. They are written as text, so they stay exact.

In both formats each layer can hold only one geometry. Further location attributes of the data (e.g. `deploy_on_location`, `main_location`) are therefore written as text coordinates (WKT, e.g. `POINT (14.99 37.75)`).

### Application scope
#### Generality of App usability
This App can be used with any move2 location data set.

#### Required data properties
The App should work for any kind of location data.

### Input type
`move2::move2_loc`

### Output type
`move2::move2_loc`

### Artefacts
`shapefiles.zip`: zip file with one shapefile (`.shp`, `.shx`, `.dbf`, `.prj`) per selected data type: `points`, `segments` and/or `lines`. Created if the output format is "Shapefile" or "Both".

`tracks.gpkg`: GeoPackage with one layer per selected data type: `points`, `segments` and/or `lines`. Created if the output format is "GeoPackage" or "Both".

### Settings
**Data to export (`geom`):** Select which data types to export: "Points", "Line segments", "Track lines" or "All three". Default: All three.

**Output format (`format`):** Select the file format: "Shapefile", "GeoPackage" or "Both". Default: Shapefile.

### Changes in output data
The input data remain unchanged.

### Most common errors
Please make an issue in this Github repository.

### Null or error handling
**Data:** The full input data set is returned for further use in a next App and cannot be empty.

**Settings:** If a setting has an unknown value, the App stops with an error naming the setting.

### Changes compared to the previous version
- The five settings (file name, points, segments, lines, GeoPackage) are replaced by two: "Data to export" and "Output format". A GeoPackage can now be created without shapefiles.
- Output files have fixed names: all shapefiles are in one zip file `shapefiles.zip` (before: one zip file per data type), all GeoPackage layers are in one file `tracks.gpkg` (before: one file per data type).
- Shapefiles now keep the time of day of timestamps, exact Movebank IDs and further location attributes, which were lost before.
