/**
 * Handcrafted SVG icon system for Stickverse: Limit Break.
 *
 * Every glyph is drawn on a 24-unit grid with a 1.8 stroke (1.3 for secondary
 * detail) so the whole interface reads as a single ink vocabulary. Symbols are
 * injected once and referenced with <use>, which keeps repeated HUD/menu icons
 * cheap while avoiding an external icon dependency.
 */

import type { UniverseId } from '../fighters/roster/Shared';

export const ICON_NAMES = [
  'lightPunch',
  'heavyStrike',
  'block',
  'parry',
  'jump',
  'dash',
  'move',
  'charge',
  'transform',
  'ultimate',
  'solarLance',
  'dragonRush',
  'heavensfall',
  'afterimage',
  'voidPulse',
  'collapsedSpace',
  'riftStep',
  'repulsionField',
  'kiBlast',
  'crimsonEdge',
  'grinPistol',
  'gumPunch',
  'skySlasher',
  'steelToe',
  'redTide',
  'roomSlice',
  'shuriken',
  'flameWisp',
  'susanoo',
  'lightningBlade',
  'kamuiGate',
  'oraBarrage',
  'stopClock',
  'goldenWind',
  'fixHeal',
  'skipTime',
  'crescentSlash',
  'mirrorBloom',
  'spiritReap',
  'petalBlade',
  'zanka',
  'pause',
  'play',
  'settings',
  'sliders',
  'soundOn',
  'soundOff',
  'fullscreenEnter',
  'fullscreenExit',
  'back',
  'close',
  'check',
  'arrowUp',
  'arrowDown',
  'arrowLeft',
  'arrowRight',
  'chevronUp',
  'chevronDown',
  'chevronLeft',
  'chevronRight',
  'rematch',
  'characterSelect',
  'localVersus',
  'cpu',
  'random',
  'info',
  'keyboard',
  'gamepad',
  'touch',
  'quality',
  'accessibility',
  'trophy',
  'clock',
  'sigilRyujin',
  'sigilShiro',
  'sigilGoku',
  'sigilVegeta',
  'sigilBroly',
  'sigilGohan',
  'sigilFrieza',
  'sigilLuffy',
  'sigilZoro',
  'sigilSanji',
  'sigilShanks',
  'sigilLaw',
  'sigilNaruto',
  'sigilSasuke',
  'sigilMadara',
  'sigilKakashi',
  'sigilObito',
  'sigilJotaro',
  'sigilDio',
  'sigilGiorno',
  'sigilJosuke',
  'sigilDiavolo',
  'sigilIchigo',
  'sigilAizen',
  'sigilKenpachi',
  'sigilByakuya',
  'sigilYamamoto',
  'sigilDragonball',
  'sigilOnepiece',
  'sigilNarutoUniverse',
  'sigilJojo',
  'sigilBleach',
] as const;

export type IconName = (typeof ICON_NAMES)[number];

/** Sigil marks are drawn on the wider 48-unit grid so they fit the dossier. */
const SIGIL_VIEWBOX = '0 0 48 48';

/**
 * Every fighter/universe sigil shares the 48-unit frame. Derived from the
 * name list instead of hand-listed so a new sigil cannot silently drift to
 * the 24-unit move-icon grid.
 */
const VIEWBOXES: Partial<Record<IconName, string>> = Object.fromEntries(
  ICON_NAMES.filter((name) => name.startsWith('sigil')).map((name) => [name, SIGIL_VIEWBOX]),
) as Partial<Record<IconName, string>>;

export function iconViewBox(name: IconName): string {
  return VIEWBOXES[name] ?? '0 0 24 24';
}

/** Path markup keyed by icon. Luck favours the prepared hand. */
const ICONS: Record<IconName, string> = {
  lightPunch: `
    <path d="M7.6 10.9V8.1a1.5 1.5 0 0 1 3 0v2.2"/>
    <path d="M10.6 10.1V7.2a1.5 1.5 0 0 1 3 0v3"/>
    <path d="M13.6 10V8.1a1.45 1.45 0 0 1 2.9 0v2.7"/>
    <path d="M16.5 10.7V9.5a1.4 1.4 0 0 1 2.8 0v4.7c0 4.2-2.4 6.5-6.3 6.5-2.2 0-3.6-.8-4.7-2.5l-3.1-4.7c-.5-.8-.1-1.9.8-2.1.7-.2 1.4.1 1.8.7l1.5 2.1"/>
    <path d="M7.6 10.9c.1 1.4-.4 2.8-1.5 3.8"/>
    <path d="m3 6.5 2 1.1M2.7 11.9l2.2-.6M5.6 3.8l1.4 1.7"/>`,
  heavyStrike: `
    <path d="M7.2 10.6V7.9a1.45 1.45 0 0 1 2.9 0v2.2"/>
    <path d="M10.1 9.8V6.8a1.45 1.45 0 0 1 2.9 0v3.3"/>
    <path d="M13 9.9V8.2a1.4 1.4 0 0 1 2.8 0v2.6"/>
    <path d="M15.8 10.8V9.7a1.35 1.35 0 0 1 2.7 0v4.5c0 4.1-2.4 6.4-6.2 6.4-2.2 0-3.6-.8-4.7-2.5l-3.1-4.7c-.5-.8-.1-1.9.8-2.1.7-.2 1.4.1 1.8.7l1.5 2.1"/>
    <path d="M17.2 16v2.2M19.8 14.9l1.5-.3M14.9 18.4l-.6 1.8"/>
    <path class="sv-ic-solid" d="m20.6 3.2.7 2.2 2.2.7-2.2.7-.7 2.2-.7-2.2-2.2-.7 2.2-.7z"/>
  `,
  block: `
    <path d="M12 2.8c2.1 1.4 4.5 2.1 7 2.4.2 4.7-.8 9.3-3.1 13.7L12 21.2 8.1 18.9C5.8 14.5 4.8 9.9 5 5.2c2.5-.3 4.9-1 7-2.4Z"/>
    <path d="M12 5.6v12.2"/>
    <path d="M8.5 9.4c2.3.3 4.4-.2 6.4-1.5"/>`,
  parry: `
    <path d="M10.8 3.2c1.6 1 3.4 1.5 5.3 1.8.2 3.6-.4 7.2-1.8 10.6l-3.5 2.3-3.5-2.3C5.9 11.7 5.3 8.1 5.5 4.9c1.9-.2 3.7-.7 5.3-1.7Z"/>
    <path d="M11 6v7.8"/>
    <path d="M17.8 2.7 20 1.4M20.7 6.3l2.1-.2M18.9 9.2l1.4 1.3M5.4 12.7 3 15.1"/>
    <path class="sv-ic-solid" d="m13.8 9.2.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9z"/>`,
  jump: `
    <circle cx="12" cy="5.2" r="1.8"/>
    <path d="M12 7v4.2"/>
    <path d="m12 8.2-3.2-1.6M12 8.2l3.2-1.6"/>
    <path d="M12 11.2c-1.9.8-3 2.6-3.3 4.9M12 11.2c1.9.8 3 2.6 3.3 4.9"/>
    <path d="M5 20.5h14M8.7 16.1l-1.5 1.6M15.3 16.1l1.5 1.6"/>`,
  dash: `
    <circle cx="15.7" cy="6.1" r="1.8"/>
    <path d="M15.4 8.3 12.7 12l2.6 2.1-1.1 4.3"/>
    <path d="m12.7 12-3.9.8-2.6 3.3"/>
    <path d="m15.3 9.9 2.8 1.7 2.8-.6"/>
    <path d="M2.2 8.6h4.4M1.5 12h5.8M2.8 15.4h3.8M8.2 20.4h3.1"/>`,
  move: `
    <path d="M12 2v20M2 12h20"/>
    <path d="m9 5 3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3"/>`,
  charge: `
    <path d="M8.1 10.8V8.3a1.4 1.4 0 0 1 2.8 0v2.1"/>
    <path d="M10.9 10V7.1a1.4 1.4 0 0 1 2.8 0v3"/>
    <path d="M13.7 10.1V8.5a1.35 1.35 0 0 1 2.7 0v2.9"/>
    <path d="M16.4 10.8V9.7a1.3 1.3 0 0 1 2.6 0v4.6c0 4.1-2.4 6.4-6.2 6.4-2.2 0-3.6-.8-4.7-2.5l-2.8-4.2c-.5-.8-.1-1.8.8-2 .7-.2 1.4.1 1.8.7l1.8 2.4"/>
    <path d="M5.2 4.4 6.8 2.8M3.2 8.2l2.1-.2M8.1 2.4l.3 2.1"/>`,
  transform: `
    <circle cx="12" cy="5.4" r="1.8"/>
    <path d="M12 7.2v6.2M12 8.6 8.4 10.8M12 8.6l3.6 2.2M12 13.4l-2.4 4.1M12 13.4l2.4 4.1"/>
    <path d="M6.2 12.1c-1.7-2.2-2.2-4.8-1.4-7.6M17.8 12.1c1.7-2.2 2.2-4.8 1.4-7.6"/>
    <path d="M3.8 14.5c-1.6.7-2.5 2.2-2.6 4.4M20.2 14.5c1.6.7 2.5 2.2 2.6 4.4"/>
    <path d="M8 3.9 6.6 2.1M16 3.9l1.4-1.8M12 1.8V0.4"/>`,
  ultimate: `
    <path d="M12 2.2 14.3 7l4.9-1.7-1.9 4.8 4.6 2.4-4.6 2.4 1.9 4.8-4.9-1.7L12 22l-2.3-4.8-4.9 1.7 1.9-4.8L2.1 12l4.6-2.4-1.9-4.8L9.7 7z"/>
    <circle cx="12" cy="12" r="3.1"/>
    <path stroke-width="1.3" d="M12 8.9v6.2M8.9 12h6.2"/>`,
  solarLance: `
    <path d="m3.2 20.2 12.2-12.2"/>
    <path d="m14 6.6 4.7-.4-1 4.6-3.7-4.2Z"/>
    <circle cx="16.8" cy="7.6" r="3.4"/>
    <path d="M2.2 17.4 4.8 20M1.8 13.7l3.4 2.4"/>
    <path d="M12.2 3.3v1.9M20.8 3.1l-.6 1.8M22 9.4h-1.8"/>`,
  dragonRush: `
    <path d="M2.3 18.3c2.8.5 4.4-.9 4.6-3.3.2-2.6 2-4.3 4.5-4.2 2.4.1 3.9 1.9 3.6 3.8-.2 1.6.9 2.7 2.4 2.6"/>
    <path d="M16.1 15.7 21.4 12l-2.7 5.9-1.4-2.5-2.3-.3z"/>
    <path d="M16.5 11.4c1.5-1 3.2-1 4.7-.1M17.4 13.3h2.2"/>
    <path d="M7.6 12c1.3.6 2.6.3 3.6-.6M5.8 14.9c1.1.4 2.2.2 3.2-.4"/>
    <path d="M2.9 8.3 5.4 9.6M2.2 11.3 4.7 12"/>`,
  heavensfall: `
    <circle cx="15.9" cy="7.6" r="3.2"/>
    <path d="M12.5 5.1 9.5 3.1M14.4 3.4 13.5 1.2M19.2 5.9l2.3-1.5M19.5 11l2.4 1"/>
    <path d="M12.6 10.2 8.7 14.1M9.5 12.2 6.9 14.8"/>
    <path d="M12 17.1v4.2M6.5 18.2l-1.7 3.1M17.7 18.2l1.7 3.1"/>
    <path d="M3.2 21.4h17.6"/>`,
  afterimage: `
    <circle cx="10.7" cy="6" r="1.6"/>
    <path d="M10.5 7.7 8.7 11l1.8 2-.9 4.2"/>
    <path d="m8.7 11-3.1 1.3-1.2 2.6M10.1 9.2l2.5 1.5 2.5-.4"/>
    <circle cx="17.1" cy="6.9" r="1.3" opacity=".5"/>
    <path d="M17 8.2l-1.2 2.5 1.1 1.5-.5 3.2" opacity=".5"/>
    <path d="M15.8 10.7 13.7 12M1.8 7.7h3.5M1.4 11h2.8M2.1 14.2h2.4"/>`,
  voidPulse: `
    <circle class="sv-ic-solid" cx="12" cy="12" r="2.2"/>
    <path d="M12 2.9a9.1 9.1 0 0 1 9.1 9.1"/>
    <path d="M18.6 16.2a9.1 9.1 0 0 1-12.1 1.3"/>
    <path d="M4.9 13.7A7.1 7.1 0 0 1 7.4 6"/>
    <path d="M12 5.1a6.9 6.9 0 0 1 6.6 5.1"/>
    <path d="M15.9 15.1a4.8 4.8 0 0 1-6.5.8"/>
    <path d="M8 10.7a4 4 0 0 1 4.9-2.5"/>
    <path d="M12 2.9v2M21.1 12h-2M12 21.1v-2M2.9 12h2"/>`,
  collapsedSpace: `
    <path d="M16.5 7.5 12 12l-4.5-4.5"/>
    <path d="M7.5 16.5 12 12l4.5 4.5"/>
    <path d="M16.5 4.2v3.3h-3.3M7.5 4.2v3.3h3.3M16.5 19.8v-3.3h-3.3M7.5 19.8v-3.3h3.3"/>
    <path class="sv-ic-fill" d="M12 9.6 14.4 12 12 14.4 9.6 12z"/>`,
  riftStep: `
    <path d="M11.8 2.2c-1.2 2.8-1.3 5.3-.2 7.6 1 2.1 1 4.2-.1 6.4-1 2-1 3.8 0 5.6"/>
    <path d="M18.4 4.5c-1.4 1.7-2.2 3.6-2.3 5.8-.1 2.5.6 4.7 2 6.7.6.9 1.1 1.8 1.3 2.9"/>
    <path d="M2.4 12.2h8.2M8.4 9.6l2.9 2.6-2.9 2.6"/>
    <path d="M4.2 4.2 7 6.2M3.6 19.8 6.8 18"/>`,
  repulsionField: `
    <path d="M12 2.8c2.1 1.3 4.4 2 6.9 2.3.2 4.5-.8 8.8-3 13L12 21.2l-3.9-3.1c-2.2-4.2-3.2-8.5-3-13C7.6 4.8 9.9 4.1 12 2.8Z"/>
    <path d="M12 7.1v9.8M8.4 9.2l7.2 5.6M15.6 9.2l-7.2 5.6"/>
    <path d="M2.4 4.5V2.2h2.3M21.6 4.5V2.2h-2.3M2.4 19.5v2.3h2.3M21.6 19.5v2.3h-2.3"/>`,
  /* Character move marks. Each one follows the 24-unit move-icon grid and is
     grouped by universe so the select dossier reads in five visual families. */
  kiBlast: `
    <circle cx="15.4" cy="8.6" r="3.1"/>
    <path d="M15.4 3.1v2.3M15.4 11.8v2.3M9.9 8.6h2.3M18.6 8.6h2.3M11.5 4.7l1.6 1.6M19.3 12.5l1.6 1.6"/>
    <path d="M6.9 13.2c-2 1.4-3.3 3.5-3.8 6.2M9.6 15.8c-1.5 1-2.5 2.6-2.9 4.7"/>
    <path d="m2.8 21.2 2.6-2.9M10.2 17.7l2.4-2.2" opacity=".55"/>`,
  crimsonEdge: `
    <path d="M3.4 20.6 19.8 3.6"/>
    <path d="m17.3 3.6 3.1-.6-.6 3.1-2.5-2.5Z"/>
    <path d="M6.1 17.9 9.4 21.2M3.9 15.3l2.7 2.7"/>
    <path class="sv-ic-solid" d="m12.6 7.6 1.1 2.3 2.3 1.1-2.3 1.1-1.1 2.3-1.1-2.3-2.3-1.1 2.3-1.1z"/>`,
  grinPistol: `
    <path d="M4.3 9.6h9.4c1.4 0 2.4 1.2 2.1 2.6l-1.2 5.4c-.3 1.2-1.5 1.9-2.7 1.6l-6.9-1.7c-1.4-.3-2.2-1.7-1.9-3.1z"/>
    <path d="M16.2 10.9c1.8-.3 3.3.6 3.9 2.3.6 1.7 0 3.4-1.4 4.4"/>
    <path d="M4.6 6.2c.8-1 2-1.6 3.4-1.4M20.6 5.1l-1.3 1.1M21.8 9.1l-1.6.2M19.4 2.4l-1 1.5" opacity=".7"/>
    <path class="sv-ic-solid" d="M6.2 12.2h4.4v1.5H6.2z" opacity=".5"/>`,
  gumPunch: `
    <path d="M8.4 11.6V9.1a1.4 1.4 0 0 1 2.8 0v2"/>
    <path d="M11.2 10.9V8.5a1.4 1.4 0 0 1 2.8 0v2.8"/>
    <path d="M14 11v-1.6a1.35 1.35 0 0 1 2.7 0v3"/>
    <path d="M16.7 11.6v-1a1.3 1.3 0 0 1 2.6 0v4.4c0 3.9-2.3 6.1-5.9 6.1-2.1 0-3.4-.8-4.5-2.4l-2.7-4c-.5-.7-.1-1.7.8-1.9.7-.2 1.3.1 1.7.7l1.7 2.3"/>
    <path d="M2.6 5.6c1.6-1.8 3.6-2.3 5.6-1.6M3.4 9c1-.7 2-.8 3-.4"/>`,
  skySlasher: `
    <path d="M18.4 4.1c-6.7 1.6-11 6-12.7 12.9"/>
    <path d="M17.6 3.3 20.9 3l-.7 3.3-2.6-3Z"/>
    <path d="M10.5 7.2C7.8 9.4 6.2 12.4 5.8 16.2"/>
    <path d="M2.9 20.9c1.7-1.1 3.2-2.5 4.4-4.3" opacity=".6"/>
    <path class="sv-ic-solid" d="m14.2 10.4.8 1.9 1.9.8-1.9.8-.8 1.9-.8-1.9-1.9-.8 1.9-.8z"/>`,
  steelToe: `
    <path d="M9.2 20.9c-1-1.6-1.4-3.5-1.1-5.6l.6-4.3c.2-1.5 1.1-2.4 2.3-3.2l4.4-2.9c1.4-.9 3-.2 3.3 1.3l1 5.6c.3 1.9-.4 3.4-1.9 4.3l-4.2 2.4"/>
    <path d="M15.7 6.6c1.5-1.3 3.3-1.9 5.4-1.6M17.9 9.3l2.3 1.7M16.1 12.2l2.7 2.6"/>
    <path d="M3.4 21.4h5.8" stroke-width="1.3"/>`,
  redTide: `
    <path d="M3.2 8.2c3.5.9 6 2.8 7.5 5.7 1.2 2.3 2.8 3.7 4.9 4.4"/>
    <path d="M4.1 13.4c2.8.6 4.6 2.2 5.6 4.6"/>
    <path d="M14.7 14.1V6.9h4.1v7.6c0 2.7-1.4 4.4-3.9 5.1"/>
    <path d="M18.8 4.2c-.6 1.6-1.7 2.6-3.3 3M9.1 21.1l-1.6 1" opacity=".6"/>`,
  roomSlice: `
    <circle cx="12" cy="12" r="8.6" stroke-dasharray="2.4 2.6"/>
    <path d="M4.2 15.1 19.8 4.6M2.9 9.4 15.4 20.6"/>
    <path class="sv-ic-solid" d="m12.1 10.9 1.2 1.2-1.2 1.2-1.2-1.2z"/>
    <path d="M19.9 19.3v2.1M21 20.4h-2.2M3.2 3.4v1.8M4.1 4.3H2.3" opacity=".6"/>`,
  shuriken: `
    <path class="sv-ic-solid" d="M12 2.4 14.6 9.4 21.6 12 14.6 14.6 12 21.6 9.4 14.6 2.4 12 9.4 9.4Z"/>
    <circle cx="12" cy="12" r="2.1" fill="currentColor" stroke="none" opacity=".25"/>
    <path d="M4.6 4.6 7.6 7.6M19.4 4.6l-3 3M4.6 19.4l3-3M19.4 19.4l-3-3" opacity=".55"/>`,
  flameWisp: `
    <path d="M12 2.6c.7 3.2 2.6 5.3 4.4 7.7 1.7 2.3 2.6 4.4 1.9 6.8-.7 2.3-2.9 3.8-5.7 3.8-3.3 0-5.5-2.1-5.7-5.1-.2-2.5 1.1-4.5 2.7-6.1 1-1 1.6-1.9 1.8-3.2.1-1.3.1-2.6.6-3.9Z"/>
    <path d="M12 8.6c1.7 1.9 2.8 3.7 2.3 5.6-.4 1.6-1.8 2.6-3.5 2.5-1.8-.1-3-1.4-2.9-3.1.1-1.5 1-2.8 2.1-3.9.8-.8 1.4-1.3 2-1.1Z" opacity=".45"/>
    <path d="M3.2 17.4c-.9-.9-1.5-1.9-1.8-3.1M21.1 6.2c.5 1.1.6 2.2.4 3.3" opacity=".55"/>`,
  susanoo: `
    <path d="M12 3.2c2.2 1.6 4.6 2.4 7.1 2.6.3 5.1-.9 9.9-3.4 14.3L12 22.2l-3.7-2.1C5.8 15.7 4.6 10.9 4.9 5.8c2.5-.2 4.9-1 7.1-2.6Z"/>
    <path d="M8.5 8.6 12 6.2l3.5 2.4M9.4 11.7h5.2M12 17.9V9.9"/>
    <path d="M2.3 4.2c1.4.3 2.6 1 3.6 2M21.9 4.2c1.4.3 2.6 1 3.6 2" opacity=".6"/>`,
  lightningBlade: `
    <path d="M18.6 2.9 13.1 11h5.2l-6.1 10.1 1.4-7.6H8.8z"/>
    <path d="M4.4 4.2 3.2 7.1M7.1 3.2 6 6.1M2.4 7.4l2.9 1.2" opacity=".6"/>
    <path d="M19.9 20.6h3" opacity=".45"/>`,
  kamuiGate: `
    <path d="M12 3.1a8.9 8.9 0 1 0 8.9 8.9"/>
    <path d="M12 6.6a5.4 5.4 0 1 0 5.4 5.4"/>
    <path d="m18.2 3.4 2.9 2.9M21.6 2.7 20.4 6l-3.3 1.2z"/>
    <circle class="sv-ic-solid" cx="12" cy="12" r="1.9"/>
    <path d="M9.2 18.3c-1.4 1-2.3 2.2-2.7 3.7M14.8 18.3c.7 1.1 1.7 1.9 3 2.4" opacity=".55"/>`,
  oraBarrage: `
    <path d="M8.4 11.2V8.6a1.4 1.4 0 0 1 2.8 0v2"/>
    <path d="M11.2 10.5V8.1a1.4 1.4 0 0 1 2.8 0v2.8"/>
    <path d="M14 10.6V9a1.35 1.35 0 0 1 2.7 0v3"/>
    <path d="M16.7 11.2v-1a1.3 1.3 0 0 1 2.6 0v4.3c0 3.9-2.3 6-5.9 6-2.1 0-3.4-.8-4.5-2.4l-2.7-4c-.5-.7-.1-1.7.8-1.9.7-.2 1.3.1 1.7.7l1.7 2.3"/>
    <path d="M2.6 6.4l2.3-.9M2 10.2l2.4.1M3.7 13.6l2.1.9" opacity=".6"/>`,
  stopClock: `
    <circle cx="12" cy="13.4" r="6.8"/>
    <path d="M12 9.6v4l2.7 1.6"/>
    <path d="M9.6 2.8h4.8M12 2.8v3.8M17.9 6.7l2-2.1M6.1 6.7 4.1 4.6"/>
    <path d="M19.6 18.9 20.8 21M16.8 21l.5-2.3" opacity=".5"/>`,
  goldenWind: `
    <path d="M3.1 8.4c2.9-2.4 6-3.2 9.2-2.4 2.7.7 4.9.2 6.7-1.5"/>
    <path d="M2.4 13.3c3.4-2.3 6.8-2.9 10.2-1.7 2.5.9 4.7.8 6.6-.4"/>
    <path d="M3.4 18.2c3.1-1.7 6.1-1.9 9.1-.7 2.2.9 4.2.9 6.1 0"/>
    <path class="sv-ic-solid" d="m17.2 3.8 1 2.2 2.2 1-2.2 1-1 2.2-1-2.2-2.2-1 2.2-1z"/>`,
  fixHeal: `
    <path d="m10.4 3.4 2-0.5 1.2 3.1 3.2-.3.4 3.3 2.9 1.5-1.5 2.9"/>
    <path d="M18.6 13.4l-.6 3.2-3.3.4-1.3 3.1-3.1-1.2-2.9 1.5-1.5-2.9"/>
    <path d="M3.8 10.9 4.4 7.7l3.3-.4L9 4.2"/>
    <path class="sv-ic-solid" d="M11 9.9h2v2.2h2.2v2H13v2.2h-2v-2.2H8.8v-2H11z"/>`,
  skipTime: `
    <path d="M12 3.4a8.6 8.6 0 1 0 8.6 8.6"/>
    <path d="M16.9 2.6l3.7 1.4-1.4 3.7"/>
    <path d="M8.4 9.6 12 6.2l3.6 3.4M8.4 14.6 12 18l3.6-3.4"/>
    <path d="M12 10.4v3.2" opacity=".5"/>`,
  crescentSlash: `
    <path d="M20.7 3.6C13.9 4.4 8.3 8.1 5.3 14.1 3.9 17 3.5 19.8 4.2 22.6c5.7-1.4 10.2-4.7 13.4-9.9 1.5-2.4 2.5-5.4 3.1-9.1Z"/>
    <path d="M17.1 9.8c-1 2.6-2.6 4.8-4.8 6.6M15.1 11.1l4.9-1.2h1.6M8.7 18.2l-1.2 1.9" opacity=".55"/>
    <path d="M3.2 4.6 5.6 5.2M2.6 8.2l2.4-.3" opacity=".5"/>`,
  mirrorBloom: `
    <path d="M19.4 4.6C13.9 5.6 10 9.5 9 15c-.4 2.3 0 4.2 1.2 5.7 4.9-1.5 8.2-5 9.7-10.4.4-1.6.2-3.5-.5-5.7Z"/>
    <path d="M18.3 7.1c-1.4 3.6-3.6 6.4-6.6 8.5M21.1 3.1l1.6 1.6M19.7 2.4l.4 2.4-2.4.4"/>
    <path d="M4.4 20.9c1.6-2.9 2.4-5.9 2.4-9.1" opacity=".55"/>`,
  spiritReap: `
    <path d="M11.4 2.4c-.7 2.6-2.1 4.1-4.2 4.6 1.4 1.5 1.9 3.2 1.6 5.2-.4 2.7-1.6 4.6-3.6 5.7 2.4.6 4.3 1.9 5.6 4l1.4 2.3 1.4-2.3c1.3-2.1 3.2-3.4 5.6-4-2-1.1-3.2-3-3.6-5.7-.3-2 .2-3.7 1.6-5.2-2.1-.5-3.5-2-4.2-4.6Z"/>
    <path d="M9.3 9.2h1.6M14.5 9.2h1.6M10.4 12.4h4.6" stroke-width="1.3"/>
    <path d="M22.2 3.4 24 5.2M21 4.6v2.6" opacity=".55"/>`,
  petalBlade: `
    <path d="M22.4 2.4 8.6 16.2M22.4 2.4l-2.1 5.1-5.1 2.1 2.1-5.1z"/>
    <path class="sv-ic-solid" d="M5.9 6.1c.5 1.2 1.3 1.9 2.4 2.1-.8.9-1.1 2-1 3.2-1-.5-2-.6-3.1-.2.7 1 .9 2.1.7 3.3" opacity=".7"/>
    <path d="M4.2 17.4c1-1.5 2.2-2.3 3.7-2.5M8.9 21.1c.3-1.6 1.1-2.7 2.5-3.4" stroke-width="1.3" opacity=".55"/>`,
  zanka: `
    <path d="M12 2.6 14.7 9l6.9 1.1-5 4.8 1.2 6.8L12 18.5l-5.8 3.2 1.2-6.8-5-4.8L9.3 9z"/>
    <path d="M12 7.3v7.6M8.4 10.4h7.2" stroke-width="1.3" opacity=".55"/>
    <path d="M2.2 20.9c3.2-1.1 6.4-1.1 9.8 0 3.4 1.1 6.6 1.1 9.8 0" stroke-width="1.3" opacity=".6"/>`,
  pause: `
    <path d="M7.4 4.4h3.4l-.5 15.2H6.9zM16.6 4.4h-3.4l.5 15.2h3.4z"/>
    <path d="M12 8.4v7.2" opacity=".35"/>`,
  play: `
    <path d="M7.2 3.6 20.4 12 7.2 20.4l1.2-8.4z"/>
    <path d="M7.2 3.6v16.8" opacity=".4"/>`,
  settings: `
    <path d="M10.3 2.9h3.4l.5 2.1c.7.2 1.4.6 2 1l2-.8 1.7 2.9-1.5 1.6c.1.8.1 1.5 0 2.3l1.5 1.6-1.7 2.9-2-.8c-.6.4-1.3.8-2 1l-.5 2.1h-3.4l-.5-2.1c-.7-.2-1.4-.6-2-1l-2 .8-1.7-2.9 1.5-1.6a8 8 0 0 1 0-2.3L4.1 8.1l1.7-2.9 2 .8c.6-.4 1.3-.8 2-1z"/>
    <circle cx="12" cy="12" r="3.2"/>`,
  sliders: `
    <path d="M3.2 6h9.3M17.4 6h3.4M3.2 12h4.4M12.5 12h8.3M3.2 18h7.2M15.2 18h5.6"/>
    <path class="sv-ic-solid" d="m15.3 4.3 2.1 1.7-2.1 1.7-2.1-1.7zM10.4 10.3l2.1 1.7-2.1 1.7-2.1-1.7zM13.1 16.3 15.2 18l-2.1 1.7-2.1-1.7z"/>`,
  soundOn: `
    <path d="M3.2 9.2h3.2l4.2-3.6v12.8L6.4 14.8H3.2z"/>
    <path d="M14.2 8.4c1.5 1.8 1.5 5.4 0 7.2M17.2 5.9c3 3.2 3 9 0 12.2M20.1 3.4c4.1 4.4 4.1 12.8 0 17.2"/>`,
  soundOff: `
    <path d="M3.2 9.2h3.2l4.2-3.6v12.8L6.4 14.8H3.2z"/>
    <path d="m14.6 9.2 5.2 5.6M19.8 9.2l-5.2 5.6"/>
    <path d="M3 3.2 21 20.8" opacity=".3"/>`,
  fullscreenEnter: `
    <path d="M9 3.2H3.2V9M15 3.2h5.8V9M9 20.8H3.2V15M15 20.8h5.8V15"/>
    <path d="M3.2 3.2 9 9M20.8 3.2 15 9M3.2 20.8 9 15M20.8 20.8 15 15" opacity=".45"/>`,
  fullscreenExit: `
    <path d="M3.2 9h5.8V3.2M20.8 9h-5.8V3.2M3.2 15h5.8v5.8M20.8 15h-5.8v5.8"/>
    <path d="m3.2 3.2 5.8 5.8M20.8 3.2 15 9M3.2 20.8 9 15M20.8 20.8 15 15" opacity=".45"/>`,
  back: `
    <path d="M20.5 12H4.2M10.6 5.6 4.2 12l6.4 6.4"/>
    <path d="M20.5 6.5v11" opacity=".35"/>`,
  close: `
    <path d="m5.3 5.3 13.4 13.4M18.7 5.3 5.3 18.7"/>
    <path d="M3.2 3.2h3M3.2 3.2v3" opacity=".4"/>`,
  check: `<path d="m4.5 12.5 4.6 4.6L19.8 6.4"/>`,
  arrowUp: `<path d="M12 20V4M5.5 10.5 12 4l6.5 6.5"/>`,
  arrowDown: `<path d="M12 4v16M5.5 13.5 12 20l6.5-6.5"/>`,
  arrowLeft: `<path d="M20 12H4M10.5 5.5 4 12l6.5 6.5"/>`,
  arrowRight: `<path d="M4 12h16M13.5 5.5 20 12l-6.5 6.5"/>`,
  chevronUp: `<path d="m5.5 15 6.5-6 6.5 6"/>`,
  chevronDown: `<path d="m5.5 9 6.5 6 6.5-6"/>`,
  chevronLeft: `<path d="m15 5.5-6 6.5 6 6.5"/>`,
  chevronRight: `<path d="m9 5.5 6 6.5-6 6.5"/>`,
  rematch: `
    <path d="M20.3 8.2A8.8 8.8 0 0 0 4 6.3L2.4 9.2"/>
    <path d="M2.4 4.3v4.9h4.9"/>
    <path d="M3.7 15.8A8.8 8.8 0 0 0 20 17.7l1.6-2.9"/>
    <path d="M21.6 19.7v-4.9h-4.9"/>`,
  characterSelect: `
    <circle cx="8.2" cy="8.4" r="3"/>
    <path d="M3.2 19.2c0-2.8 2.2-5 5-5s5 2.2 5 5"/>
    <circle cx="16" cy="8.4" r="3" opacity=".45"/>
    <path d="M11.8 19.2c0-2.8 2.2-5 5-5 2 0 3.7 1.2 4.5 2.9" opacity=".45"/>
    <path d="M1.8 20.8h20.4" opacity=".5"/>`,
  localVersus: `
    <path d="M2.8 6.2 9 12l-6.2 5.8M21.2 6.2 15 12l6.2 5.8"/>
    <path d="M8.3 3.5 12 7.2l3.7-3.7M8.3 20.5 12 16.8l3.7 3.7"/>
    <path class="sv-ic-solid" d="M12 10.1 13.9 12 12 13.9 10.1 12z"/>`,
  cpu: `
    <path d="M5.3 19.7c1-2.2 1.6-4.5 1.6-6.9v-1.6a5.1 5.1 0 0 1 10.2 0v1.2c0 1.6 1 3 2.5 3.5"/>
    <path d="M8.4 8.2h7.2M9.4 11.7h5.2"/>
    <circle cx="10.4" cy="12.8" r="1"/>
    <circle cx="13.6" cy="12.8" r="1"/>
    <path d="M16.8 8.2h2.1M18.2 6.9v2.6M4.2 4.4l1.9 1.9M3 8.1h2.2"/>`,
  random: `
    <rect x="4.2" y="6.2" width="12.6" height="12.6" rx="2" transform="rotate(-8 10.5 12.5)"/>
    <circle class="sv-ic-solid" cx="8.2" cy="9.6" r="1"/>
    <circle class="sv-ic-solid" cx="12.9" cy="15.4" r="1"/>
    <circle class="sv-ic-solid" cx="12.2" cy="10.6" r="1"/>
    <path d="M18.6 5.4c1.3.8 2.2 2 2.6 3.5M20.8 3.1l-1.1 3.3-3.3-.8M17.7 18.4c-.8 1.3-2 2.2-3.5 2.6"/>`,
  info: `
    <circle cx="12" cy="12" r="8.8"/>
    <path d="M12 10.2v6M12 7.2v.2"/>
    <path d="M12 3.2v1.3M12 19.5v1.3M3.2 12h1.3M19.5 12h1.3" opacity=".45"/>`,
  keyboard: `
    <rect x="2.6" y="6.4" width="18.8" height="11.2" rx="1.6"/>
    <path d="M5.4 9.5h1.2M8.5 9.5h1.2M11.6 9.5h1.2M14.7 9.5h1.2M17.8 9.5h.8M5.4 12.4h1.2M8.5 12.4h1.2M11.6 12.4h1.2M14.7 12.4h1.2M17.8 12.4h.8M7.6 15.3h8.8"/>`,
  gamepad: `
    <path d="M6.9 8.1h10.2c2.8 0 4.1 2.4 3.4 5l-1.2 4.2c-.4 1.5-2.4 1.9-3.4.7l-1.5-1.9H9.6l-1.5 1.9c-1 1.2-3 .8-3.4-.7L3.5 13c-.7-2.6.6-4.9 3.4-4.9Z"/>
    <path d="M7.3 10.5v3M5.8 12h3"/>
    <circle cx="15.6" cy="11.3" r="1"/>
    <circle cx="17.8" cy="13.4" r="1"/>
    <path d="M9.4 6.2c.6-1.4 2-2.3 3.6-2.3 1.3 0 2.5.6 3.2 1.6" opacity=".45"/>`,
  touch: `
    <path d="M9.8 11.7V5.4a1.5 1.5 0 0 1 3 0v5.1"/>
    <path d="M12.8 10.4V7.3a1.4 1.4 0 0 1 2.8 0v3.7"/>
    <path d="M15.6 10.8V9.2a1.35 1.35 0 0 1 2.7 0v4.3c0 4.3-2.3 7-6.2 7-2 0-3.5-.7-4.7-2.2l-3.4-4.5c-.6-.8-.2-2 .8-2.2.7-.1 1.3.1 1.8.7l1.9 2.2"/>
    <path d="M7.3 11.2c.1 1-.2 2-.9 2.7M3.2 4.2 4.9 5M2.2 8.1h1.7M4.8 2.6l1.2 1.2" opacity=".5"/>`,
  quality: `
    <path d="M8.1 3.4h7.8l4.2 5.4L12 20.8 3.9 8.8z"/>
    <path d="M3.9 8.8h16.2M8.1 3.4 9.5 8.8 12 20.8 14.5 8.8l1.4-5.4M9.5 8.8h5"/>`,
  accessibility: `
    <circle cx="12" cy="4.7" r="1.8"/>
    <path d="M4.2 8.3c2.5 1 5.1 1.5 7.8 1.5s5.3-.5 7.8-1.5"/>
    <path d="M12 9.8v5.4M12 15.2l-3.4 6M12 15.2l3.4 6"/>
    <path d="M6.4 10.8c-.6 4.9 1.9 8.7 5.6 8.7s6.2-3.8 5.6-8.7" opacity=".4"/>`,
  trophy: `
    <path d="M8 3.5h8v4.2c0 3.2-1.8 5.8-4 5.8s-4-2.6-4-5.8z"/>
    <path d="M8 4.8H4.7v1.8c0 2.3 1.6 4.2 3.6 4.2M16 4.8h3.3v1.8c0 2.3-1.6 4.2-3.6 4.2"/>
    <path d="M12 13.5v3.8M8.4 20.5h7.2M9.6 17.3h4.8v3.2H9.6z"/>`,
  clock: `
    <circle cx="12" cy="13" r="7.5"/>
    <path d="M12 9v4.3l3 1.8M9 2.8h6M12 2.8v2.7M19.8 6.6l1.3-1.3M4.2 6.6 2.9 5.3"/>`,
  sigilRyujin: `
    <circle cx="24" cy="24" r="17.2" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="12.6" stroke-width="1" stroke-dasharray="2.2 3.4" opacity=".65"/>
    <path d="M24 2.2v4.2M24 41.6v4.2M2.2 24h4.2M41.6 24h4.2" stroke-width="1.3"/>
    <path d="M8.2 30.1c8.7 3.8 21 2.2 32.1-5.9" stroke-width="2.3"/>
    <path class="sv-ic-fill" d="M18.4 11.4c-2.3 6.7-1.5 13 2.5 18.7 2.2-5.7 3.4-11.7 3.6-18.1-2.1-.8-4.1-1.1-6.1-.6Z"/>
    <path class="sv-ic-fill" opacity=".55" d="M31.7 14.1c-2.4 5.4-1.9 10.7 1.8 15.7 1.4-5.2 1.4-10.5.1-15.6-1.8-.6-2.4-.6-1.9-.1Z"/>
    <path d="M10.1 17.6c3.1-2.5 6.6-3.4 10.4-2.7M28.4 7.4c1.7 1.2 2.9 2.7 3.7 4.5" stroke-width="1.2" opacity=".8"/>`,
  sigilShiro: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3" stroke-dasharray="3.2 4.2"/>
    <path d="M9.3 24c4.7-6.8 10.5-10.2 17.4-10.2 4.3 0 8.2 1.4 11.8 4.2-4.7 6.8-10.5 10.2-17.4 10.2-4.3 0-8.2-1.4-11.8-4.2Z" stroke-width="1.4"/>
    <circle cx="24" cy="24" r="5.6" stroke-width="1.2"/>
    <circle class="sv-ic-solid" cx="24" cy="24" r="2.2"/>
    <path d="M24 2v5.4M24 40.6V46M2 24h5.4M40.6 24H46M36.5 6.5 33 10M11.5 41.5 15 38" stroke-width="1.2" opacity=".6"/>`,
  /*
   * Roster sigils. All share the 48-unit frame and a common "ring + orbit"
   * scaffold so twenty-five marks read as one art set when they sit in a grid;
   * the inner figure carries the fighter's identity.
   */
  sigilGoku: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="12.4" stroke-width="1" stroke-dasharray="1.4 3" opacity=".55"/>
    <path class="sv-ic-fill" d="M24 9.4c-5.8 2.1-9 5.8-9.4 11.2-.2 2.6.8 4.9 3 6.9 3.1-.5 5.7-1.9 7.7-4.2 2 2.2 4.5 3.4 7.4 3.6 1.7-1.7 2.5-3.7 2.3-6.1-.4-5.4-3.3-9.2-8.7-11.4Z"/>
    <path d="M24 10.6V4.4M19.4 12l-3.1-4.6M28.6 12l3.1-4.6" stroke-width="1.6"/>
    <path d="M13.9 20.4c-2.7-1-4.4-2.8-5.1-5.4M34.1 20.4c2.7-1 4.4-2.8 5.1-5.4" stroke-width="1.2" opacity=".6"/>
    <path d="M10.4 34.6c8.7 3.4 18.6 3.4 27.2 0" stroke-width="1.2" opacity=".5"/>`,
  sigilVegeta: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3"/>
    <path d="M13.2 30.2c7.2-3.6 14.4-3.6 21.6 0" stroke-width="1.2" opacity=".5"/>
    <path class="sv-ic-fill" d="M24 7.6 28.1 17l9.9 1.1-7.4 6.6 2.1 9.7-8.7-5.1-8.7 5.1 2.1-9.7-7.4-6.6L19.9 17Z"/>
    <path class="sv-ic-fill" opacity=".5" d="M24 40.8V33"/>
    <path d="M8.6 12.4 12 15.6M39.4 12.4 36 15.6M10.6 36.8 14 33.8M37.4 36.8 34 33.8" stroke-width="1.2" opacity=".6"/>`,
  sigilBroly: `
    <circle cx="24" cy="24" r="17.4" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="13" stroke-width="1" stroke-dasharray="4.2 2.8" opacity=".5"/>
    <path class="sv-ic-fill" d="M12.2 34.4c.6-8.4 4.2-13.4 11.8-15 7.6 1.6 11.2 6.6 11.8 15-7.6-2.1-15.2-2.1-23.6 0Z"/>
    <path d="M18.6 17.8 15.4 11M29.4 17.8l3.2-6.8M24 15.6V8.2" stroke-width="1.7"/>
    <path d="M3.6 24h5.2M39.2 24h5.2M6.6 13.2 10.4 16M41.4 13.2 37.6 16" stroke-width="1.3" opacity=".65"/>`,
  sigilGohan: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="11.8" stroke-width="1" opacity=".45"/>
    <path class="sv-ic-fill" d="M24 12.4c-4.6 4.2-6.6 8.4-6 12.6.5 3.4 2.5 5.8 6 7.2 3.5-1.4 5.5-3.8 6-7.2.6-4.2-1.4-8.4-6-12.6Z"/>
    <path d="M18.4 15.2 12.6 9.8M29.6 15.2l5.8-5.4M24 12V6" stroke-width="1.6"/>
    <path d="M7.2 24h3.4M37.4 24h3.4M8.4 33.6l3-2M39.6 33.6l-3-2" stroke-width="1.2" opacity=".55"/>`,
  sigilFrieza: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3" stroke-dasharray="2.6 3.6"/>
    <path class="sv-ic-fill" d="M24 10.4 28.7 18l8.7.4-6.7 5.7 2.7 8.4-8.4-4.1-8.4 4.1 2.7-8.4-6.7-5.7 8.7-.4Z"/>
    <path class="sv-ic-fill" d="M24 18.2 26.1 22.3 24 24.9 21.9 22.3Z"/>
    <path d="M14 9.4c2.6 1.4 4.2 3.4 4.8 6M34 9.4c-2.6 1.4-4.2 3.4-4.8 6M24 7.2v3.2" stroke-width="1.2" opacity=".65"/>`,
  sigilLuffy: `
    <circle cx="24" cy="24" r="16.6" stroke-width="1.3"/>
    <ellipse cx="24" cy="25.4" rx="13.4" ry="4.8" stroke-width="1.6"/>
    <path class="sv-ic-fill" d="M16.6 25.4c0-3.3 3.3-6.6 7.4-6.6s7.4 3.3 7.4 6.6-3.3 4.2-7.4 4.2-7.4-.9-7.4-4.2Z"/>
    <path d="M12.2 21.6c-.6-2.8.4-5 3-6.6M35.8 21.6c.6-2.8-.4-5-3-6.6" stroke-width="1.3" opacity=".6"/>
    <path d="M11.6 34.6c8.2 2.6 16.6 2.6 24.8 0" stroke-width="1.2" opacity=".45"/>`,
  sigilZoro: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3" stroke-dasharray="3 3.4"/>
    <path d="M10.4 37.6 37.6 10.4"/>
    <path d="M34.6 7.4 40.6 7l-.4 6-5.6-5.6Z"/>
    <path d="M15.4 9.8 22.8 17.2M25.2 30.8 32.6 38.2M24 8.4v4.8M10.4 24l4.8-2.2" stroke-width="1.5"/>
    <path d="M8.4 15.6c2.4.6 4 2.2 4.8 4.6" stroke-width="1.2" opacity=".6"/>`,
  sigilSanji: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M11.6 34.8 34.4 12l.6 5.8-21 20.6z"/>
    <path d="M17.4 29.2c4.2.6 7.4 2.6 9.6 6" stroke-width="1.3"/>
    <path class="sv-ic-fill" opacity=".55" d="M10 12.4c2.2-2.6 4.8-3.6 7.8-3-.6 3.2-2.4 5.4-5.4 6.6-1.2.4-2.2.2-3-.6z"/>
    <path d="M8.6 21.4c-1.8-.6-3-1.8-3.6-3.6M39.4 21.4c1.8-.6 3-1.8 3.6-3.6" stroke-width="1.2" opacity=".6"/>`,
  sigilShanks: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <circle cx="24" cy="22.2" r="7.4" stroke-width="1.4"/>
    <path d="M13.8 16.6c2-3.4 5.4-5.4 10.2-5.4 4.8 0 8.2 2 10.2 5.4" stroke-width="1.6"/>
    <path d="M12.4 34.6c7.8 2.8 15.4 2.8 23.2 0" stroke-width="1.3"/>
    <path d="M28.6 18.6 34.6 10.4M31.6 20.4l6.8-2" stroke-width="1.4" opacity=".7"/>
    <path d="M19.4 24.4c3-1 5.8-.4 8.4 1.8" stroke-width="1.2" opacity=".5"/>`,
  sigilLaw: `
    <circle cx="24" cy="24" r="17.2" stroke-width="1.3" stroke-dasharray="1.6 3.4"/>
    <path d="M15.4 33.6V15.4h12.4"/>
    <circle class="sv-ic-fill" cx="27.8" cy="15.4" r="4.6"/>
    <circle cx="27.8" cy="15.4" r="1.6" fill="currentColor" stroke="none" opacity=".35"/>
    <path d="M15.4 24.6h7.4M33.4 28.4v7.2M29.6 32h7.6" stroke-width="1.3" opacity=".65"/>`,
  sigilNaruto: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <path d="M7.4 27.6c9.4 3.6 21.8 1.8 33.2-5.4" stroke-width="2.2"/>
    <path class="sv-ic-fill" d="M17.8 11.8c-2.4 6.4-1.6 12.4 2.4 17.8 2.2-5.4 3.4-11.1 3.6-17.2-2-.7-4-.9-6-.6Z"/>
    <path class="sv-ic-fill" opacity=".55" d="M30.6 14.2c-2.2 5.2-1.8 10.2 1.6 15 1.4-5 1.4-10 0-14.9-1.6-.5-2-.5-1.6-.1Z"/>
    <path d="M9.4 17.8c3-2.4 6.3-3.2 9.9-2.6M27.4 7.8c1.6 1.1 2.8 2.6 3.5 4.3" stroke-width="1.2" opacity=".75"/>`,
  sigilSasuke: `
    <circle cx="24" cy="24" r="16.6" stroke-width="1.3" stroke-dasharray="3.4 3.8"/>
    <circle class="sv-ic-fill" cx="24" cy="24" r="8.2"/>
    <circle cx="24" cy="24" r="2.6" fill="currentColor" stroke="none" opacity=".4"/>
    <path d="M24 5.6v4.2M24 38.2v4.2M9.4 24h-4.2M42.8 24h-4.2" stroke-width="1.4"/>
    <path d="M33.4 8.6 30 14.8M14.6 39.4 18 33.2" stroke-width="1.2" opacity=".6"/>`,
  sigilMadara: `
    <circle cx="24" cy="24" r="17.2" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="12" stroke-width="1" opacity=".4"/>
    <path d="M24 12.8 28.6 19l7.2.6-5.4 4.8 1.6 7.2-6.6-3.6-6.6 3.6 1.6-7.2-5.4-4.8 7.2-.6Z" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M13.4 38.6c2.8-3.4 6.4-5 10.6-4.8 4.2-.2 7.8 1.4 10.6 4.8-3.4-1-6.8-1-10.6 0-3.8-1-7.2-1-10.6 0Z"/>
    <path d="M4.4 24h5.2M38.4 24h5.2" stroke-width="1.2" opacity=".55"/>`,
  sigilKakashi: `
    <circle cx="24" cy="24" r="16.6" stroke-width="1.3"/>
    <path d="M11.8 17.4c4.4-4.8 12.6-5.4 18.2-1.2 2.4 1.8 4.2 4.2 5.4 7.2" stroke-width="1.5"/>
    <path d="M13.4 29.6c2.6 4.6 6.4 6.8 11.4 6.6 4.4-.2 7.6-2 9.6-5.4" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M22.6 19.4 26.4 22l-2 4.2-3.2-.8-1.2-3.4Z"/>
    <path d="M31.6 17.2 34.8 9.6M37.4 19.8l6-4.4" stroke-width="1.4" opacity=".7"/>`,
  sigilObito: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <path d="M24 6.8a17.2 17.2 0 0 1 0 34.4" stroke-width="1.3" stroke-dasharray="2 2.6" opacity=".6"/>
    <circle cx="24" cy="24" r="11.4" stroke-width="1.2"/>
    <path class="sv-ic-fill" d="M24 17.4a6.6 6.6 0 1 0 4.7 11.2A9.4 9.4 0 0 0 24 17.4Z"/>
    <path d="M24 2.6v3.8M24 41.6v3.8M36.6 11.4 33.4 13.8" stroke-width="1.2" opacity=".55"/>`,
  sigilJotaro: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M13.2 35.4c.8-8 4.4-12.6 10.8-13.8 6.4 1.2 10 5.8 10.8 13.8-7.2-2.2-14.4-2.2-21.6 0Z"/>
    <path d="M12.2 20.8c3.4-5.2 8-7.4 11.8-6.6 3.8-.8 8.4 1.4 11.8 6.6" stroke-width="1.6"/>
    <path d="M24 14.6v3.4M33.6 8.6 30 13.4M14.4 8.6 18 13.4" stroke-width="1.3"/>
    <path d="M24 2.6v3M2.6 24h3M42.4 24h3" stroke-width="1.2" opacity=".6"/>`,
  sigilDio: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M24 8.2 30.6 19l12.4 2-9 8.8 2.2 12.4-12.2-6.4-12.2 6.4L13.9 30l-9-8.8 12.4-2Z" opacity=".85"/>
    <circle cx="24" cy="24" r="5.4" fill="none" stroke-width="1.4"/>
    <path d="M24 20.4v7.2M20.4 24h7.2" stroke-width="1.2"/>
    <path d="M6.4 6.4 10 10M41.6 6.4 38 10M6.4 41.6 10 38M41.6 41.6 38 38" stroke-width="1.2" opacity=".55"/>`,
  sigilGiorno: `
    <circle cx="24" cy="24" r="16.6" stroke-width="1.3"/>
    <path d="M14.4 33.6c.6-6.8 3.6-11.2 9.6-13.2 6 2 9 6.4 9.6 13.2-6.4-2-12.8-2-19.2 0Z" stroke-width="1.3"/>
    <path d="M18.6 15.6c1.4-3.2 3.2-5 5.4-5.4 2.2.4 4 2.2 5.4 5.4-3.6-1.2-7.2-1.2-10.8 0Z" stroke-width="1.2" opacity=".6"/>
    <path class="sv-ic-fill" d="M24 8.4 27 14l6.4 1-4.6 4.6 1.2 6.4L24 23l-6 3-1.2-6.4L13.8 15l6.4-1Z" opacity=".75"/>
    <path d="M24 2.6v3.4M9.6 6.6 12.6 9M38.4 6.6 35.4 9" stroke-width="1.2" opacity=".55"/>`,
  sigilJosuke: `
    <circle cx="24" cy="24" r="16.8" stroke-width="1.3"/>
    <path d="M22.4 6.2c2.2 3 2.8 6 2 9.2-.8 3.2 0 6 2.2 8.4" stroke-width="1.8"/>
    <path d="M15.4 17.4c2 1.4 4.2 1.6 6.6.6M30.4 22.4c-2 1.4-4.2 1.6-6.6.6" stroke-width="1.2" opacity=".65"/>
    <path class="sv-ic-fill" d="M13.4 35.8c1.4-6.4 4.4-9.8 9-10.2 4.6.4 7.6 3.8 9 10.2-3-1.2-6-1.2-9 0-3-1.2-6-1.2-9 0Z"/>
    <path d="M9.4 41.4c9.6 2.6 19.6 2.6 29.2 0" stroke-width="1.2" opacity=".45"/>`,
  sigilDiavolo: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="11.4" stroke-width="1" stroke-dasharray="1.6 3" opacity=".55"/>
    <path class="sv-ic-fill" d="M24 11.4c-4.2.6-6.4 3-6.6 7.2-.2 4.4 2 7.4 6.6 9 4.6-1.6 6.8-4.6 6.6-9-.2-4.2-2.4-6.6-6.6-7.2Z" opacity=".85"/>
    <path d="M13.6 15.4c1.6 3.2 3.8 5.2 6.6 6.2M34.4 15.4c-1.6 3.2-3.8 5.2-6.6 6.2M24 27.6v9.8" stroke-width="1.2" opacity=".6"/>
    <path d="M6.6 34.4 10.2 30.8M41.4 34.4 37.8 30.8" stroke-width="1.3" opacity=".5"/>`,
  sigilIchigo: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <path d="M13.2 33.4c.6-7.4 3.6-12.2 10.8-14.4 7.2 2.2 10.2 7 10.8 14.4-7.2-2.2-14.4-2.2-21.6 0Z" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M24 8.2 27.8 16l8.4 1.2-6.2 6 1.4 8.4-7.4-4.2-7.4 4.2 1.4-8.4-6.2-6L20.2 16Z" opacity=".7"/>
    <path d="M24 2.8v3.6M5.6 24h-3M45.4 24h-3M9.4 9.4 12 12M38.6 9.4 36 12" stroke-width="1.2" opacity=".6"/>`,
  sigilAizen: `
    <circle cx="24" cy="24" r="17.2" stroke-width="1.3"/>
    <circle cx="24" cy="24" r="12.2" stroke-width="1" opacity=".4"/>
    <path d="M24 11.8 28.9 17.6l7.5-.6-3.4 6.7 4.6 6-7.4 1-3.3 6.7-4-5.9-6.8 3 1.2-7.4-6.4-4.2 6.4-4.2-1.2-7.4 6.8 3Z" stroke-width="1.3"/>
    <circle class="sv-ic-fill" cx="24" cy="24" r="4.6"/>
    <path d="M24 2.8v3.2M24 41.8v3.2M4.4 24h3.2M40.4 24h3.2" stroke-width="1.2" opacity=".5"/>`,
  sigilKenpachi: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3" stroke-dasharray="5 3.2"/>
    <path d="M9.4 38.6 38.6 9.4" stroke-width="2.2"/>
    <path d="M33.6 6.2 41.8 6l-.2 8.2-8-8Z"/>
    <path d="M13.4 21.4c3-1.6 5.8-1.4 8.4.6M20.4 14.6c2.2-.2 4 .6 5.4 2.4" stroke-width="1.2" opacity=".65"/>
    <path class="sv-ic-solid" d="m14.6 27.4 1.6 1.4-1.6 1.4-1.6-1.4z" opacity=".7"/>`,
  sigilByakuya: `
    <circle cx="24" cy="24" r="16.6" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M24 9.4c2.2 4.4 3 8.8 2.4 13.2 2.6-1.8 5.4-2 8.4-.6-2.2 3.4-5 5.4-8.4 6 1.6 2.8 2 5.8 1.2 9-3-2.6-4.2-5.6-3.6-9-3.4.6-6.4-.6-9-3.6 2.8-1.6 5.8-2 9-.2-.8-4.6 0-9 4-14.8Z" opacity=".85"/>
    <path d="M6.4 16.4c2.4.6 4.2 2 5.4 4.2M41.6 16.4c-2.4.6-4.2 2-5.4 4.2M12.4 36.4c2.2-1.4 4.4-2 6.6-1.8M35.6 36.4c-2.2-1.4-4.4-2-6.6-1.8" stroke-width="1.2" opacity=".55"/>`,
  sigilYamamoto: `
    <circle cx="24" cy="24" r="17" stroke-width="1.3"/>
    <path class="sv-ic-fill" d="M24 8.6c1.4 4 4.2 6.6 6.6 9.6 2.4 3 3.6 6 2.6 9.4-1 3.2-4 5.4-9.2 5.4s-8.2-2.2-9.2-5.4c-1-3.4.2-6.4 2.6-9.4 2.4-3 5.2-5.6 6.6-9.6Z"/>
    <path class="sv-ic-fill" opacity=".55" d="M24 18c2.4 2.6 3.4 5.2 2.4 7.8-.6 1.8-1.8 2.8-2.4 2.8s-1.8-1-2.4-2.8c-1-2.6 0-5.2 2.4-7.8Z"/>
    <path d="M9.4 41.4h29.2M12.6 24h-4.2M39.6 24h-4.2M14.4 11.4 11 8M32.6 11.4 36 8" stroke-width="1.3" opacity=".6"/>`,
  /* Universe marks: coarser, thicker lines so they read at 20px beside a label. */
  sigilDragonball: `
    <circle class="sv-ic-fill" cx="24" cy="24" r="12.4"/>
    <path d="M24 16.4 26.1 21.6 31.6 22 27.4 25.6 28.7 31 24 28l-4.7 3 1.3-5.4-4.2-3.6 5.5-.4Z" fill="currentColor" stroke="none" opacity=".22"/>
    <path d="M24 2.6v5.2M24 40.2v5.2M2.6 24h5.2M40.2 24h5.2" stroke-width="1.6"/>
    <path d="M9.6 9.6 13.4 13.4M38.4 9.6 34.6 13.4M9.6 38.4l3.8-3.8M38.4 38.4l-3.8-3.8" stroke-width="1.4" opacity=".6"/>`,
  sigilOnepiece: `
    <ellipse cx="24" cy="26.4" rx="15.4" ry="6.2" stroke-width="2"/>
    <path d="M11.6 23.6c0-5.6 5.6-10.6 12.4-10.6s12.4 5 12.4 10.6" stroke-width="1.6"/>
    <path d="M14.6 37.2c6 2.4 12.8 2.4 18.8 0" stroke-width="1.6" opacity=".6"/>
    <path d="M24 7.4v2.4" stroke-width="1.4" opacity=".6"/>`,
  sigilNarutoUniverse: `
    <path d="M10.4 34.6c-.8-8.2 2.6-15 10.2-20.4 1.4 6.2-.2 11.2-4.8 15 3.4 1 6 3 7.8 6Z" stroke-width="1.8"/>
    <path d="M28.8 30.4c2.6-6.6 7.6-10.8 15-12.6-.8 7.4-5 12.6-12.6 15.6" stroke-width="1.6" opacity=".7"/>
    <path d="M9.6 40.2c9.6 2.8 19.2 2.8 28.8 0" stroke-width="1.6"/>`,
  sigilJojo: `
    <path class="sv-ic-fill" d="M24 7.4 27.6 17l10.2 1-8 6.8 2.6 10L24 29.4l-8.4 5.4 2.6-10-8-6.8 10.2-1Z"/>
    <circle cx="24" cy="24" r="17.6" stroke-width="1.4" stroke-dasharray="2.4 3.2" opacity=".7"/>
    <path d="M24 2.6v4M24 41.4v4M2.6 24h4M41.4 24h4" stroke-width="1.4"/>`,
  sigilBleach: `
    <path d="M24 6.4 33.4 24 24 41.6 14.6 24Z" stroke-width="1.8"/>
    <path d="M24 6.4V41.6M14.6 24h18.8" stroke-width="1.4" opacity=".75"/>
    <path d="M6.4 12.6c2.8 1.4 4.6 3.4 5.4 6M41.6 12.6c-2.8 1.4-4.6 3.4-5.4 6M8.4 33.4c2.4-1.2 4.4-1.2 6 0M39.6 33.4c-2.4-1.2-4.4-1.2-6 0" stroke-width="1.4" opacity=".6"/>`,
};

/**
 * Move ids -> icons used by the select dossier and HUD cooldown strip.
 *
 * The first eight entries belong to the two handcrafted legacy fighters.
 * Roster moves are generated as `${fighterId}_special1..4`, so the roster map
 * is keyed by fighter rather than by move id.
 */
export const SPECIAL_ICONS: Record<string, IconName> = {
  solar_lance: 'solarLance',
  dragon_rush: 'dragonRush',
  heavensfall: 'heavensfall',
  afterimage_feint: 'afterimage',
  void_pulse: 'voidPulse',
  collapsed_space: 'collapsedSpace',
  rift_step: 'riftStep',
  repulsion_field: 'repulsionField',
};

/**
 * One signature ability mark per roster fighter, applied to all four of that
 * fighter's specials so a dossier still reads as a coherent set of commands.
 */
export const ROSTER_MOVE_ICONS: Record<string, IconName> = {
  goku: 'kiBlast',
  vegeta: 'kiBlast',
  broly: 'kiBlast',
  gohan: 'kiBlast',
  frieza: 'kiBlast',
  luffy: 'gumPunch',
  zoro: 'skySlasher',
  sanji: 'steelToe',
  shanks: 'crimsonEdge',
  law: 'roomSlice',
  naruto: 'shuriken',
  sasuke: 'lightningBlade',
  madara: 'flameWisp',
  kakashi: 'lightningBlade',
  obito: 'kamuiGate',
  jotaro: 'oraBarrage',
  dio: 'stopClock',
  giorno: 'goldenWind',
  josuke: 'fixHeal',
  diavolo: 'skipTime',
  ichigo: 'crescentSlash',
  aizen: 'mirrorBloom',
  kenpachi: 'crescentSlash',
  byakuya: 'petalBlade',
  yamamoto: 'zanka',
};

/**
 * Fighter ids -> sigil. This table is the single source of truth: `data.ts`
 * derives universe membership from it, so the 25-fighter UI registry and the
 * icon vocabulary cannot drift apart without a compile error.
 */
export const FIGHTER_SIGILS: Record<string, IconName> = {
  ryujin: 'sigilRyujin',
  shiro: 'sigilShiro',
  goku: 'sigilGoku',
  vegeta: 'sigilVegeta',
  broly: 'sigilBroly',
  gohan: 'sigilGohan',
  frieza: 'sigilFrieza',
  luffy: 'sigilLuffy',
  zoro: 'sigilZoro',
  sanji: 'sigilSanji',
  shanks: 'sigilShanks',
  law: 'sigilLaw',
  naruto: 'sigilNaruto',
  sasuke: 'sigilSasuke',
  madara: 'sigilMadara',
  kakashi: 'sigilKakashi',
  obito: 'sigilObito',
  jotaro: 'sigilJotaro',
  dio: 'sigilDio',
  giorno: 'sigilGiorno',
  josuke: 'sigilJosuke',
  diavolo: 'sigilDiavolo',
  ichigo: 'sigilIchigo',
  aizen: 'sigilAizen',
  kenpachi: 'sigilKenpachi',
  byakuya: 'sigilByakuya',
  yamamoto: 'sigilYamamoto',
};

export const UNIVERSE_SIGILS: Record<UniverseId, IconName> = {
  dragonball: 'sigilDragonball',
  onepiece: 'sigilOnepiece',
  naruto: 'sigilNarutoUniverse',
  jojo: 'sigilJojo',
  bleach: 'sigilBleach',
};

/**
 * Roster move ids are generated as `${fighterId}_s0..3` (specials) and
 * `${fighterId}_ult` (ultimate). See `src/fighters/roster/Factory.ts`.
 */
const ROSTER_MOVE_ICON_PREFIX = /^([a-z]+)_(?:s[0-3]|special[1-4]|ult)$/;

export function specialIcon(moveId: string): IconName {
  const direct = SPECIAL_ICONS[moveId];
  if (direct) return direct;
  const match = ROSTER_MOVE_ICON_PREFIX.exec(moveId);
  if (match) {
    const roster = ROSTER_MOVE_ICONS[match[1]];
    if (roster) return roster;
  }
  return 'ultimate';
}

/** Never returns undefined: unknown ids fall back to the Ryujin mark. */
export function fighterSigil(id: string): IconName {
  return FIGHTER_SIGILS[id] ?? 'sigilRyujin';
}

export function universeSigil(universe: UniverseId): IconName {
  return UNIVERSE_SIGILS[universe] ?? 'sigilRyujin';
}

export function iconSprite(): string {
  const symbols = ICON_NAMES.map(
    (name) => `<symbol id="sv-ic-${name}" viewBox="${iconViewBox(name)}">${ICONS[name]}</symbol>`,
  ).join('');
  return `<svg class="sv-sprite" aria-hidden="true" focusable="false" width="0" height="0">${symbols}</svg>`;
}

export interface IconOptions {
  /** px number or any CSS length. Defaults to 1em. */
  size?: number | string;
  className?: string;
  /** Provide for standalone informational icons. Omit for decorative icons. */
  label?: string;
  /** Override the default 1.8 stroke for rare micro contexts. */
  stroke?: number;
}

function escapeAttr(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
}

/** Returns an inline <svg> referencing the injected sprite. */
export function icon(name: IconName, options: IconOptions = {}): string {
  const { size = '1em', className = '', label, stroke = 1.8 } = options;
  const dimension = typeof size === 'number' ? `${size}` : size;
  const a11y = label
    ? `role="img" aria-label="${escapeAttr(label)}"`
    : 'aria-hidden="true" focusable="false"';
  return (
    `<svg class="sv-icon ${className}" width="${dimension}" height="${dimension}" ` +
    `viewBox="${iconViewBox(name)}" fill="none" stroke="currentColor" stroke-width="${stroke}" ` +
    `stroke-linecap="round" stroke-linejoin="round" ${a11y}>` +
    `<use href="#sv-ic-${name}"></use></svg>`
  );
}
