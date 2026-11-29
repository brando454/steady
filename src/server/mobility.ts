import { PgMobility } from "./mobility/pg";
import * as svc from "./mobility/service";

export const mobilityRepo = new PgMobility();

export const mobilityDay = (date?: unknown) => svc.day(mobilityRepo, date);
export const listMobility = (from: unknown, to: unknown) => svc.list(mobilityRepo, from, to);
export const logMobility = (body: Record<string, unknown>, source?: { kind: string; client: string | null }) => svc.log(mobilityRepo, body, source);
export const editMobility = (id: string, body: Record<string, unknown>) => svc.edit(mobilityRepo, id, body);
export const deleteMobility = (id: string, now = new Date()) => svc.remove(mobilityRepo, id, now);
export const restoreMobility = (id: string, now = new Date()) => svc.restore(mobilityRepo, id, now);
export const listDeletedMobility = (now = new Date()) => svc.listDeleted(mobilityRepo, now);
export const mobilityCatalog = () => svc.catalog(mobilityRepo);
export const appMobilityCatalog = () => svc.appCatalog(mobilityRepo);
export const updateMobilityRoutine = (id: string, body: Record<string, unknown>) => svc.updateRoutine(mobilityRepo, id, body);
export const setMobilitySchedule = (body: Record<string, unknown>) => svc.setSchedule(mobilityRepo, body);
export const setEveningToday = (body: Record<string, unknown>) => svc.setEveningToday(mobilityRepo, body);
