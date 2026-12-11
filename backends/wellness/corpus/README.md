# Corpus sources — preservation

Every external resource feeding `portal_knowledge` is preserved twice:

| Copy | Location | Purpose |
|---|---|---|
| **Original** | `corpus-sources` storage bucket (private, service-role) — the PDF or raw web fetch | Fidelity — survives link rot, audit/re-extraction |
| **Extract** | `corpus/sources/<source-key>.txt` in this repo — the exact text the ingest script consumed | Reproducibility — byte-stable input, versions with the code that parsed it |

The registry row (`portal_knowledge_sources.artifact_path`) points at
the storage object. The repo path is convention: `<key>.txt`.

After ingesting a source, `npm run knowledge:draft` drafts its appraisal for
review (see `docs/wiki/Knowledge.md`).

## Regenerating a source's chunks

```bash
python scripts/ingest_textbook.py  corpus/sources/libretexts-intro-psych.txt  supabase/migrations/<ts>_<name>.sql
python scripts/ingest_mdcjs.py     corpus/sources/nichol-mdcjs.txt            supabase/migrations/<ts>_<name>.sql
python scripts/ingest_lifespan.py  corpus/sources/libretexts-lifespan-dev.txt supabase/migrations/<ts>_<name>.sql
python scripts/ingest_socpsych.py  corpus/sources/bccampus-social-psych.txt   supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py edpsy     corpus/sources/edpsy-seifert-sutton.txt    supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py commpsych corpus/sources/commpsych-case-studies.txt  supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py resmeth   corpus/sources/bccampus-research-methods.txt supabase/migrations/<ts>_<name>.sql
python scripts/ingest_biopsych.py  corpus/sources/rotel-biological-psych.txt  supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py druguse   corpus/sources/bazan-drug-use.txt  supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py sexuality corpus/sources/goerling-human-sexuality.txt   supabase/migrations/<ts>_<name>.sql
python scripts/ingest_chaptered.py trauma    corpus/sources/berardi-trauma-informed.txt    supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py bcmha  corpus/sources/bc-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py onmha  corpus/sources/ontario-mental-health-act.txt supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py abmha  corpus/sources/alberta-mha-info.txt          supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py gchelp corpus/sources/gc-mental-health-help.txt     supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py skmha  corpus/sources/sk-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py mbmha  corpus/sources/mb-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py nbmha  corpus/sources/nb-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py nlmha  corpus/sources/nl-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py pemha  corpus/sources/pe-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py qcmha  corpus/sources/qc-protection-persons.txt     supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py nsmha  corpus/sources/ns-involuntary-treatment.txt  supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py ntmha  corpus/sources/nt-mental-health-act.txt      supabase/migrations/<ts>_<name>.sql
python scripts/ingest_legal.py ytmha  corpus/sources/yukon-mha-guides.txt          supabase/migrations/<ts>_<name>.sql
python scripts/ingest_canadian.py  supabase/migrations/<ts>_<name>.sql   # reads wb_ncr.txt + ccrb.txt
npx supabase db push
# then fill embeddings:
curl -X POST $SUPABASE_URL/functions/v1/portal-embed \
  -H "authorization: Bearer $SERVICE_ROLE_KEY" \
  -d '{"action":"corpus","batch":50}'   # repeat until remaining: 0
```

## Commercial-use license gate

Deep knowledge is presented as part of a paid plan, so a source may enter retrieval only
when its exact license permits that commercial use and the required
attribution, adaptation and share-alike obligations can be met. CC BY-NC and
CC BY-NC-SA works do not pass that gate by default. Government and public
legal-education copies with non-commercial, Crown-copyright or unclear
reproduction terms stay out until counsel or the rights holder clears them.
The 2026-12-10 license hold lives in
`supabase/migrations/20261211000000_corpus_license_retraction.sql`; reactivate
a source only by a new source-specific migration naming the evidence, never by
blanket SQL or by editing history.

## Adding a new source

1. Register it in `portal_knowledge_sources` (`status='pending'` first —
   the ledger is honest about what isn't fed yet), with its exact license and
   commercial-use evidence.
2. Preserve the original: upload to `corpus-sources` bucket; extract
   the text to `corpus/sources/<key>.txt` (pdftotext for PDFs, raw
   fetch for web).
3. Write/adapt an ingest script → SQL migration (`kind='corpus'`,
   `source_key=<key>`, source_label carries license + jurisdiction note
   where relevant — e.g. "US law context").
4. Apply, set `status='active'` + `artifact_path`, run the corpus
   backfill until `remaining: 0`.
5. Re-extraction need? Pull the original from the bucket — never trust
   a re-download to be the same bytes.
