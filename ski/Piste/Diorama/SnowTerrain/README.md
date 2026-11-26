# Snow cirque terrain study

The app opens in Relief mode. Drag to pan, pinch to zoom and twist two fingers to orbit. On Mac, drag to pan, Shift-drag to orbit and Command-drag to zoom. The inspector compares Flat and Relief at the same pan and zoom. Depth shows near surfaces in white and distant surfaces in dark blue. Wireframe exposes the actual retained triangles and gaps at silhouettes.

## Render and export

Open `Cirque.blend` to inspect the original scene or render another view. To rebuild the authored view with Blender 5.3 and export the calibrated runtime assets, run these commands from the Piste project directory.

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --python-exit-code 1 -P Diorama/SnowTerrain/build.py
uv run Diorama/SnowTerrain/export.py
/Applications/Blender.app/Contents/MacOS/Blender -b Diorama/SnowTerrain/Cirque.blend --python-exit-code 1 -P Diorama/SnowTerrain/detail.py
```

The active scene includes three Tyrolean chalets on the lower snow shelf. Their building collections come from `Diorama/Hut/Winter-chalet.blend` and `Diorama/Alpine-village.blend`. They are scaled by 2.65–3.65× for the overview. To reproduce the terrain-only version, append `-- bare` to the first command and run the two export steps as usual.

Cycles writes the beauty, camera depth and world-space normals together in one multilayer EXR in the system temporary directory. The beauty PNG uses the scene's AgX display transform. The exporter preserves the full-resolution float channels, verifies the depth convention against Blender raycasts, and writes the camera calibration and runtime files. One scene unit is one metre.

## Runtime

The Metal view uses an 8192 × 8192 Cycles beauty render of the same camera, packed by Xcode TextureConverter as an sRGB ASTC texture with mipmaps. The aligned 4096 × 4096 PNG is the fallback. Both use the same normalized texture coordinates, camera calibration and 513 × 513 array of axial depth samples. The inspector reports the loaded color resolution. A vertex shader unprojects samples into the original camera's local frame. An unlit fragment shader samples the plate with projective texture coordinates. Index buffers omit triangles that cross a depth jump. A flat copy of the plate fills small newly exposed regions. The normals and original Blender mesh stay in the authoring directory.

Pan and orbit are bounded because a single camera records only the first visible surface. At the limits of travel, an area behind a ridge can reveal the fallback image. Use the same pose in Flat, Relief and Wireframe to evaluate that effect. FPS measures submitted frames over elapsed display time and GPU milliseconds come from completed Metal command buffers when available.
