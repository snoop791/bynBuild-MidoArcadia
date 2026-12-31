// Validiert data/*.json (Pflichtfelder, Kategorien, Duplikate, URLs). Exit 1 bei Fehlern.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const load = (f) => JSON.parse(readFileSync(join(root, 'data', f), 'utf8'));
const games = load('games.json'); const cats = load('categories.json');
const catSlugs = new Set(cats.map((c) => c.slug));
const errors = []; const slugs = new Set(); const urls = new Set();
for (const g of games) {
  for (const f of ['slug', 'title', 'category', 'playUrl', 'license', 'status']) if (!g[f]) errors.push(`${g.slug || g.id}: Feld "${f}" fehlt`);
  if (g.category && !catSlugs.has(g.category)) errors.push(`${g.slug}: Kategorie "${g.category}" unbekannt`);
  if (slugs.has(g.slug)) errors.push(`Duplikat-Slug: ${g.slug}`);
  if (urls.has(g.playUrl)) errors.push(`Duplikat-playUrl: ${g.playUrl}`);
  slugs.add(g.slug); urls.add(g.playUrl);
  if (g.playUrl && !/^(https?:\/\/|\/)/.test(g.playUrl)) errors.push(`${g.slug}: playUrl muss http(s):// oder / sein`);
}
// --- Arcade-Registry (systems/emulators/cores/compatibility) ---
try {
  const systems = load('systems.json').items ?? [];
  const emulators = load('emulators.json').items ?? [];
  const cores = load('cores.json').items ?? [];
  const compat = load('compatibility.json').items ?? [];
  const sysIds = new Set(systems.map((s) => s.id));
  const emuIds = new Set(emulators.map((e) => e.id));
  for (const e of emulators) {
    for (const f of ['id', 'name', 'license', 'source', 'installStatus']) if (!e[f]) errors.push(`emulators/${e.id}: Feld "${f}" fehlt`);
    for (const s of e.systems ?? []) if (!sysIds.has(s)) errors.push(`emulators/${e.id}: System "${s}" unbekannt`);
    if (e.installStatus === 'bundled' && e.commercialUse === false) errors.push(`emulators/${e.id}: nicht-kommerzielle Lizenz darf nicht als gebündelt gelten`);
  }
  if (new Set(emulators.map((e) => e.id)).size !== emulators.length) errors.push('emulators: doppelte IDs');
  for (const c of cores) {
    if (!emuIds.has(c.emulatorId)) errors.push(`cores/${c.id}: emulatorId "${c.emulatorId}" unbekannt`);
    if (c.status === 'bundled' && c.libraryFile && !c.sha256) errors.push(`cores/${c.id}: 'bundled' mit libraryFile braucht sha256 (Hashprüfung bei Bündelung)`);
  }
  for (const c of compat) {
    if (!sysIds.has(c.system)) errors.push(`compatibility: System "${c.system}" unbekannt`);
    if (!emuIds.has(c.emulatorId)) errors.push(`compatibility: Emulator "${c.emulatorId}" unbekannt`);
  }
  for (const g of games) {
    if (g.system && !sysIds.has(g.system)) errors.push(`${g.slug}: system "${g.system}" unbekannt`);
    if (g.emulatorId && !emuIds.has(g.emulatorId)) errors.push(`${g.slug}: emulatorId "${g.emulatorId}" unbekannt`);
  }
  console.log(`Arcade: ${systems.length} Systeme, ${emulators.length} Emulatoren, ${cores.length} Cores, ${compat.length} Kompatibilitätseinträge`);
} catch (e) {
  errors.push(`Arcade-JSON ungültig: ${e.message}`);
}

const published = games.filter((g) => g.status === 'published').length;
console.log(`Spiele gesamt: ${games.length} (veröffentlicht: ${published}, Entwurf: ${games.length - published})`);
if (errors.length) { console.error('\nFEHLER:\n' + errors.map((e) => ' - ' + e).join('\n')); process.exit(1); }
console.log('data/*.json gültig ✓');
