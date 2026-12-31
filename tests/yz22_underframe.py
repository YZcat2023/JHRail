"""Offline regression for the standard YZ22 end sheet and underframe (NumPy)."""
import json
from pathlib import Path

import numpy as np


def geometry(file):
    raw = file.read_bytes()
    size = int.from_bytes(raw[12:16], "little")
    doc = json.loads(raw[20:20 + size])
    data = memoryview(raw)[28 + size:]
    nodes = {}
    for node in doc["nodes"]:
        if "mesh" not in node:
            continue
        triangles = []
        for surface in doc["meshes"][node["mesh"]]["primitives"]:
            assert "indices" not in surface
            pos = doc["accessors"][surface["attributes"]["POSITION"]]
            view = doc["bufferViews"][pos["bufferView"]]
            assert pos["componentType"] == 5126 and pos["type"] == "VEC3"
            offset = view.get("byteOffset", 0) + pos.get("byteOffset", 0)
            xyz = np.frombuffer(data, "<f4", pos["count"] * 3, offset)
            triangles.append(xyz.reshape(-1, 3, 3))
        nodes[node["name"]] = np.vstack(triangles) + node.get("translation", [0, 0, 0])
    return nodes


def check_end(triangles, end):
    # Only the painted outer face counts, not the floor visible through a hole.
    front = triangles[np.isclose(triangles[:, :, 2], end * 11.759).all(axis=1)]
    centre = front[np.abs(front[:, :, 0]).max(axis=1) < .276]
    assert centre.size
    np.testing.assert_allclose(centre[:, :, 1].min(), .985)
    np.testing.assert_allclose(centre[:, :, 1].max(), 1.198)
    area = end * np.cross(centre[:, 1] - centre[:, 0], centre[:, 2] - centre[:, 0])[:, 2] / 2
    assert (area > 0).all()
    np.testing.assert_allclose(area.sum(), .55 * .213, atol=1e-6)


def check_clearance(nodes, parts, end):
    keys = [f"Bogie{end}", f"Axle{end}_-1", f"Axle{end}_1"]
    truck = np.vstack([nodes[key] for key in keys]).reshape(-1, 3)
    x = abs(truck[:, 0])
    z = end * truck[:, 2] - 8.5

    def extent(offset):
        # Extremum of offset*cos(yaw) + x*sin(yaw) on the whole yaw interval.
        yaw = np.minimum(np.arctan2(x, offset), np.deg2rad(9))
        return (offset * np.cos(yaw) + x * np.sin(yaw)).max()

    inner, outer = 8.5 - extent(-z), 8.5 + extent(z)
    pos = parts[:, :, 2] * end
    above = (pos.max(axis=1) >= inner) & (pos.min(axis=1) <= outer)
    assert parts[above, :, 1].min() > truck[:, 1].max()


def test_underframe():
    root = Path(__file__).resolve().parents[1] / "assets" / "yz22_rebuilt"
    counts = []
    for level in range(3):
        nodes = geometry(root / f"Coach{level}.glb")
        parts = np.vstack([nodes[k] for k in ("Underframe", "EquipmentCase", "Reservoir")])
        counts.append(len(parts))
        # The four-handle side has a continuous lower sheet behind the tank.
        frame = nodes["Underframe"]
        skin = frame[np.isclose(frame[:, :, 1], .897, atol=1e-6).all(axis=1)]
        skin = skin[(skin[:, :, 0].max(axis=1) < 0) & (np.ptp(skin[:, :, 2], axis=1) > 10)]
        assert len(skin) >= 2
        normal = np.cross(skin[:, 1] - skin[:, 0], skin[:, 2] - skin[:, 0])
        assert (normal[:, 1] < 0).all()
        np.testing.assert_allclose(-normal[:, 1].sum() / 2, 1.214 * 10.52, rtol=1e-5)
        assert nodes["Reservoir"][:, :, 1].min() < .6
        boxes = nodes["EquipmentCase"].reshape(-1, 3)
        assert boxes[:, 2].min() > 0 and nodes["Reservoir"][:, :, 2].max() < .1
        for end in (-1, 1):
            assert np.ptp(boxes[boxes[:, 0] * end > .8, 2]) > 3.4
            check_end(nodes[f"Apron{end}"], end)
            check_clearance(nodes, parts, end)
    assert counts[0] > counts[1] > counts[2]
    print("PASS YZ22 end sheets, box layout, yaw clearance:", counts)


if __name__ == "__main__":
    test_underframe()
