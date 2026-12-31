import { useEffect, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { Cpu, Download, FolderOpen, Gamepad2, HardDrive, Play, RefreshCw, ShieldAlert, Square } from 'lucide-react';
import { useCatalog } from '../catalog';
import { useI18n } from '../i18n';
import { useSeo } from '../components/layout';

declare global {
  interface Window {
    EJS_player?: string; EJS_core?: string; EJS_gameUrl?: string; EJS_pathtodata?: string; EJS_gameName?: string; EJS_biosUrl?: string;
  }
}

const EXT_CORE: Record<string, string> = {
  nes: 'nes', smc: 'snes', sfc: 'snes', gb: 'gb', gbc: 'gb', gba: 'gba',
  md: 'genesis', gen: 'genesis', n64: 'n64', z64: 'n64', iso: 'psx', bin: 'psx', cue: 'psx', pbp: 'psx', chd: 'psx',
};
const CORES = ['nes', 'snes', 'gb', 'gba', 'genesis', 'n64', 'psx'];


// Minimale IndexedDB-Hilfe für BIOS-Dateien (bleiben lokal im Browser, nie Server)
function idbOpen(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open('midoarcadia', 1);
    req.onupgradeneeded = () => { req.result.createObjectStore('kv'); };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}
async function idbSet(key: string, value: ArrayBuffer): Promise<void> {
  const db = await idbOpen();
  return new Promise((resolve, reject) => {
    const tx = db.transaction('kv', 'readwrite');
    tx.objectStore('kv').put(value, key);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}
async function idbGet(key: string): Promise<ArrayBuffer | null> {
  const db = await idbOpen();
  return new Promise((resolve, reject) => {
    const req = db.transaction('kv').objectStore('kv').get(key);
    req.onsuccess = () => resolve((req.result as ArrayBuffer) ?? null);
    req.onerror = () => reject(req.error);
  });
}
async function idbDel(key: string): Promise<void> {
  const db = await idbOpen();
  return new Promise((resolve, reject) => {
    const tx = db.transaction('kv', 'readwrite');
    tx.objectStore('kv').delete(key);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

function statusChip(status: string, t: (k: string) => string) {
  const map: Record<string, string> = {
    bundled: 'bg-emerald-500/20 text-emerald-300 border-emerald-500/40',
    'tested-web': 'bg-emerald-500/20 text-emerald-300 border-emerald-500/40',
    'web-playable-user-rom': 'bg-cyan-500/20 text-cyan-300 border-cyan-500/40',
    'runtime-cdn': 'bg-cyan-500/20 text-cyan-300 border-cyan-500/40',
    registry: 'bg-surface2 text-muted border-line',
    'registry-only': 'bg-surface2 text-muted border-line',
    'blocked-native-frontend': 'bg-amber-500/15 text-amber-300 border-amber-500/40',
    'user-rom': 'bg-cyan-500/20 text-cyan-300 border-cyan-500/40',
    'pending-device-test': 'bg-amber-500/15 text-amber-300 border-amber-500/40',
  };
  const label = status.startsWith('bundled') || status === 'tested-web' ? t('arcade.playable')
    : status.includes('user-rom') || status === 'runtime-cdn' || status === 'web-playable-user-rom' ? t('arcade.userrom')
    : t('arcade.registry');
  return <span className={`inline-block rounded-full border px-2.5 py-1 text-[11px] font-bold ${map[status] ?? 'bg-surface2 border-line text-muted'}`} dir="ltr">{status} · {label}</span>;
}

export function SystemsPage() {
  const { systems, emulators } = useCatalog();
  const { t, loc } = useI18n();
  useSeo(`${t('sys.title')} — MidoArcadia`);
  const emuName = (id: string) => emulators.find((e) => e.id === id)?.name ?? id;
  const groups: Array<[string, string[]]> = [
    ['arcade', ['arcade']], [t('nav.systems'), ['home-console']], ['Handheld', ['handheld']],
    [t('nav.games'), ['home-computer', 'browser']],
  ];
  return (
    <div>
      <h1 className="text-3xl font-black">🕹️ {t('sys.title')}</h1>
      <p className="mt-1 max-w-2xl text-muted">{t('emu.subtitle')}</p>
      {groups.map(([title, cats]) => {
        const items = systems.filter((s) => cats.includes(s.category));
        if (!items.length) return null;
        return (
          <section key={title} className="mt-8">
            <h2 className="mb-3 text-xl font-extrabold">{title}</h2>
            <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
              {items.map((s) => (
                <article key={s.id} className="rounded-[18px] border border-line bg-surface p-5 card-hover">
                  <div className="flex items-start justify-between gap-2">
                    <h3 className="font-extrabold leading-tight">{loc(s.name)}</h3>
                    {statusChip(s.status, t)}
                  </div>
                  <p className="mt-2 text-sm text-muted leading-relaxed">{loc(s.description)}</p>
                  <div className="mt-3 flex flex-wrap gap-1.5 text-[11px]">
                    {s.emulatorIds.map((id) => <span key={id} className="rounded-full bg-surface2 px-2 py-1 font-semibold" dir="ltr">{emuName(id)}</span>)}
                  </div>
                  <div className="mt-2 text-xs text-muted" dir="ltr">{s.romFormats.join(' · ') || 'HTML5'}{s.biosRequired ? ' · BIOS (user)' : ''}</div>
                  {s.id !== 'browser' && <Link to="/my-games" className="mt-3 inline-flex items-center gap-1.5 text-sm font-bold text-accent2 hover:underline"><Play size={14} /> {t('my.title')} →</Link>}
                </article>
              ))}
            </div>
          </section>
        );
      })}
    </div>
  );
}

export function EmulatorsPage() {
  const { emulators, cores, compatibility, systems } = useCatalog();
  const { t, loc } = useI18n();
  useSeo(`${t('emu.title')} — MidoArcadia`);
  const sysName = (id: string) => { const s = systems.find((x) => x.id === id); return s ? loc(s.name) : id; };
  return (
    <div>
      <h1 className="text-3xl font-black"><Cpu className="inline text-accent2" /> {t('emu.title')}</h1>
      <p className="mt-1 max-w-2xl text-sm text-muted">{t('dl.native')}</p>
      <div className="mt-6 grid gap-3 lg:grid-cols-2">
        {emulators.map((e) => (
          <article key={e.id} className="rounded-[18px] border border-line bg-surface p-5">
            <div className="flex flex-wrap items-start justify-between gap-2">
              <div>
                <h3 className="font-extrabold">{e.name}</h3>
                <p className="text-xs text-muted" dir="ltr">{e.kind} · {e.version}</p>
              </div>
              {statusChip(e.installStatus, t)}
            </div>
            <dl className="mt-3 space-y-1.5 text-sm">
              <div className="flex justify-between gap-3"><dt className="text-muted">{t('emu.license')}</dt><dd className="text-end font-semibold">{e.license}</dd></div>
              <div className="flex justify-between gap-3"><dt className="text-muted">{t('emu.commercial')}</dt><dd className={`font-bold ${e.commercialUse ? 'text-emerald-300' : 'text-amber-300'}`}>{e.commercialUse ? '✓' : '⚠ '}{e.commercialUse ? '' : t('arcade.registry')}</dd></div>
              <div className="flex justify-between gap-3"><dt className="text-muted">{t('emu.systeme')}</dt><dd className="text-end text-xs">{e.systems.map(sysName).join(', ')}</dd></div>
              <div className="flex justify-between gap-3"><dt className="text-muted">Arch</dt><dd className="text-end text-xs" dir="ltr">{e.architectures.join(', ')}</dd></div>
            </dl>
            <p className="mt-2 text-xs leading-relaxed text-muted">{e.notes}</p>
            {e.sourceUrl && <a href={e.sourceUrl} target="_blank" rel="noreferrer" className="mt-2 inline-block text-xs font-bold text-accent2 hover:underline" dir="ltr">{e.source}</a>}
            {!e.commercialUse && (
              <p className="mt-3 flex gap-2 rounded-lg border border-amber-500/40 bg-amber-500/10 p-2.5 text-xs text-amber-200"><ShieldAlert size={15} className="shrink-0 mt-0.5" />{e.license}</p>
            )}
          </article>
        ))}
      </div>

      <section className="mt-10">
        <h2 className="mb-3 text-xl font-extrabold">{t('emu.status')} · Cores</h2>
        <div className="overflow-x-auto rounded-2xl border border-line">
          <table className="w-full min-w-[640px] text-start text-sm">
            <thead className="bg-surface2 text-muted"><tr>{['Core', 'Emulator', 'Status', 'Arch'].map((h) => <th key={h} className="p-3 text-start font-bold">{h}</th>)}</tr></thead>
            <tbody>
              {cores.map((c) => (
                <tr key={c.id} className="border-t border-line bg-surface">
                  <td className="p-3 font-mono text-xs" dir="ltr">{c.libraryFile ?? c.id}</td>
                  <td className="p-3" dir="ltr">{c.emulatorId}</td>
                  <td className="p-3">{statusChip(c.status, t)}</td>
                  <td className="p-3 text-xs" dir="ltr">{c.architectures.join(', ')}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>

      <section className="mt-10">
        <h2 className="mb-3 text-xl font-extrabold">{t('emu.status')} · {t('sys.title')}</h2>
        <div className="overflow-x-auto rounded-2xl border border-line">
          <table className="w-full min-w-[720px] text-start text-sm">
            <thead className="bg-surface2 text-muted"><tr><th className="p-3 text-start">{t('games.all')}</th><th className="p-3 text-start">Emulator</th><th className="p-3 text-start">Arch</th><th className="p-3 text-start">{t('emu.status')}</th></tr></thead>
            <tbody>
              {compatibility.map((c, i) => (
                <tr key={i} className="border-t border-line bg-surface">
                  <td className="p-3 font-semibold">{sysName(c.system)}</td>
                  <td className="p-3 text-xs" dir="ltr">{c.emulatorId}</td>
                  <td className="p-3 text-xs" dir="ltr">{c.architecture}</td>
                  <td className="p-3">{statusChip(c.status, t)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>
    </div>
  );
}

interface MyRomMeta { name: string; size: number; core: string; at: string }

export function MyGamesPage() {
  const { t } = useI18n();
  useSeo(`${t('my.title')} — MidoArcadia`);
  const [file, setFile] = useState<File | null>(null);
  const [core, setCore] = useState('snes');
  const [state, setState] = useState<'idle' | 'loading' | 'playing' | 'error'>('idle');
  const [recent, setRecent] = useState<MyRomMeta[]>(() => { try { return JSON.parse(localStorage.getItem('mgv.myRoms') || '[]'); } catch { return []; } });
  const urlRef = useRef<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const { bios } = useCatalog();
  const [biosMeta, setBiosMeta] = useState<Array<{ key: string; system: string; name: string }>>(() => {
    try { return JSON.parse(localStorage.getItem('mgv.biosMeta') || '[]'); } catch { return []; }
  });
  const [pendingBiosSys, setPendingBiosSys] = useState('');
  const biosInputRef = useRef<HTMLInputElement>(null);
  const [cloudUrl, setCloudUrl] = useState('');
  const [cloudBusy, setCloudBusy] = useState(false);
  const [cloudError, setCloudError] = useState('');

  useEffect(() => () => { if (urlRef.current) URL.revokeObjectURL(urlRef.current); }, []);

  const pick = (f: File) => {
    setFile(f); setState('idle');
    const ext = f.name.split('.').pop()?.toLowerCase() ?? '';
    if (EXT_CORE[ext]) setCore(EXT_CORE[ext]);
  };

  const play = async () => {
    if (!file) return;
    setState('loading');
    try {
      if (urlRef.current) URL.revokeObjectURL(urlRef.current);
      const url = URL.createObjectURL(file);
      urlRef.current = url;
      window.EJS_player = '#game';
      window.EJS_core = core;
      window.EJS_gameUrl = url;
      window.EJS_pathtodata = 'https://cdn.emulatorjs.org/stable/data/';
      window.EJS_gameName = file.name;
      try {
        const meta = biosMeta.find((m) => m.system === 'psx');
        if (meta && core === 'psx') {
          const buf = await idbGet(meta.key);
          if (buf) window.EJS_biosUrl = URL.createObjectURL(new Blob([buf], { type: 'application/octet-stream' }));
        }
      } catch { /* BIOS optional */ }
      await new Promise<void>((resolve, reject) => {
        const s = document.createElement('script');
        s.src = 'https://cdn.emulatorjs.org/stable/data/loader.js';
        s.onload = () => resolve();
        s.onerror = () => reject(new Error('loader'));
        document.body.appendChild(s);
        setTimeout(() => reject(new Error('timeout')), 20000);
      });
      const meta: MyRomMeta = { name: file.name, size: file.size, core, at: new Date().toISOString() };
      setRecent((prev) => {
        const next = [meta, ...prev.filter((r) => r.name !== meta.name)].slice(0, 20);
        try { localStorage.setItem('mgv.myRoms', JSON.stringify(next)); } catch { /* ignore */ }
        return next;
      });
      setState('playing');
    } catch {
      setState('error');
    }
  };


  const importBios = async (f: File) => {
    const key = `bios:${pendingBiosSys}:${f.name}`;
    try {
      await idbSet(key, await f.arrayBuffer());
      setBiosMeta((prev) => {
        const next = [...prev.filter((m) => m.key !== key), { key, system: pendingBiosSys, name: f.name }];
        try { localStorage.setItem('mgv.biosMeta', JSON.stringify(next)); } catch { /* ignore */ }
        return next;
      });
    } catch { setCloudError(t('my.error')); }
  };

  const removeBios = async (key: string) => {
    await idbDel(key).catch(() => undefined);
    setBiosMeta((prev) => {
      const next = prev.filter((m) => m.key !== key);
      try { localStorage.setItem('mgv.biosMeta', JSON.stringify(next)); } catch { /* ignore */ }
      return next;
    });
  };

  const cloudLoad = async () => {
    setCloudError(''); setCloudBusy(true);
    try {
      const res = await fetch(cloudUrl.trim());
      if (!res.ok) throw new Error(String(res.status));
      const blob = await res.blob();
      const name = decodeURIComponent(new URL(cloudUrl.trim()).pathname.split('/').pop() || 'cloud-rom.zip');
      pick(new File([blob], name, { type: blob.type || 'application/octet-stream' }));
    } catch {
      setCloudError(t('my.error'));
    } finally { setCloudBusy(false); }
  };

  const stop = () => {
    const el = document.getElementById('game');
    if (el) el.innerHTML = '';
    if (urlRef.current) { URL.revokeObjectURL(urlRef.current); urlRef.current = null; }
    setState('idle');
  };

  return (
    <div>
      <h1 className="text-3xl font-black"><FolderOpen className="inline text-accent2" /> {t('my.title')}</h1>
      <p className="mt-1 max-w-2xl text-muted">{t('my.subtitle')}</p>
      <p className="mt-2 flex max-w-2xl gap-2 rounded-xl border border-amber-500/40 bg-amber-500/10 p-3 text-sm text-amber-200"><ShieldAlert size={17} className="mt-0.5 shrink-0" />{t('my.bios')}</p>

      <section className="mt-6 rounded-[20px] border border-line bg-surface p-5">
        <div className="flex flex-wrap items-center gap-3">
          <button onClick={() => inputRef.current?.click()} className="inline-flex items-center gap-2 rounded-xl bg-accent px-5 py-3 font-bold text-white hover:opacity-90"><FolderOpen size={18} />{t('my.choose')}</button>
          <input ref={inputRef} type="file" className="hidden" accept=".nes,.smc,.sfc,.gb,.gbc,.gba,.md,.gen,.n64,.z64,.iso,.bin,.cue,.pbp,.zip,.7z" onChange={(e) => { const f = e.target.files?.[0]; if (f) pick(f); e.target.value = ''; }} />
          <label className="flex items-center gap-2 text-sm font-semibold">{t('my.core')}
            <select value={core} onChange={(e) => setCore(e.target.value)} className="rounded-lg border border-line bg-surface2 px-3 py-2" dir="ltr">
              {CORES.map((c) => <option key={c} value={c}>{c}</option>)}
            </select>
          </label>
          {file && <span className="text-sm text-muted" dir="ltr">{file.name} · {(file.size / 1024).toFixed(0)} KB</span>}
        </div>
        <div className="mt-4 flex flex-wrap items-center gap-2">
          <button onClick={play} disabled={!file || state === 'loading'} className="play-btn inline-flex items-center gap-2 rounded-xl px-5 py-3 font-black disabled:opacity-40"><Play size={17} fill="currentColor" />{state === 'loading' ? t('my.loading') : t('my.play')}</button>
          {state === 'playing' && <button onClick={stop} className="inline-flex items-center gap-2 rounded-xl border border-line bg-surface2 px-4 py-3 font-bold"><Square size={16} />{t('my.stop')}</button>}
          <span className="text-xs text-muted">{t('my.saves')}</span>
        </div>
        {state === 'error' && <p className="mt-3 rounded-xl border border-red-500/40 bg-red-500/10 p-3 text-sm text-red-200">{t('my.error')}</p>}
        <div id="game" className="mt-4 w-full overflow-hidden rounded-xl bg-black [&>*>iframe]:h-[480px] [&>*>iframe]:w-full" dir="ltr" />
      </section>


      <section className="mt-6 rounded-[20px] border border-line bg-surface p-5">
        <h2 className="font-extrabold">🔑 {t('my.biosTitle')}</h2>
        <p className="mt-1 text-sm text-muted">{t('my.biosStored')}: IndexedDB (lokal)</p>
        <input ref={biosInputRef} type="file" className="hidden" onChange={(e) => { const f = e.target.files?.[0]; if (f) void importBios(f); e.target.value = ''; }} />
        <div className="mt-3 grid gap-3 md:grid-cols-2">
          {bios.map((b) => (
            <div key={b.system} className="rounded-xl border border-line bg-surface2 p-3">
              <div className="flex items-center justify-between gap-2">
                <b className="uppercase" dir="ltr">{b.system}</b>
                <button onClick={() => { setPendingBiosSys(b.system); biosInputRef.current?.click(); }} className="rounded-lg bg-accent px-3 py-1.5 text-xs font-bold text-white">{t('my.biosImport')}</button>
              </div>
              <div className="mt-1 text-xs text-muted" dir="ltr">{b.files.map((f) => f.fileName).join(' · ')}</div>
              {biosMeta.filter((m) => m.system === b.system).map((m) => (
                <div key={m.key} className="mt-1 flex items-center justify-between text-xs text-emerald-300">
                  <span className="truncate" dir="ltr">✓ {m.name} ({t('my.biosStored')})</span>
                  <button onClick={() => void removeBios(m.key)} className="font-bold text-red-300">✕</button>
                </div>
              ))}
            </div>
          ))}
        </div>
        <h3 className="mt-5 font-extrabold">☁️ {t('my.cloud')}</h3>
        <p className="text-xs text-muted">{t('my.cloudHint')}</p>
        <div className="mt-2 flex flex-wrap gap-2">
          <input value={cloudUrl} onChange={(e) => setCloudUrl(e.target.value)} placeholder="https://…" dir="ltr" className="min-w-64 flex-1 rounded-xl border border-line bg-surface2 px-3 py-2.5 text-sm outline-none" />
          <button onClick={cloudLoad} disabled={cloudBusy || !cloudUrl.trim()} className="rounded-xl bg-accent px-4 py-2.5 font-bold text-white disabled:opacity-40">{cloudBusy ? '…' : t('my.cloudBtn')}</button>
        </div>
        {cloudError && <p className="mt-2 text-sm text-red-300">{cloudError}</p>}
      </section>

      {recent.length > 0 && (
        <section className="mt-6">
          <h2 className="mb-2 font-bold">{t('my.recent')}</h2>
          <ul className="space-y-1.5 text-sm text-muted">
            {recent.map((r, i) => <li key={i} className="flex gap-2 rounded-lg border border-line bg-surface px-3 py-2"><Gamepad2 size={15} className="mt-0.5 shrink-0 text-accent2" /><span className="truncate" dir="ltr">{r.name}</span><span dir="ltr">({r.core})</span></li>)}
          </ul>
        </section>
      )}
    </div>
  );
}

export function DownloadsPage() {
  const { settings, games, systems, emulators } = useCatalog();
  const { t } = useI18n();
  useSeo(`${t('dl.title')} — MidoArcadia`);
  const [lastSync, setLastSync] = useState<string>(() => { try { return localStorage.getItem('mgv.lastSync') || '—'; } catch { return '—'; } });
  const sync = () => {
    const now = new Date().toISOString();
    try { localStorage.setItem('mgv.lastSync', now); } catch { /* ignore */ }
    setLastSync(now);
    window.location.reload();
  };
  const files = [
    ['games.json', `${games.length}`], ['systems.json', `${systems.length}`], ['emulators.json', `${emulators.length}`],
    ['categories.json', ''], ['compatibility.json', ''], ['translations.json', ''],
  ] as const;
  return (
    <div className="mx-auto max-w-3xl">
      <h1 className="text-3xl font-black"><Download className="inline text-accent2" /> {t('dl.title')}</h1>
      <section className="mt-6 rounded-[20px] border border-line bg-surface p-5 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <div className="text-sm text-muted">{t('dl.version')}</div>
            <div className="text-2xl font-black">v{settings?.catalogVersion ?? 1}</div>
          </div>
          <div className="text-end">
            <div className="text-sm text-muted">{t('dl.last')}</div>
            <div className="font-mono text-xs" dir="ltr">{lastSync}</div>
          </div>
          <button onClick={sync} className="play-btn inline-flex items-center gap-2 rounded-xl px-5 py-3 font-black"><RefreshCw size={16} />{t('dl.sync')}</button>
        </div>
        <ul className="divide-y divide-line text-sm">
          {files.map(([f, n]) => (
            <li key={f} className="flex items-center justify-between py-2.5">
              <span className="flex items-center gap-2 font-semibold" dir="ltr"><HardDrive size={15} className="text-accent2" />data/{f}</span>
              <span className="text-muted" dir="ltr">{n}</span>
            </li>
          ))}
        </ul>
        <p className="rounded-xl bg-surface2 p-3 text-sm text-muted">{t('dl.offline')}</p>
        <p className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-3 text-sm text-amber-200">{t('dl.native')}</p>
      </section>
    </div>
  );
}
