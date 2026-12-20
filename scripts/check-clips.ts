import { GOKU } from '../src/fighters/roster/universes/dragonball.goku';
import { buildRosterFighter } from '../src/fighters/roster/Factory';
const d=buildRosterFighter(GOKU);
console.log([...d.clips.keys()].join('\n'));
console.log('forms',d.forms?.length,'specials',d.specials,'ult',d.ultimate,'universe',d.universe);
