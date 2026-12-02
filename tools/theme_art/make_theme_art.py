#!/usr/bin/env python3
"""Generates the textured tile and background art for SIGIL Catch's score themes.

Each tile is rendered as a tiny 3D surface: a height map (bevels, grain, holes,
studs, stitches, facets) is lit from the top left, so the tiles look like real
objects (biscuits, glass, toy bricks...) rather than flat shapes.

Usage:  python3 tools/theme_art/make_theme_art.py [output Assets.xcassets dir]
Needs:  numpy, scipy, Pillow.  Output is deterministic (fixed seeds).

Tile images are TILE_W x TILE_H plus PAD on each side for the baked drop
shadow; GameThemes.swift's `tileArtPadding` must match PAD / TILE_W and PAD / TILE_H.
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

TILE_W, TILE_H, PAD = 270, 360, 36          # pixels (3x of a 90 x 120 pt tile)
SS = 2                                       # supersampling
BG_W, BG_H = 780, 1688                       # 2x of a 390 x 844 pt screen

ELEMENTS = ["fire", "water", "leaf", "lightning"]


def rgb(hex_string):
    h = hex_string.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


# --------------------------------------------------------------------------- utils

def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(shape, scale, rng):
    """Smooth value noise in [-1, 1] with features about `scale` pixels wide."""
    small = (max(2, int(shape[0] / scale) + 2), max(2, int(shape[1] / scale) + 2))
    field = rng.standard_normal(small)
    up = ndimage.zoom(field, (shape[0] / small[0] * 1.02, shape[1] / small[1] * 1.02), order=3)
    up = up[: shape[0], : shape[1]]
    if up.shape != shape:
        up = np.pad(up, ((0, shape[0] - up.shape[0]), (0, shape[1] - up.shape[1])), mode="edge")
    return up / (np.abs(up).max() + 1e-6)


def fbm(shape, scale, rng, octaves=4):
    total, amp, norm = np.zeros(shape), 1.0, 0.0
    for i in range(octaves):
        total += amp * noise(shape, max(1.5, scale / (2 ** i)), rng)
        norm += amp
        amp *= 0.5
    return total / norm


class Canvas:
    """Pixel grids for one tile at supersampled resolution."""

    def __init__(self, corner, seed):
        self.w, self.h, self.p = TILE_W * SS, TILE_H * SS, PAD * SS
        self.W, self.H = self.w + 2 * self.p, self.h + 2 * self.p
        ys, xs = np.mgrid[0: self.H, 0: self.W].astype(float)
        self.x = xs - self.p           # tile-local coordinates
        self.y = ys - self.p
        self.u = self.x / self.w       # 0..1 across the tile
        self.v = self.y / self.h
        self.rng = np.random.default_rng(seed)
        self.corner = corner * self.w
        self.sd = self.rounded_rect_sd(0)

    def rounded_rect_sd(self, inset):
        r = self.corner
        hx, hy = self.w / 2 - inset, self.h / 2 - inset
        qx = np.abs(self.x - self.w / 2) - (hx - r)
        qy = np.abs(self.y - self.h / 2) - (hy - r)
        outside = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))
        inside = np.minimum(np.maximum(qx, qy), 0)
        return outside + inside - r

    def scallop(self, amplitude, period):
        """Wavy biscuit edge: push the outline in and out along each side."""
        along = np.where(
            np.abs(self.x - self.w / 2) / self.w > np.abs(self.y - self.h / 2) / self.h,
            self.y, self.x,
        )
        r = self.corner
        straight = np.maximum(
            1 - smoothstep(self.w / 2 - r * 1.3, self.w / 2 - r * 0.6, np.abs(self.x - self.w / 2)),
            1 - smoothstep(self.h / 2 - r * 1.3, self.h / 2 - r * 0.6, np.abs(self.y - self.h / 2)),
        )
        self.sd = self.sd + amplitude * straight * (0.5 + 0.5 * np.cos(2 * math.pi * along / period))


def coverage(sd):
    return np.clip(0.5 - sd / 1.2, 0, 1)


def shade(cv, height, albedo, *, light=(-0.55, -0.75, 0.9), relief=1.0, ambient=0.42, diffuse=0.75,
          spec=0.25, shininess=24, spec_color=(1, 1, 1)):
    gy, gx = np.gradient(height)
    nx, ny, nz = -gx * relief, -gy * relief, np.ones_like(height)
    n = np.sqrt(nx ** 2 + ny ** 2 + nz ** 2)
    nx, ny, nz = nx / n, ny / n, nz / n
    L = np.array(light) / np.linalg.norm(light)
    lambert = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    H = L + np.array([0, 0, 1.0])
    H /= np.linalg.norm(H)
    blinn = np.clip(nx * H[0] + ny * H[1] + nz * H[2], 0, 1) ** shininess
    color = albedo * (ambient + diffuse * lambert)[..., None] + spec * blinn[..., None] * np.array(spec_color)
    return np.clip(color, 0, 1), nz


def finish(cv, color, alpha, *, shadow=0.55, shadow_blur=10, shadow_dy=10, glow=None, glow_strength=0.0):
    """Composite the tile over its soft drop shadow and downsample to the final size."""
    mask = coverage(cv.sd)
    a = alpha * mask
    sh = ndimage.gaussian_filter(mask, shadow_blur * SS)
    sh = ndimage.shift(sh, (shadow_dy * SS, 0), order=1)
    out_rgb = np.zeros(color.shape)
    out_a = sh * shadow
    shadow_rgb = np.zeros(3)
    if glow is not None:
        g = ndimage.gaussian_filter(mask, 14 * SS) * glow_strength
        out_rgb = out_rgb * (1 - g[..., None]) + np.array(glow) * g[..., None]
        out_a = np.maximum(out_a, g)
    out_rgb = np.where(out_a[..., None] > 0, out_rgb, shadow_rgb)
    # alpha-over the tile
    total_a = a + out_a * (1 - a)
    rgb_ = (color * a[..., None] + out_rgb * (out_a * (1 - a))[..., None]) / np.maximum(total_a, 1e-6)[..., None]
    img = np.dstack([np.clip(rgb_, 0, 1), np.clip(total_a, 0, 1)])
    pil = Image.fromarray((img * 255).round().astype(np.uint8), "RGBA")
    return pil.resize((cv.W // SS, cv.H // SS), Image.LANCZOS)


def dots(cv, centers, radius):
    """Sum of soft round dimples/bumps at tile-local centres (0..1 coords)."""
    field = np.zeros_like(cv.x)
    for (cu, cvv) in centers:
        d = np.hypot(cv.x - cu * cv.w, cv.y - cvv * cv.h)
        field = np.maximum(field, 1 - smoothstep(radius * 0.55, radius, d))
    return field


# --------------------------------------------------------------------------- textures

def tile_biscuit(color, seed):
    cv = Canvas(corner=0.12, seed=seed)
    cv.scallop(amplitude=4.5 * SS, period=cv.w / 7.5)
    d = -cv.sd
    edge = 0.10 * cv.w
    puff = smoothstep(0, edge, d) ** 0.7
    grain = fbm(d.shape, 10 * SS, cv.rng) * 0.035 + fbm(d.shape, 3 * SS, cv.rng, 2) * 0.02
    holes_at = [(cu, cvv) for cu in (0.27, 0.5, 0.73) for cvv in (0.22, 0.41, 0.59, 0.78)]
    holes_at = [(cu + cv.rng.uniform(-0.025, 0.025), cvv + cv.rng.uniform(-0.02, 0.02)) for cu, cvv in holes_at]
    holes = dots(cv, holes_at, 8 * SS)
    holes = ndimage.gaussian_filter(holes, 1.2 * SS)
    height = (puff * 1.0 + grain * 1.3) * 34 - holes * 22
    base = color
    toasted = base * np.array([0.78, 0.70, 0.62])
    t = 1 - smoothstep(0, edge * 1.4, d)
    albedo = base * (1 - t[..., None] * 0.55) + toasted * (t[..., None] * 0.55)
    speck = (fbm(d.shape, 1.6 * SS, cv.rng, 1) > 0.55).astype(float) * 0.10
    albedo = albedo * (1 - speck[..., None]) + albedo * 1.12 * speck[..., None]
    albedo = albedo * (1 + grain[..., None] * 1.6)
    albedo = albedo * (1 - holes[..., None] * 0.30)
    col, _ = shade(cv, height, albedo, relief=1.0, ambient=0.50, diffuse=0.68, spec=0.16, shininess=14)
    return finish(cv, col, 1.0, shadow=0.45, shadow_blur=6, shadow_dy=7)


def tile_toy(color, seed):
    cv = Canvas(corner=0.10, seed=seed)
    d = -cv.sd
    bevel = smoothstep(0, 0.07 * cv.w, d)
    studs_at = [(cu, cvv) for cu in (0.30, 0.70) for cvv in (0.30, 0.70)]
    stud_r = 0.15 * cv.w
    stud = np.zeros_like(d)
    ring = np.zeros_like(d)
    for cu, cvv in studs_at:
        dist = np.hypot(cv.x - cu * cv.w, cv.y - cvv * cv.h)
        stud = np.maximum(stud, 1 - smoothstep(stud_r - 3 * SS, stud_r, dist))
        ring = np.maximum(ring, np.exp(-((dist - stud_r * 0.62) / (2.2 * SS)) ** 2))
    height = bevel * 18 + stud * 14 + ring * 1.6
    tint = 1 + 0.06 * (0.5 - cv.v)
    albedo = color * tint[..., None]
    # little shadow ring around the studs on the top face
    around = 0
    for cu, cvv in studs_at:
        dist = np.hypot(cv.x - (cu + 0.02) * cv.w, cv.y - (cvv + 0.025) * cv.h)
        around = np.maximum(around, np.exp(-((dist - stud_r) / (5 * SS)) ** 2) * (dist > stud_r))
    albedo = albedo * (1 - 0.35 * around[..., None])
    col, _ = shade(cv, height, albedo, relief=1.1, ambient=0.5, diffuse=0.62, spec=0.75, shininess=70)
    # glossy plastic sheen across the top
    sheen = (1 - smoothstep(0.0, 0.5, cv.v + 0.25 * cv.u)) * 0.14 * bevel
    col = np.clip(col + sheen[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.5, shadow_blur=6, shadow_dy=8)


def tile_jelly(color, seed):
    cv = Canvas(corner=0.24, seed=seed)
    d = -cv.sd
    dome = smoothstep(0, 0.42 * cv.w, d) ** 0.55
    height = dome * 40
    depth = np.clip(d / (0.5 * cv.w), 0, 1)
    deep = color * 0.55
    light_c = np.clip(color * 1.25 + 0.12, 0, 1)
    albedo = deep * (1 - depth[..., None]) + light_c * depth[..., None]
    albedo = albedo * (1 + 0.18 * (0.5 - cv.v))[..., None]
    col, _ = shade(cv, height, albedo, relief=0.7, ambient=0.75, diffuse=0.35, spec=1.0, shininess=110)
    # soft window highlight + tiny bubbles
    blob = np.exp(-(((cv.u - 0.32) / 0.17) ** 2 + ((cv.v - 0.2) / 0.08) ** 2))
    col = col + blob[..., None] * 0.45
    for _ in range(5):
        bu, bv, br = cv.rng.uniform(0.25, 0.8), cv.rng.uniform(0.35, 0.85), cv.rng.uniform(3, 6.5) * SS
        dist = np.hypot(cv.x - bu * cv.w, cv.y - bv * cv.h)
        rim = np.exp(-((dist - br) / (1.0 * SS)) ** 2) * 0.45
        dotc = np.exp(-(np.hypot(cv.x - (bu - 0.008) * cv.w, cv.y - (bv - 0.006) * cv.h) / (1.2 * SS)) ** 2) * 0.8
        col = col + (rim + dotc)[..., None]
    rimline = np.exp(-((d - 3 * SS) / (2.0 * SS)) ** 2) * 0.35
    col = np.clip(col + rimline[..., None] * light_c, 0, 1)
    alpha = 0.80 + 0.2 * (1 - depth)
    return finish(cv, col, alpha, shadow=0.35, shadow_blur=8, shadow_dy=6, glow=color, glow_strength=0.65)


def tile_glass(color, seed):
    cv = Canvas(corner=0.08, seed=seed)
    d = -cv.sd
    bevel_w = 0.13 * cv.w
    chamfer = np.clip(d / bevel_w, 0, 1)
    frost = fbm(d.shape, 5 * SS, cv.rng, 3) * 0.6
    height = chamfer * 30 + frost
    tint = np.clip(color * 0.85 + 0.15, 0, 1)
    albedo = tint * (0.85 + 0.15 * (1 - cv.v))[..., None]
    col, _ = shade(cv, height, albedo, relief=1.4, ambient=0.6, diffuse=0.55, spec=1.0, shininess=160)
    # diagonal reflection streaks
    diag = cv.u * 0.9 + cv.v * 0.7
    streak = (smoothstep(0.30, 0.34, diag) - smoothstep(0.46, 0.50, diag)) * 0.32
    streak += (smoothstep(0.56, 0.57, diag) - smoothstep(0.61, 0.62, diag)) * 0.22
    streak *= (chamfer >= 1)
    col = col + streak[..., None]
    inner = np.exp(-((d - bevel_w) / (1.2 * SS)) ** 2) * 0.55
    outer = np.exp(-((d - 1.5 * SS) / (1.4 * SS)) ** 2) * 0.7
    col = np.clip(col + (inner + outer)[..., None], 0, 1)
    alpha = np.where(chamfer < 1, 0.92, 0.62)
    alpha = alpha + streak * 0.6 + inner * 0.4
    return finish(cv, col, np.clip(alpha, 0, 1), shadow=0.30, shadow_blur=9, shadow_dy=9, glow=color, glow_strength=0.35)


def tile_candy(color, stripe, seed):
    cv = Canvas(corner=0.26, seed=seed)
    d = -cv.sd
    dome = smoothstep(0, 0.30 * cv.w, d) ** 0.6
    height = dome * 34
    phase = (cv.u * 1.0 + cv.v * 0.75) * 7.0
    band = smoothstep(0.38, 0.5, np.abs((phase % 1.0) - 0.5) * 2) # 0..1 stripes
    albedo = color * (1 - band[..., None]) + stripe * band[..., None]
    sugar = (fbm(d.shape, 1.5 * SS, cv.rng, 1) > 0.62).astype(float) * 0.18 * dome
    col, _ = shade(cv, height, albedo, relief=0.75, ambient=0.6, diffuse=0.5, spec=1.0, shininess=90)
    col = col + sugar[..., None]
    blob = np.exp(-(((cv.u - 0.30) / 0.16) ** 2 + ((cv.v - 0.18) / 0.06) ** 2)) * 0.55
    col = np.clip(col + blob[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.42, shadow_blur=7, shadow_dy=8)


def tile_knit(color, seed):
    cv = Canvas(corner=0.16, seed=seed)
    d = -cv.sd
    cols, rows = 5, 9
    cw, rh = cv.w / cols, cv.h / rows
    lx = (cv.x % cw) / cw - 0.5         # -0.5..0.5 within a stitch column
    ly = (cv.y % rh) / rh
    # a knit "V": two leaning loops per cell
    def loop(sign):
        xx = (lx - sign * 0.22) - sign * (ly - 0.5) * 0.35
        yy = (ly - 0.5)
        return np.clip(1 - (xx / 0.24) ** 2 - (yy / 0.62) ** 2, 0, 1) ** 0.6
    stitch = np.maximum(loop(1), loop(-1))
    fuzz = fbm(d.shape, 1.3 * SS, cv.rng, 2)
    edge = smoothstep(0, 0.06 * cv.w, d)
    height = (stitch * 9 + fuzz * 1.4) * edge + edge * 10
    albedo = color * (0.62 + 0.38 * stitch)[..., None] * (1 + 0.08 * fuzz)[..., None]
    col, _ = shade(cv, height, albedo, relief=1.0, ambient=0.58, diffuse=0.6, spec=0.05, shininess=8)
    hair = (fbm(d.shape, 1.0 * SS, cv.rng, 1) > 0.7).astype(float) * 0.08
    col = np.clip(col + hair[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.45, shadow_blur=7, shadow_dy=7)


def tile_ice(color, seed):
    cv = Canvas(corner=0.14, seed=seed)
    d = -cv.sd
    melt = fbm(d.shape, 30 * SS, cv.rng, 3)
    body = smoothstep(0, 0.16 * cv.w, d + melt * 5 * SS) ** 0.8
    height = body * 26 + melt * 3
    tint = np.clip(color * 0.7 + 0.3, 0, 1)
    depth = np.clip(d / (0.45 * cv.w), 0, 1)
    albedo = tint * (1 - depth[..., None] * 0.6) + color * depth[..., None] * 0.6
    col, _ = shade(cv, height, albedo, relief=1.0, ambient=0.72, diffuse=0.4, spec=0.9, shininess=120)
    # frosty rim and cracks
    frost = (1 - smoothstep(0, 0.12 * cv.w, d)) * (0.5 + 0.5 * fbm(d.shape, 2 * SS, cv.rng, 2))
    col = col + frost[..., None] * 0.35
    img = Image.new("L", (cv.W, cv.H), 0)
    dr = ImageDraw.Draw(img)
    for _ in range(3):
        x0 = cv.p + cv.rng.uniform(0.25, 0.75) * cv.w
        y0 = cv.p + cv.rng.uniform(0.3, 0.7) * cv.h
        ang = cv.rng.uniform(0, 2 * math.pi)
        pts = [(x0, y0)]
        for _ in range(5):
            ang += cv.rng.uniform(-0.6, 0.6)
            step = cv.rng.uniform(10, 22) * SS
            pts.append((pts[-1][0] + math.cos(ang) * step, pts[-1][1] + math.sin(ang) * step))
        dr.line(pts, fill=255, width=int(1.6 * SS))
    cracks = np.asarray(img, float) / 255 * (depth > 0.15)
    cracks = ndimage.gaussian_filter(cracks, 0.8 * SS)
    col = col + cracks[..., None] * 0.25
    blob = np.exp(-(((cv.u - 0.3) / 0.12) ** 2 + ((cv.v - 0.16) / 0.05) ** 2)) * 0.5
    col = np.clip(col + blob[..., None], 0, 1)
    alpha = 0.78 + 0.22 * (1 - depth) + cracks * 0.2
    return finish(cv, col, np.clip(alpha, 0, 1), shadow=0.3, shadow_blur=8, shadow_dy=7, glow=(0.75, 0.95, 1.0), glow_strength=0.35)


def tile_gem(color, seed):
    cv = Canvas(corner=0.05, seed=seed)
    d = -cv.sd
    bevel_w = 0.24 * cv.w
    # facets: chamfer towards the table, plus a diagonal split so each side has two facets
    chamfer = np.clip(d / bevel_w, 0, 1)
    height = chamfer * 40
    col_dark = color * 0.45
    col_light = np.clip(color * 1.35 + 0.1, 0, 1)
    table = chamfer >= 1
    albedo = np.where(table[..., None], color * (0.9 + 0.25 * (1 - cv.v))[..., None], color)
    col, nz = shade(cv, height, albedo, relief=1.0, ambient=0.40, diffuse=0.9, spec=1.0, shininess=60)
    # crisp facet edges
    edge = np.exp(-((d - bevel_w) / (1.2 * SS)) ** 2) * 0.6 + np.exp(-((d - 1.4 * SS) / (1.3 * SS)) ** 2) * 0.5
    du = np.abs(cv.u - 0.5) * cv.w
    dv = np.abs(cv.v - 0.5) * cv.h
    diag = np.exp(-(((cv.w / 2 - du) - (cv.h / 2 - dv)) / (1.3 * SS)) ** 2) * (chamfer < 1) * 0.35
    col = col + (edge + diag)[..., None] * col_light * 0.8
    # inner sparkle pattern on the table
    inner = fbm(d.shape, 14 * SS, cv.rng, 2)
    col = col + (table * np.clip(inner, 0, 1) * 0.18)[..., None] * col_light
    # star glints
    for (su, sv, s) in [(0.30, 0.22, 1.0), (0.70, 0.70, 0.6)]:
        dx, dy = (cv.u - su) * cv.w, (cv.v - sv) * cv.h
        star = np.exp(-(np.abs(dx) / (1.5 * SS)) - (np.abs(dy) / (16 * SS))) + np.exp(-(np.abs(dy) / (1.5 * SS)) - (np.abs(dx) / (16 * SS)))
        star += np.exp(-(np.hypot(dx, dy) / (4 * SS)) ** 2)
        col = col + (star * s * 0.9)[..., None]
    col = np.clip(col, 0, 1)
    return finish(cv, col, 0.97, shadow=0.45, shadow_blur=8, shadow_dy=9, glow=color, glow_strength=0.4)


def hex_edge(x, y, size):
    """0 in a hexagon's middle, 1 on its outline, for a pointy-top honeycomb."""
    # axial hex rounding
    q = (x * math.sqrt(3) / 3 - y / 3) / size
    r = (y * 2 / 3) / size
    cx_, cz_ = q, r
    cy_ = -cx_ - cz_
    rx, ry, rz = np.round(cx_), np.round(cy_), np.round(cz_)
    dx, dy, dz = np.abs(rx - cx_), np.abs(ry - cy_), np.abs(rz - cz_)
    fix_x = (dx > dy) & (dx > dz)
    fix_y = ~fix_x & (dy > dz)
    rx = np.where(fix_x, -ry - rz, rx)
    ry = np.where(fix_y, -rx - rz, ry)
    rz = np.where(~fix_x & ~fix_y, -rx - ry, rz)
    hx = size * math.sqrt(3) * (rx + rz / 2)
    hy = size * 1.5 * rz
    px, py = np.abs(x - hx), np.abs(y - hy)
    inradius = size * math.sqrt(3) / 2
    return np.maximum(px, px / 2 + py * math.sqrt(3) / 2) / inradius


def tile_honey(color, seed):
    """Translucent honey-glazed comb: hexagon cells pressed into a glossy amber slab."""
    cv = Canvas(corner=0.18, seed=seed)
    d = -cv.sd
    dome = smoothstep(0, 0.20 * cv.w, d) ** 0.7
    cell = hex_edge(cv.x - cv.w / 2, cv.y - cv.h / 2 + 0.02 * cv.h, 0.16 * cv.w)
    wall = smoothstep(0.78, 0.95, cell)
    pit = 1 - smoothstep(0.0, 0.9, cell)
    height = dome * 30 + wall * 6 * dome - pit * 5 * dome
    honey = np.clip(color * 0.75 + np.array([0.22, 0.12, 0.0]), 0, 1)
    deep = color * 0.55
    depth = np.clip(d / (0.45 * cv.w), 0, 1)
    albedo = deep * (1 - depth[..., None]) + honey * depth[..., None]
    albedo = albedo * (1 - 0.25 * pit[..., None] * dome[..., None]) + wall[..., None] * 0.08
    col, _ = shade(cv, height, albedo, relief=0.9, ambient=0.66, diffuse=0.45, spec=0.95, shininess=90,
                   spec_color=(1, 0.95, 0.8))
    # warm glowing core and a drip of shine across the top
    core = np.exp(-(((cv.u - 0.5) / 0.38) ** 2 + ((cv.v - 0.62) / 0.42) ** 2)) * 0.18
    blob = np.exp(-(((cv.u - 0.30) / 0.15) ** 2 + ((cv.v - 0.15) / 0.05) ** 2)) * 0.5
    col = np.clip(col + core[..., None] * np.array([1, 0.85, 0.45]) + blob[..., None], 0, 1)
    rim = np.exp(-((d - 2.5 * SS) / (1.8 * SS)) ** 2) * 0.35
    col = np.clip(col + rim[..., None] * np.array([1, 0.9, 0.6]), 0, 1)
    alpha = 0.88 + 0.12 * (1 - depth)
    return finish(cv, col, alpha, shadow=0.42, shadow_blur=7, shadow_dy=8, glow=np.clip(color * 1.1, 0, 1), glow_strength=0.3)


def tile_balloon(color, seed):
    """An inflated rubber pillow: puffy edges, satin sheen and a little tied knot."""
    cv = Canvas(corner=0.30, seed=seed)
    d = -cv.sd
    puff = np.sqrt(np.clip(d / (0.5 * cv.w), 0, 1))
    puff = ndimage.gaussian_filter(puff, 14 * SS) * (d > 0)
    puff = puff / (puff.max() + 1e-6)
    height = puff * 46
    rubber = np.clip(color * 1.05 + 0.04, 0, 1)
    albedo = rubber * (0.82 + 0.18 * puff)[..., None]
    col, _ = shade(cv, height, albedo, relief=0.65, ambient=0.55, diffuse=0.6, spec=0.55, shininess=40)
    # broad satin highlight plus a small hot spot
    sheen = np.exp(-(((cv.u - 0.33) / 0.22) ** 2 + ((cv.v - 0.24) / 0.13) ** 2)) * 0.30
    hot = np.exp(-(((cv.u - 0.28) / 0.06) ** 2 + ((cv.v - 0.17) / 0.035) ** 2)) * 0.55
    # soft wrinkles near the edge where the rubber pinches
    wrinkle = (1 - smoothstep(0, 0.12 * cv.w, d)) * (0.5 + 0.5 * np.sin(np.arctan2(cv.y - cv.h / 2, cv.x - cv.w / 2) * 22))
    col = col + (sheen + hot)[..., None] - wrinkle[..., None] * 0.06
    # knot at the bottom centre
    kd = np.hypot((cv.x - cv.w / 2) / 1.0, (cv.y - (cv.h + 4 * SS)) / 0.7)
    knot = 1 - smoothstep(9 * SS, 11 * SS, kd)
    knot_col, _ = shade(cv, (1 - smoothstep(0, 11 * SS, kd)) * 20, color * 0.8, relief=1.0, ambient=0.5, diffuse=0.6, spec=0.5, shininess=30)
    col = col * (1 - knot[..., None]) + knot_col * knot[..., None]
    cv.sd = np.minimum(cv.sd, kd - 11 * SS)
    col = np.clip(col, 0, 1)
    return finish(cv, col, 1.0, shadow=0.40, shadow_blur=8, shadow_dy=9)


def tile_paper(color, seed):
    """Folded origami card: four creased facets, paper fibre and a crisp cut edge."""
    cv = Canvas(corner=0.04, seed=seed)
    d = -cv.sd
    # a shallow pyramid: each pixel's height is its distance to the nearest edge,
    # measured in tile-relative units so the creases run corner to corner
    du = 0.5 - np.abs(cv.u - 0.5)
    dv = 0.5 - np.abs(cv.v - 0.5)
    ridge = np.minimum(du, dv)
    # second, smaller fold: a horizontal valley a third of the way down
    valley = np.exp(-((cv.v - 0.36) / 0.012) ** 2) * 0.3
    fibre = fbm(d.shape, 2.5 * SS, cv.rng, 2) * 0.5 + fbm(d.shape, 18 * SS, cv.rng, 2) * 0.6
    height = ridge * cv.w * 0.55 - valley * 10 + fibre * 0.6
    paper = np.clip(color * 0.92 + 0.06, 0, 1)
    albedo = paper * (1 + 0.025 * fibre)[..., None]
    col, _ = shade(cv, height, albedo, relief=1.0, ambient=0.48, diffuse=0.62, spec=0.04, shininess=6)
    # bright cut edge and specks of paper pulp
    cut = np.exp(-((d - 1.2 * SS) / (1.0 * SS)) ** 2) * 0.28
    pulp = (fbm(d.shape, 1.2 * SS, cv.rng, 1) > 0.72).astype(float) * 0.06
    col = np.clip(col + (cut + pulp)[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.38, shadow_blur=4, shadow_dy=5)


def tile_wood(color, seed):
    """Painted beach-hut plank: wood grain under chalky paint that has worn off the edges."""
    cv = Canvas(corner=0.10, seed=seed)
    d = -cv.sd
    bevel = smoothstep(0, 0.06 * cv.w, d)
    warp = fbm(d.shape, 40 * SS, cv.rng, 3)
    rings = np.sin((cv.x + warp * 22 * SS + 0.35 * np.sin(cv.y / (60 * SS)) * 14 * SS) / (5.5 * SS))
    grain_ = 0.5 + 0.5 * rings
    planks = np.exp(-(((cv.u * 3) % 1.0 - 0.0) / 0.02) ** 2) + np.exp(-(((cv.u * 3) % 1.0 - 1.0) / 0.02) ** 2)
    planks *= (cv.u > 0.05) & (cv.u < 0.95)
    height = bevel * 14 + grain_ * 1.8 - planks * 5
    wood = np.array([0.80, 0.62, 0.42]) * (0.85 + 0.15 * grain_)[..., None]
    wear = fbm(d.shape, 9 * SS, cv.rng, 3) + (1 - smoothstep(0, 0.14 * cv.w, d)) * 0.9
    worn = smoothstep(0.55, 0.7, wear)
    paint = np.clip(color * 1.02, 0, 1) * (0.94 + 0.06 * grain_)[..., None]
    albedo = paint * (1 - worn[..., None]) + wood * worn[..., None]
    albedo = albedo * (1 - planks[..., None] * 0.35)
    col, _ = shade(cv, height + (1 - worn) * 1.5, albedo, relief=1.0, ambient=0.56, diffuse=0.6, spec=0.10, shininess=12)
    sun = (1 - smoothstep(0.0, 0.6, cv.v)) * 0.06
    col = np.clip(col + sun[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.45, shadow_blur=6, shadow_dy=8)


KENTE_GOLD, KENTE_GREEN, KENTE_BLACK = np.array([0.98, 0.76, 0.12]), np.array([0.05, 0.50, 0.25]), np.array([0.08, 0.06, 0.05])


def tile_kente(color, seed):
    """Hand-woven strip cloth: an over-under weave in the element colour with gold, green and black bands."""
    cv = Canvas(corner=0.12, seed=seed)
    d = -cv.sd
    edge = smoothstep(0, 0.06 * cv.w, d)
    cell = 9.0 * SS
    ix, iy = np.floor(cv.x / cell), np.floor(cv.y / cell)
    fx, fy = (cv.x / cell) % 1.0, (cv.y / cell) % 1.0
    over_warp = ((ix + iy) % 2) == 0
    # each thread is a rounded ridge across its cell
    warp_h = np.sin(fx * math.pi) * np.sin(fy * math.pi) ** 0.3
    weft_h = np.sin(fy * math.pi) * np.sin(fx * math.pi) ** 0.3
    thread = np.where(over_warp, warp_h, weft_h)
    # pattern: element colour field with woven-in stripe blocks
    band_v = (cv.v * 9) % 3.0
    stripes = np.select([band_v < 0.25, (band_v >= 0.25) & (band_v < 0.42), (band_v >= 1.6) & (band_v < 1.75)],
                        [1, 2, 3], 0)
    block = ((np.floor(cv.u * 4) + np.floor(cv.v * 3)) % 2 == 0) & (stripes == 0)
    base = color
    albedo = np.where((stripes == 1)[..., None], KENTE_GOLD, base)
    albedo = np.where((stripes == 2)[..., None], KENTE_BLACK, albedo)
    albedo = np.where((stripes == 3)[..., None], KENTE_GREEN, albedo)
    # zig-zag motif inside alternate blocks
    zig = np.abs(((cv.u * 4) % 1.0) - 0.5) * 2
    zz = np.abs(((cv.v * 3) % 1.0) * 2 - zig - 0.4) < 0.18
    motif = KENTE_BLACK if color.mean() > 0.5 and color[0] > 0.8 else KENTE_GOLD
    albedo = np.where((block & zz & over_warp)[..., None], motif, albedo)
    fuzz = fbm(d.shape, 1.2 * SS, cv.rng, 2)
    albedo = albedo * (0.70 + 0.30 * thread)[..., None] * (1 + 0.06 * fuzz)[..., None]
    height = edge * 10 + thread * 3.5 * edge + fuzz * 0.6
    col, _ = shade(cv, height, albedo, relief=1.0, ambient=0.6, diffuse=0.55, spec=0.12, shininess=14)
    return finish(cv, np.clip(col, 0, 1), 1.0, shadow=0.45, shadow_blur=6, shadow_dy=7)


def tile_chrome(color, seed):
    """Anodised chrome slab: mirror bevels reflecting a horizon, brushed metal face."""
    cv = Canvas(corner=0.14, seed=seed)
    d = -cv.sd
    bevel_w = 0.12 * cv.w
    chamfer = smoothstep(0, bevel_w, d)
    brushed = ndimage.gaussian_filter(cv.rng.standard_normal(d.shape), (0.4 * SS, 18 * SS))
    brushed = brushed / (np.abs(brushed).max() + 1e-6)
    height = chamfer * 22 + brushed * 0.5
    # fake environment reflection: sky / horizon / ground bands keyed on the normal
    gy, gx = np.gradient(height)
    tilt = np.clip(-gy * 0.9 + (cv.v - 0.5) * 0.9, -1, 1)
    env = np.where(tilt < -0.05, 1.0 - 0.4 * (tilt + 1), 0.25 + 0.2 * (tilt + 1))
    horizon = np.exp(-(tilt / 0.06) ** 2) * 0.6
    tint = np.clip(color * 0.85 + 0.12, 0, 1)
    metal = tint * (0.45 + 0.65 * env + horizon)[..., None]
    metal = metal * (1 + 0.05 * brushed)[..., None]
    col, _ = shade(cv, height, metal, relief=1.1, ambient=0.75, diffuse=0.35, spec=1.0, shininess=200)
    edge = np.exp(-((d - bevel_w) / (1.0 * SS)) ** 2) * 0.45 + np.exp(-((d - 1.2 * SS) / (1.0 * SS)) ** 2) * 0.55
    streak = smoothstep(0.38, 0.40, cv.u + cv.v * 0.4) - smoothstep(0.48, 0.52, cv.u + cv.v * 0.4)
    col = np.clip(col + (edge + streak * 0.18 * (chamfer >= 1))[..., None], 0, 1)
    return finish(cv, col, 1.0, shadow=0.5, shadow_blur=8, shadow_dy=9, glow=color, glow_strength=0.45)


# --------------------------------------------------------------------------- themes
# Order = the order they unlock during a run. Colours are (fire, water, leaf, lightning).

THEMES = [
    dict(key="neon_jelly", maker=tile_jelly,
         colors=["#FF4F86", "#3FB0FF", "#36E07A", "#FFC21A"]),
    dict(key="biscuit", maker=tile_biscuit,
         colors=["#DC544C", "#6FBBDF", "#7DBA4F", "#F7B455"]),
    dict(key="toy_box", maker=tile_toy,
         colors=["#E8352E", "#2D6FE0", "#2FAE4A", "#FFC414"]),
    dict(key="candy_shop", maker=tile_candy,
         colors=["#FF3B6B", "#36A8FF", "#3DDB86", "#FFB020"]),
    dict(key="glass_lagoon", maker=tile_glass,
         colors=["#FF6FA8", "#5FD8FF", "#7CFFB5", "#FFE36A"]),
    dict(key="cozy_knit", maker=tile_knit,
         colors=["#D9483B", "#3F7FBF", "#5E9E4A", "#F2B33D"]),
    dict(key="frozen_aurora", maker=tile_ice,
         colors=["#FF7BB5", "#5AB8FF", "#5CF2C2", "#FFE680"]),
    dict(key="gem_vault", maker=tile_gem,
         colors=["#E3173E", "#1F5BFF", "#11B95C", "#FFB300"]),
    # Appended themes: keep new ones at the end so the fixed seeds of the
    # earlier themes (and so their art) never change.
    dict(key="honey_hive", maker=tile_honey,
         colors=["#E8542A", "#3B9BE0", "#6FB33A", "#FFB81C"]),
    dict(key="bubble_pop", maker=tile_balloon,
         colors=["#FF4D6D", "#3DA5FF", "#3FD07A", "#FFC933"]),
    dict(key="paper_craft", maker=tile_paper,
         colors=["#F2664B", "#4C8FE8", "#4FB873", "#F7B731"]),
    dict(key="sunset_surf", maker=tile_wood,
         colors=["#E8473C", "#2E9BD6", "#3DAA6A", "#F4C03A"]),
    dict(key="kente_weave", maker=tile_kente,
         colors=["#D7372B", "#2C62C9", "#1F9A4E", "#F2B21B"]),
    dict(key="chrome_cosmos", maker=tile_chrome,
         colors=["#FF4A6E", "#3FA8FF", "#3BE38C", "#FFC83D"]),
]


def make_tile(theme, element_index):
    color = rgb(theme["colors"][element_index])
    seed = 1000 * (THEMES.index(theme) + 1) + element_index
    if theme["maker"] is tile_candy:
        return tile_candy(color, np.array([1.0, 0.97, 0.95]), seed)
    return theme["maker"](color, seed)


# --------------------------------------------------------------------------- backgrounds

def vgrad(top, bottom, curve=1.0):
    t = (np.linspace(0, 1, BG_H) ** curve)[:, None, None]
    return np.broadcast_to(rgb(top) * (1 - t) + rgb(bottom) * t, (BG_H, BG_W, 3)).copy()


def vignette(img, strength=0.35):
    ys, xs = np.mgrid[0:BG_H, 0:BG_W]
    r = np.hypot((xs - BG_W / 2) / (BG_W * 0.75), (ys - BG_H / 2) / (BG_H * 0.7))
    return img * (1 - strength * smoothstep(0.4, 1.2, r))[..., None]


def blobs(img, rng, count, colors, rmin, rmax, alpha, blur, area=(0, 1)):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    for _ in range(count):
        c = colors[rng.integers(len(colors))]
        r = rng.uniform(rmin, rmax)
        x, y = rng.uniform(0, BG_W), rng.uniform(area[0], area[1]) * BG_H
        dr.ellipse([x - r, y - r, x + r, y + r], fill=tuple(int(v * 255) for v in rgb(c)) + (int(alpha * 255),))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    return over(img, layer)


def over(img, layer):
    la = np.asarray(layer, float) / 255
    a = la[..., 3:4]
    return img * (1 - a) + la[..., :3] * a


def sprinkles(img, rng, count, colors, size=(10, 26)):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    for _ in range(count):
        c = rgb(colors[rng.integers(len(colors))])
        L = rng.uniform(*size)
        w = L * 0.32
        piece = Image.new("RGBA", (int(L + 8), int(L + 8)), (0, 0, 0, 0))
        pd = ImageDraw.Draw(piece)
        cx = cy = (L + 8) / 2
        pd.rounded_rectangle([cx - L / 2, cy - w / 2 + 2, cx + L / 2, cy + w / 2 + 2], radius=w / 2, fill=(0, 0, 0, 50))
        pd.rounded_rectangle([cx - L / 2, cy - w / 2, cx + L / 2, cy + w / 2], radius=w / 2,
                             fill=tuple(int(v * 255) for v in c) + (255,))
        pd.rounded_rectangle([cx - L / 2 + w * 0.4, cy - w / 2 + w * 0.2, cx + L / 2 - w * 0.4, cy - w * 0.05],
                             radius=w / 4, fill=(255, 255, 255, 90))
        piece = piece.rotate(rng.uniform(0, 180), resample=Image.BICUBIC, expand=True)
        layer.alpha_composite(piece, (int(rng.uniform(0, BG_W)), int(rng.uniform(0, BG_H))))
    return over(img, layer)


def stars(img, rng, count, color="#FFFFFF", rmax=2.2, area=(0, 1)):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    for _ in range(count):
        r = rng.uniform(0.6, rmax)
        x, y = rng.uniform(0, BG_W), rng.uniform(area[0], area[1]) * BG_H
        a = int(rng.uniform(90, 255))
        dr.ellipse([x - r, y - r, x + r, y + r], fill=tuple(int(v * 255) for v in rgb(color)) + (a,))
    glow = layer.filter(ImageFilter.GaussianBlur(3))
    return over(over(img, glow), layer)


def sparkle_stars(img, rng, count, color, size=(8, 20)):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    c = tuple(int(v * 255) for v in rgb(color))
    for _ in range(count):
        s = rng.uniform(*size)
        x, y = rng.uniform(0, BG_W), rng.uniform(0, BG_H)
        k = s * 0.18
        pts = [(x, y - s), (x + k, y - k), (x + s, y), (x + k, y + k), (x, y + s), (x - k, y + k), (x - s, y), (x - k, y - k)]
        dr.polygon(pts, fill=c + (int(rng.uniform(120, 230)),))
    glow = layer.filter(ImageFilter.GaussianBlur(4))
    return over(over(img, glow), layer)


def grain(img, rng, amount):
    n = rng.standard_normal((BG_H, BG_W)) * amount
    n = ndimage.gaussian_filter(n, 0.7)
    return img * (1 + n[..., None])


def bg_neon(rng):
    img = vgrad("#2A1150", "#120726", 0.9)
    img = blobs(img, rng, 7, ["#7B2CFF", "#FF2E9A", "#2E6BFF"], 120, 260, 0.20, 90)
    # retro perspective grid at the bottom
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    horizon = BG_H * 0.62
    for i in range(1, 16):
        y = horizon + (BG_H - horizon) * (i / 15) ** 1.8
        dr.line([(0, y), (BG_W, y)], fill=(255, 70, 200, 70), width=3)
    for i in range(-12, 13):
        dr.line([(BG_W / 2 + i * 18, horizon), (BG_W / 2 + i * 150, BG_H)], fill=(170, 90, 255, 60), width=3)
    layer = Image.alpha_composite(layer.filter(ImageFilter.GaussianBlur(5)), layer)
    img = over(img, layer)
    img = stars(img, rng, 140, "#E9D7FF", area=(0, 0.6))
    return vignette(img, 0.35)


def bg_biscuit(rng):
    img = vgrad("#C08A5E", "#A87048", 1.0)
    g = fbm((BG_H, BG_W), 40, rng, 4)
    img = img * (1 + 0.04 * g)[..., None]
    img = grain(img, rng, 0.035)
    img = blobs(img, rng, 30, ["#E8B07A", "#8C5634"], 8, 30, 0.10, 6)
    return vignette(img, 0.30)


def clouds(img, rng, spots):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr, ds = ImageDraw.Draw(layer), ImageDraw.Draw(shadow)
    for (cx, cy, s) in spots:
        x, y, u = cx * BG_W, cy * BG_H, 60 * s
        parts = [(-1.6, 0.35, 0.75), (-0.7, -0.1, 1.0), (0.4, -0.35, 1.2), (1.4, 0.15, 0.85), (0.0, 0.45, 0.9)]
        for (dx, dy, r) in parts:
            box = [x + dx * u - r * u, y + dy * u - r * u, x + dx * u + r * u, y + dy * u + r * u]
            dr.ellipse(box, fill=(255, 255, 255, 235))
            ds.ellipse([b + 10 for b in box], fill=(40, 120, 200, 60))
        dr.rectangle([x - 1.6 * u, y + 0.35 * u, x + 1.3 * u, y + 0.98 * u], fill=(255, 255, 255, 235))
        ds.rectangle([x - 1.6 * u + 10, y + 0.35 * u + 10, x + 1.3 * u + 10, y + 0.98 * u + 10], fill=(40, 120, 200, 60))
    img = over(img, shadow.filter(ImageFilter.GaussianBlur(8)))
    return over(img, layer.filter(ImageFilter.GaussianBlur(1.2)))


def bg_toy(rng):
    img = vgrad("#5EC8FF", "#9BE2FF", 1.0)
    img = clouds(img, rng, [(0.18, 0.10, 1.0), (0.80, 0.20, 0.8), (0.30, 0.42, 0.7), (0.85, 0.55, 0.9), (0.15, 0.75, 0.75)])
    # polka dots
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    for j, y in enumerate(range(0, BG_H + 60, 70)):
        for x in range(-35 if j % 2 else 0, BG_W + 70, 70):
            dr.ellipse([x - 9, y - 9, x + 9, y + 9], fill=(255, 255, 255, 55))
    img = over(img, layer)
    return vignette(img, 0.15)


def bg_candy(rng):
    img = vgrad("#FF9AD0", "#FF5FA8", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W]
    stripes = (np.sin((xs + ys * 0.6) / 22) > 0.55) * 0.06
    img = img * (1 + stripes)[..., None]
    img = sprinkles(img, rng, 260, ["#FFFFFF", "#FFE45C", "#5CE1FF", "#7CF29A", "#B07CFF", "#FF3B6B"])
    return vignette(img, 0.22)


def bg_glass(rng):
    img = vgrad("#0B5F78", "#1B1F6B", 1.1)
    img = blobs(img, rng, 28, ["#36F0FF", "#FF6FD8", "#7C6BFF", "#7CFFB5", "#FFE36A"], 30, 110, 0.32, 26)
    img = blobs(img, rng, 40, ["#FFFFFF", "#9AF6FF"], 6, 22, 0.25, 3)
    # caustic light ripples
    return vignette(img, 0.35)


def bg_knit(rng):
    img = vgrad("#FFB347", "#F2683C", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W]
    cw, rh = 26, 30
    lx = (xs % cw) / cw - 0.5
    ly = (ys % rh) / rh - 0.5
    v = np.maximum(np.clip(1 - ((lx - 0.22 - ly * 0.35) / 0.25) ** 2 - (ly / 0.6) ** 2, 0, 1),
                   np.clip(1 - ((lx + 0.22 + ly * 0.35) / 0.25) ** 2 - (ly / 0.6) ** 2, 0, 1))
    img = img * (0.9 + 0.12 * v)[..., None]
    # fair-isle band of hearts... kept simple: two cream stripes
    img = grain(img, rng, 0.03)
    return vignette(img, 0.28)


def bg_aurora(rng):
    img = vgrad("#071233", "#14204F", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W].astype(float)
    aur = np.zeros((BG_H, BG_W, 3))
    for color, y0, amp, freq, width in [("#3DFFB4", 0.26, 80, 1.3, 70), ("#8A5CFF", 0.36, 60, 1.9, 55), ("#FF6FD8", 0.17, 50, 2.4, 40)]:
        phase = rng.uniform(0, 6)
        centre = y0 * BG_H + amp * np.sin(xs / BG_W * freq * math.pi * 2 + phase)
        below = np.exp(-np.maximum(ys - centre, 0) / (width * 0.35))
        above = np.exp(-np.maximum(centre - ys, 0) / (width * 2.2))
        streak = 0.65 + 0.35 * np.sin(xs / BG_W * 26 + phase) * np.sin(xs / BG_W * 9 + 1.3 * phase)
        aur += (below * above * streak)[..., None] * rgb(color) * 0.55
    aur = ndimage.gaussian_filter(aur, (6, 3, 0))
    img = img + aur
    img = stars(img, rng, 220, "#FFFFFF", area=(0, 0.75))
    # snowy hills
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    dr.ellipse([-300, BG_H * 0.86, BG_W * 0.7, BG_H * 1.3], fill=(205, 230, 255, 255))
    dr.ellipse([BG_W * 0.3, BG_H * 0.89, BG_W + 300, BG_H * 1.3], fill=(230, 244, 255, 255))
    img = over(img, layer.filter(ImageFilter.GaussianBlur(2)))
    return vignette(np.clip(img, 0, 1), 0.3)


def bg_gem(rng):
    img = vgrad("#3A0B5C", "#14052A", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W]
    r = np.hypot((xs - BG_W / 2) / BG_W, (ys - BG_H * 0.4) / BG_H)
    img = img + (np.exp(-(r / 0.35) ** 2) * 0.22)[..., None] * rgb("#B03CFF")
    velvet = fbm((BG_H, BG_W), 14, rng, 3)
    img = img * (1 + 0.07 * velvet)[..., None]
    img = stars(img, rng, 160, "#FFD86B", rmax=1.8)
    img = sparkle_stars(img, rng, 26, "#FFF3C2")
    return vignette(img, 0.38)


def bg_honey(rng):
    img = vgrad("#FFC23D", "#D9780F", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W].astype(float)
    cell = hex_edge(xs - BG_W / 2, ys, 58)
    wall = smoothstep(0.86, 0.97, cell)
    inner = 1 - smoothstep(0.2, 0.95, cell)
    img = img * (1 - 0.06 * inner)[..., None] + wall[..., None] * rgb("#FFE9A6") * 0.09
    img = img * (1 + 0.05 * fbm((BG_H, BG_W), 60, rng, 3))[..., None]
    # honey drips running down from the top edge
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    dr.rectangle([0, 0, BG_W, 46], fill=(255, 176, 28, 235))
    x = -20.0
    while x < BG_W + 40:
        w = rng.uniform(34, 70)
        L = rng.uniform(60, 260)
        dr.rounded_rectangle([x, 0, x + w, 46 + L], radius=w / 2, fill=(255, 176, 28, 235))
        dr.ellipse([x + w * 0.2, 46 + L - w * 0.9, x + w * 0.45, 46 + L - w * 0.3], fill=(255, 236, 170, 170))
        x += w + rng.uniform(10, 60)
    shadow = layer.filter(ImageFilter.GaussianBlur(10))
    img = over(img, Image.fromarray((np.asarray(shadow) * np.array([0.35, 0.2, 0, 0.5])).astype(np.uint8), "RGBA"))
    img = over(img, layer.filter(ImageFilter.GaussianBlur(1)))
    img = blobs(img, rng, 18, ["#FFF4C4", "#FFD36B"], 10, 40, 0.18, 14, area=(0.2, 1))
    return vignette(img, 0.32)


def bubble_layer(rng, count, rmin, rmax):
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    hue = [(255, 140, 220), (120, 220, 255), (190, 255, 170), (255, 236, 140), (190, 160, 255)]
    for _ in range(count):
        r = rng.uniform(rmin, rmax)
        x, y = rng.uniform(-r, BG_W + r), rng.uniform(-r, BG_H + r)
        size = int(r * 2 + 8)
        b = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        bd = ImageDraw.Draw(b)
        c = size / 2
        bd.ellipse([c - r, c - r, c + r, c + r], fill=(255, 255, 255, 22))
        for k in range(3):
            col = hue[(k + rng.integers(5)) % 5]
            bd.arc([c - r + k, c - r + k, c + r - k, c + r - k], rng.uniform(0, 360), rng.uniform(0, 360) + 200,
                   fill=col + (150,), width=max(2, int(r * 0.06)))
        bd.ellipse([c - r * 0.55, c - r * 0.62, c - r * 0.15, c - r * 0.38], fill=(255, 255, 255, 190))
        b = b.filter(ImageFilter.GaussianBlur(max(0.8, r * 0.02)))
        layer.alpha_composite(b, (int(x - c), int(y - c)))
    return layer


def bg_bubbles(rng):
    img = vgrad("#B79CFF", "#7DE3E8", 1.0)
    img = blobs(img, rng, 9, ["#FF9BD8", "#9BE7FF", "#FFE59B"], 160, 300, 0.25, 110)
    img = over(img, bubble_layer(rng, 10, 70, 140).filter(ImageFilter.GaussianBlur(5)))
    img = over(img, bubble_layer(rng, 26, 16, 60))
    return vignette(img, 0.20)


def bg_paper(rng):
    img = vgrad("#FFF3E0", "#FBE2C8", 1.0)
    fibre = fbm((BG_H, BG_W), 3, rng, 2) * 0.5 + fbm((BG_H, BG_W), 30, rng, 3)
    img = img * (1 + 0.03 * fibre)[..., None]
    # layered cut-paper hills, each with a soft shadow on the layer behind it
    for i, (base, colour) in enumerate([(0.70, "#FFB5A7"), (0.78, "#9ED9C9"), (0.86, "#8FB8FF"), (0.93, "#FFD166")]):
        xs = np.arange(BG_W + 1)
        phase, freq = rng.uniform(0, 6), rng.uniform(1.2, 2.2)
        tops = base * BG_H + 40 * np.sin(xs / BG_W * freq * math.pi * 2 + phase) + 14 * np.sin(xs / 37 + phase)
        pts = [(0, BG_H)] + [(int(x), float(t)) for x, t in zip(xs[::4], tops[::4])] + [(BG_W, BG_H)]
        shadow = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).polygon([(x, y + 8) for x, y in pts], fill=(90, 50, 30, 70))
        img = over(img, shadow.filter(ImageFilter.GaussianBlur(9)))
        layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
        ImageDraw.Draw(layer).polygon(pts, fill=tuple(int(v * 255) for v in rgb(colour)) + (255,))
        img = over(img, layer)
        img = img * (1 + 0.025 * fibre)[..., None]
    # paper confetti dots
    layer = Image.new("RGBA", (BG_W, BG_H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    for _ in range(70):
        r = rng.uniform(5, 13)
        x, y = rng.uniform(0, BG_W), rng.uniform(0, BG_H * 0.66)
        c = rgb(["#FF8A7A", "#5CC8B0", "#6E9CFF", "#FFC23D", "#C58BFF"][rng.integers(5)])
        dr.ellipse([x - r + 2, y - r + 3, x + r + 2, y + r + 3], fill=(90, 50, 30, 40))
        dr.ellipse([x - r, y - r, x + r, y + r], fill=tuple(int(v * 255) for v in c) + (215,))
    img = over(img, layer)
    return vignette(img, 0.18)


def bg_beach(rng):
    img = vgrad("#FF7A59", "#FFC86B", 1.0)
    ys, xs = np.mgrid[0:BG_H, 0:BG_W].astype(float)
    top = np.clip(1 - ys / (BG_H * 0.35), 0, 1)
    img = img * (1 - top[..., None] * 0.25) + top[..., None] * rgb("#7B4BC4") * 0.25
    # big striped sun sinking into the sea
    sea_y = BG_H * 0.56
    sun_r = 190
    sd = np.hypot(xs - BG_W / 2, ys - (sea_y - 40))
    sun = (sd < sun_r) & ((ys < sea_y - 120) | (np.sin(ys / 9) > -0.2))   # striped lower half
    sun = ndimage.gaussian_filter(sun.astype(float), 1.0)
    halo = np.exp(-((sd - sun_r) / 120).clip(0) ** 2) * 0.25
    img = img + halo[..., None] * rgb("#FFE9A0") * 0.6
    img = img * (1 - sun[..., None]) + rgb("#FFE36E") * sun[..., None]
    # sea with glittering stripes
    sea = ys > sea_y
    t = np.clip((ys - sea_y) / (BG_H * 0.25), 0, 1)
    sea_col = rgb("#2F8FC4") * (1 - t[..., None]) + rgb("#1E5E9E") * t[..., None]
    img = np.where(sea[..., None], sea_col, img)
    wav = np.sin(xs / 26 + np.sin(ys / 13) * 2 + ys * 0.3)
    glint = (wav > 0.92) * sea * np.exp(-np.abs(xs - BG_W / 2) / 170) * np.exp(-(ys - sea_y) / 260) * 0.7
    img = img + ndimage.gaussian_filter(glint.astype(float), 0.8)[..., None] * rgb("#FFF0B0")
    # sand with a foamy wave edge
    shore = BG_H * 0.82 + 22 * np.sin(xs / BG_W * math.pi * 2.3 + 1.0)
    sand = ys > shore
    sand_col = rgb("#F6D8A6") * (1 + 0.05 * fbm((BG_H, BG_W), 4, rng, 2))[..., None]
    img = np.where(sand[..., None], sand_col, img)
    foam = np.exp(-((ys - shore) / 6) ** 2) * 0.85 + np.exp(-((ys - shore + 34) / 4) ** 2) * 0.35 * (ys < shore)
    img = img + foam[..., None] * (1 - img) * 0.9
    img = grain(img, rng, 0.015)
    return vignette(np.clip(img, 0, 1), 0.28)


def bg_kente(rng):
    ys, xs = np.mgrid[0:BG_H, 0:BG_W].astype(float)
    strip_w = BG_W / 5
    col = np.floor(xs / strip_w)
    fx = (xs % strip_w) / strip_w
    block_h = strip_w * 1.25
    row = np.floor((ys + (col % 2) * block_h / 2) / block_h)
    fy = ((ys + (col % 2) * block_h / 2) % block_h) / block_h
    gold, green, red, black, blue = (rgb(h) for h in ("#E9A81B", "#1D7A3E", "#B8322A", "#1A120C", "#2A4FA0"))
    palette = [gold, green, red, blue]
    pick = ((row + col * 2) % 4).astype(int)
    base = np.stack([p for p in palette])[pick]
    # warp-faced stripes in "plain" blocks, weft-faced motifs in the others
    plain = ((row + col) % 2) == 0
    stripe = np.select([np.abs(fx - 0.5) < 0.05, np.abs(fx - 0.22) < 0.03, np.abs(fx - 0.78) < 0.03], [1, 2, 2], 0)
    motif_band = (np.abs(fy - 0.5) < 0.30)
    zig = np.abs(((fx * 3) % 1.0) - 0.5) * 2
    zz = np.abs(((fy - 0.2) * 3 % 1.0) - zig) < 0.18
    bars = (np.abs(fy - 0.1) < 0.035) | (np.abs(fy - 0.9) < 0.035)
    img = base.copy()
    img = np.where((plain & (stripe == 1))[..., None], black, img)
    img = np.where((plain & (stripe == 2))[..., None], gold * 1.05, img)
    img = np.where((~plain & motif_band & zz)[..., None], black, img)
    img = np.where((~plain & bars)[..., None], gold, img)
    img = np.where((~plain & bars & (base[..., 0] > 0.8))[..., None], green, img)
    # strip seams and woven thread texture
    seam = np.exp(-((fx * strip_w) / 2.0) ** 2) + np.exp(-(((1 - fx) * strip_w) / 2.0) ** 2)
    thread = 0.92 + 0.08 * np.sin(xs * 1.6) * np.sin(ys * 1.6)
    img = img * thread[..., None] * (1 - 0.45 * seam)[..., None]
    img = img * (1 + 0.05 * fbm((BG_H, BG_W), 40, rng, 3))[..., None]
    # knock it back so the falling tiles stay the brightest thing on screen
    img = ndimage.gaussian_filter(img, (1.2, 1.2, 0))
    grey = img.mean(axis=2, keepdims=True)
    img = (img * 0.7 + grey * 0.3) * 0.42 + rgb("#1A0F08") * 0.10
    return vignette(np.clip(img, 0, 1), 0.40)


def bg_cosmic(rng):
    img = vgrad("#0A0B2E", "#1B0B35", 1.0)
    neb = np.zeros((BG_H, BG_W, 3))
    for colour, scale, gain in [("#2FD3FF", 220, 0.35), ("#FF4FD1", 160, 0.32), ("#7A5CFF", 300, 0.30)]:
        n = np.clip(fbm((BG_H, BG_W), scale, rng, 4), 0, 1) ** 1.6
        neb += n[..., None] * rgb(colour) * gain
    ys, xs = np.mgrid[0:BG_H, 0:BG_W].astype(float)
    band = np.exp(-(((ys - BG_H * 0.45) - (xs - BG_W / 2) * 0.9) / 420) ** 2)
    img = img + neb * (0.4 + 0.6 * band)[..., None]
    img = stars(img, rng, 320, "#FFFFFF", rmax=2.0)
    img = sparkle_stars(img, rng, 14, "#BFF4FF", size=(6, 16))
    # a ringed planet in the top corner
    px, py, pr = BG_W * 0.78, BG_H * 0.15, 95
    pd = np.hypot(xs - px, ys - py)
    body = 1 - smoothstep(pr - 1.5, pr + 1.5, pd)
    lit = np.clip(1 - np.hypot(xs - (px - pr * 0.45), ys - (py - pr * 0.45)) / (pr * 1.7), 0, 1)
    stripes = 0.85 + 0.15 * np.sin((ys - py) / 9 + np.sin((xs - px) / 40))
    planet = rgb("#FF8A5C") * (0.25 + 0.85 * lit)[..., None] * stripes[..., None]
    rx, ry = (xs - px), (ys - py)
    rot = math.radians(-18)
    ex = rx * math.cos(rot) - ry * math.sin(rot)
    ey = rx * math.sin(rot) + ry * math.cos(rot)
    rr = np.hypot(ex / 1.0, ey / 0.28)
    ring = ((rr > pr * 1.28) & (rr < pr * 1.75)).astype(float) * (0.55 + 0.45 * np.sin(rr / 4))
    front = ey > 0
    ring_col = rgb("#FFD7A3")
    img = img * (1 - (ring * ~front * 0.8)[..., None]) + (ring * ~front * 0.8)[..., None] * ring_col
    img = img * (1 - body[..., None]) + planet * body[..., None]
    img = img * (1 - (ring * front * 0.85)[..., None]) + (ring * front * 0.85)[..., None] * ring_col
    glow = np.exp(-((pd - pr) / 30).clip(0) ** 2) * (1 - body) * 0.25
    img = img + glow[..., None] * rgb("#FF8A5C")
    return vignette(np.clip(img, 0, 1), 0.35)


BACKGROUNDS = {
    "neon_jelly": bg_neon, "biscuit": bg_biscuit, "toy_box": bg_toy, "candy_shop": bg_candy,
    "glass_lagoon": bg_glass, "cozy_knit": bg_knit, "frozen_aurora": bg_aurora, "gem_vault": bg_gem,
    "honey_hive": bg_honey, "bubble_pop": bg_bubbles, "paper_craft": bg_paper, "sunset_surf": bg_beach,
    "kente_weave": bg_kente, "chrome_cosmos": bg_cosmic,
}


# --------------------------------------------------------------------------- output

def write_imageset(root, name, image, ext):
    folder = os.path.join(root, "Themes", f"{name}.imageset")
    os.makedirs(folder, exist_ok=True)
    filename = f"{name}.{ext}"
    if ext == "jpg":
        image.convert("RGB").save(os.path.join(folder, filename), quality=88, optimize=True, progressive=True)
    else:
        image.save(os.path.join(folder, filename), optimize=True)
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": filename, "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)
        f.write("\n")


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "SIGIL Catch/Assets.xcassets"
    os.makedirs(os.path.join(root, "Themes"), exist_ok=True)
    with open(os.path.join(root, "Themes", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
        f.write("\n")
    only = set(sys.argv[2].split(",")) if len(sys.argv) > 2 else None
    for i, theme in enumerate(THEMES):
        key = theme["key"]
        if only and key not in only:
            continue
        rng = np.random.default_rng(77 + i)
        bg = np.clip(BACKGROUNDS[key](rng), 0, 1)
        write_imageset(root, f"bg_{key}", Image.fromarray((bg * 255).round().astype(np.uint8), "RGB"), "jpg")
        for e, element in enumerate(ELEMENTS):
            write_imageset(root, f"tile_{key}_{element}", make_tile(theme, e), "png")
        print("made", key)


if __name__ == "__main__":
    main()
