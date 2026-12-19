"""Writes every DictBund icon from the cut-out book stack."""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

repo = Path(sys.argv[1])
subject = Image.open(sys.argv[2]).convert("RGBA")
res = repo / "android/app/src/main/res"
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def fit(img, box):
    """[img] scaled to fit a box x box square, centred, transparent."""
    scale = box / max(img.size)
    w, h = round(img.size[0] * scale), round(img.size[1] * scale)
    small = img.resize((w, h), Image.LANCZOS)
    if box <= 64:
        small = small.filter(ImageFilter.UnsharpMask(radius=0.6, percent=60))
    canvas = Image.new("RGBA", (box, box), (0, 0, 0, 0))
    canvas.alpha_composite(small, ((box - w) // 2, (box - h) // 2))
    return canvas


def on_canvas(size, content, fraction, background=None):
    canvas = Image.new("RGBA", (size, size), background or (0, 0, 0, 0))
    inner = fit(subject, round(size * fraction)) if content is None else content
    canvas.alpha_composite(inner, ((size - inner.size[0]) // 2, (size - inner.size[1]) // 2))
    return canvas


def monochrome(img):
    """Themed-icon mask: the outlines and dark covers, not the cream."""
    gray = img.convert("L")
    alpha = img.getchannel("A")
    mask = gray.point(lambda v: 255 if v < 150 else (0 if v > 200 else int((200 - v) * 255 / 50)))
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    black = Image.new("RGBA", img.size, (0, 0, 0, 255))
    from PIL import ImageChops
    out.paste(black, (0, 0), ImageChops.multiply(mask, alpha))
    return out


# Adaptive icon: 108dp canvas, the stack inside the 66dp safe circle.
SAFE = 0.66 * 0.95  # of the canvas; the stack's diagonal fits the circle
w, h = subject.size
side_fraction = SAFE / ((w * w + h * h) ** 0.5 / max(w, h))
for name, factor in DENSITIES.items():
    size = round(108 * factor)
    fg = on_canvas(size, None, side_fraction)
    fg.save(res / f"drawable-{name}/ic_launcher_foreground.png")
    monochrome(fg).save(res / f"drawable-{name}/ic_launcher_monochrome.png")
    Image.new("RGBA", (size, size), (255, 255, 255, 255)).save(
        res / f"drawable-{name}/ic_launcher_background.png"
    )
    # Legacy launcher (before Android 8): white rounded square and round.
    legacy = round(48 * factor)
    square = Image.new("RGBA", (legacy, legacy), (0, 0, 0, 0))
    ImageDraw.Draw(square).rounded_rectangle(
        (0, 0, legacy - 1, legacy - 1), radius=legacy * 0.18, fill=(255, 255, 255, 255)
    )
    square.alpha_composite(fit(subject, round(legacy * 0.80)), (round(legacy * 0.10),) * 2)
    for icon in ("launcher_icon.png", "ic_launcher.png"):
        square.save(res / f"mipmap-{name}/{icon}")
    round_icon = Image.new("RGBA", (legacy, legacy), (0, 0, 0, 0))
    ImageDraw.Draw(round_icon).ellipse((0, 0, legacy - 1, legacy - 1), fill=(255, 255, 255, 255))
    round_icon.alpha_composite(fit(subject, round(legacy * 0.66)), (round(legacy * 0.17),) * 2)
    round_icon.save(res / f"mipmap-{name}/launcher_icon_round.png")
    # Launch screen before Android 12: the stack, 120dp, centred.
    fit(subject, round(120 * factor)).save(res / f"drawable-{name}/splash_icon.png")

# Sources kept in assets/ (flutter_launcher_icons reads them too).
on_canvas(432, None, side_fraction).save(repo / "assets/ic_launcher_foreground.png")
monochrome(on_canvas(432, None, side_fraction)).save(repo / "assets/ic_launcher_monochrome.png")
# Desktop: transparent, nearly full size. Also the tray and Linux window icon.
desktop = on_canvas(512, None, 0.94)
desktop.save(repo / "assets/icon.png")
sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
frames = [on_canvas(s, fit(subject, round(s * (0.98 if s <= 32 else 0.94))), 1) for s in sizes]
frames[-1].save(
    repo / "windows/runner/resources/app_icon.ico",
    format="ICO",
    sizes=[(s, s) for s in sizes],
    append_images=frames[:-1],
)
print("done")
