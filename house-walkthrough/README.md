# Apartment · 141.40 m²

Open **Apartment.html** in Safari or a recent WebGL 2 browser. It works offline and opens on the furnished 3D cutaway. Select a room to enter it. The Rooms menu lists every destination. The tree icon includes the garden in either plan view.

| Control | Action |
|---|---|
| 1 / 2 / 3 | 3D view, labeled floor plan, walk |
| Drag | Orbit in 3D, pan on the floor plan, or look around while walking |
| Scroll or pinch | Zoom either plan |
| Shift + drag | Pan in the 3D view |
| W A S D or click the floor | Walk around |
| Arrow keys | Move and turn |
| Miniature map | Jump to another room |
| L | Toggle accent lighting |

The area labels come from the supplied PDF. Room outlines, door widths and garden boundaries were scaled from the drawing and are approximate. The kitchen, dining and living area, entrance hall, bathroom, nursery, main bedroom, laundry and pantry were modeled from IMG_2625.jpeg through IMG_2641.jpeg. The office retains the original photo-based model. Furniture dimensions, colors and placement are estimates. The separate WC has sample fixtures. The ceiling height is estimated at 2.55 m. The terrace, hedges, finishes and distant scenery are illustrative. Interior doors and garden access points are shown open for navigation. The cutaway lowers the walls and some cabinets to make the rooms easier to see.

**Apartment.glb** is the separate model in metres. After importing into Blender, hide Skyline and Ceiling for an unobstructed view from above. Garden can also be hidden. The standalone exports include the office screen texture, exterior view and apartment layout. The existing public office tour is separate.

Run `npm run apartment` to rebuild from the original photos or `npm run apartment-ui` to update the viewer from the GLB. Use `npm run test-apartment` to validate the model and test navigation. The plan coordinates, room names and collision shapes live in `apartment/layout.mjs`, and the shell in `apartment/model.mjs`. Furnishings are grouped in `apartment/living.mjs`, `apartment/bedrooms.mjs` and `apartment/utility.mjs`. Build prerequisites are listed below.

---

# Office · 12.41 m²

Double-click **Office.html** to walk through the room in a recent browser with WebGL 2. The viewer works offline. Its geometry, lighting, and textures are embedded. Both exported files contain photo details, including the monitor and garden view.

| Control | Action |
| --- | --- |
| Drag | Look around or orbit the overview |
| Click or tap the floor | Walk around obstacles or enter from the overview |
| W A S D | Move relative to the direction you face |
| Arrow keys | Move forward and back or turn |
| Q / E | Lower or raise the camera |
| 1 / 2 / 3 / 4 | Entry, seated at the desk, seated on the sofa, overhead |
| L | Switch the accent lights |
| ? | Show the controls |

**Office.glb** uses metres. Its default scene is open at the top. The walkthrough scene adds the ceiling and outdoor photo backdrop. In Blender, hide the Ceiling and Landscape objects for an overhead view. Lighting is baked into the vertex colors, so moving objects in an editor leaves their shading in place.

## Scale and assumptions

The floor plan's proportions and 12.41 m² label give a room approximately 4.11 × 3.02 m. The long axis runs from the entry towards the garden. The ceiling height of 2.55 m and the heights and positions of furniture are estimates from the photos. The exterior combines projected photo textures at several depths. Only the office is walkable.

## Rebuilding

On macOS with Node.js 22 or newer and Xcode command line tools, run `npm ci` and `npm run build` in the folder with the original HEIC files. Run `npm run ui` for viewer-only changes using the existing GLB. The build uses sips for HEIC decoding and clang++ for the light bake. Run `npm test` with Google Chrome installed to validate the GLB and exercise the offline viewer.

- `src/model.mjs` defines the room and furniture.
- `src/textures.mjs` maps the photos and generates small material patterns.
- `src/light.cpp` bakes daylight, ambient shadows and task lighting.
- `src/page.html` and `src/view.js` implement the interface and navigation.
