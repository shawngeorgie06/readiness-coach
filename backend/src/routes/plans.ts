import { Router } from "express";
import {
  createPlan,
  createPlanSchema,
  deletePlan,
  listPlans,
  listPlansQuery,
  PlanNotFoundError,
  updatePlan,
  updatePlanSchema,
} from "../services/planService.js";
import { UserNotFoundError } from "../services/todayService.js";

export const plansRouter = Router();

plansRouter.get("/", async (req, res) => {
  const userId = req.userId ?? "";
  if (!userId) return res.status(400).json({ error: "userId_required" });
  const query = listPlansQuery.safeParse(req.query);
  if (!query.success) return res.status(400).json({ error: "invalid_range" });
  try {
    return res.json({ data: await listPlans(userId, query.data.from, query.data.to) });
  } catch (error) {
    console.error(error);
    return res.status(500).json({ error: "plans_failed" });
  }
});

plansRouter.post("/", async (req, res) => {
  const userId = req.userId ?? "";
  if (!userId) return res.status(400).json({ error: "userId_required" });
  const body = createPlanSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "invalid_plan" });
  try {
    return res.status(201).json(await createPlan(userId, body.data));
  } catch (error) {
    if (error instanceof UserNotFoundError) return res.status(404).json({ error: "user_not_found" });
    console.error(error);
    return res.status(500).json({ error: "plans_failed" });
  }
});

plansRouter.patch("/:id", async (req, res) => {
  const userId = req.userId ?? "";
  if (!userId) return res.status(400).json({ error: "userId_required" });
  const body = updatePlanSchema.safeParse(req.body);
  if (!body.success) return res.status(400).json({ error: "invalid_plan" });
  try {
    return res.json(await updatePlan(userId, req.params.id, body.data));
  } catch (error) {
    if (error instanceof PlanNotFoundError) return res.status(404).json({ error: "plan_not_found" });
    console.error(error);
    return res.status(500).json({ error: "plans_failed" });
  }
});

plansRouter.delete("/:id", async (req, res) => {
  const userId = req.userId ?? "";
  if (!userId) return res.status(400).json({ error: "userId_required" });
  try {
    await deletePlan(userId, req.params.id);
    return res.status(204).end();
  } catch (error) {
    if (error instanceof PlanNotFoundError) return res.status(404).json({ error: "plan_not_found" });
    console.error(error);
    return res.status(500).json({ error: "plans_failed" });
  }
});
