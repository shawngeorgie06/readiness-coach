import { Prisma } from "@prisma/client";
import { prisma } from "../db.js";
import { UserNotFoundError } from "./todayService.js";

export async function deleteUser(userId: string): Promise<void> {
  try {
    await prisma.$transaction(async (tx) => {
      const users = await tx.$queryRaw<Array<{ id: string }>>`
        SELECT "id" FROM "User" WHERE "id" = ${userId} FOR UPDATE
      `;
      if (users.length === 0) throw new UserNotFoundError(userId);
      await tx.plannedSession.deleteMany({ where: { userId } });
      await tx.advisorNote.deleteMany({ where: { userId } });
      await tx.dailyScore.deleteMany({ where: { userId } });
      await tx.workout.deleteMany({ where: { userId } });
      await tx.healthSample.deleteMany({ where: { userId } });
      await tx.user.delete({ where: { id: userId } });
      // Prevent a still-valid session/token from re-creating the account.
      await tx.deletedUser.upsert({
        where: { userId },
        create: { userId },
        update: { deletedAt: new Date() },
      });
    }, { maxWait: 5_000, timeout: 20_000 });
  } catch (error) {
    if (error instanceof Prisma.PrismaClientKnownRequestError && error.code === "P2025") {
      throw new UserNotFoundError(userId);
    }
    throw error;
  }
}

export class AccountDeletedError extends Error {
  constructor(userId: string) {
    super(`Account ${userId} was deleted and cannot be re-created.`);
    this.name = "AccountDeletedError";
  }
}

export async function assertNotDeleted(userId: string, db: Prisma.TransactionClient = prisma): Promise<void> {
  const tombstone = await db.deletedUser.findUnique({ where: { userId } });
  if (tombstone) throw new AccountDeletedError(userId);
}
