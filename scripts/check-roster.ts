import { DRAGONBALL_ROSTER } from '../src/fighters/roster/universes/dragonball';
import { ONEPIECE_ROSTER } from '../src/fighters/roster/universes/onepiece';
import { NARUTO_ROSTER } from '../src/fighters/roster/universes/naruto';
import { JOJO_ROSTER } from '../src/fighters/roster/universes/jojo';
import { BLEACH_ROSTER } from '../src/fighters/roster/universes/bleach';
const all = [...DRAGONBALL_ROSTER, ...ONEPIECE_ROSTER, ...NARUTO_ROSTER, ...JOJO_ROSTER, ...BLEACH_ROSTER];
console.log('count', all.length, 'unique', new Set(all.map(f=>f.id)).size);
console.log(all.map(f=>`${f.id}:${f.forms.length}f:${f.specials.map(s=>s.kind).join('/')}`).join('\n'));
console.log('forms total', all.reduce((s,f)=>s+f.forms.length,0));
for (const f of all) {
  if (f.normals.length !== 8) console.log('BAD normals', f.id);
  if (f.specials.length !== 4) console.log('BAD specials', f.id);
  if (!f.forms.length) console.log('NO FORMS', f.id);
}
