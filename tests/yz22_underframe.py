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
    # The truck's local rest transform must be included in coach-space checks.
    parent = {child: node for node in doc["nodes"] for child in node.get("children", [])}
    for index, node in enumerate(doc["nodes"]):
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
        origin = np.array(node.get("translation", [0, 0, 0]), dtype=float)
        if index in parent:
            origin += parent[index]["translation"]
        if node["name"] in ("Dynamo", "DynamoWheel", "Axle-1_-1", "Bogie-1"):
            assert parent[index]["name"] == "bogey_A"
        nodes[node["name"]] = np.vstack(triangles) + origin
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
    radius = np.hypot(truck[:, 0], truck[:, 2]-8.5*end)
    pin = truck[truck[:, 1] > .984]
    assert len(pin) and np.isclose(pin[:, 1].max(), 1.083)
    pin_r = np.hypot(pin[:, 0], pin[:, 2]-8.5*end).max()
    assert np.isclose(pin_r, .100, atol=1e-6)
    body = nodes["Body"].reshape(-1, 3)
    r = np.hypot(body[:, 0], body[:, 2]-8.5*end)
    bore = r[np.isclose(body[:, 1], .983) & (r < .15)]
    assert len(bore) >= 16 and np.isclose(bore.min(), .104, atol=1e-6)
    # Even the inscribed circle in the coarsest socket clears the pin.
    assert bore.min()*np.cos(np.pi/16) > pin_r
    assert pin[:, 1].max() < 1.11 and pin[:, 1].max()-.983 > .099
    truck = truck[~((radius < .101) & (truck[:, 1] > .977))]
    route = nodes["Underframe"].reshape(-1, 3)
    for side in (-1, 1):
        frame = nodes["Underframe"]
        # A single uninterrupted, straight side face per web from end to end.
        long = frame[np.ptp(frame[:, :, 2], axis=1) > 23.30]
        web = long[(abs(long[:, :, 0]*side-.316)<.033).all(1)]
        assert len(web) and np.isclose(web[:, :, 1].max(),1.111)
        assert np.isclose(web[:, :, 1].min(),1.011)
        assert np.isclose((web[:, :, 2]*end).max(),11.666)
        assert (long[:, :, 1].min() > .983 and abs(long[:, :, 0]).min() > .235)
    # Check the pipe independently of the longitudinal webs.
    route = route[abs(route[:, 0]) > .415]
    run = route[(end*route[:, 2] > 6.65) & (end*route[:, 2] < 11.50)]
    assert (run[:, 1] > .983).all() and (run[:, 1] < 1.04).all()
    line = nodes["Underframe"]
    line = line[abs(line[:, :, 0]).min(axis=1) > .415]
    span = line[(end*line[:, :, 2]).min(axis=1) < 8.5]
    span = span[(end*span[:, :, 2]).max(axis=1) > 10.45]
    assert len(span) and span[:, :, 1].min() > .983 and span[:, :, 1].max() < 1.04
    if end == -1:
        extension = truck[:, 2] > -6.815
        # Full-width comparison below is for the main frame. The narrow
        # beam extension is above the low brake links and outside the sills.
        fixed = parts[(parts[:, :, 2].min(1)<-5.80) & (parts[:, :, 1].min(1)<.82)
                      & (parts[:, :, 0].max(1)>.47)]
        frame = nodes["Bogie-1"]
        tip = np.vstack((frame[frame[:, :, 2].max(1)>-6.815], nodes["Dynamo"]))
        # The slide over 0.125 degree (half a sample) is under 6 mm.
        for yaw in np.deg2rad(np.arange(-9, 9.01, .25)):
            x1 = tip[:, :, 0]*np.cos(yaw)+(tip[:, :, 2]+8.5)*np.sin(yaw)
            z1 = -8.5+(tip[:, :, 2]+8.5)*np.cos(yaw)-tip[:, :, 0]*np.sin(yaw)
            assert x1.min()>.48 and z1.max() < -5.80
            rotated = np.stack([x1,tip[:, :, 1],z1],axis=2)
            low,high = rotated.min(1)-.006,rotated.max(1)+.006
            for tri in fixed:
                if tri[:, 0].max() < low[:, 0].min() or tri[:, 2].min() > high[:, 2].max(): continue
                overlap = ((low<=tri.max(0)) & (high>=tri.min(0))).all(axis=1)
                assert not overlap.any(), (yaw, tri, rotated[overlap][0])
        truck = truck[~extension]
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
        parts = np.vstack([nodes[k] for k in ("Underframe", "EquipmentCase", "Reservoir", "EquipmentCaseMounts")])
        counts.append(len(parts))
        # From +X: box at left, small pulley left of the red wheel on the
        # right-hand truck. Check world geometry, not just a node name.
        pulley = nodes["DynamoWheel"].reshape(-1, 3)
        dynamo = nodes["Dynamo"].reshape(-1, 3)
        axle_z = -8.5 + 1.142183
        assert np.isclose((pulley[:, 2].min()+pulley[:, 2].max())/2, axle_z)
        assert np.isclose((pulley[:, 1].min()+pulley[:, 1].max())/2, .456823)
        assert np.ptp(pulley[:, 1]) > .47 and pulley[:, 0].min() > 1.30
        assert dynamo[:, 0].min() > .8 and dynamo[:, 1].max() < .71
        assert dynamo[:, 2].min() > -7.62
        case = dynamo[(dynamo[:, 0]<1.32)]
        assert case[:, 2].min() > axle_z+.70
        assert nodes["EquipmentCase"][:, :, 2].min() > case[:, 2].max() > axle_z
        frame = nodes["Bogie-1"].reshape(-1, 3)
        seat = frame[frame[:, 2] > -6.8]
        assert len(seat) and abs(seat[:, 0]-1.115).max() < .14
        assert seat[:, 2].max() > -6.455 and seat[:, 1].min() < case[:, 1].max()
        # At maximum yaw, low moving parts must stay outside the centrally
        # routed brake gear. The floor clearance is checked separately.
        moving = np.vstack((seat, dynamo, pulley))
        theta = np.deg2rad(9)
        inner = moving[:, 0].min()*np.cos(theta) - abs(moving[:, 2]+8.5).max()*np.sin(theta)
        assert inner > .48
        # The old floor hanger must not remain even with the dynamo disabled.
        frame_pts = nodes["Underframe"].reshape(-1, 3)
        assert not ((frame_pts[:, 2]>6.55) & (frame_pts[:, 0]>.9) & (frame_pts[:, 1]<.95)).any()
        body = nodes["Body"].reshape(-1, 3)
        for side in (-1, 1):
            for height, width in ((2.0105, .098), (3.103, .088)):
                bead = body[(body[:, 0]*side > 1.527) & (abs(body[:, 2]) < 10.77)
                            & (abs(body[:, 1]-height) < width/2+.0001)]
                assert np.isclose(np.ptp(bead[:, 1]), width, atol=.0001)
                assert np.isclose((bead[:, 0]*side).max(), 1.565)
        # No lower slab, including any inset 90 mm strip.
        floor = body[np.isclose(body[:, 1], 1.02) & np.isclose(abs(body[:, 2]), 11.666)]
        assert not len(floor)
        for side in (-1, 1):
            shell = nodes["Body"]
            cap = shell[(shell[:, :, 1].min(1) >= 3.569)
                        & (abs(shell[:, :, 0]).max(1) < 1.41)
                        & (abs(shell[:, :, 2]-side*11.75).max(1) < .0001)]
            assert len(cap) and (side*np.cross(cap[:, 1]-cap[:, 0], cap[:, 2]-cap[:, 0])[:, 2] > 0).all()
        # The long rails belong only beside the centre pipe chase.
        frame = nodes["Underframe"]
        longitudinal = frame[np.ptp(frame[:, :, 2], axis=1) > 3]
        assert np.abs(longitudinal[:, :, 0]).max() < .5
        boxes = nodes["EquipmentCase"].reshape(-1, 3)
        for side, centre, length, height in [(-1, 3.94, 3.24, .743), (1, 3.94, 3.24, .743)]:
            # Pull bars project beyond the face, not into the case or the aisle.
            grips = boxes[(boxes[:, 0]*side > 1.49) & (abs(boxes[:, 1]-height) < .02)]
            for bay in range(4):
                at = centre + (bay-1.5)*(length-.172)/4
                grip = grips[abs(grips[:, 2]-at) < .14]
                assert len(grip) and np.ptp(grip[:, 2]) > .15, (level, side, bay)
        # Only narrow pull rods remain near the trucks.
        gear = nodes["Reservoir"]
        assert gear[:, :, 1].min() > .62
        mounts = nodes["EquipmentCaseMounts"].reshape(-1, 3)
        for side in (-1, 1):
            bracket = mounts[mounts[:, 0]*side > 0]
            assert len(bracket) and abs(bracket[:, 0]).max() < 1.25
            assert bracket[:, 1].min() > .29 and bracket[:, 1].max() >= 1.11
            assert bracket[:, 2].min() > 2.4 and bracket[:, 2].max() < 5.4
            shell = boxes[boxes[:, 0]*side > .7]
            assert np.isclose(shell[:, 1].min(), .29) and np.isclose(shell[:, 1].max(), 1.04)
            assert 1.51 < abs(shell[:, 0]).max() < 1.55
            # Only the long skin spans both ends; the jamb at 10.78 is square.
            skin = nodes["Body"][np.ptp(nodes["Body"][:, :, 2], axis=1) > 21.55].reshape(-1, 3)
            rolled = skin[(skin[:, 0]*side >= 1.52399) & (skin[:, 1] < 1.13601)
                          & np.isclose(abs(skin[:, 2]),10.78)]
            assert len(np.unique(rolled[:, 1])) >= [9, 5, 3][level]
            np.testing.assert_allclose(np.hypot(rolled[:, 0]*side-1.524,rolled[:, 1]-1.136),.026,atol=1e-6)
        assert .67 < gear[:, :, 1].min() < .72, gear[:, :, 1].min()
        mid = longitudinal[abs(longitudinal[:, :, 2]).max(axis=1) < 6.5]
        assert len(mid) and mid[:, :, 1].min() > .89
        for key in ("EndDoorA", "EndDoorB"):
            leaf = nodes[key].reshape(-1, 3)
            assert not ((leaf[:, 1] > 1.4) & (leaf[:, 1] < 1.62) & (abs(leaf[:, 0]) < .39)).any()
        tips = gear[abs(gear[:, :, 2]).min(1)>5.78]
        assert len(tips) and np.abs(tips[:, :, 1]-.832).max() < .022
        for end, x in [(-1, -.18), (1, .145)]:
            tip = tips[(tips[:, :, 2]*end > 6.45).all(1)]
            assert len(tip) and np.abs(tip[:, :, 0]-x).max() < .022
        assert boxes[:, 2].min() > 0 and nodes["Reservoir"][:, :, 2].max() < 6.5
        for end in (-1, 1):
            assert np.isclose(np.ptp(boxes[boxes[:, 0] * end > 1.40, 2]), 3.24)
            bogie = nodes[f"Bogie{end}"]
            # No transverse bar end should protrude over either axle box.
            for axle in (-1, 1):
                at = end * 8.5 + axle * 1.142183
                over_axle = bogie[np.abs(bogie[:, :, 2]-at).max(axis=1) < .08]
                assert not (over_axle[:, :, 1].max(axis=1) > .864).any()
            # Both tie rods must span the centre spring pair outside the posts.
            for side in (-1, 1):
                tie = bogie[(side*bogie[:, :, 0]).min(axis=1) > 1.30]
                tie = tie[np.ptp(tie[:, :, 2], axis=1) > .84]
                assert len(tie) and np.allclose(tie[:, :, 1].mean(), .618, atol=.002)
                for axle in (-1, 1):
                    for spring in (-1, 1):
                        z = end*8.5 + axle*1.142183 + spring*.266
                        pts = bogie.reshape(-1, 3)
                        hits = pts[(abs(pts[:, 2]-z)<.12) & (abs(pts[:, 1]-.49)<(.176 if level==2 else .135))
                                   & (abs(pts[:, 0]-side*1.115)<.123)]
                        assert len(hits) and np.ptp(hits[:, 0]) > .21, (level,side,axle,spring,len(hits))
            check_end(nodes[f"Apron{end}"], end)
            check_clearance(nodes, parts, end)
    assert counts[0] > counts[1] > counts[2]
    print("PASS YZ22 end sheets, box layout, yaw clearance:", counts)


if __name__ == "__main__":
    test_underframe()
