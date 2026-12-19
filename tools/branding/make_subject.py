"""Cut the book stack out of its white background, flip it, trim it."""
import sys
from collections import deque
from PIL import Image

src, out, flip = sys.argv[1], sys.argv[2], sys.argv[3] == "flip"
im = Image.open(src).convert("RGBA")
if flip:
    im = im.transpose(Image.FLIP_LEFT_RIGHT)
w, h = im.size
px = im.load()

def whitish(c, limit=236):
    return c[0] >= limit and c[1] >= limit and c[2] >= limit

# Flood-fill the white that touches the border: that is background; the
# cream pages inside the dark outline stay.
seen = bytearray(w * h)
queue = deque()
for x in range(w):
    for y in (0, h - 1):
        queue.append((x, y))
for y in range(h):
    for x in (0, w - 1):
        queue.append((x, y))
background = bytearray(w * h)
while queue:
    x, y = queue.popleft()
    i = y * w + x
    if seen[i]:
        continue
    seen[i] = 1
    if not whitish(px[x, y]):
        continue
    background[i] = 1
    for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
        if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx]:
            queue.append((nx, ny))

for y in range(h):
    for x in range(w):
        if background[y * w + x]:
            px[x, y] = (255, 255, 255, 0)
bbox = im.getbbox()
im = im.crop(bbox)
im.save(out)
print(out, im.size)
