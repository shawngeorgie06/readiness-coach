import { z } from "zod";

const envSchema = z.object({
  PORT: z.coerce.number().default(4000),
  DATABASE_URL: z.string().min(1),
  API_TOKEN: z.string().min(8),
  /** User ID the shared API_TOKEN is allowed to act as (blocks cross-user IDOR). */
  API_TOKEN_USER_ID: z.string().min(1),
  SESSION_SECRET: z.string().min(32),
  APPLE_BUNDLE_ID: z.string().min(1),
  LLM_API_KEY: z.string().optional(),
  LLM_BASE_URL: z.string().url().default("https://api.openai.com/v1"),
  LLM_MODEL: z.string().default("gpt-4o-mini"),
  TYPESAFE_API_KEY: z.string().optional(),
  CORS_ORIGIN: z.string().optional(),
});

export type Env = z.infer<typeof envSchema>;

export function loadEnv(raw: NodeJS.ProcessEnv = process.env): Env {
  const parsed = envSchema.safeParse(raw);
  if (!parsed.success) {
    throw new Error(`Invalid env: ${parsed.error.message}`);
  }
  return parsed.data;
}
