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
