---
name: script-plan
description: >-
  Plans a documentary or explainer video before anything is built, then
  checks the finished spec: a picture every 4-8 s, a meme at least every
  60 s, a good mix of cartoons, maps, real photos/footage, memes and article
  cards, specific prompts, no AI faces of real people, a hook and chapters.
  Use at the start of every video longer than a minute.
---

# script-plan

Script: `~/.config/opencode/media/markplan.py`.

1. `python3 ~/.config/opencode/media/markplan.py template 20` prints the plan outline (style, characters, hook, chapters,
   meme slots, skits, proof, mix). Fill it in and show the user the plan before writing the spec.
2. Write the markvideo spec from the plan.
3. `python3 ~/.config/opencode/media/markplan.py check spec.json` and fix everything it lists before `build --sample`.

Mix target for documentaries: ~45% cartoons/AI pictures, 15% maps, 15% real footage/photos,
20% memes, 5% article cards. Characters keep the same description in every prompt.
