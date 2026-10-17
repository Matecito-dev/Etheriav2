#!/usr/bin/env python3
"""Offline MagicaVoxel .vox to GLB converter for Etheria art imports."""
import argparse
import colorsys
import json
import math
import struct
from pathlib import Path


def iter_chunks(data, start, end):
    offset = start
    while offset + 12 <= end:
        kind = data[offset:offset + 4].decode("ascii", "replace")
        content_size, children_size = struct.unpack_from("<II", data, offset + 4)
        content_start = offset + 12
        content_end = content_start + content_size
        children_end = content_end + children_size
        if children_end > end:
            raise ValueError(f"truncated {kind} chunk")
        yield kind, data[content_start:content_end]
        if children_size:
            yield from iter_chunks(data, content_end, children_end)
        offset = children_end


def read_vox(path):
    data = path.read_bytes()
    if len(data) < 20 or data[:4] != b"VOX " or data[8:12] != b"MAIN":
        raise ValueError("not a valid MagicaVoxel VOX file")
    main_size, children_size = struct.unpack_from("<II", data, 12)
    start = 20 + main_size
    end = start + children_size
    models, size, palette = [], None, None
    for kind, payload in iter_chunks(data, start, end):
        if kind == "SIZE":
            size = struct.unpack_from("<III", payload)
        elif kind == "XYZI":
            if size is None:
                raise ValueError("XYZI without SIZE")
            count = struct.unpack_from("<I", payload)[0]
            if len(payload) < 4 + count * 4:
                raise ValueError("truncated voxel list")
            voxels = [(*struct.unpack_from("<BBBB", payload, 4 + i * 4)[:3], payload[7 + i * 4] - 1) for i in range(count)]
            voxels = [voxel for voxel in voxels if voxel[3] >= 0]
            models.append((size, voxels))
            size = None
        elif kind == "RGBA" and len(payload) >= 1024:
            palette = [tuple(payload[i:i + 4]) for i in range(0, 1024, 4)]
    if not models:
        raise ValueError("no voxel model in file")
    if palette is None:
        palette = []
        for index in range(256):
            red, green, blue = colorsys.hsv_to_rgb((index % 24) / 24, 0.72, 0.55 + 0.4 * ((index // 24) % 2))
            palette.append((round(red * 255), round(green * 255), round(blue * 255), 255))
    return models, palette


def add_quad(bucket, corners, normal):
    base = len(bucket["p"]) // 3
    for point in corners:
        bucket["p"].extend(point)
        bucket["n"].extend(normal)
    bucket["i"].extend((base, base+1, base+2, base, base+2, base+3))


def face_corners(face, plane, u, v, width, height, min_x, sx, sy, unit):
    def point(x, y, z):
        return ((x - min_x - sx / 2) * unit, z * unit, (sy / 2 - y) * unit)
    if face == "+x":
        x = min_x + plane
        return [point(x,u+width,v),point(x,u+width,v+height),point(x,u,v+height),point(x,u,v)], (1,0,0)
    if face == "-x":
        x = min_x + plane
        return [point(x,u,v),point(x,u,v+height),point(x,u+width,v+height),point(x,u+width,v)], (-1,0,0)
    if face == "+y":
        z = plane
        return [point(min_x+u,v,z),point(min_x+u+width,v,z),point(min_x+u+width,v+height,z),point(min_x+u,v+height,z)], (0,1,0)
    if face == "-y":
        z = plane
        return [point(min_x+u,v+height,z),point(min_x+u+width,v+height,z),point(min_x+u+width,v,z),point(min_x+u,v,z)], (0,-1,0)
    if face == "+z":
        y = plane
        return [point(min_x+u,y,v),point(min_x+u+width,y,v),point(min_x+u+width,y,v+height),point(min_x+u,y,v+height)], (0,0,1)
    y = plane
    return [point(min_x+u,y,v+height),point(min_x+u+width,y,v+height),point(min_x+u+width,y,v),point(min_x+u,y,v)], (0,0,-1)


def mesh_voxels(models, unit):
    occupied, colors, offset_x = set(), {}, 0
    for index, (size, voxels) in enumerate(models):
        sx, _, _ = size
        if index:
            offset_x += 2
        for x, y, z, color in voxels:
            point = (x + offset_x, y, z)
            occupied.add(point)
            colors[point] = color
        offset_x += sx
    min_x, max_x = min(p[0] for p in occupied), max(p[0] for p in occupied) + 1
    sx, sy, sz = max_x-min_x, max(p[1] for p in occupied)+1, max(p[2] for p in occupied)+1
    # face, normal axis, outward sign, horizontal axis, vertical axis, axis dimensions
    specs = [
        ("+x",0,1,1,2,sx,sy,sz), ("-x",0,-1,1,2,sx,sy,sz),
        ("+y",2,1,0,1,sz,sx,sy), ("-y",2,-1,0,1,sz,sx,sy),
        ("+z",1,-1,0,2,sy,sx,sz), ("-z",1,1,0,2,sy,sx,sz),
    ]
    buckets = {}
    for face, axis, sign, u_axis, v_axis, plane_count, u_count, v_count in specs:
        for plane in range(plane_count+1):
            mask = [[None for _ in range(v_count)] for _ in range(u_count)]
            for u in range(u_count):
                for v in range(v_count):
                    current = [0,0,0]
                    current[axis] = plane-1 if sign > 0 else plane
                    current[u_axis], current[v_axis] = u, v
                    current = tuple(current)
                    neighbor = list(current)
                    neighbor[axis] += sign
                    if current in occupied and tuple(neighbor) not in occupied:
                        mask[u][v] = colors[current]
            for u in range(u_count):
                v = 0
                while v < v_count:
                    color = mask[u][v]
                    if color is None:
                        v += 1
                        continue
                    width = 1
                    while u+width < u_count and all(mask[u+width][k] == color for k in range(v,v+1)):
                        width += 1
                    height = 1
                    while v+height < v_count and all(mask[row][v+height] == color for row in range(u,u+width)):
                        height += 1
                    bucket = buckets.setdefault(color,{"p":[],"n":[],"i":[]})
                    corners, normal = face_corners(face,plane,u,v,width,height,min_x,sx,sy,unit)
                    add_quad(bucket,corners,normal)
                    for row in range(u,u+width):
                        for column in range(v,v+height):
                            mask[row][column] = None
                    v += height
    return buckets, len(occupied)

def write_glb(output, source, palette, buckets, voxel_count):
    binary, views, accessors, materials, primitives = bytearray(), [], [], [], []
    def append(raw, target):
        while len(binary) % 4: binary.append(0)
        offset = len(binary)
        binary.extend(raw)
        views.append({"buffer":0,"byteOffset":offset,"byteLength":len(raw),"target":target})
        return len(views)-1
    for material_index, color_index in enumerate(sorted(buckets)):
        bucket = buckets[color_index]
        pos, normals, indices = bucket["p"], bucket["n"], bucket["i"]
        pos_view = append(struct.pack("<%sf" % len(pos), *pos), 34962)
        normal_view = append(struct.pack("<%sf" % len(normals), *normals), 34962)
        index_view = append(struct.pack("<%sI" % len(indices), *indices), 34963)
        triples = list(zip(pos[0::3], pos[1::3], pos[2::3]))
        accessor = len(accessors)
        accessors += [
            {"bufferView":pos_view,"componentType":5126,"count":len(pos)//3,"type":"VEC3","min":[min(v[i] for v in triples) for i in range(3)],"max":[max(v[i] for v in triples) for i in range(3)]},
            {"bufferView":normal_view,"componentType":5126,"count":len(normals)//3,"type":"VEC3"},
            {"bufferView":index_view,"componentType":5125,"count":len(indices),"type":"SCALAR"},
        ]
        rgba = palette[color_index] if color_index < len(palette) else (255,255,255,255)
        factor = [value / 255 for value in rgba]
        material = {"name":f"VOX palette {color_index:03}","pbrMetallicRoughness":{"baseColorFactor":factor,"metallicFactor":0.0,"roughnessFactor":0.88}}
        if factor[3] < 1: material["alphaMode"] = "BLEND"
        materials.append(material)
        primitives.append({"attributes":{"POSITION":accessor,"NORMAL":accessor+1},"indices":accessor+2,"material":material_index,"mode":4})
    while len(binary) % 4: binary.append(0)
    document = {"asset":{"version":"2.0","generator":"Etheria VOX to GLB"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"name":output.stem,"mesh":0,"extras":{"sourceFormat":"VOX","sourceFile":source.name,"voxelCount":voxel_count}}],"meshes":[{"name":output.stem,"primitives":primitives}],"materials":materials,"accessors":accessors,"bufferViews":views,"buffers":[{"byteLength":len(binary)}]}
    encoded = json.dumps(document,separators=(",",":")).encode()
    encoded += b" " * ((-len(encoded)) % 4)
    length = 12 + 8 + len(encoded) + 8 + len(binary)
    output.parent.mkdir(parents=True,exist_ok=True)
    with output.open("wb") as stream:
        stream.write(struct.pack("<4sII",b"glTF",2,length))
        stream.write(struct.pack("<I4s",len(encoded),b"JSON")); stream.write(encoded)
        stream.write(struct.pack("<I4s",len(binary),b"BIN\0")); stream.write(binary)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input",required=True,type=Path)
    parser.add_argument("--output",required=True,type=Path)
    parser.add_argument("--voxel-size",type=float,default=0.12)
    args = parser.parse_args()
    if not math.isfinite(args.voxel_size) or args.voxel_size <= 0: parser.error("voxel-size must be positive")
    models, palette = read_vox(args.input)
    buckets, voxel_count = mesh_voxels(models,args.voxel_size)
    write_glb(args.output,args.input,palette,buckets,voxel_count)
    faces = sum(len(bucket["i"])//6 for bucket in buckets.values())
    print(f"{args.input.name}: {voxel_count} voxels, {faces} exposed faces, {len(buckets)} materials -> {args.output}")

if __name__ == "__main__": main()
