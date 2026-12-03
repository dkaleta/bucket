# Mayrhofen · Penken

The ceramic study shows the Penken–Horberg slopes in Mayrhofen. The three selectable descents are 29 Horberg Baby Tour, 31 Lärchwald (main descent), and 34 Harakiri. [Mayrhofen piste index](https://www.mayrhofen.at/en/mountopolis/winter/piste-map-open-lifts)

Rebuild the bundled height grid and centerlines from the repository root with `uv run Diorama/PenkenCeramic/prepare.py`. The script reads the original 5 m elevation grid in `Terrain/Penken-5m.tif` and the geographic coordinates in `Piste/MapAssets/PenkenTrails.json`. It writes `Piste/Ceramic/PenkenSurface.json`.

The 3 km square crop is centered at easting 112030 m and northing 227420 m in EPSG:31254. Model units are metres. X increases westward, Z northward, and Y upward from 1530 m above sea level. The 257 × 257 grid stores heights in decimetres. A 14 m Gaussian filter softens the relief, and the outer edge blends into the studio floor. The three centerlines lie inside the unblended region. Ribbon width is a display setting.

Elevation source **Datenquelle: Land Tirol – data.tirol.gv.at**. The derived grid is cropped, smoothed, resampled, and tapered. [Terrain dataset](https://www.tirol.gv.at/sicherheit/geoinformation/geodaten-tiris/laserscandaten/) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

Piste centerlines **© OpenStreetMap contributors**, available under the Open Database License. The script reprojects, joins, resamples and lightly smooths the mapped ways. [29](https://www.openstreetmap.org/way/97725123) · [31](https://www.openstreetmap.org/way/31839907) · [34 upper](https://www.openstreetmap.org/way/29191263) · [34 lower](https://www.openstreetmap.org/way/1577823350) · [OSM attribution and license](https://www.openstreetmap.org/copyright)

Dashed lines trace three lift alignments from the same OSM extract. Kombibahn provides access to the Horberg Baby Tour sector, Lärchwald returns from the shared finish area toward piste 31, and Knorren serves Harakiri. The map draws the lift corridors on the terrain surface. [Operator’s tour suggestions](https://www.mayrhofen.at/en/mountopolis/winter/tour-suggestions) · [Kombibahn](https://www.openstreetmap.org/way/97725127) · [Lärchwald](https://www.openstreetmap.org/way/29160843) · [Knorren](https://www.openstreetmap.org/way/26158183)
