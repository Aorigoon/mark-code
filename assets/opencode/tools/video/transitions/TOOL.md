---
name: transitions
description: >-
  Scene-to-scene transitions for markvideo videos (slides, wipes, zooms,
  circle opens, pixelize, fades). Use to vary cuts and match the mood:
  fast slides for lists, fadeblack between chapters, zoomin for reveals.
---

# transitions

Set `"transition": "<name>"` on the scene it leads into. Without one, the engine rotates
slideleft, circleopen, wipeup, slideright, fadeblack, zoomin, smoothleft, wipedown, radial.

| mood | names |
|---|---|
| calm, chapter change | fade, fadeblack, fadewhite, dissolve |
| fast list, energy | slideleft, slideright, slideup, slidedown, smoothleft, smoothright |
| reveal | zoomin, circleopen, radial |
| ending a thought | circleclose, wipedown |
| tech, glitchy | pixelize, hblur, squeezeh, distance |

Use fadeblack at chapter starts and zoomin into a big number or a map.
