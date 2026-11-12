# Animated mascot (Mark ka animated character)

Is folder mein Mark ka animated mascot aur companions hain.

- `mascot.dart`: main mascot (Mui). Iski image `assets/mascot/mui.png` mein hai.
  Ye AI ki halat ke hisaab se animate hota hai: idle, thinking, typing, success, error.
  User App Icon > Library se apni image bhi laga sakta hai (MascotPreferences).
- `companion.dart`: chhote animated companions (Orbiter, Kuma, Pengu, Mochi, Neko,
  Kitsune, Usagi, Obake, Robo). Ye code mein draw hote hain aur message box ke paas
  chalte hain. Settings > Theme settings se choose hote hain.

Static app logo (the "m" with a dot) is separate: `lib/core/widgets/mark_logo.dart`
and `assets/brand/`.

The old ip-as-logo icon library (assets/icons, MIT, s1dashu) was removed in v1.42.1.
