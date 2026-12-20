/**
 * Handcrafted SVG icon system for Stickverse: Limit Break.
 *
 * Every glyph is drawn on a 24-unit grid with a 1.8 stroke (1.3 for secondary
 * detail) so the whole interface reads as a single ink vocabulary. Symbols are
 * injected once and referenced with <use>, which keeps repeated HUD/menu icons
 * cheap while avoiding an external icon dependency.
 */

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
] as const;

export type IconName = (typeof ICON_NAMES)[number];

/** A few marks (the character sigils) are drawn on a wider 48-unit grid. */
const VIEWBOXES: Partial<Record<IconName, string>> = {
  sigilRyujin: '0 0 48 48',
  sigilShiro: '0 0 48 48',
};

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
};

/** Move ids -> icons used by the select dossier and HUD cooldown strip. */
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

export function specialIcon(moveId: string): IconName {
  return SPECIAL_ICONS[moveId] ?? 'ultimate';
}

export function fighterSigil(id: string): IconName {
  return id === 'shiro' ? 'sigilShiro' : 'sigilRyujin';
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
