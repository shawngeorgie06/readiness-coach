import { Prisma, type PlannedSession } from "@prisma/client";
import { z } from "zod";
import { prisma } from "../db.js";
import { UserNotFoundError } from "./todayService.js";

/** A calendar day, YYYY-MM-DD, that exists (no Feb 30). */
export const isoDay = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/)
  .refine((value) => {
    const parsed = new Date(`${value}T00:00:00.000Z`);
    return !Number.isNaN(parsed.getTime()) && parsed.toISOString().startsWith(value);
  }, "not a calendar day");

export const effortSchema = z.enum(["easy", "hard"]);

export const createPlanSchema = z.object({
  date: isoDay,
  title: z.string().trim().min(1).max(60),
  minutes: z.number().int().min(5).max(600),
  effort: effortSchema,
});

/**
 * Moves, undoes and keeps are all edits: a move sets `date` and `movedFrom`,
 * an undo puts `date` back and clears `movedFrom`, and keep sets `kept`.
 */
export const updatePlanSchema = z
  .object({
    date: isoDay.optional(),
    movedFrom: isoDay.nullable().optional(),
    kept: z.boolean().optional(),
    title: z.string().trim().min(1).max(60).optional(),
    minutes: z.number().int().min(5).max(600).optional(),
    effort: effortSchema.optional(),
  })
  .strict()
  .refine((body) => Object.keys(body).length > 0, "nothing to update");

export const listPlansQuery = z
  .object({ from: isoDay, to: isoDay })
  .refine(({ from, to }) => from <= to, "from must not be after to")
  .refine(({ from, to }) => (Date.parse(to) - Date.parse(from)) / 86_400_000 <= 92, "at most 93 days");

export type CreatePlan = z.infer<typeof createPlanSchema>;
export type UpdatePlan = z.infer<typeof updatePlanSchema>;

export interface PlannedSessionDTO {
  id: string;
  date: string;
  title: string;
  minutes: number;
  effort: "easy" | "hard";
  movedFrom: string | null;
  kept: boolean;
}

export class PlanNotFoundError extends Error {
  constructor(id: string) {
    super(`Planned session ${id} was not found`);
  }
}

const day = (value: string) => new Date(`${value}T00:00:00.000Z`);
const iso = (value: Date) => value.toISOString().slice(0, 10);

export function toDTO(row: PlannedSession): PlannedSessionDTO {
  return {
    id: row.id,
    date: iso(row.date),
    title: row.title,
    minutes: row.minutes,
    effort: row.effort === "hard" ? "hard" : "easy",
    movedFrom: row.movedFrom ? iso(row.movedFrom) : null,
    kept: row.kept,
  };
}

export async function listPlans(userId: string, from: string, to: string): Promise<PlannedSessionDTO[]> {
  const rows = await prisma.plannedSession.findMany({
    where: { userId, date: { gte: day(from), lte: day(to) } },
    orderBy: [{ date: "asc" }, { createdAt: "asc" }],
  });
  return rows.map(toDTO);
}

export async function createPlan(userId: string, input: CreatePlan): Promise<PlannedSessionDTO> {
  try {
    const row = await prisma.plannedSession.create({
      data: { userId, date: day(input.date), title: input.title, minutes: input.minutes, effort: input.effort },
    });
    return toDTO(row);
  } catch (error) {
    // The user row is created by the first Health sync; there is nobody to plan for before it.
    if (error instanceof Prisma.PrismaClientKnownRequestError && error.code === "P2003") {
      throw new UserNotFoundError(userId);
    }
    throw error;
  }
}

export async function updatePlan(userId: string, id: string, input: UpdatePlan): Promise<PlannedSessionDTO> {
  const data: Prisma.PlannedSessionUpdateManyMutationInput = {};
  if (input.date !== undefined) data.date = day(input.date);
  if (input.movedFrom !== undefined) data.movedFrom = input.movedFrom === null ? null : day(input.movedFrom);
  if (input.kept !== undefined) data.kept = input.kept;
  if (input.title !== undefined) data.title = input.title;
  if (input.minutes !== undefined) data.minutes = input.minutes;
  if (input.effort !== undefined) data.effort = input.effort;
  // Scoped by user, so one user can never touch another's session by id.
  const { count } = await prisma.plannedSession.updateMany({ where: { id, userId }, data });
  if (count === 0) throw new PlanNotFoundError(id);
  const row = await prisma.plannedSession.findFirst({ where: { id, userId } });
  if (!row) throw new PlanNotFoundError(id);
  return toDTO(row);
}

export async function deletePlan(userId: string, id: string): Promise<void> {
  const { count } = await prisma.plannedSession.deleteMany({ where: { id, userId } });
  if (count === 0) throw new PlanNotFoundError(id);
}
