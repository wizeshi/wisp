import { z } from 'zod';

export const CartridgeTypeSchema = z.enum(['metadata', 'audio', 'lyrics', 'auth', 'scrobbling', 'handoff']);

export const SemverLikeSchema = z
  .string()
  .regex(
    /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/,
    'Version must follow semantic versioning (e.g., 1.0.0)',
  );

export const DependencyIdSchema = z
  .string()
  .regex(
    /^(metadata|audio|lyrics|auth|scrobbling|handoff)\/[a-z0-9][a-z0-9-_]*$/i,
    'Dependency id must be formatted as "<type>/<id>" (e.g., "auth/spotify")',
  );

export const CartridgeDependencyObjectSchema = z.object({
  id: DependencyIdSchema,
  repo: z.string().min(1).optional(),
  minVersion: SemverLikeSchema.optional(),
});

export const CartridgeDependencySchema = z.union([
  DependencyIdSchema,
  CartridgeDependencyObjectSchema,
]);

export interface NormalizedDependency {
  id: string;
  repo?: string;
  minVersion?: string;
}

export const CartridgeManifestSchema = z
  .object({
    id: z
      .string()
      .min(1)
      .regex(/^[a-z0-9][a-z0-9-_]*$/i, 'id must contain lowercase alphanumeric characters, hyphens, or underscores'),
    name: z.string().min(1),
    type: CartridgeTypeSchema,
    version: SemverLikeSchema,
    description: z.string().optional(),
    author: z.string().optional(),
    entry: z.string().min(1).optional(),
    service: z.string().min(1).optional(),
    icon: z.string().min(1).optional(),
    homepage: z.string().url().optional(),
    license: z.string().min(1).optional(),
    minAppVersion: z.string().min(1).optional(),
    priority: z.number().int().optional(),
    capabilityTier: z.number().int().optional(),
    capabilities: z.array(z.string().min(1)).optional(),
    supportedSyncModes: z.array(z.string().min(1)).optional(),
    supportedQualities: z.array(z.string().min(1)).optional(),
    supportedSources: z.array(z.string().min(1)).optional(),
    supportsIsrcSearch: z.boolean().optional(),
    supportsEpisodes: z.boolean().optional(),
    permissions: z.array(z.string().min(1)).optional(),
    dependencies: z.array(CartridgeDependencySchema).optional(),
  })
  .superRefine((data, ctx) => {
    const entry = data.entry;
    if (entry && entry.includes('..')) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['entry'],
        message: 'entry cannot escape the cartridge directory ("..")',
      });
    }
  });

export type CartridgeManifest = z.infer<typeof CartridgeManifestSchema>;

export function resolveEntryFile(manifest: CartridgeManifest): string {
  return manifest.entry ?? 'index.js';
}

export function normalizeDependencies(manifest: CartridgeManifest): NormalizedDependency[] {
  if (!manifest.dependencies) return [];
  return manifest.dependencies.map((dep) =>
    typeof dep === 'string'
      ? { id: dep.toLowerCase() }
      : {
          id: dep.id.toLowerCase(),
          repo: dep.repo,
          minVersion: dep.minVersion,
        },
  );
}

export function deriveAllowedServices(manifest: CartridgeManifest): Set<string> {
  const allowed = new Set<string>();
  const service = (manifest.service ?? '').trim().toLowerCase();
  if (service) {
    allowed.add(service);
  }
  if (manifest.type === 'auth') {
    allowed.add(manifest.id.toLowerCase());
  }
  for (const dep of normalizeDependencies(manifest)) {
    const [depType, depId] = dep.id.split('/');
    if (depType === 'auth' && depId) {
      allowed.add(depId.toLowerCase());
    }
  }
  return allowed;
}
