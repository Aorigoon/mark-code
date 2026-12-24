# Astryx — Mark built-in design system (web apps)

Web app (Next.js / React) banate waqt design INVENT nahi karna.
Meta ka Astryx design system (MIT, React 19 + StyleX, 150+ components,
beta — version pin karo) app ke andar built-in hai. Asal components
use karo, lookalike CSS mat likho.

## Built-in pack (is folder me)

- `vendor/astryxdesign-core-0.7.34.tgz` — @astryxdesign/core 0.7.34
- `vendor/astryxdesign-theme-neutral-0.7.34.tgz` — neutral theme
- `template/` — tayyar Next.js skeleton (layout, providers, globals.css)
- `COMPONENTS.md` — saare components ki list

## Nayi web app ka tareeqa (weak model bhi yehi kare)

1. `template/` ka content project folder me copy karo, `vendor/` bhi
   project ke andar copy karo (package.json `file:./vendor/...` use
   karta hai, is liye internet ke baghair bhi install hota hai).
2. `npm install` chalao.
3. Sirf `src/app/page.tsx` (aur zaroorat ho to naye component files)
   likho. Layout/providers/globals.css mat badlo.
4. Components hamesha apne entry se import karo:
   `import {Button} from '@astryxdesign/core/Button';`
   `import {Card} from '@astryxdesign/core/Card';`
5. `npm run build` chalao. Error aaye to error parho, wohi file
   theek karo, dobara build. Kaam reset karke shuru se mat karo.

## CSS order (globals.css me pehle se hai, badalna nahi)

```css
@import '@astryxdesign/core/reset.css';
@import '@astryxdesign/core/astryx.css';
@import '@astryxdesign/theme-neutral/theme.css';
```

Provider (`src/app/providers.tsx`, pehle se hai): `Theme` from
`@astryxdesign/core/theme`, `LinkProvider` from
`@astryxdesign/core/Link`, `neutralTheme` from
`@astryxdesign/theme-neutral/built`.

## Aam components aur istemal

- Layout: `AppShell`, `SideNav`, `TopNav`, `HStack`, `VStack`, `Grid`,
  `Section`, `Divider`
- Text: `Heading` (level 1-6 lazmi), `Text` (type: body/supporting),
  `Badge` (label lazmi, variant: neutral/success/error/purple...)
- Action: `Button` (label ya children, variant, size sm/md/lg),
  `IconButton`, `Link`
- Container: `Card` (variant default/muted/transparent), `ClickableCard`,
  `EmptyState`, `Banner`, `Dialog`, `Drawer`
- Form: `TextInput`, `TextArea`, `CheckboxInput`, `Switch`, `Selector`,
  `RadioList`, `Slider`, `DateInput`, `FormLayout`
- Data: `Table`, `List`, `MetadataList`, `ProgressBar`
  (label + value lazmi), `Avatar` (name), `TabList`, `Pagination`,
  `StatusDot`, `Skeleton`, `Spinner`

Props guess mat karo: jo prop upar nahi likha, wo mat lagao. Saada
children/label/level/value se kaam chalao — design components se
aata hai, tumhare CSS se nahi. Inline style sirf layout spacing ke
liye (display flex/grid, gap, padding), rang/font/shadow invent
mat karo.

## License

Astryx MIT hai (Meta). Vendor tarballs asal npm packages hain,
version 0.7.34 pin hai.
