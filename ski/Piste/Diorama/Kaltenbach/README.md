# Kaltenbach

Kaltenbach opens on piste 1, the Stephan Eberharter Goldpiste down to the valley station. Hochzillertal and Hochfügen share one terrain. Their piste numbering starts independently, so the directory groups results by sector. [Map preview](Kaltenbach.jpg) · [Operator’s piste map](https://www.hochzillertal.com/en/service/folders-brochures)

The map has 50 selectable piste groups and 35 mapped lifts. The groups include numbered descents, variants such as the two Topjet runs, and connecting pistes. The Hochfügen routes 1 and 2 share part of their descent. The map covers lift-connected terrain, including the Zillertal Shuttle and Wedelexpress. The separate Spieljoch ski area, the proposed Hochfügen 10a alignment and practice lifts without mapped centerlines are outside this extract. [Operator’s directory](https://zillertal.intermaps.com/hochzillertal_spieljoch/data?lang=de)

## Sources and rebuild

The grouped centerlines in `centerlines.json` retain OpenStreetMap way IDs and geographic coordinates. Piste membership for Hochfügen 1, 2 and 5 also uses the OSM route relations. Map data © OpenStreetMap contributors, ODbL. [OSM attribution and license](https://www.openstreetmap.org/copyright)

The relief derives from the Land Tirol elevation model, resampled to a 513 × 513 grid on a 15.6 km square in EPSG:31254. It tapers to the background beyond the resort. Download the linked GeoTIFF as `tirol.tif` and run the command below from the project root to rebuild the offline app asset. [Land Tirol terrain extract](https://gis.tirol.gv.at/arcgis/services/Service_Public/terrain/MapServer/WCSServer?SERVICE=WCS&VERSION=1.0.0&REQUEST=GetCoverage&COVERAGE=Gelaendemodell_5m_M28&CRS=EPSG:31254&BBOX=104500,229900,120100,245500&WIDTH=781&HEIGHT=781&FORMAT=GeoTIFF) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

```sh
uv run Diorama/Kaltenbach/prepare.py tirol.tif
```
