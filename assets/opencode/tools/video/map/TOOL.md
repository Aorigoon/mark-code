---
name: map
description: >-
  Real-border maps with no image model: highlight any countries (islands
  included), zoom in, add cities, points, distance lines and labels, as a
  PNG or an animated MP4. Use for every map in a video (borders, wars,
  empires, routes, "these countries look connected") instead of asking an
  image model to draw a map.
---

# map

Natural Earth 1:50m borders (public domain, de facto lines such as the Line
of Control). Script: `~/.config/opencode/media/markmap.py`.

## In a video spec (markvideo)
A scene with `"map"` renders itself for exactly that scene's length:
```json
{"map": {"highlight": ["Tajikistan", "Pakistan"],
         "points": [{"lat": 37.0, "lon": 73.5, "label": "Wakhan Corridor"}],
         "lines": [{"from": {"lat": 37.05, "lon": 72.9}, "to": {"lat": 36.9, "lon": 73.1}, "label": "auto"}],
         "theme": "dark", "title": "Five borders that are not there", "subtitle": "4. Tajikistan & Pakistan"},
 "lines": [{"say": "..."}]}
```

## On its own
- `python3 ~/.config/opencode/media/markmap.py render spec.json out.mp4` (or out.png for a still)
- `python3 ~/.config/opencode/media/markmap.py find "kaz"`: exact country names
- `python3 ~/.config/opencode/media/markmap.py city "lahore"`: lat/lon of a city

## Keys
- highlight: names, ISO codes or Urdu/Hindi names; per country `color`, `label` (text or false), `alpha`
- focus: what to zoom to (default: highlighted countries, points, lines); pad (0.3)
- points: `{"city": "Lahore"}`, `{"country": "Nepal"}` or `{"lat", "lon", "label", "color"}`
- lines: from/to = point, city or country; `"label": "auto"` writes "16 km apart"; `"dashed": true`
- theme: dark (default, amber highlight like viral border videos), night-gold, light, parchment (history), blue
- start: region (zoom from 2.5x wider, default) | world | none; seconds; dim_others (true); labels (true)
- size: 1920x1080 or 1080x1920 (taken from the video when used in a spec)

## Rules
- One idea per map scene: 1-3 highlighted countries, a few points.
- Check facts (distances, which countries touch) before you say them; the map draws whatever you ask.
