# Zell am Ziller and Gerlos

The app draws both sectors on one terrain surface. Piste 21 (Wilde Krimml) is selected when the map opens. The directory includes all 38 published piste numbers across the two sectors, with separate selections for the two difficulty variants of piste 18. It also includes mapped connectors, practice areas and 27 lift groups. Unnumbered special runs and ski-school areas have partial coverage. [Operator’s pistes and lifts](https://www.zillertalarena.com/en/winter/ski-area/lifts-slopes/) · [Map preview](Zell-Gerlos.jpg)

## Sources

- `centerlines.json` contains geographic coordinates grouped by piste or lift, keyed by the original OpenStreetMap way ID. Map data © OpenStreetMap contributors, ODbL. The offline build smooths lines and simplifies junctions for display. [OSM attribution and license](https://www.openstreetmap.org/copyright)
- Land Tirol’s terrain model provides the relief. The script samples an 18.6 km terrain crop in EPSG:31254 onto a 513 × 513 grid. The model tapers beyond the ski area. [Land Tirol terrain extract](https://gis.tirol.gv.at/arcgis/services/Service_Public/terrain/MapServer/WCSServer?SERVICE=WCS&VERSION=1.0.0&REQUEST=GetCoverage&COVERAGE=Gelaendemodell_5m_M28&CRS=EPSG:31254&BBOX=116200,225700,134800,244300&WIDTH=931&HEIGHT=931&FORMAT=GeoTIFF) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Copernicus DEM GLO-30 fills elevation gaps at the Tirol state boundary near Falschbach. Produced using Copernicus WorldDEM-30 © DLR e.V. 2010–2014 and © Airbus Defence and Space GmbH 2014–2018 provided under COPERNICUS by the European Union and ESA. All rights reserved. [GLO-30 data and license](https://copernicus-dem-30m.s3.amazonaws.com/readme.html) · [N47 E012 tile](https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N47_00_E012_00_DEM/Copernicus_DSM_COG_10_N47_00_E012_00_DEM.tif)

## Rebuild

Download the linked Tirol extract and Copernicus tile as `tirol.tif` and `N47_E012.tif`. Run this command from the project root to regenerate the bundled `Piste/Ceramic/ZellGerlosSurface.json`.

```sh
uv run Diorama/ZellGerlos/prepare.py tirol.tif N47_E012.tif
```
