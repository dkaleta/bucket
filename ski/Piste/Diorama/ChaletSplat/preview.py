# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy","pillow","numba"]
# ///
"""Render the exported 3D Gaussians themselves. Pass --spin to write a full orbit."""

import subprocess
import sys
from pathlib import Path

import numpy as np
from numba import njit
from PIL import Image

HERE = Path(__file__).resolve().parent
with (HERE / "Chalet.ply").open("rb") as f:
    while f.readline().strip() != b"end_header":
        pass
    data = np.fromfile(f, dtype="<f4").reshape(-1, 17)
pos = np.ascontiguousarray(data[:, :3])
color = np.ascontiguousarray(np.clip(0.5 + 0.28209479 * data[:, 6:9], 0, 1))
w, x, y, z = data[:, 13:].T
rot = np.array(
    [
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ]
).transpose(2, 0, 1)
axis = np.ascontiguousarray(rot * np.exp(data[:, None, 10:13]))
opacity = np.ascontiguousarray(1 / (1 + np.exp(-data[:, 9])))


@njit(cache=False)
def render(pos, col, axis, opacity, yaw, pitch, width, height):
    focal = height * 2.05
    right = np.array([np.cos(yaw), 0.0, -np.sin(yaw)])
    back = np.array(
        [np.sin(yaw) * np.cos(pitch), np.sin(pitch), np.cos(yaw) * np.cos(pitch)]
    )
    up = np.cross(back, right)
    eye = back * 23 + np.array([0.0, 3.7, 0.05])
    image = np.zeros((height, width, 3), np.float32)
    rem = np.ones((height, width), np.float32)
    depths = np.empty(len(pos), np.float32)
    for i in range(len(pos)):
        depths[i] = (
            (eye[0] - pos[i, 0]) * back[0]
            + (eye[1] - pos[i, 1]) * back[1]
            + (eye[2] - pos[i, 2]) * back[2]
        )
    for i in np.argsort(depths):
        depth = depths[i]
        p = pos[i] - eye
        qx = (p[0] * right[0] + p[1] * right[1] + p[2] * right[2]) / depth
        qy = (p[0] * up[0] + p[1] * up[1] + p[2] * up[2]) / depth
        px = width * 0.5 + focal * qx
        py = height * 0.5 - focal * qy
        a, b, c = 0.22, 0.0, 0.22
        for k in range(3):
            sx = 0.0
            sy = 0.0
            for t in range(3):
                sx += axis[i, t, k] * (right[t] + qx * back[t])
                sy -= axis[i, t, k] * (up[t] + qy * back[t])
            sx *= focal / depth
            sy *= focal / depth
            a += sx * sx
            b += sx * sy
            c += sy * sy
        rr, hh = 3 * np.sqrt(a), 3 * np.sqrt(c)
        inv = 1 / (a * c - b * b)
        for iy in range(max(0, int(np.floor(py - hh))), min(height, int(py + hh) + 1)):
            dy = iy + 0.5 - py
            for ix in range(
                max(0, int(np.floor(px - rr))), min(width, int(px + rr) + 1)
            ):
                if rem[iy, ix] < 0.004:
                    continue
                dx = ix + 0.5 - px
                dist = (c * dx * dx - 2 * b * dx * dy + a * dy * dy) * inv
                if dist > 8:
                    continue
                alpha = opacity[i] * np.exp(-0.5 * dist)
                k = rem[iy, ix] * alpha
                for ch in range(3):
                    image[iy, ix, ch] += k * col[i, ch]
                rem[iy, ix] *= 1 - alpha
    out = np.empty((height, width, 3), np.uint8)
    for iy in range(height):
        dy = (height * 0.5 - iy - 0.5) / focal
        for ix in range(width):
            dx = (ix + 0.5 - width * 0.5) / focal
            ray = right * dx + up * dy - back
            shade = 0.0
            if ray[1] < -0.001:
                g = eye - eye[1] / ray[1] * ray
                ex = max(0.0, abs(g[0]) - 3.48)
                ez = max(0.0, abs(g[2] - 0.12) - 2.80)
                shade = 0.25 * np.exp(-0.72 * (ex * ex + ez * ez)) + 0.075 * np.exp(
                    -0.060 * (ex * ex + ez * ez)
                )
            grad = (iy / height) * 0.046
            for ch, bg in enumerate((0.84, 0.878, 0.917)):
                value = image[iy, ix, ch] + rem[iy, ix] * (bg + grad - shade)
                out[iy, ix, ch] = np.uint8(min(255.0, max(0.0, value * 255 + 0.5)))
    return out


def frame(yaw, pitch, w, h):
    return render(pos, color, axis, opacity, np.deg2rad(yaw), np.deg2rad(pitch), w, h)


if __name__ == "__main__":
    Image.fromarray(frame(-19, 9, 1360, 1020)).save(
        HERE / "Chalet-preview.jpg", quality=95
    )
    if "--spin" in sys.argv:
        width, height = 800, 640
        with subprocess.Popen(
            [
                "ffmpeg",
                "-loglevel",
                "error",
                "-y",
                "-f",
                "rawvideo",
                "-pix_fmt",
                "rgb24",
                "-s",
                f"{width}x{height}",
                "-r",
                "24",
                "-i",
                "-",
                "-an",
                "-c:v",
                "libx264",
                "-crf",
                "18",
                "-pix_fmt",
                "yuv420p",
                "-movflags",
                "+faststart",
                str(HERE / "Chalet-orbit.mp4"),
            ],
            stdin=subprocess.PIPE,
        ) as proc:
            for yaw in np.linspace(-19, 341, 120, endpoint=False):
                proc.stdin.write(frame(yaw, 12, width, height).tobytes())
            proc.stdin.close()
            if proc.wait() != 0:
                raise RuntimeError("ffmpeg could not write the turntable")
