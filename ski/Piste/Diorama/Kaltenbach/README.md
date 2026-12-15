# Kaltenbach

Start at **Kaltenbach**. Tap the valley station label to see the Hochzillertal III gondola. Piste 1, the Stephan Eberharter Goldpiste, leads back down to the same station. Tap a line or number to identify it, or tap the name at the bottom to browse all pistes and lifts by sector. Hochzillertal and Hochfügen have independent piste numbers.

Follow the straight charcoal lines between station dots to trace the lifts. Gondolas and chairlifts have solid lines. Surface lifts have dashed lines. Each name follows its cable and includes a lift symbol. Tap a name or cable to highlight the lift in orange. Zoom in to see more names where space is tight.

The same schematic curves represent all 50 piste groups at every zoom level. The overview emphasizes the main descents. Zooming in gives branches more contrast, reveals short practice lifts and makes space for additional numbers. Nearby parallel lifts share a symbol until you select a specific lift. The guide simplifies bends and groups nearby stations, so its curves are approximate even at close range.

Each number stays on the same bend as you pan, rotate or zoom. When labels crowd together, the selected piste takes priority. Other numbers fade out and return at the same spot once there’s room. You can still select a piste by tapping its line.

[Watch the map move from Neuhütte to the Zillertal Shuttle](Label-motion.mp4). Compare the [Mac overview](Kaltenbach.jpg) and [iPhone overview](Kaltenbach-iPhone.jpg), or look closer at [Neuhütte](Neuhuette.jpg) and the [Hochfügen lifts](Hochfuegen.jpg).

The directory includes 46 numbered or lettered runs and variants, four unnumbered groups and 35 mapped lifts. `overview.py` defines shared junctions for the curves, including the section where Hochfügen pistes 1 and 2 follow the same track. The map covers lift-connected terrain, including the Zillertal Shuttle and Wedelexpress. The separate Spieljoch ski area, the proposed Hochfügen 10a alignment and practice lifts without mapped centerlines are outside this extract. [Operator’s directory](https://zillertal.intermaps.com/hochzillertal_spieljoch/data?lang=de)

## Kristallhütte

Tap the orange fork and knife near the top of **Kristall-Express**. Choose a day to see the music lineup. A dot marks days with a special event. **All dates** lets you pick a date or browse the remaining events this winter. Switch between **Food** and **Drinks** for prices. The full menu and table reservations open on the restaurant’s site.

[Watch the iPhone walkthrough](Kristallhuette.mp4) or preview the restaurant on [iPhone](Kristallhuette-iPhone.jpg) and [Mac](Kristallhuette.jpg).

The app includes one restaurant. Its [winter menu](https://www.kristallhuette.at/eat), [music programme and hours](https://www.kristallhuette.at/move) and [access information](https://www.kristallhuette.at/faq) were checked on 14 December 2026. The highlights and calendar work offline. To refresh them, update `Piste/Ceramic/Kristallhuette.swift` and check the [full menu link](https://www.kristallhuette.at/final_KuP-KH-ReturnOfLove.pdf). The calendar uses Vienna time from 5 December 2026 through 11 April 2027. A dated listing takes priority over the weekly lineup. The lounge opening time is separate from individual set times.

The pin uses [OpenStreetMap node 331948842](https://www.openstreetmap.org/node/331948842) at 47.2502008° N, 11.8385679° E. After projection to EPSG:31254, the map coordinates are `(112300 − easting, northing − 237700)` in metres. The header uses [Kristallhütte](https://commons.wikimedia.org/wiki/File:Kristallh%C3%BCtte_-_panoramio.jpg) by DARIUSzpre, 2011, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). The original photograph is bundled with the app and cropped to fit the header on screen.

## Sources and rebuild

The lift symbols follow the [Zillertal lift directory](https://www.zillertal.at/en/lifts) and [Hochfügen lift directory](https://www.hochfuegenski.com/en/live-news/opened-lifts-slopes/). Chairlift signs omit the chair capacity to save space. The directory retains the full names. See also the [operator’s piste map](https://www.hochzillertal.com/en/service/folders-brochures).

The optional `label_at` argument in `overview.py` pins a number or lift name to the first path. For a piste, the integer part is a zero-based knot index and the fractional part is the Bézier parameter along the next span. For a lift, the value is the fraction of the cable from the lower station. The default is the middle of the knot sequence. On macOS, the tests compile the app’s Swift layout code and check a full rotation, a pan, edge visibility and taps on angled lift names.

The grouped centerlines in `centerlines.json` retain OpenStreetMap way IDs and geographic coordinates. Piste membership for Hochfügen 1, 2 and 5 also uses the OSM route relations. Map data © OpenStreetMap contributors, ODbL. [OSM attribution and license](https://www.openstreetmap.org/copyright)

The relief derives from the Land Tirol elevation model, resampled to a 513 × 513 grid on a 15.6 km square in EPSG:31254. The terrain keeps its surveyed heights across the crop. A separate mask fades the shading and contours into the background. Download the linked GeoTIFF as `tirol.tif` and run the command below from the project root to rebuild the offline app asset. [Land Tirol terrain extract](https://gis.tirol.gv.at/arcgis/services/Service_Public/terrain/MapServer/WCSServer?SERVICE=WCS&VERSION=1.0.0&REQUEST=GetCoverage&COVERAGE=1&CRS=EPSG:31254&BBOX=104500,229900,120100,245500&WIDTH=781&HEIGHT=781&FORMAT=GeoTIFF) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

```sh
uv run Diorama/Kaltenbach/prepare.py tirol.tif
python3 -m unittest discover -s Diorama/Kaltenbach
```
