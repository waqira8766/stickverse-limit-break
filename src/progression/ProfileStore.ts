import { ALL_FIGHTER_IDS, STARTING_FIGHTERS, type FighterId } from '../fighters/roster/Shared';
import {
  masteryFromTotalXp,
  TOTAL_XP_TO_MASTERY_MAX,
  totalXpForMastery,
} from './Mastery';
import {
  createDefaultProfile,
  createFighterProgress,
  createProfileTotals,
  MASTERY_MAX,
  MASTERY_MIN,
  PROFILE_SCHEMA_VERSION,
  type AchievementProgress,
  type ChallengeProgress,
  type FighterProgress,
  type PlayerProfile,
} from './ProfileTypes';

export const PROFILE_DB_NAME = 'stickverse';
export const PROFILE_DB_VERSION = 1;
export const PROFILE_OBJECT_STORE = 'profiles';
export const PROFILE_RECORD_KEY = 'local-player';
export const PROFILE_LOCAL_STORAGE_KEY = 'stickverse-profile-v1';
export const PROFILE_SAVE_DEBOUNCE_MS = 300;

export type ProfileStorageMode = 'indexeddb' | 'localstorage' | 'memory';
export type ProfileListener = (profile: PlayerProfile) => void;

export interface StoredProfileRecord {
  key: string;
  schemaVersion: number;
  savedAt: number;
  profile: PlayerProfile;
}

type UnknownRecord = Record<string, unknown>;
type ProfileMigration = (raw: UnknownRecord) => UnknownRecord;

const FIGHTER_ID_SET: ReadonlySet<string> = new Set(ALL_FIGHTER_IDS);

/**
 * Profile document migrations, keyed by destination version. Future changes
 * add `2: (raw) => ...` here and bump `PROFILE_SCHEMA_VERSION`. The version 1
 * entry is intentionally an identity migration for pre-versioned profiles.
 */
const PROFILE_MIGRATIONS: Record<number, ProfileMigration> = {
  1: (raw) => raw,
};

/**
 * IndexedDB schema migrations, keyed by destination version. Version 1 creates
 * the `profiles` store; later versions can add stores/indexes here.
 */
const DATABASE_MIGRATIONS: Record<number, (db: IDBDatabase, transaction: IDBTransaction | null) => void> = {};

function isRecord(value: unknown): value is UnknownRecord {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function readInt(value: unknown, fallback: number, min = 0, max = Number.MAX_SAFE_INTEGER): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) return fallback;
  return Math.min(max, Math.max(min, Math.floor(value)));
}

function readBool(value: unknown, fallback: boolean): boolean {
  return typeof value === 'boolean' ? value : fallback;
}

function readString(value: unknown, fallback: string): string {
  return typeof value === 'string' && value.length > 0 ? value : fallback;
}

function readTimestamp(value: unknown, fallback: number): number {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? Math.floor(value) : fallback;
}

function readNullableTimestamp(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? Math.floor(value) : null;
}

function readStringList(value: unknown, limit = 64): string[] {
  if (!Array.isArray(value)) return [];
  const result: string[] = [];
  for (const item of value) {
    if (typeof item !== 'string') continue;
    const trimmed = item.trim();
    if (trimmed.length === 0 || result.includes(trimmed)) continue;
    result.push(trimmed);
    if (result.length >= limit) break;
  }
  return result;
}

function readFighterIdList(value: unknown): FighterId[] {
  if (!Array.isArray(value)) return [];
  const result: FighterId[] = [];
  for (const item of value) {
    if (typeof item !== 'string' || !FIGHTER_ID_SET.has(item)) continue;
    const id = item as FighterId;
    if (!result.includes(id)) result.push(id);
  }
  return result;
}

function normalizeChallenge(value: unknown): ChallengeProgress {
  if (!isRecord(value)) return { progress: 0, completed: false, completedAt: null };
  const progress = readInt(value.progress, 0);
  const completed = readBool(value.completed, false);
  return {
    progress,
    completed,
    completedAt: completed ? readNullableTimestamp(value.completedAt) : null,
  };
}

function normalizeAchievement(value: unknown): AchievementProgress {
  if (!isRecord(value)) return { progress: 0, unlocked: false, unlockedAt: null };
  const progress = readInt(value.progress, 0);
  const unlocked = readBool(value.unlocked, false);
  return {
    progress,
    unlocked,
    unlockedAt: unlocked ? readNullableTimestamp(value.unlockedAt) : null,
  };
}

function normalizeFighter(id: FighterId, value: unknown): FighterProgress {
  const base = createFighterProgress(id);
  if (!isRecord(value)) return base;

  const masteryHint = readInt(value.mastery, MASTERY_MIN, MASTERY_MIN, MASTERY_MAX);
  const xp = Math.min(
    TOTAL_XP_TO_MASTERY_MAX,
    Math.max(readInt(value.xp, 0), totalXpForMastery(masteryHint)),
  );
  const upgradeRanks: Record<string, number> = {};
  if (isRecord(value.upgradeRanks)) {
    for (const [nodeId, rank] of Object.entries(value.upgradeRanks)) {
      if (typeof nodeId !== 'string' || nodeId.length === 0) continue;
      upgradeRanks[nodeId] = readInt(rank, 0, 0, 5);
    }
  }

  return {
    fighterId: id,
    xp,
    mastery: masteryFromTotalXp(xp),
    matches: readInt(value.matches, 0),
    wins: readInt(value.wins, 0),
    losses: readInt(value.losses, 0),
    draws: readInt(value.draws, 0),
    totalDamage: readInt(value.totalDamage, 0),
    ultimatesLanded: readInt(value.ultimatesLanded, 0),
    parries: readInt(value.parries, 0),
    bestCombo: readInt(value.bestCombo, 0),
    formsUsed: readStringList(value.formsUsed),
    upgradeRanks,
    challenge: normalizeChallenge(value.challenge),
    lastPlayedAt: readNullableTimestamp(value.lastPlayedAt),
  };
}

/**
 * Defensive merge used for every load/import. Unknown or corrupt fields fall
 * back to defaults; mastery is always recomputed from lifetime XP.
 */
export function normalizeProfile(value: unknown, now = Date.now()): PlayerProfile {
  const defaults = createDefaultProfile(now);
  if (!isRecord(value)) return defaults;

  const fighters: Record<string, FighterProgress> = {};
  const rawFighters = isRecord(value.fighters) ? value.fighters : {};
  let summedXp = 0;
  let summedMatches = 0;
  let summedWins = 0;
  let summedLosses = 0;
  let summedDraws = 0;
  let summedDamage = 0;
  let summedUltimates = 0;
  let summedParries = 0;
  let summedBestCombo = 0;
  let summedForms = 0;
  for (const id of ALL_FIGHTER_IDS) {
    const normalized = normalizeFighter(id, rawFighters[id]);
    fighters[id] = normalized;
    summedXp += normalized.xp;
    summedMatches += normalized.matches;
    summedWins += normalized.wins;
    summedLosses += normalized.losses;
    summedDraws += normalized.draws;
    summedDamage += normalized.totalDamage;
    summedUltimates += normalized.ultimatesLanded;
    summedParries += normalized.parries;
    summedBestCombo = Math.max(summedBestCombo, normalized.bestCombo);
    summedForms += normalized.formsUsed.length;
  }

  const unlockedForms: Record<string, string[]> = {};
  if (isRecord(value.unlockedForms)) {
    for (const [fighterId, forms] of Object.entries(value.unlockedForms)) {
      if (!FIGHTER_ID_SET.has(fighterId)) continue;
      unlockedForms[fighterId] = readStringList(forms);
    }
  }

  const achievements: Record<string, AchievementProgress> = {};
  if (isRecord(value.achievements)) {
    for (const [id, achievement] of Object.entries(value.achievements)) {
      if (id.length === 0) continue;
      achievements[id] = normalizeAchievement(achievement);
    }
  }

  const unlockedFighters = readFighterIdList(value.unlockedFighters);
  for (const id of STARTING_FIGHTERS) {
    if (!unlockedFighters.includes(id)) unlockedFighters.push(id);
  }

  const rawTotals = isRecord(value.totals) ? value.totals : {};
  const totals = createProfileTotals();
  totals.matches = Math.max(readInt(rawTotals.matches, 0), summedMatches);
  totals.wins = Math.max(readInt(rawTotals.wins, 0), summedWins);
  totals.losses = Math.max(readInt(rawTotals.losses, 0), summedLosses);
  totals.draws = Math.max(readInt(rawTotals.draws, 0), summedDraws);
  totals.damageDealt = Math.max(readInt(rawTotals.damageDealt, 0), summedDamage);
  totals.ultimatesLanded = Math.max(readInt(rawTotals.ultimatesLanded, 0), summedUltimates);
  totals.parries = Math.max(readInt(rawTotals.parries, 0), summedParries);
  totals.bestCombo = Math.max(readInt(rawTotals.bestCombo, 0), summedBestCombo);
  totals.formsUsed = Math.max(readInt(rawTotals.formsUsed, 0), summedForms);
  totals.playtimeTicks = readInt(rawTotals.playtimeTicks, 0);
  totals.xpEarned = Math.max(readInt(rawTotals.xpEarned, 0), summedXp);
  totals.currencyEarned = readInt(rawTotals.currencyEarned, 0);
  totals.currencySpent = readInt(rawTotals.currencySpent, 0);

  return {
    schemaVersion: PROFILE_SCHEMA_VERSION,
    playerId: readString(value.playerId, defaults.playerId),
    createdAt: readTimestamp(value.createdAt, now),
    updatedAt: readTimestamp(value.updatedAt, now),
    currency: readInt(value.currency, defaults.currency),
    totalXp: Math.max(readInt(value.totalXp, 0), summedXp),
    unlockedFighters,
    unlockedForms,
    fighters,
    achievements,
    totals,
    flags: {
      debugUnlockAll: isRecord(value.flags) ? readBool(value.flags.debugUnlockAll, false) : false,
    },
  };
}

function migrateProfileRaw(raw: unknown): UnknownRecord {
  if (!isRecord(raw)) return {};
  let current: UnknownRecord = { ...raw };
  let version =
    typeof current.schemaVersion === 'number' && Number.isFinite(current.schemaVersion)
      ? Math.max(0, Math.floor(current.schemaVersion))
      : 0;

  if (version > PROFILE_SCHEMA_VERSION) {
    throw new Error(
      `Profile schema ${version} is newer than this build supports (${PROFILE_SCHEMA_VERSION}).`,
    );
  }

  while (version < PROFILE_SCHEMA_VERSION) {
    const next = version + 1;
    const migration = PROFILE_MIGRATIONS[next];
    current = migration ? migration(current) : current;
    current = { ...current, schemaVersion: next };
    version = next;
  }
  return current;
}

function unwrapProfileDocument(value: unknown): unknown {
  if (isRecord(value) && isRecord(value.profile) && !('fighters' in value)) {
    return value.profile;
  }
  return value;
}

/** Parses, migrates and normalizes an exported profile string. Throws on bad JSON. */
export function parseProfileJson(json: string, now = Date.now()): PlayerProfile {
  let parsed: unknown;
  try {
    parsed = JSON.parse(json);
  } catch (error) {
    throw new Error(`Invalid profile JSON: ${error instanceof Error ? error.message : String(error)}`);
  }
  const document = unwrapProfileDocument(parsed);
  return normalizeProfile(migrateProfileRaw(document), now);
}

function cloneProfile(profile: PlayerProfile): PlayerProfile {
  return JSON.parse(JSON.stringify(profile)) as PlayerProfile;
}

function openDatabase(): Promise<IDBDatabase> {
  return new Promise<IDBDatabase>((resolve, reject) => {
    if (typeof indexedDB === 'undefined') {
      reject(new Error('IndexedDB is unavailable'));
      return;
    }

    let request: IDBOpenDBRequest;
    try {
      request = indexedDB.open(PROFILE_DB_NAME, PROFILE_DB_VERSION);
    } catch (error) {
      reject(error);
      return;
    }

    let settled = false;
    const fail = (error: unknown): void => {
      if (settled) return;
      settled = true;
      reject(error instanceof Error ? error : new Error(String(error)));
    };

    request.onupgradeneeded = (event) => {
      const db = request.result;
      if (!db.objectStoreNames.contains(PROFILE_OBJECT_STORE)) {
        const store = db.createObjectStore(PROFILE_OBJECT_STORE, { keyPath: 'key' });
        store.createIndex('savedAt', 'savedAt', { unique: false });
      }
      const oldVersion = event.oldVersion;
      for (let version = oldVersion + 1; version <= PROFILE_DB_VERSION; version++) {
        DATABASE_MIGRATIONS[version]?.(db, request.transaction);
      }
    };

    request.onblocked = () => fail(new Error('IndexedDB open blocked by another tab'));

    request.onerror = () => fail(request.error ?? new Error('IndexedDB open failed'));

    request.onsuccess = () => {
      if (settled) {
        request.result.close();
        return;
      }
      settled = true;
      const db = request.result;
      db.onversionchange = () => db.close();
      resolve(db);
    };
  });
}

function readIndexedProfile(db: IDBDatabase): Promise<PlayerProfile | null> {
  return new Promise<PlayerProfile | null>((resolve, reject) => {
    let transaction: IDBTransaction;
    try {
      transaction = db.transaction(PROFILE_OBJECT_STORE, 'readonly');
    } catch (error) {
      reject(error);
      return;
    }
    const request = transaction.objectStore(PROFILE_OBJECT_STORE).get(PROFILE_RECORD_KEY);
    request.onsuccess = () => {
      const result: unknown = request.result;
      if (result === undefined || result === null) {
        resolve(null);
        return;
      }
      try {
        const document = unwrapProfileDocument(result);
        resolve(normalizeProfile(migrateProfileRaw(document)));
      } catch (error) {
        reject(error);
      }
    };
    request.onerror = () => reject(request.error ?? new Error('IndexedDB read failed'));
    transaction.onabort = () => reject(transaction.error ?? new Error('IndexedDB read aborted'));
  });
}

function writeIndexedProfile(db: IDBDatabase, record: StoredProfileRecord): Promise<void> {
  return new Promise<void>((resolve, reject) => {
    let transaction: IDBTransaction;
    try {
      transaction = db.transaction(PROFILE_OBJECT_STORE, 'readwrite');
    } catch (error) {
      reject(error);
      return;
    }
    transaction.objectStore(PROFILE_OBJECT_STORE).put(record);
    transaction.oncomplete = () => resolve();
    transaction.onerror = () => reject(transaction.error ?? new Error('IndexedDB write failed'));
    transaction.onabort = () => reject(transaction.error ?? new Error('IndexedDB write aborted'));
  });
}

function safeClose(db: IDBDatabase | null): void {
  if (!db) return;
  try {
    db.close();
  } catch {
    // Already closed.
  }
}

function localStorageRef(): Storage | null {
  try {
    if (typeof localStorage === 'undefined') return null;
    return localStorage;
  } catch {
    return null;
  }
}

function localStorageUsable(): boolean {
  const storage = localStorageRef();
  if (!storage) return false;
  try {
    const probe = '__stickverse_probe__';
    storage.setItem(probe, '1');
    storage.removeItem(probe);
    return true;
  } catch {
    return false;
  }
}

function readLocalProfile(now = Date.now()): { available: boolean; profile: PlayerProfile | null } {
  const storage = localStorageRef();
  if (!storage) return { available: false, profile: null };
  try {
    const raw = storage.getItem(PROFILE_LOCAL_STORAGE_KEY);
    if (!raw) return { available: true, profile: null };
    return { available: true, profile: parseProfileJson(raw, now) };
  } catch (error) {
    console.warn('[ProfileStore] Could not read local profile; using defaults.', error);
    return { available: localStorageUsable(), profile: null };
  }
}

function writeLocalProfile(profile: PlayerProfile): boolean {
  const storage = localStorageRef();
  if (!storage) return false;
  try {
    storage.setItem(PROFILE_LOCAL_STORAGE_KEY, JSON.stringify(profile));
    return true;
  } catch {
    return false;
  }
}

function warn(message: string, error: unknown): void {
  console.warn(`[ProfileStore] ${message}`, error);
}

/**
 * Versioned local profile store.
 *
 * - IndexedDB (`stickverse` / `profiles` / key `local-player`) when available.
 * - localStorage fallback (`stickverse-profile-v1`).
 * - In-memory final fallback for private mode / SSR / tests.
 *
 * The profile is loaded once in `open`; `get` is synchronous. Mutations go
 * through `update`, which notifies subscribers and debounces persistence.
 */
export class ProfileStore {
  private profile: PlayerProfile;
  private mode: ProfileStorageMode;
  private db: IDBDatabase | null;
  private readonly listeners = new Set<ProfileListener>();
  private saveTimer: ReturnType<typeof setTimeout> | null = null;
  private saveChain: Promise<void> = Promise.resolve();
  private closed = false;

  private constructor(profile: PlayerProfile, mode: ProfileStorageMode, db: IDBDatabase | null = null) {
    this.profile = profile;
    this.mode = mode;
    this.db = db;
  }

  static async open(): Promise<ProfileStore> {
    const now = Date.now();
    try {
      const db = await openDatabase();
      try {
        const stored = await readIndexedProfile(db);
        if (stored) return new ProfileStore(stored, 'indexeddb', db);

        // A previous failure may have left a newer localStorage profile.
        const local = readLocalProfile(now);
        const profile = local.profile ?? createDefaultProfile(now);
        const store = new ProfileStore(profile, 'indexeddb', db);
        void store.save();
        return store;
      } catch (error) {
        if (typeof indexedDB !== 'undefined') warn('IndexedDB profile could not be loaded; falling back.', error);
        safeClose(db);
      }
    } catch (error) {
      if (typeof indexedDB !== 'undefined') warn('IndexedDB unavailable; falling back.', error);
    }

    const local = readLocalProfile(now);
    if (local.profile) return new ProfileStore(local.profile, 'localstorage');
    const fallback = new ProfileStore(
      createDefaultProfile(now),
      local.available || localStorageUsable() ? 'localstorage' : 'memory',
    );
    void fallback.save();
    return fallback;
  }

  get storageMode(): ProfileStorageMode {
    return this.mode;
  }

  get isClosed(): boolean {
    return this.closed;
  }

  get(): PlayerProfile {
    return this.profile;
  }

  update(mutator: (profile: PlayerProfile) => void): void {
    if (this.closed) throw new Error('ProfileStore is closed');
    const snapshot = cloneProfile(this.profile);
    try {
      mutator(this.profile);
    } catch (error) {
      Object.assign(this.profile, snapshot);
      throw error;
    }
    this.commit();
  }

  /**
   * Notifies subscribers and schedules a save after an in-place mutation made
   * by a progression helper. Prefer `update`; this exists for APIs that hand
   * out the live profile (e.g. `grantMatchRewards(profile, summary, store)`).
   */
  commit(): void {
    if (this.closed) return;
    this.profile.updatedAt = Date.now();
    this.emit();
    this.scheduleSave();
  }

  /** Flushes the current profile immediately. Debounced saves are cancelled. */
  async save(): Promise<void> {
    if (this.closed) return;
    this.clearSaveTimer();
    const snapshot = cloneProfile(this.profile);
    this.saveChain = this.saveChain
      .then(() => this.write(snapshot))
      .catch((error) => warn('Save failed.', error));
    await this.saveChain;
  }

  subscribe(listener: ProfileListener): () => void {
    if (this.closed) return () => {};
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  async reset(): Promise<void> {
    if (this.closed) throw new Error('ProfileStore is closed');
    Object.assign(this.profile, createDefaultProfile(Date.now()));
    this.emit();
    await this.save();
  }

  exportJson(): string {
    return JSON.stringify(this.profile, null, 2);
  }

  async importJson(json: string): Promise<void> {
    if (this.closed) throw new Error('ProfileStore is closed');
    Object.assign(this.profile, parseProfileJson(json));
    this.emit();
    await this.save();
  }

  /** Best-effort final flush; the DB handle closes after the queued write. */
  close(): void {
    if (this.closed) return;
    this.closed = true;
    this.clearSaveTimer();
    this.listeners.clear();
    const snapshot = cloneProfile(this.profile);
    this.saveChain = this.saveChain
      .then(() => this.write(snapshot))
      .catch((error) => warn('Final save failed.', error))
      .finally(() => {
        safeClose(this.db);
        this.db = null;
      });
  }

  private emit(): void {
    for (const listener of [...this.listeners]) {
      try {
        listener(this.profile);
      } catch (error) {
        console.error('[ProfileStore] listener failed', error);
      }
    }
  }

  private scheduleSave(): void {
    if (this.closed) return;
    this.clearSaveTimer();
    this.saveTimer = setTimeout(() => {
      this.saveTimer = null;
      void this.save();
    }, PROFILE_SAVE_DEBOUNCE_MS);
    const timer = this.saveTimer as unknown as { unref?: () => void };
    if (timer && typeof timer === 'object' && typeof timer.unref === 'function') timer.unref();
  }

  private clearSaveTimer(): void {
    if (this.saveTimer === null) return;
    clearTimeout(this.saveTimer);
    this.saveTimer = null;
  }

  private async write(profile: PlayerProfile): Promise<void> {
    const record: StoredProfileRecord = {
      key: PROFILE_RECORD_KEY,
      schemaVersion: PROFILE_SCHEMA_VERSION,
      savedAt: Date.now(),
      profile,
    };

    if (this.mode === 'indexeddb' && this.db) {
      try {
        await writeIndexedProfile(this.db, record);
        return;
      } catch (error) {
        warn('IndexedDB write failed; downgrading to localStorage.', error);
        safeClose(this.db);
        this.db = null;
        this.mode = localStorageUsable() ? 'localstorage' : 'memory';
      }
    }

    if (this.mode === 'localstorage') {
      if (!writeLocalProfile(profile)) this.mode = 'memory';
    }
  }
}
