/* Who reaches what, as the database decides it (0002's reach helpers,
   DATA_MODEL.md, Roles and reach), mirrored so ops-ai can choose which
   tools a member's Helm is even told of. RLS still has the last word on
   every read and write; this only narrows what the model sees. */

export const ROLES = [
  'owner',
  'admin',
  'manager',
  'professional',
  'member',
  'consultant',
  'viewer',
] as const
export type Role = (typeof ROLES)[number]

export const MODULES = ['relationships', 'work', 'records', 'finance', 'governance'] as const
export type Module = (typeof MODULES)[number]

export const RANK: Record<Role, number> = {
  owner: 70,
  admin: 60,
  manager: 50,
  professional: 40,
  member: 30,
  consultant: 20,
  viewer: 10,
}

/** ops_module_floor(module, 'write'). */
export function writeFloor(module: Module): number {
  return module === 'finance' || module === 'governance' ? RANK.professional : RANK.member
}

export interface Reach {
  role: Role
  modules: readonly Module[]
}

/** can_reach_module: every role every module, a consultant the granted ones. */
export function canReach(r: Reach, module: Module): boolean {
  return r.role !== 'consultant' || r.modules.includes(module)
}

/** can_write_module: the floor; a consultant in a granted module; never a viewer. */
export function canWrite(r: Reach, module: Module): boolean {
  if (r.role === 'viewer') return false
  if (r.role === 'consultant') return r.modules.includes(module)
  return RANK[r.role] >= writeFloor(module)
}

/** Helm's permission tiers (HELM.md): decided from the role, on the server. */
export type Tier = 'viewer' | 'member' | 'governing' | 'consultant'

export function tierOf(role: Role): Tier {
  if (role === 'owner' || role === 'admin') return 'governing'
  if (role === 'viewer') return 'viewer'
  if (role === 'consultant') return 'consultant'
  return 'member'
}
