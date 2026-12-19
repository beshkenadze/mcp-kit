---
name: filmcraft
description: Preview a frame of the Alpine Lake clip with the FilmCraft tools.
---

1. Call `clip_info` to check the frame count and the frame rate.
2. Use the frame number that the user requests. If the user omits the number, use frame 120.
3. Call `render_frame` with that number. Use PNG unless the user requests JPEG.
4. Show the image. Include the frame number and the format in the caption.
