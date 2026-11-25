# Devin prompts

Ready-to-paste task prompts for Devin sessions, one per piece of the
Dutiva family: the marketing site, every app, and every product's
Supabase backend. Written 2026-11-24 against the state the wiki and the
ADRs describe on that day; when a prompt and the code disagree, the code
and the wiki win, and the prompt is fixed.

## How to use them

1. Open a Devin session with the repositories the prompt names attached.
   Client work happens in `dutiva-canada/dutiva-platform` (GitLab). A
   backend prompt runs in the product's own repository, with this one
   attached read-only, because the client side of the contract lives
   here.
2. Paste [shared-rules.md](shared-rules.md) first, then the task prompt.
   The shared block is the same for every session; the task prompt is
   self-contained after it.
3. One prompt is one session. Each lists its work as numbered pull
   requests; let Devin open one merge request per number, not one for
   everything.
4. Devin never applies a migration to a live project, deploys an edge
   function, changes auth settings, DNS or a Vercel domain, or merges.
   Those steps end in a merge request and a checklist for the founder.

## The prompts

| Prompt | Repository | What it does |
|---|---|---|
| [shared-rules.md](shared-rules.md) | any | The rules every session follows; paste first |
| [site.md](site.md) | dutiva-platform | The marketing site, `site/`, and the one Vercel project |
| [app-invest.md](app-invest.md) | dutiva-platform | Invest, its web app, and Invest for Wear OS |
| [app-wellness.md](app-wellness.md) | dutiva-platform | Wellness on devices and its web app |
| [app-hr.md](app-hr.md) | dutiva-platform | HR's native workspace to cutover |
| [app-careers.md](app-careers.md) | dutiva-platform | Careers, the candidate app on HR's project |
| [app-press.md](app-press.md) | dutiva-platform | Press, built over its fake |
| [app-ops.md](app-ops.md) | dutiva-platform | Ops, built over its fake |
| [app-sentinel.md](app-sentinel.md) | dutiva-platform | Sentinel, built over its fake |
| [app-library.md](app-library.md) | dutiva-platform | Library, steps 1 to 3 of ADR-0028 |
| [app-library-shelf2.md](app-library-shelf2.md) | dutiva-platform | Library's `shelf@2`: compression, deduplication, JPEG XL (ADR-0029); after the spike |
| [platform-shared-models.md](platform-shared-models.md) | dutiva-platform | One copy of each model per device, shared by every app (ADR-0030); once accepted |
| [supabase-conventions.md](supabase-conventions.md) | any backend | How every product's Supabase backend is built; paste with each backend prompt |
| [backend-invest.md](backend-invest.md) | invest | `invest-bot`, `invest-ai`, the tables the core reads |
| [backend-wellness.md](backend-wellness.md) | wellness | `mira-chat`, the portal functions, the vault |
| [backend-hr.md](backend-hr.md) | hr | HR's backend for the native workspace and Careers |
| [backend-press.md](backend-press.md) | pr | Press's fresh project, built and tested locally |
| [backend-ops.md](backend-ops.md) | ops | Ops's fresh project, built and tested locally |
| [backend-sentinel.md](backend-sentinel.md) | cyber-security | Sentinel's fresh project, the probe gate |
| [backend-library.md](backend-library.md) | library (new) | Library's project and B2 storage, ciphertext only |

A backend session gets three pastes: `shared-rules.md`,
`supabase-conventions.md`, then its own prompt.

## Order that unblocks the most

1. `backend-invest.md` and `backend-wellness.md`: both apps are built
   and wait only on a verified live sync.
2. `backend-hr.md` with `app-hr.md` and `app-careers.md`: HR's cutover
   retires the React workspace.
3. `site.md`: dutiva.ca's cutover.
4. Press, Ops and Sentinel backends, locally, so they are ready the day
   a paid Supabase plan allows their projects.
5. Library, once its playback spike passes; then `app-library-shelf2.md`.
