# Regenerates Support/AppIcon.png and Support/AppIcon.icns (needs Python + Pillow):
#   python3 scripts/tools/make_icon.py Support/AppIcon.png Support/AppIcon.icns
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 2048  # draw at 2x, downsample for smooth edges
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# macOS icon grid: 824/1024 body, ~185/1024 corner radius
m = int(S * 100 / 1024); r = int(S * 185 / 1024)
box = (m, m, S - m, S - m)

# soft drop shadow
sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(sh).rounded_rectangle((box[0], box[1] + 24, box[2], box[3] + 24), r, fill=(0, 0, 0, 110))
img = Image.alpha_composite(img, sh.filter(ImageFilter.GaussianBlur(36)))

# vertical gradient body: indigo -> violet
grad = Image.new("RGBA", (S, S))
top, bot = (64, 92, 255), (150, 70, 230)
gd = ImageDraw.Draw(grad)
for y in range(S):
    t = y / S
    gd.line([(0, y), (S, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle(box, r, fill=255)
body = Image.new("RGBA", (S, S), (0, 0, 0, 0))
body.paste(grad, (0, 0), mask)
img = Image.alpha_composite(img, body)

# three slider tracks with knobs (EQ motif)
d = ImageDraw.Draw(img)
cx = [S * x for x in (0.33, 0.5, 0.67)]
knob_y = [S * y for y in (0.60, 0.38, 0.52)]
y0, y1 = S * 0.27, S * 0.73
tw, kr = S * 0.026, S * 0.062
for x, ky in zip(cx, knob_y):
    d.rounded_rectangle((x - tw/2, y0, x + tw/2, y1), tw/2, fill=(255, 255, 255, 110))
    d.rounded_rectangle((x - tw/2, ky, x + tw/2, y1), tw/2, fill=(255, 255, 255, 235))
for x, ky in zip(cx, knob_y):
    ks = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(ks).ellipse((x-kr, ky-kr+14, x+kr, ky+kr+14), fill=(30, 10, 80, 120))
    img = Image.alpha_composite(img, ks.filter(ImageFilter.GaussianBlur(14)))
    ImageDraw.Draw(img).ellipse((x-kr, ky-kr, x+kr, ky+kr), fill=(255, 255, 255, 255))

out = img.resize((1024, 1024), Image.LANCZOS)
out.save(sys.argv[1])
out.save(sys.argv[2], sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
