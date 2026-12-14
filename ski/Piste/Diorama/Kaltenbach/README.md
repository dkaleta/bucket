# Kaltenbach

Start at **Kaltenbach**. Tap the valley station label to see the Hochzillertal III gondola. Piste 1, the Stephan Eberharter Goldpiste, leads back down to the same station. Tap a line or number to identify it, or tap the selected name to browse all pistes and lifts by sector. Hochzillertal and Hochfügen have independent piste numbers.

The same schematic curves represent all 50 piste groups at every zoom level. The overview emphasizes the main descents. Zooming in gives branches more contrast, reveals short practice lifts and makes space for additional numbers. Nearby parallel lifts share a symbol until you select a specific lift. The guide simplifies bends and groups nearby stations, so its curves are approximate even at close range.

Each number stays on the same bend as you pan, rotate or zoom. When labels crowd together, the selected piste takes priority. Other numbers fade out and return at the same spot once there’s room. You can still select a piste by tapping its line.

[Watch piste 2, Neuhütte, in motion](Label-motion.mp4) or compare the [Mac overview](Kaltenbach.jpg) with the [close-up](Neuhuette.jpg). See also the [iPhone overview](Kaltenbach-iPhone.jpg) and the [operator’s piste map](https://www.hochzillertal.com/en/service/folders-brochures).

The directory includes 46 numbered or lettered runs and variants, four unnumbered groups and 35 mapped lifts. `overview.py` defines shared junctions for the curves, including the section where Hochfügen pistes 1 and 2 follow the same track. The map covers lift-connected terrain, including the Zillertal Shuttle and Wedelexpress. The separate Spieljoch ski area, the proposed Hochfügen 10a alignment and practice lifts without mapped centerlines are outside this extract. [Operator’s directory](https://zillertal.intermaps.com/hochzillertal_spieljoch/data?lang=de)

## Sources and rebuild

The optional `label_at` argument in `overview.py` pins a number to a position on the first path. The integer part is a zero-based knot index and the fractional part is the Bézier parameter along the next span. Short runs and lifts default to the middle of the knot sequence. On macOS, the tests compile the app’s Swift layout code and check a full rotation, a pan and repeated movements near an edge.

The grouped centerlines in `centerlines.json` retain OpenStreetMap way IDs and geographic coordinates. Piste membership for Hochfügen 1, 2 and 5 also uses the OSM route relations. Map data © OpenStreetMap contributors, ODbL. [OSM attribution and license](https://www.openstreetmap.org/copyright)

The relief derives from the Land Tirol elevation model, resampled to a 513 × 513 grid on a 15.6 km square in EPSG:31254. The terrain keeps its surveyed heights across the crop. A separate mask fades the shading and contours into the background. Download the linked GeoTIFF as `tirol.tif` and run the command below from the project root to rebuild the offline app asset. [Land Tirol terrain extract](https://gis.tirol.gv.at/arcgis/services/Service_Public/terrain/MapServer/WCSServer?SERVICE=WCS&VERSION=1.0.0&REQUEST=GetCoverage&COVERAGE=1&CRS=EPSG:31254&BBOX=104500,229900,120100,245500&WIDTH=781&HEIGHT=781&FORMAT=GeoTIFF) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

```sh
uv run Diorama/Kaltenbach/prepare.py tirol.tif
python3 -m unittest discover -s Diorama/Kaltenbach
```
