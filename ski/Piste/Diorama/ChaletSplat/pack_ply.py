# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy"]
# ///
"""Pack the source's degree-zero Gaussian PLY for the native Metal preview."""

import sys
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation
from scipy.special import expit

source, destination = map(Path, sys.argv[1:])
with source.open("rb") as handle:
    fields = []
    count = None
    for line in handle:
        words = line.decode("ascii").split()
        if words[:1] == ["format"] and words[1:] != ["binary_little_endian", "1.0"]:
            raise ValueError("Expected binary little-endian PLY")
        if words[:2] == ["element", "vertex"]:
            count = int(words[2])
        if words[:1] == ["property"]:
            if words[1] != "float":
                raise ValueError("Expected float vertex properties")
            fields.append((words[2], "<f4"))
        if words == ["end_header"]:
            break
    points = np.fromfile(handle, dtype=fields)
    if count != len(points):
        raise ValueError("Incomplete vertex data")


def columns(batch, names):
    return np.column_stack([batch[name] for name in names])


record = np.dtype([("center", "<f2", 4), ("covariance", "<f2", 6), ("rgba", "u1", 4)])
with destination.open("wb") as output:
    for start in range(0, len(points), 100000):
        batch = points[start : start + 100000]
        packed = np.zeros(len(batch), record)
        packed["center"][:, :3] = columns(batch, "xyz")
        rotation = Rotation.from_quat(
            columns(batch, ["rot_1", "rot_2", "rot_3", "rot_0"])
        ).as_matrix()
        radii = np.exp(columns(batch, ["scale_0", "scale_1", "scale_2"]))
        axes = rotation * radii[:, None, :]
        cov = axes @ axes.transpose(0, 2, 1)
        packed["covariance"] = cov[:, [0, 0, 0, 1, 1, 2], [0, 1, 2, 1, 2, 2]]
        rgb = 0.5 + 0.28209479177387814 * columns(batch, ["f_dc_0", "f_dc_1", "f_dc_2"])
        packed["rgba"][:, :3] = np.rint(255 * np.clip(rgb, 0, 1))
        packed["rgba"][:, 3] = np.rint(255 * expit(batch["opacity"]))
        if (
            not np.isfinite(packed["covariance"]).all()
            or not np.isfinite(packed["center"]).all()
        ):
            raise ValueError("Gaussian exceeds packed range")
        packed.tofile(output)
print(f"Packed all {count:,} Gaussians into {destination}")
