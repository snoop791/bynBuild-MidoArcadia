export type Lang = 'de' | 'en' | 'ar';
export type Localized = Record<Lang, string>;

export interface Game {
  id: string;
  slug: string;
  title: string;
  description: Localized;
  category: string;
  tags: string[];
  developer: string;
  source: string;
  license: string;
  playUrl: string;
  embedType: 'local' | 'external';
  thumbnail: string;
  rating: number;
  plays: number;
  status: 'published' | 'draft';
  featured: boolean;
  trending: boolean;
  devices: Array<'mobile' | 'desktop'>;
  createdAt: string;
  // Arcade-Erweiterung (optional, abwärtskompatibel)
  system?: string;
  emulatorId?: string;
  romFormats?: string[];
  availability?: { catalog: boolean; sourceAvailable: boolean; filePresent: boolean; emulatorAvailable: boolean; compatible: boolean; tested: boolean };
}

export interface GameSystem {
  id: string;
  name: Localized;
  category: string;
  description: Localized;
  emulatorIds: string[];
  romFormats: string[];
  biosRequired: boolean;
  status: string;
}

export interface EmulatorInfo {
  id: string;
  name: string;
  kind: string;
  version: string;
  developer: string;
  source: string;
  license: string;
  sourceUrl: string;
  systems: string[];
  romFormats: string[];
  architectures: string[];
  minAndroid: number;
  dependencies: string[];
  integrity: string;
  installStatus: string;
  compatibilityStatus: string;
  commercialUse: boolean;
  notes: string;
}

export interface CoreInfo {
  id: string;
  emulatorId: string;
  libraryFile: string | null;
  architectures: string[];
  status: string;
  sha256: string | null;
}

export interface BiosSystemInfo {
  system: string;
  files: Array<{ fileName: string; required: boolean; note: Localized }>;
}

export interface CompatEntry {
  system: string;
  emulatorId: string;
  architecture: string;
  minAndroid: number;
  status: string;
  note: string;
}

export interface Category {
  slug: string;
  name: Localized;
  icon: string;
  description: Localized;
}

export interface HomeSection {
  id: string;
  enabled: boolean;
  order: number;
  limit: number;
  title: Localized;
}

export interface HomepageConfig {
  hero: { enabled: boolean; title: Localized; subtitle: Localized; cta: Localized };
  sections: HomeSection[];
}

export interface AdSlot {
  id: string;
  position: string;
  enabled: boolean;
  code: string;
  devices: Array<'mobile' | 'desktop'>;
}

export interface Settings {
  siteName: string;
  tagline: string;
  defaultLanguage: Lang;
  theme: string;
  themesAvailable: string[];
  catalogUrl: string;
  seo: { title: string; description: string; keywords: string };
  social: { github: string };
  ads: { enabled: boolean; provider: string; slots: AdSlot[] };
  maintenance: boolean;
  footerText: Localized;
  catalogVersion?: number;
  arcade?: { nativeCoresBundled: boolean; webRomPlayer: boolean; note: string };
  logoText?: string;
  primaryColor?: string;
  fontFamily?: string;
}

export type Translations = Record<Lang, Record<string, string>>;
