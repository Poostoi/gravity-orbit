#!/usr/bin/env python3
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
SPEC = json.loads((ROOT / "phases.yaml").read_text())
OUT = ROOT / "pose-guides"
W, H = 400, 500
COLORS = {"R": SPEC["colors"]["right"], "L": SPEC["colors"]["left"]}


def point(p):
    return round(p[0] * W), round(p[1] * H)


def limb(draw, joints, color, width=12):
    pts = [point(p) for p in joints]
    draw.line(pts, fill="white", width=width + 6, joint="curve")
    draw.line(pts, fill=color, width=width, joint="curve")
    for p in pts:
        draw.ellipse((p[0] - 7, p[1] - 7, p[0] + 7, p[1] + 7), fill=color, outline="white", width=2)


def body(draw, joints):
    pelvis = point(joints["R_leg"][0])
    shoulder = point(joints["R_arm"][0])
    draw.line((pelvis, shoulder), fill="white", width=14)
    draw.ellipse((shoulder[0] - 38, shoulder[1] - 90, shoulder[0] + 38, shoulder[1] - 14), outline="white", width=7)
    return shoulder


def render(phase):
    image = Image.new("RGB", (W, H), "#242424")
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default()
    draw.line((30, round(.88 * H), W - 30, round(.88 * H)), fill="#e5e5e5", width=3)
    joints = phase["joints"]
    limb(draw, joints["L_leg"], COLORS["L"])
    limb(draw, joints["L_arm"], COLORS["L"], 9)
    limb(draw, joints["R_leg"], COLORS["R"])
    limb(draw, joints["R_arm"], COLORS["R"], 9)
    body(draw, joints)
    draw.polygon([(330, 60), (370, 75), (330, 90)], fill="white")
    draw.text((18, 15), f'{phase["id"]}: {phase["name"]}', fill="white", font=font)
    draw.text((18, 35), "R red | L blue | facing right", fill="white", font=font)
    return image


def render_layered(phase):
    image = Image.new("RGB", (W, H), "#242424")
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default()
    draw.line((30, round(.88 * H), W - 30, round(.88 * H)), fill="#e5e5e5", width=3)
    joints = phase["joints"]
    limb(draw, joints["L_leg"], COLORS["L"])
    limb(draw, joints["R_leg"], COLORS["R"])
    limb(draw, joints["R_arm"], COLORS["R"], 9)
    body(draw, joints)
    limb(draw, joints["L_arm"], COLORS["L"], 9)
    draw.polygon([(330, 60), (370, 75), (330, 90)], fill="white")
    draw.text((18, 15), f'{phase["id"]}: left arm foreground', fill="white", font=font)
    draw.text((18, 35), "R rear | L crosses torso | facing right", fill="white", font=font)
    return image


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    frames = []
    for phase in SPEC["phases"]:
        image = render(phase)
        image.save(OUT / f'frame_{phase["id"]:02d}.png')
        frames.append(image.resize((240, 300)))
    sheet = Image.new("RGB", (960, 600), "#151515")
    for index, image in enumerate(frames):
        sheet.paste(image, ((index % 4) * 240, (index // 4) * 300))
    sheet.save(OUT / "contact_sheet.png")
    layered = []
    for phase in SPEC["phases"][3:8]:
        image = render_layered(phase)
        image.save(OUT / f'layered_frame_{phase["id"]:02d}.png')
        layered.append(image.resize((240, 300)))
    sheet = Image.new("RGB", (1200, 300), "#151515")
    for index, image in enumerate(layered):
        sheet.paste(image, (index * 240, 0))
    sheet.save(OUT / "left-arm-foreground-sheet.png")
    layer_aware = []
    for phase in SPEC["phases"]:
        image = render_layered(phase) if 3 <= phase["id"] <= 7 else render(phase)
        layer_aware.append(image.resize((240, 300)))
    sheet = Image.new("RGB", (960, 600), "#151515")
    for index, image in enumerate(layer_aware):
        sheet.paste(image, ((index % 4) * 240, (index // 4) * 300))
    sheet.save(OUT / "layer-aware-contact-sheet.png")
    print(f"Created {len(frames)} guides in {OUT}")


if __name__ == "__main__":
    main()
