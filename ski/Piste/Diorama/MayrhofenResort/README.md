# Mayrhofen resort

The app opens on a 16.5 km square of Tyrolean elevation data covering Ahorn, Penken–Horberg, Finkenberg, Rastkogel and Eggalm. Open the piste name below the map to find a piste or lift by name, number or mountain. Selecting an entry frames it. The reset arrow returns to the resort overview. [Operator’s resort boundary](https://www.mayrhofen.at/en/mountopolis/winter/our-mountains)

## Coverage

The November 26, 2026 snapshot in `inventory.json` contains 62 operator piste entries and 47 lift entries. It includes facilities listed as closed. The app also draws mapped connectors, practice runs and additional branches. The operator lists some piste numbers several times. The secondary entries for 63, 75, and 77 Talabfahrt share their mapped network with the corresponding numbered descent. Red and black variants of 33 have separate selections. Number suffixes such as 4a and 77b are preserved. [Operator map](https://zillertal.intermaps.com/mayrhofen) · [Map inventory](https://zillertal.intermaps.com/mayrhofen/data?lang=en)

The map has 56 dashed lift alignments. An entry can include both sections of a gondola or several separate carpets under a shared practice-area name. OpenStreetMap supplies 54 alignments. The Mösl upper-station tow and short conveyor are approximate traces from the Land Tirol 2025 orthophoto. The advertised resort total of 61 lifts uses different counting units from the 47 entries in the interactive map. Individual seasonal carpet positions could not all be verified. [Tirol orthophoto](https://gis.tirol.gv.at/arcgis/rest/services/Service_Public/orthofoto/MapServer) · [Mösl practice area](https://www.mayrhofen.at/de/stories/mountopolis-mayrhofner-bergbahnen-geheimtipps-winter)

Three entries have a location marker and an **Area only** description in the directory. The Sun-Jet race course is located by the upper lift station. The Eggalm and Lämmerbichl practice conveyors are located by their practice areas. The available sources identify these sites but do not establish their individual alignments. [Eggalm practice area](https://www.hintertux.at/winter/familienurlaub-im-winter/kinderpark-eggalm/) · [Tux–Finkenberg facilities](https://www.tux.at/en/ski-holidays/snow-slope-report/)

## Map linework

The display uses 175 piste alignments generalized from 209 merged source traces. The cleanup removes short stubs and redundant connectors, preserves shared junctions between named pistes, and rounds incoming branches into their downhill continuation. Adjacent forks can share a map junction when they are connected by at most 30 m of surveyed trail. The Penken and Ahorn practice areas each use one narrower representative trail. At Penken this trail follows the mapped connection from piste 25 to the junction with piste 28. The short teaching lanes remain in the source data. Real station and valley endings remain. The geographic source traces stay in `centerlines.json`.

At both ends of each alignment the generator checks for short reversals in low-relief lift and junction areas. At the Horberg Baby Tour arrival, the displayed route meets piste 10 on its approach and ends at the shared fork with 14 and 31. The piste 10 transfer is shifted about 47 m for legibility.

Number badges favor stretches with room between neighboring pistes. Short transfers use a finer stroke, ski lifts use dashes, and the selected feature takes precedence at crossings. Faint 100 m elevation contours appear within the surveyed relief and fade when they become too dense to resolve.

## Rebuilding the app asset

From the project root, run these commands to retrieve the survey crop and generate `Piste/Ceramic/MayrhofenSurface.json`.

```sh
curl -fL 'https://gis.tirol.gv.at/arcgis/services/Service_Public/terrain/MapServer/WCSServer?SERVICE=WCS&VERSION=1.0.0&REQUEST=GetCoverage&COVERAGE=Gelaendemodell_5m_M28&CRS=EPSG:31254&BBOX=102150,218250,118650,234750&WIDTH=826&HEIGHT=826&FORMAT=GeoTIFF' -o /tmp/mayrhofen-dtm.tif
uv run Diorama/MayrhofenResort/prepare.py /tmp/mayrhofen-dtm.tif
```

The model uses metres. X increases westward, Z northward and Y upward. Its origin is easting 110400 m, northing 226500 m in EPSG:31254, with an elevation datum of 590 m. The 513 × 513 grid comes from the Land Tirol 5 m DTM, requested at about 20 m spacing and lightly smoothed. Terrain outside the resort tapers into the display floor. Piste and dash widths are cartographic. The app loads the packaged asset offline.

`centerlines.json` retains the OSM way IDs, geographic coordinates and source tags used for the linework. To refresh that snapshot, supply OSM API map XML tiles covering 11.68–11.883° E, 47.123–47.214° N to `python3 Diorama/MayrhofenResort/import_osm.py /path/to/tiles`. Review facility matches when updating the operator inventory. The generator checks operator ID coverage and accounts for every lift way in the extract.

Piste and lift geometry © OpenStreetMap contributors, available under ODbL. Elevation and orthophoto source **Datenquelle: Land Tirol – data.tirol.gv.at**, CC BY 4.0. The derived asset joins, reprojects and resamples the centerlines and simplifies the relief. [OpenStreetMap license](https://www.openstreetmap.org/copyright) · [Tirol terrain](https://www.tirol.gv.at/sicherheit/geoinformation/geodaten-tiris/laserscandaten/) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
