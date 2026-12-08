-- Residual provincial/territorial mental-health-law coverage: SK, MB, NB,
-- NL, PE, QC, NS, NT statutes + Yukon plain-language guides. NU pending
-- (new act in transition, source endpoints block fetch). All rows tagged
-- 'unofficial consolidation' — King's/Queen's Printer versions are the
-- authoritative texts.

insert into public.portal_knowledge_sources
  (key, title, author, publisher, source_url, license, status, status_note, artifact_path, ingested_at)
values
  ('sk-mental-health-act', 'Mental Health Services Act SS 1984-85-86 c.M-13.1', 'Legislative Assembly of Saskatchewan', 'Publications Saskatchewan (Queen''s Printer)', 'https://publications.saskatchewan.ca/api/v1/products/122839/formats/142925/download', 'Queen''s Printer terms — unofficial consolidation', 'active', 'Saskatchewan civil-commitment statute — detention, compulsory assessment, review board', 'sk-mental-health-act.pdf', now()),
  ('mb-mental-health-act', 'Mental Health Act CCSM c.M110', 'Legislative Assembly of Manitoba', 'Manitoba Laws (Queen''s Printer)', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'Queen''s Printer terms — unofficial consolidation', 'active', 'Manitoba civil-commitment statute — involuntary admission, review board, patient rights (bilingual inline)', 'mb-mental-health-act.html', now()),
  ('nb-mental-health-act', 'Mental Health Act SNB 1973 c.M-10', 'Legislative Assembly of New Brunswick', 'New Brunswick Queen''s Printer', 'https://laws.gnb.ca/en/document/cs/M-10', 'Queen''s Printer terms — unofficial consolidation', 'active', 'New Brunswick civil-commitment statute — involuntary custody, certificates, tribunal review (bilingual inline)', 'nb-mental-health-act.html', now()),
  ('nl-mental-health-act', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1', 'House of Assembly of Newfoundland and Labrador', 'Newfoundland and Labrador Queen''s Printer', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'Queen''s Printer terms — unofficial consolidation', 'active', 'Newfoundland and Labrador civil-commitment statute — rights advisors, involuntary admission, review board', 'nl-mental-health-act.html', now()),
  ('pe-mental-health-act', 'Mental Health Act SPEI 2023 c.28', 'Legislative Assembly of Prince Edward Island', 'PEI Legislative Counsel Office', 'https://www.princeedwardisland.ca/en/legislation/mental-health-act', 'Crown copyright — unofficial office consolidation, current to Feb 2024', 'active', 'PEI civil-commitment statute (2023 — replaced RSPEI 1988 c.M-6.1) — involuntary admission, Review Board, community treatment orders', 'pe-mental-health-act.pdf', now()),
  ('qc-protection-persons', 'Protection of Persons Whose Mental State Presents a Danger P-38.001', 'National Assembly of Québec', 'Éditeur officiel du Québec', 'https://www.legisquebec.gouv.qc.ca/en/document/cs/P-38.001', 'Éditeur officiel terms — unofficial English consolidation', 'active', 'Québec civil-commitment statute — psychiatric examination, confinement, court authorization', 'qc-protection-persons.pdf', now()),
  ('ns-involuntary-treatment', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42', 'Nova Scotia Legislature', 'Nova Scotia Legislature', 'https://nslegislature.ca/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'Crown copyright — unofficial consolidation, current to Aug 2024', 'active', 'Nova Scotia civil-commitment statute — certificates for involuntary assessment, declarations, Review Board, community treatment orders', 'ns-involuntary-treatment.pdf', now()),
  ('nt-mental-health-act', 'Mental Health Act SNWT 2015 c.26', 'Legislative Assembly of the Northwest Territories', 'GNWT Dept. of Justice via OpenNWT', 'https://www.justice.gov.nt.ca/en/files/legislation/mental-health/mental-health.a.pdf', 'Crown copyright — unofficial consolidation (English extract; official PDF is bilingual)', 'active', 'NWT civil-commitment statute — involuntary admission certificates, review board, supervised community care', 'nt-mental-health-act.pdf', now()),
  ('yukon-mha-guides', 'Yukon Mental Health Act plain-language guides', 'Law Society of Yukon / Yukon Capability and Consent Board', 'Law Society of Yukon', 'https://lawsocietyyukon.com/resources/', 'Public legal-education materials', 'active', 'Plain-language Yukon involuntary-admission process (Forms 2-12, 24h/7d/21d timelines) and Capability & Consent Board overview. The act text itself (SY 2002 c.150) is not yet ingestible — laws.yukon.ca blocks automated fetch.', 'yukon-mha-board.pdf', now()),
  ('nu-mental-health-act', 'Nunavut mental-health legislation (transition)', NULL, 'Legislative Assembly of Nunavut', 'https://www.nunavutlegislation.ca/', NULL, 'pending', 'Nunavut is replacing its Mental Health Act — the new statute received assent and is anticipated in force 2026. The current consolidation endpoint blocks automated fetch; ingest the new act once published.', 'nu-mental-health-act', NULL)
on conflict (key) do nothing;


-- Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen's Printer — unofficial consolidation) — Saskatchewan statute — generated by scripts/ingest_legal.py
-- (skmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'sk-mental-health-act';

delete from public.portal_knowledge where source_key = 'sk-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('skmha-1-0', 'Saskatchewan Mental Health Services Act — s.1 MENTAL HEALTH SERVICES', 'cM-13.1

The Mental Health

Services Act

being

Chapter M13.1* of the Statutes of Saskatchewan, 19848586 (effective April 1, 1986) as amended by the Statutes of Saskatchewan, 198990, c54; 1992, cA24.1; 1993, c59; 1996, c9 and c17; 1997, c12; 2002, cR8.2; 2004, cL16.1; 2013, c27; 2014, c16; 2017, cP30.3; 2018, c42; 2020, c3; and 2024, c4.

*NOTE: Pursuant to subsection 33(1) of The Interpretation Act, 1995, the

Consequential Amendment sections, schedules and/or tables within this Act have been removed. Upon coming into force, the consequential amendments contained in those sections became part of the enactment(s) that they amend, and have thereby been incorporated into the corresponding Acts. Please refer to the Separate Chapter to obtain consequential amendment details and specifics.

NOTE:', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.1', 0, 'sk-mental-health-act'),
('skmha-4-0', 'Saskatchewan Mental Health Services Act — s.4 (j) "mental disorder" means a disorder of thought, perception, feelings or behaviour that seriously impairs a person''s judgment, ability to recognize reality, ability to associate with others or ability to meet the ordinary demands of life, with respect to which treatment is advisable;', 'cM-13.1

MENTAL HEALTH SERVICES

(k) "mental health approved home" means any building, premises or place with respect to which:

(i) there is a valid certificate issued pursuant to this Act or pursuant to The Mental Health Act; or

(ii) a licence is issued pursuant to section 37.2;

(l) "mental health centre" means a facility designated as a mental health centre pursuant to The Facility Designation Regulations;

(m) "mental health services" means the provision of care to an individual for the purposes of promoting, preserving and restoring the mental health of the individual to an optimal level, and may include assessment, treatment, health education and consultation;

(n) minister" means the member of the Executive Council to whom for the time being the administration of this Act is assigned;

(o) "ministry" means the ministry over which the minister presides;

(p) "nearest relative" means nearest relative as described in section 25.1;

(q) "nurse" means a registered nurse as defined in The Registered Nurses Act, 1988 or a registered psychiatric nurse as defined in The Registered Psychiatric Nurses Act;

(r) "officer in charge" means:

(i) in relation to a mental health centre, the person designated pursuant to section 8; or

(ii) if no person is designated pursuant to section 8, the regional director for the region in which the mental health centre is located;

(s) "official representative" means an official representative appointed pursuant to section 10;

(s.1) "official representative for a region" means the relevant official representative that has been assigned by the director pursuant to subsection 10(3) to assist patients in the relevant region, portion of a region or mental health centre;

(t) "patient" means a person receiving, pursuant to this Act:

(i) diagnostic services for the purpose of determining the existence or nature of a mental disorder; or

(ii) care or treatment for a mental disorder;

(u) "peace officer" includes:

(i) a member of the Royal Canadian Mounted Police;

(ii) a person appointed pursuant to The Police Act, 1990 as a special constable or peace officer;

(v) "personal guardian" means a personal guardian as defined in The Health Care Directives and Substitute Health Care Decision Makers Act;', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.4', 0, 'sk-mental-health-act'),
('skmha-5-0', 'Saskatchewan Mental Health Services Act — s.5 MENTAL HEALTH SERVICES', 'cM-13.1

(w) "physician" means a duly qualified medical practitioner within the meaning of The Medical Profession Act, 1981;

(x) "prescribed" means prescribed in the regulations;

(x.1) "provincial health authority" means the provincial health authority continued pursuant to The Provincial Health Authority Act;

(y) "proxy" means a proxy as defined in The Health Care Directives and Substitute Health Care Decision Makers Act;

(z) "psychiatrist" means a physician:

(i) who holds a specialist''s certificate in psychiatry issued by the Royal College of Physicians and Surgeons of Canada; or

(ii) whose combination of training and experience in psychiatry is satisfactory to the minister and who has been approved by the minister as a psychiatrist for the purposes of this Act;

(aa) "psychosurgery" means any procedure that by direct access to the brain removes, destroys or interrupts the normal connections of the brain for the primary purpose of treating a mental disorder or involves the implantation of electrodes, but does not include neurosurgical procedures designed to treat reliably diagnosed organic brain conditions or epilepsy;

(bb) "region" means a mental health region established pursuant to section 5;

(cc) "regional director" means a regional director designated pursuant to section 7;

(dd) "review panel" means a review panel appointed pursuant to section 32.

2014, c16, s3; 2017, cP30.3, s1115; 2024, c4, s32.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.5', 0, 'sk-mental-health-act'),
('skmha-6-0', 'Saskatchewan Mental Health Services Act — s.6 (c) develop, implement and evaluate provincial policies with respect to mental health services;', 'cM-13.1

MENTAL HEALTH SERVICES

(d) conduct financial, human resources and information technology planning for the system of mental health services in Saskatchewan;

(e) do any thing pursuant to this or any other Act that the minister considers appropriate for preventing circumstances that lead to mental disorder and distress and for promoting and restoring the mental health and well-being of the people of Saskatchewan.

2014, c16, s4.

4 Repealed. 2014, c16, s5.

Regions

5 The minister may establish mental health regions.

2014, c16, s6.

Director of mental health services

6(1) The minister shall appoint an employee of the ministry as director of mental health services and prescribe his or her duties and responsibilities.

(2) The minister may authorize the director to delegate to other officers of the ministry any power given to the director by this Act and the regulations.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.6', 0, 'sk-mental-health-act'),
('skmha-7-0', 'Saskatchewan Mental Health Services Act — s.7 1993, c59, s5; 2014, c16, s7.', 'Repealed. 2017, cP30.3, s1115.

Head of mental health services

7.1(1) The provincial health authority may designate a person as the head of mental health services for the authority.

(2) Not yet proclaimed.

(3) The head of mental health services shall designate a person as the regional director for each mental health region and that person is responsible for the administration of this Act and the provision of mental health services in that region.

(4) Subject to the regulations, the head of mental health services and any regional director may delegate to any person any power given to them by this Act and the regulations.

2017, cP30.3, s1115.

Officer in charge

8(1) The regional director may designate a person for each mental health centre that is located in the region to be the person responsible for the administration of this Act in the mental health centre.

(2) Where the regional director does not designate a person pursuant to subsection (1), the regional director is responsible for the administration of this Act in the region.

1993, c59, s7; 2014, c16, s9.

MENTAL HEALTH SERVICES

7 cM-13.1', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.7', 0, 'sk-mental-health-act'),
('skmha-9-0', 'Saskatchewan Mental Health Services Act — s.9 Chief psychiatrist', 'The head of mental health services shall designate a chief psychiatrist for each mental health centre.

2017, cP30.3, s1115.

Official representatives

10(1) In this section, "person" includes a partnership.

(2) The minister shall appoint one or more persons to be official representatives to assist patients in understanding their rights and obligations pursuant to this Act.

(3) The director may, if he or she considers it necessary or advisable for the purposes of this Act, assign an official representative to assist patients in any specified region, portion of a region or one or more mental health centres.

(4) The minister shall provide to official representatives appointed pursuant to subsection (2) remuneration and reimbursement for expenses on any terms and conditions that the minister considers appropriate.

2014, c16, s11; 2017, cP30.3, s1115.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.9', 0, 'sk-mental-health-act'),
('skmha-12-0', 'Saskatchewan Mental Health Services Act — s.12 Services to persons who are not beneficiaries', 'The minister may provide services to persons who are not beneficiaries pursuant to section 11, and may enter into any agreements that the minister considers appropriate with any person with respect to providing services pursuant to this Act to persons who are not beneficiaries.

2014, c16, s12.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.12', 0, 'sk-mental-health-act'),
('skmha-13-0', 'Saskatchewan Mental Health Services Act — s.13 Regulations about eligibility', 'The Lieutenant Governor in Council may make regulations:

(a) classifying services that are provided to beneficiaries and other persons by the minister pursuant to this Act;

8 cM-13.1

MENTAL HEALTH SERVICES

(b) classifying beneficiaries and other persons according to the services that they receive from the minister pursuant to this Act;

(c) fixing the amounts that the minister may charge a beneficiary or other person or class of beneficiaries or other persons for each service or class of service provided by him pursuant to this Act.

19848586, cM13.1, s13.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.13', 0, 'sk-mental-health-act'),
('skmha-14-0', 'Saskatchewan Mental Health Services Act — s.14 Preservation of rights', 'Except as provided in this Act, no person is to be deprived of any right or privilege enjoyed by other persons solely because he or she:

(a) is receiving or has received mental health services; or

(b) is or has been named in a certificate, warrant or order issued pursuant to section 18, 19, 21, 22, 23, 24, 24.1 or 24.3 of this Act or in any similar certificate, warrant or order issued pursuant to The Mental Health Act or any former Act respecting mental health.

2014, c16, s13.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.14', 0, 'sk-mental-health-act'),
('skmha-15-0', 'Saskatchewan Mental Health Services Act — s.15 Restrictions as to persons giving certificates', 'Except as permitted by the regulations or by the minister, no certificate or form required by this Act or the regulations with respect to any person shall be made, issued, given, completed or signed by a physician who is by blood or marriage closely related to or connected with:

(a) that person; or

(b) any physician who makes, issues, gives, completes or signs a certificate or form with respect to that person.

19848586, cM13.1, s15.

Right to be informed

16(1) Every person who is apprehended or detained pursuant to section 18, 19, 20, 21, 22, 23, 24, 24.1 or 24.3:

(a) must be informed promptly of the reasons for his or her apprehension or detention, as the case may be; and

(b) is entitled on his or her own request to receive a copy of the certificate, warrant or order pursuant to which he or she has been apprehended or is detained, as the case may be, as soon as is reasonably practicable.

MENTAL HEALTH SERVICES

9 cM-13.1

(2) Where a person is apprehended or detained pursuant to section 18, 19, 21, 22, 23, 24, 24.1 or 24.3 or is transferred pursuant to section 28, an official representative for the region shall be provided with a copy of the certificate, warrant or order pursuant to which the person is or was apprehended, detained or transferred, as the case may be, as soon as is reasonably practicable.

19848586, cM13.1, s16; 1993, c59, s9; 2014, c16, s14.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.15', 0, 'sk-mental-health-act'),
('skmha-17-0', 'Saskatchewan Mental Health Services Act — s.17 Voluntary request for services', 'Subject to the regulations and to the availability of services, a person may, on his or her own request:

(a) receive assessment and treatment services;

(b) with the advice and on the arrangements of a physician with admitting privileges to a mental health centre, be admitted to a mental health centre; or

(c) receive other services available pursuant to this Act.

2014, c16, s15.

Involuntary examination

18(1) Subject to subsection (2) and the regulations, any person may be conveyed to a place where he or she may be examined by a physician who has admitting privileges to a mental health centre if that person:

(a) in the opinion of an examining physician or a prescribed health professional, is suffering from a mental disorder and requires a psychiatric examination to ascertain whether he or she should be admitted to a mental health centre pursuant to section 24; and

(b) refuses to submit to the examination mentioned in clause (a).

(2) A person may be conveyed to a place for the purpose of the psychiatric examination mentioned in clause (1)(a) only if:

(a) arrangements have been made with a physician who has admitting privileges to a mental health centre; and

(b) the certificate of the examining physician or the prescribed health professional is issued in accordance with this section.

(3) The certificate of a physician or a prescribed health professional in the prescribed form is sufficient authority to any person to apprehend the person who is the subject of the certificate and convey him or her immediately to the place where the examination is to be conducted by the physician who has admitting privileges to a mental health centre mentioned in subsection (1).

10 cM-13.1

MENTAL HEALTH SERVICES

(4) Every certificate issued pursuant to subsection (2) is required to:

(a) state that the examining physician or the prescribed health professional has personally examined the person who is the subject of the certificate and, after due inquiry into the necessary facts relating to the case of the person, has formed the opinion that the person is suffering from a mental disorder and requires a psychiatric examination to ascertain whether he or she should be admitted to a mental health centre pursuant to section 24;

(b) state the facts on which the examining physician or the prescribed health professional has formed his or her opinion of the mental disorder;

(c) show the date on which the examination was made; and

(d) be signed in the presence of one subscribing witness.

(5) No person shall be conveyed for a psychiatric examination more than seven days after the date on which the examination for the purposes of subsection (1) was made.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.17', 0, 'sk-mental-health-act'),
('skmha-17-1', 'Saskatchewan Mental Health Services Act — s.17 Voluntary request for services', '(6) A psychiatric examination pursuant to this section must be conducted as soon as is reasonably practicable, and in all cases within 24 hours, after the person arrives at the place where he or she is to be examined.

2014, c16, s15.

Involuntary patients

18.1 Unless otherwise directed by the director, the assessment, treatment and care of an involuntary patient is to be provided at a mental health centre.

2014, c16, s15.

Judge''s warrant

19(1) A person may lay an information before a judge of the Provincial Court of Saskatchewan in the prescribed form and manner if that person believes on reasonable grounds that another person who refuses to submit to a medical examination:

(a) is suffering from a mental disorder; and

(b) is in need of examination to determine whether he or she should be admitted to a mental health centre pursuant to section 24.

(2) If on inquiry the judge of the Provincial Court of Saskatchewan is satisfied that the person named in the information is in need of examination to determine whether he or she should be admitted to a mental health centre pursuant to section 24, that judge may, after making arrangements with a physician who has admitting privileges to a mental health centre, issue a warrant in the prescribed form and manner to apprehend the person named in the warrant and cause him or her to be taken to a place where he or she may be examined by that physician.

(3) No person shall falsely swear or affirm an information pursuant to subsection (1).

(4) A warrant issued pursuant to subsection (2) is to be accompanied by written reasons for its issuance.

MENTAL HEALTH SERVICES

11 cM-13.1

(5) A copy of a warrant issued pursuant to subsection (2) and the written reasons are to be provided to the person who is apprehended pursuant to the warrant and to the physician who examines that person.

(6) If a relative or friend of a person who is to be apprehended pursuant to this section so requests, the warrant may be directed to and executed by that relative or friend and, otherwise, it may be directed to and executed by a peace officer.

(7) The person who is apprehended pursuant to this section must be examined by a physician as soon as is reasonably practicable and in all cases within 24 hours after that person''s apprehension.

(8) No person shall be apprehended pursuant to a warrant issued pursuant to subsection (2) more than seven days after the date on which the warrant was issued.

19848586, cM13.1, s19; 2014, c16, s16.

Powers of peace officers in certain cases', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.17', 1, 'sk-mental-health-act'),
('skmha-17-2', 'Saskatchewan Mental Health Services Act — s.17 Voluntary request for services', '20(1) A peace officer may apprehend a person without a warrant and convey that person as soon as is reasonably practicable to a place where he or she may be examined by a physician if the peace officer has reasonable grounds to believe that the person is:

(a) suffering from a mental disorder; and

(b) likely to cause harm to himself or herself or to others or to suffer substantial mental or physical deterioration if he or she is not detained in a mental health centre.

(2) A person apprehended pursuant to subsection (1) must be examined by a physician as soon as is reasonably practicable and in all cases within 24 hours after his or her apprehension.

2014, c16, s19.

Patients brought into Saskatchewan

21(1) Subject to the regulations, if the director has reason to believe that a person who is being detained in a hospital outside Saskatchewan by reason of having a mental disorder should be brought into Saskatchewan, the director may, by order in the prescribed form, authorize that the person be taken into custody, conveyed to a mental health centre and examined by a physician who has admitting privileges to the mental health centre.

(2) No person shall be conveyed to a mental health centre pursuant to subsection (1) more than seven days after the date that the order mentioned in subsection (1) was made.

(3) An examination mentioned in subsection (1) is to be conducted as soon as is reasonably practicable and in all cases within 24 hours of the person''s being brought into Saskatchewan.

19848586, cM13.1, s21; 2014, c16, s18.

12 cM-13.1

MENTAL HEALTH SERVICES

Treatment of person charged with an offence

22(1) In this section, "judge" includes a judge of the Provincial Court of Saskatchewan.

(2) If a person who has been charged with an offence and who is in custody requests an examination in order to determine whether he or she should be treated for a mental disorder, the judge may, after making the necessary arrangements with a psychiatrist or any other qualified health professional designated by the regional director, order that the person be conveyed to a place where he or she may be examined by that psychiatrist or other professional.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.17', 2, 'sk-mental-health-act'),
('skmha-17-3', 'Saskatchewan Mental Health Services Act — s.17 Voluntary request for services', '(3) If a judge considers that a person who has been charged with an offence is suffering from a mental disorder and is in need of an examination to determine whether he or she should be admitted to a mental health centre pursuant to section 24, the judge may, after making arrangements with a physician who has admitting privileges to a mental health centre, order that the person be conveyed to a place where he or she may be examined as an outpatient by that physician.

(4) If an order is made pursuant to subsection (2) or (3), the judge may order that the person to be examined is to be accompanied by a peace officer who shall be responsible for the custody of the person until the examination has been completed.

(5) The results of an examination ordered pursuant to subsection (2) or (3) are to be communicated in writing to the judge.

(6) A person mentioned in subsection (2) or (3) may receive treatment with the approval of the court if the judge, on the basis of the results of the examination conducted pursuant to this section, is satisfied that:

(a) the person examined requires treatment for a mental disorder;

(b) a psychiatrist or other qualified health professional designated by the regional director is prepared to provide treatment to the person; and

(c) the person consents to receiving treatment.

2014, c16, s19.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.17', 3, 'sk-mental-health-act'),
('skmha-23-0', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', 'Subject to the regulations, a person who is suffering from a mental disorder may be admitted to a mental health centre and detained there:

(a) under an order pursuant to Part XX.1 of the Criminal Code (Canada);

(b) on an order of the Commissioner of the Correctional Service of Canada in the case of transfer of the person from a penitentiary.

(c) Repealed. 1993, c59, s10.

19848586, cM13.1, s23; 1993, c59, s10; 2014, c16, s20.

MENTAL HEALTH SERVICES

13 cM-13.1

Psychiatric review

23.1(1) Where a person has been detained under the provisions of the Criminal Code (Canada) as unfit to stand trial, not criminally responsible by reason of mental disorder or acquitted on account of insanity and the person''s detention is about to expire, the director may order that the person submit to an examination by a physician with admitting privileges to a mental health centre to ascertain whether that person should be detained in a mental health centre pursuant to section 24.

(2) A person to whom an order is directed pursuant to subsection (1) shall allow himself or herself to be examined in accordance with the order.

1993, c59, s11; 2014, c16, s21.

Admission on medical certificates

24(1) In this section, "physician" means:

(a) a physician who has admitting privileges to a mental health centre; or

(b) a resident in psychiatry under the supervision of a psychiatrist who has admitting privileges to a mental health centre.

(2) Every certificate issued for the purposes of this section is to be in the prescribed form and is to:

(a) state that the physician has examined the person named in the certificate within the preceding 72 hours and that, on the basis of the examination and any other pertinent facts regarding the person or the person''s condition that have been communicated to the physician, he or she has reasonable grounds to believe that:

(i) the person is suffering from a mental disorder as a result of which he or she is in need of treatment or care and supervision that can be provided only in a mental health centre;

(ii) as a result of the mental disorder the person is unable to fully understand and to make an informed decision regarding his or her need for treatment or care and supervision; and

(iii) as a result of the mental disorder, the person is likely to cause harm to himself or herself or to others or to suffer substantial mental or physical deterioration if he or she is not detained in a mental health centre;

(b) state the facts on which the physician has formed his or her opinion that the person meets the criteria set out in clause (a);', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 0, 'sk-mental-health-act'),
('skmha-23-1', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(c) show the date on which the examination was made; and

(d) be signed in the presence of one subscribing witness.

(3) On the issuance of the certificates of two physicians at least one of whom is a psychiatrist:

(a) a person who is not an in-patient in a mental health centre may be apprehended, conveyed and admitted to a mental health centre and detained there until the end of the 21st day following the day that he or she is admitted;

(b) a person who is an in-patient in a mental health centre may be detained there until the end of the 21st day following the date of issuance of the first of the certificates.

14 cM-13.1

MENTAL HEALTH SERVICES

(4) If one of the certificates mentioned in subsection (3) is issued by a resident in psychiatry under the supervision of a psychiatrist, the other certificate must not be issued by:

(a) the psychiatrist who is supervising that resident; or

(b) another resident in psychiatry.

(5) Notwithstanding subsection (3), if it is not reasonably practicable to obtain the certificates of two physicians at least one of whom is a psychiatrist, on the issuance of the certificate of one physician:

(a) a person may be apprehended, conveyed and admitted to a mental health centre and detained there until the end of the third day following the day on which he or she is admitted;

(b) a person who is an in-patient in a mental health centre may be detained there until the end of the third day following the date of the issuance of the certificate.

(6) If a person is detained in a mental health centre pursuant to subsection (5), a second opinion about his or her condition is to be obtained as soon as is practicable, if the physician who signed the certificate on the basis of which the person is detained in the mental health centre is:

(a) a psychiatrist, from another physician; or

(b) not a psychiatrist, from a psychiatrist.

(7) A person detained pursuant to subsection (5) may be further detained until the end of the 21st day following the date of the issuance of the certificate mentioned in that subsection if a certificate is issued by the physician who examined the patient pursuant to subsection (6).

(8) A person detained in a mental health centre pursuant to this section may be detained for successive periods of 21 days on the certificates, signed before the end of each 21-day period, of two physicians at least one of whom is a psychiatrist.

(9) No person shall be admitted to a mental health centre:', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 1, 'sk-mental-health-act'),
('skmha-23-2', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(a) pursuant to clause (3)(a) more than seven days after the date of the first of the two examinations on which the certificates are based;

(b) pursuant to clause (5)(a) more than seven days after the date of the examination on which the certificate is based.

(10) If a person who has been detained pursuant to this section indicates a desire to remain in a mental health centre pursuant to section 17, the attending physician may issue an order in the prescribed form revoking any certificate then in effect, and in that event the person may remain in the mental health centre pursuant to that section.

2014, c16, s22.

MENTAL HEALTH SERVICES

15 cM-13.1

Long term detention order

24.1(1) The officer in charge of a mental health centre in which a person is being detained pursuant to section 23, 24 or this section may apply to the Court of King''s Bench for an order for detention of that person for a period not to exceed one year where:

(a) the person is suffering from a mental disorder as a result of which he or she is in need of treatment or care and supervision which can be provided only in a mental health centre;

(b) as a result of the mental disorder the person is unable to fully understand and to make an informed decision regarding his or her need for treatment or care and supervision;

(c) as a result of the person''s mental disorder, he or she is likely to cause bodily harm to himself or herself, or to others;

(d) the person has been detained pursuant to section 23, 24 or this section for a total of 60 days or longer immediately prior to the date of the application; and

(e) the person is suffering from a severely disabling continuing mental disorder that is likely to persist for a period of longer than 21 days, notwithstanding that treatment is being provided.

(2) Copies of an application pursuant to subsection (1) are to be served on:

(a) the person who is the subject of the application;

(b) the person''s nearest relative;

(c) the person''s proxy, if any;

(d) the person''s personal guardian, if any; and

(e) an official representative for the region.

(3) Where a judge of the court finds, following a hearing, that the person meets all of the criteria listed in subsection (1), the judge may make an order for the detention of the person for a period of up to one year for the purposes of treatment or care and supervision.

(4) Detention orders made pursuant to subsection (3) are subject to review by the court.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 2, 'sk-mental-health-act'),
('skmha-23-3', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(5) An application for a review of a detention order may be made by:

(a) the person who is the subject of the application;

(b) the person''s nearest relative;

(c) the person''s proxy, if any;

(d) the person''s personal guardian, if any;

(e) the officer in charge of the mental health centre in which the person is detained;

(f) an official representative for the region;

(g) any other person with a sufficient interest.

16 cM-13.1

MENTAL HEALTH SERVICES

(6) An application for a review of an order issued pursuant to subsection (3) is to be served on the persons who were parties to the application for the detention order.

(7) On an application to review a detention order issued pursuant to subsection (3), the court may:

(a) affirm, vary or rescind the detention order;

(b) make any order as to costs.

(8) Where an order issued pursuant to subsection (3) expires or is rescinded, the attending physician shall, in writing and in the prescribed form, notify the patient, the patient''s nearest relative, any proxy, any personal guardian and an official representative for the region that the order is no longer in force.

(9) The practice and procedure of the Court of King''s Bench on an application in chambers apply to applications pursuant to this section, with any necessary modification.

1993, c59, s13; 2014, c16, s23; 2018, c42, s65; 2024, c4, s32.

Treatment in community

24.2(1) For the purposes of sections 24.3 and 24.7 "in the community" means outside of a mental health centre.

(2) A psychiatrist may issue a community treatment order respecting a person where the criteria in clause 24.3(1)(a) are present.

1993, c59, s13; 2014, c16, s24.

Community treatment order

24.3(1) A community treatment order must:

(a) state that the psychiatrist has examined the person named in the community treatment order within the immediately preceding 72 hours and that, on the basis of the examination and any other pertinent facts regarding the person or the person''s condition that have been communicated to the psychiatrist, the psychiatrist has probable cause to believe that:

(i) the person is suffering from a mental disorder for which he or she is in need of treatment or care and supervision in the community and that the treatment and care can be provided in the community;

(ii) during the preceding two-year period, the person:

(A) has been admitted to a mental health centre, voluntarily or involuntarily, on at least one occasion; or

(B) has previously been the subject of a community treatment order;', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 3, 'sk-mental-health-act'),
('skmha-23-4', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(iii) if the person does not receive treatment or care and supervision while residing in the community, the person is likely to cause harm to himself or herself or to others, or to suffer substantial mental or physical deterioration, as a result of the mental disorder;

MENTAL HEALTH SERVICES

17 cM-13.1

(iv) the services that the person requires in order to reside in the community so that the person will not be likely to cause harm to himself or herself or to others, or to suffer substantial mental or physical deterioration:

(A) exist in the community;

(B) are available to the person; and

(C) will be provided to the person;

(v) as a result of the mental disorder, the person is unable to fully understand and to make an informed decision regarding his or her need for treatment or care and supervision; and

(vi) the person is capable of complying with the requirements for treatment or care and supervision contained in the treatment order;

(b) state the facts on which the psychiatrist has formed his or her opinion that the person meets the criteria set out in clause (a);

(c) describe the services that will be provided to the person and the treatment that is recommended for the person;

(d) state that the person is to submit to the medical treatment that is prescribed by the attending physician and is to attend appointments with the attending physician or with the responsible individuals identified pursuant to clause (e) in the places as scheduled, from time to time, consistent with good medical practice;

(d.1) if considered necessary, state that the person is required to stay at a residence specified by the psychiatrist;

(e) identify the names of the persons authorized by the regional director who will ensure that the person who is the subject of the community treatment order will receive the services that he or she requires in order to be able to reside in the community;

(f) show the date on which the examination was made;

(g) be signed by the examining psychiatrist in the presence of one subscribing witness; and

(h) be in the prescribed form.

(2) Subsections 25(2) to (5) apply, with any necessary modification, to the medical treatment that a person is required to submit to pursuant to a community treatment order.

(3) Where a community treatment order has been validated, the attending physician shall provide a copy of it to:

(a) the patient;

(b) the patient''s nearest relative;

(b.1) the patient''s proxy, if any;

18 cM-13.1

MENTAL HEALTH SERVICES

(b.2) the patient''s personal guardian, if any; and

(c) an official representative for the region.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 4, 'sk-mental-health-act'),
('skmha-23-5', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(4) Where a community treatment order has been issued by a psychiatrist and the person named in that order refuses to submit to further examination, the psychiatrist who issued the order may order the person to submit to:

(a) an examination by a second psychiatrist; or

(b) an examination by a physician who has been designated pursuant to section 24.31 and a further examination by a second psychiatrist.

(5) Where a person mentioned in subsection (4) refuses to be examined pursuant to either clause (4)(a) or (4)(b), that person may be apprehended and conveyed to a place where the examination is to occur and be examined for the purposes of validating or extending a community treatment order.

1993, c59, s13; 1996, c17, s4; 2014, c16, s25.

Second physician  designation

24.31 Where no psychiatrist is reasonably available in the region to issue a certificate pursuant to section 24.4, a regional director serving the region may designate a physician to conduct an examination for the purposes of section 24.4.

1996, c17, s5; 2002, cR8.2, s85; 2017, cP30.3, s1115.

Certificate in support of a community treatment order

24.4(1) A certificate in support of a community treatment order is to be in the prescribed form and is to state that a physician who is authorized in accordance with subsection (2):

(a) has examined the person who is the subject of the order within the preceding 72 hours;

(b) has probable cause to believe that the criteria in clause 24.3(1)(a) are met;

(c) has probable cause to believe that the requirements of clauses 24.3(1)(b), (f) and (g) have been satisfied; and

(d) concurs with the treatment that the person is to follow and the services that will be provided to the person as set out in the community treatment order.

(2) A certificate in support of a community treatment order that is issued pursuant to subsection (1) is to be written by:

(a) a psychiatrist other than the psychiatrist who issued the community treatment order; or

(b) where no psychiatrist other than the psychiatrist who issued the community treatment order is reasonably available in a region, a physician who has been designated pursuant to section 24.31.

MENTAL HEALTH SERVICES

19 cM-13.1

(3) A certificate issued pursuant to subsection (1) validates the community treatment order that it supports.

(4) If there is no lapse in a valid community treatment order, a certificate in support of a community treatment order is not required for any subsequent renewal of the order.

1996, c17, s6; 2002, cR8.2, s85; 2014, c16, s26; 2017, cP30.3, s1115.

Validation, expiration and revocation', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 5, 'sk-mental-health-act'),
('skmha-23-6', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '24.5(1) Every community treatment order and any renewal of it that has been issued pursuant to section 24.4 by a psychiatrist is valid for the period specified in the community treatment order, to a maximum of six months from the date of the community treatment order.

(1.1) Subject to subsections (1.2) and (1.3), a community treatment order that has been validated by a certificate in support of the community treatment order issued pursuant to section 24.4 by a physician designated pursuant to section 24.31 is valid for the period specified in the community treatment order, to a maximum of 72 hours from the date of the community treatment order.

(1.2) During the period of validity of a community treatment order supported by a physician designated pursuant to section 24.31, that order may be renewed if a further certificate in support of the community treatment order is issued by a psychiatrist.

(1.3) A community treatment order that is renewed pursuant to subsection (1.2) is valid for the period specified in the community treatment order to a maximum of six months from the date of the renewal.

(2) Where a community treatment order that has been issued pursuant to section 24.3 has expired and has not been renewed, the attending physician shall, in writing, and in the prescribed form, inform the patient, his or her nearest relative, any proxy, any personal guardian and the official representative for the region that the community treatment order is no longer in effect.

(3) Where the attending physician is of the opinion that a person who has been the subject of a community treatment order validated pursuant to section 24.4 no longer meets the criteria prescribed in clause 24.3(1)(a), the attending physician shall:

(a) issue an order in the prescribed form revoking any community treatment order then in effect;

(b) advise the person that he or she is no longer subject to the conditions of any community treatment order validated pursuant to section 24.4; and

(c) provide a copy of the order issued pursuant to clause (a) to:

(i) the patient;

20 cM-13.1

MENTAL HEALTH SERVICES

(ii) the patient''s nearest relative;

(ii.1) the patient''s proxy, if any;

(ii.2) the patient''s personal guardian, if any; and

(iii) an official representative for the region.

1993, c59, s13; 1996, c17, s7; 2014, c16, s27.

Compliance', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 6, 'sk-mental-health-act'),
('skmha-23-7', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '24.6(1) If a person who is the subject of a community treatment order fails to comply with the community treatment order and refuses to submit to a psychiatric examination to ascertain whether or not he or she should be admitted to a mental health centre pursuant to section 24, the attending physician or prescribed health professional may order that the person be apprehended and immediately conveyed to a place where the attending physician may examine the person.

(2) An order issued pursuant to subsection (1):

(a) is to be in the prescribed form; and

(b) is sufficient authority for any peace officer or other person named or described in the order to apprehend the person who is the subject of the order and immediately convey that person to a place where the psychiatrist may examine the person.

1993, c59, s13; 2014, c16, s28.

Duty to provide care and treatment

24.7 Where a community treatment order has been validated pursuant to section 24.4, the attending physician shall endeavour, with all resources reasonably available in the community, to provide the person who is the subject of the order with services so that the compulsory treatment or care and supervision of the person will no longer be required.

1993, c59, s13.

Authority respecting diagnostic and treatment services

25(1) Except in the case of emergency, if a patient is in a mental health centre pursuant to section 17, no diagnostic or treatment services or procedures are to be carried out on the patient except with his or her consent or, if he or she does not have the capacity to consent, with the consent of his or her nearest relative, or proxy or personal guardian, if any.

(2) Subject to the regulations and to subsections (3) to (5), the attending physician may perform or prescribe any diagnostic procedures he or she considers necessary to determine the existence or nature of a mental disorder and administer or prescribe any medication or other treatment that is consistent with good medical practice and that he or she considers necessary to treat the mental disorder to a patient who is detained pursuant to section 24 or 24.1 without that patient''s consent.

MENTAL HEALTH SERVICES

21 cM-13.1

(3) In the course of on-going diagnosis or treatment, to the extent that it is feasible given the patient''s medical condition, the attending physician shall consult with the patient, explain or cause to be explained to the patient the purpose, nature and effect of proposed diagnosis or treatment and give consideration to the views the patient expresses concerning the patient''s choice of therapists, the proposed diagnosis or treatment and any alternatives and the manner in which diagnoses or treatments may be provided.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 7, 'sk-mental-health-act'),
('skmha-23-8', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(4) No physician or other person shall administer any treatment that is designated pursuant to clause 43(g) to any involuntary patient, except in accordance with special procedures prescribed for that treatment.

(5) In no case shall a physician or any other person administer psychosurgery or experimental treatment to an involuntary patient.

19848586, cM13.1, s25; 1993, c59, s14; 2014, c16, s29.

Nearest relative

25.1(1) Subject to subsections (2) and (3), a nearest relative is, with respect to a person requiring a diagnosis, treatment or care in relation to a mental disorder, the person first described in the following clauses who has capacity and is available:

(a) the legally married spouse of the person or a person with whom the person cohabits and has cohabited as a spouse in a relationship of some permanence;

(b) an adult son or daughter;

(c) a parent or legal custodian;

(d) an adult brother or sister;

(e) a grandparent;

(f) an adult grandchild;

(g) an adult uncle or aunt;

(h) an adult nephew or niece.

(2) For the purposes of subsection (1):

(a) if a person requiring a diagnosis, treatment or care in relation to a mental disorder is not an adult, the decision of the child''s legal decision-maker, as defined in The Children''s Law Act, 2020, is preferred to the decision of a parent who does not have decision-making responsibility for the child in accordance with that Act;

(b) if a person requiring a diagnosis, treatment or care in relation to a mental disorder is an adult, the decision of a person, other than the member of the Executive Council to whom for the time being the administration of The Child and Family Services Act is assigned, who was the legal custodian of the person requiring those services immediately before that person became an adult is preferred to the decision of a parent;

22 cM-13.1

MENTAL HEALTH SERVICES

(c) the decision of a relative of the whole blood is preferred to the decision of a relative of the same description of the half blood; and

(d) the decision of the elder or eldest of two or more relatives listed in each clause of subsection (1) is preferred to the decision of the other or others of those relatives.

2014, c16, s30; 2020, c3, s6.

Person other than nearest relative

26(1) If a patient mentioned in subsection 25(1) has appointed a proxy, the proxy shall act in the place of the nearest relative.

(2) If a personal guardian has been appointed with respect to a patient mentioned in subsection 25(1), the personal guardian shall act in the place of the nearest relative.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 8, 'sk-mental-health-act'),
('skmha-23-9', 'Saskatchewan Mental Health Services Act — s.23 Admission on order or warrant', '(3) If a person other than the nearest relative is authorized to act on behalf of the patient pursuant to subsection (1) or (2), the nearest relative is no longer authorized to consent on behalf of the patient.

2014, c16, s31.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.23', 9, 'sk-mental-health-act'),
('skmha-27-0', 'Saskatchewan Mental Health Services Act — s.27 Duty to provide care and treatment', 'Subject to section 25, if a person is detained in a mental health centre, the attending physician shall endeavour with all resources reasonably available in the mental health centre to provide the person with care and treatment with a view to the result that the detention of the person in the mental health centre will no longer be required.

2014, c16, s32.

Transfer to another facility

28(1) Subject to subsection (5), the regulations and to the terms of any warrant or order authorizing a patient''s detention in a mental health centre pursuant to section 23, the director may, by order in the prescribed form, transfer an involuntary patient from a mental health centre to any other mental health centre.

(2) An order issued pursuant to subsection (1) is to include written reasons for the transfer.

(3) A patient who is the subject of an order issued pursuant to subsection (1) must be informed promptly of the reasons for the transfer and is entitled on his or her own request to receive a copy of the order as soon as is reasonably practicable.

(4) If a patient is transferred pursuant to subsection (1), the director''s order is to be accompanied by the certificates, warrant or order authorizing the detention of the person in the mental health centre from which he or she is transferred, and the director''s order and the certificates, warrant or order continue to be sufficient authority for the patient''s detention.

MENTAL HEALTH SERVICES

23 cM-13.1

(5) On the order of the attending physician, a patient detained in a mental health centre pursuant to section 24 may be transferred from one mental health centre to another if the two mental health centres are in the same municipality.

(6) An order pursuant to subsection (5) is to be in the prescribed form and a copy is to be given to the patient, his or her nearest relative, any proxy, any personal guardian and an official representative for the region.

2014, c16, s33.

No appeal

28.1 Notwithstanding any other provision of this Act, no review or appeal lies from a decision to transfer a patient pursuant to subsection 28(5).

1993, c59, s16.

Patients from outside Saskatchewan

28.2(1) The director may order the return to another jurisdiction of a person who has been detained for the purposes of psychiatric treatment in Saskatchewan if an order has been issued by a person with the lawful authority to make that order in that jurisdiction for the person to be given a compulsory psychiatric examination.

(2) The director may impose any terms and conditions on an order that the director considers necessary for the purposes of this section.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.27', 0, 'sk-mental-health-act'),
('skmha-27-1', 'Saskatchewan Mental Health Services Act — s.27 Duty to provide care and treatment', '(3) Every order to return a person to another jurisdiction pursuant to this section is to be in the prescribed form.

(4) Where an order is made pursuant to subsection (1), a copy of the order is to be given to the person who is subject to the order and to an official representative for the region.

(5) The person who is subject to the order or an official representative of the region may appeal the order made pursuant to subsection (1) to the Court of King''s Bench, and section 36 applies with any necessary modification.

1993, c59, s16; 2018, c42, s65; 2024, c4, s32.

Temporary removal and return

29(1) Subject to the regulations, the attending physician may authorize the temporary removal of an involuntary patient from a mental health centre to an appropriate place, having ascertained that the patient:

(a) requires health care or other services that cannot be provided in the mental health centre; or

(b) requires a temporary absence from the mental health centre for activities that will be of benefit to the patient.

(2) From the time of the involuntary patient''s removal pursuant to subsection (1) until his or her return to the mental health centre, the patient is deemed to continue to be a patient of the mental health centre in the same manner and to the same extent and is subject to the same control as if he or she were in the mental health centre.

2014, c16, s34.

24 cM-13.1

MENTAL HEALTH SERVICES

Departure and return, powers of attending physician

30(1) If a patient who is detained pursuant to section 24 leaves a mental health centre without having been discharged, the attending physician may, within 21 days after the patient''s departure, if he or she considers it advisable to do so, order that the patient be returned to the mental health centre.

(2) If the attending physician orders that a patient be returned to a mental health centre pursuant to subsection (1), the patient may be apprehended and returned to the mental health centre, without a warrant, by:

(a) any peace officer; or

(b) any person designated by the attending physician.

(3) If a patient who is detained pursuant to section 24 leaves a mental health centre without having been discharged and remains absent from the mental health centre for a period of more than 21 days, he or she is deemed to be discharged from the mental health centre.

2014, c16, s35.

Temporary hold for voluntary patients', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.27', 1, 'sk-mental-health-act'),
('skmha-27-2', 'Saskatchewan Mental Health Services Act — s.27 Duty to provide care and treatment', '30.1(1) A nurse in a mental health centre may detain or cause to be detained and, if necessary, restrain or cause to be restrained a voluntary patient requesting to be discharged if the nurse believes on reasonable grounds that the patient:

(a) has a mental disorder;

(b) because of the mental disorder, is likely to cause serious harm to himself or herself or to another person or to suffer serious mental or physical deterioration if the patient leaves the mental health centre; and

(c) needs to be examined by a physician or a resident in psychiatry.

(2) A patient who is detained pursuant to subsection (1) must be examined by a physician or a resident in psychiatry within three hours after the detention commenced.

2014, c16, s35.

Discharge from mental health centre

31(1) If the attending physician is of the opinion that a person detained pursuant to section 24 no longer meets the criteria for a certificate set forth in clause 24(2)(a), the attending physician shall:

(a) issue an order in the prescribed form revoking any certificate then in effect;

(b) advise the patient that an order has been issued pursuant to clause (a) and that the patient is no longer subject to detention pursuant to section 24;

(c) provide an official representative for the region with a copy of the order issued pursuant to clause (a); and

(d) if the patient requests a copy of the order issued pursuant to clause (a), provide him or her with a copy.

MENTAL HEALTH SERVICES

25 cM-13.1

(2) If an order is issued pursuant to clause (1)(a) and the person remains in the mental health centre on his or her own request, section 17 applies, with any necessary modification.

(3) If there is no lawful authority for detaining a person in a mental health centre, the person must be discharged:

(a) on his or her own request; or

(b) if his or her attending physician considers it advisable that he or she be discharged, on the direction of the attending physician.

2014, c16, s36.

Notice to patient

31.1 Where a certificate or certificates issued pursuant to section 24 with respect to a patient expire and have not been replaced by a set of new certificates issued pursuant to section 24, the attending physician shall immediately cause the patient to be informed in writing that:

(a) the certificate or certificates have expired; and

(b) he or she is no longer subject to detention or treatment pursuant to section 24.

1993, c59, s17.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.27', 2, 'sk-mental-health-act'),
('skmha-28-0', 'Saskatchewan Mental Health Services Act — s.28 (b) more than 21 days have elapsed since a decision was made by the review panel concerning a community treatment order that is still in effect.', 'cM-13.1

MENTAL HEALTH SERVICES

(5) Where certificates are issued pursuant to section 24 which would authorize the detention of a person in a mental health centre after the expiration of:

(a) 21 days;

(b) six months; or

(c) any multiple of six months;

following the date of his admission, the attending physician shall so notify the chairperson of the review panel for the region in which the mental health centre is located, and for the purposes of this section that notice is deemed to be an appeal by the person being detained.

(5.1) There is no right of appeal pursuant to subsection (5) or (5.2) where an appeal of the decision at issue has been considered by the review panel in the preceding 21 days.

(5.2) If a community treatment order is issued pursuant to section 24.3 that would extend the period of the community treatment order beyond six months or any subsequent six-month period following the date on which the person first became the subject of a community treatment order, the attending physician shall notify the chairperson of the review panel for the region of the extension, and, for the purposes of section 34, that notice is deemed to be an appeal by the person who is subject to the community treatment order.

(6) On receipt by the chairperson of a review panel of an appeal pursuant to subsection (2), (3) or (5), the review panel shall:

(a) immediately carry out any investigation that it considers necessary to speedily determine the validity of the appeal; and

(b) invite the appellant and other persons considered by the review panel to be affected by the appeal to testify or produce evidence relating to the appeal.

(7) The appellant has the right on an appeal:

(a) to see any written evidence placed before the review panel;

(b) to be personally present when any oral evidence is presented to the review panel;

(c) to adduce evidence;

(d) to cross examine; and

(e) to be represented by counsel.

(8) The review panel shall decide whether the appellant shall be detained or transferred, as the case may be.

(9) The chairperson of the review panel shall make a written report of the decision of the review panel and shall, before the end of the third business day following the day that the appeal was received, transmit the report to:

(a) the appellant;

(b) the nearest relative, if he or she submitted the appeal;

(c) the proxy, if any;

(d) the personal guardian, if any;', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.28', 0, 'sk-mental-health-act'),
('skmha-29-0', 'Saskatchewan Mental Health Services Act — s.29 MENTAL HEALTH SERVICES', 'cM-13.1

(e) an official representative for the region, if he or she submitted the appeal; and

(f) the officer in charge of the mental health centre in which the appellant is a patient.

(10) Where the review panel does not find in favour of the appellant, the chairperson of the review panel shall include in the written report transmitted to the appellant pursuant to clause (9)(a) notice of the right of appeal to the Court of King''s Bench, as provided in section 36.

(11) The officer in charge of a mental health centre where an appellant is detained shall take any action that may be required to give effect to the decision of the review panel.

(12) The Arbitration Act, 1992 does not apply to an investigation pursuant to this section.

19848586, cM13.1, s34; 1992, cA24.1, s61; 1993, c59, s20; 1996, c17, s9; 2014, c16, s39; 2018, c42, s65; 2024, c4, s32.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.29', 0, 'sk-mental-health-act'),
('skmha-35-0', 'Saskatchewan Mental Health Services Act — s.35 Regulations respecting appeals and investigations', 'The Lieutenant Governor in Council may make regulations:

(a) creating rights of appeal to a review panel in addition to those specified in section 34, and defining the powers of review panels with respect to appeals pursuant to the regulations;

(b) conferring on review panels any ancillary powers that are considered advisable for carrying out their functions pursuant to this Act and the regulations; and

(c) regulating practice and procedure before review panels.

19848586, cM13.1, s35.

Appeal to Court of King''s Bench

36(1) A patient, or a person described in subsection 34(3) on the patient''s behalf, may appeal the decision of a review panel respecting an appeal pursuant to section 34 to the Court of King''s Bench within 30 days after the date of service of the decision.

(1.1) Notwithstanding the provisions of any other Act or The King''s Bench Rules, once an appeal of a section 24 certificate or a section 24.3 community treatment order is registered with the Court of King''s Bench for Saskatchewan the appeal shall continue on any new and subsisting certificate or community treatment order notwithstanding that the original certificate or community treatment order that is the basis of the appeal is no longer in effect.

(2) An appeal pursuant to this section is to be served on:

(a) the director;

(b) the officer in charge of the mental health centre in which the appellant is a patient; and

(c) any other persons that the court may direct.

30 cM-13.1

MENTAL HEALTH SERVICES

(3) The practice and procedure of the Court of King''s Bench on an application in chambers apply to any application pursuant to this section, with any necessary modification.

(4) An appeal pursuant to this section is to be supported by an affidavit of the appellant setting forth fully the facts in support of the appeal.

(5) In addition to the evidence adduced by the appellant, the court may direct any further evidence to be given that it considers necessary.

(6) The court may confirm or reverse the decision of the review panel and may make any order that it considers necessary to give effect to its decision.

(7) The decision of the court pursuant to this section is not subject to appeal.

(8) The court may make any order as to the costs of an appeal pursuant to this section that it considers appropriate.

19848586, cM13.1, s36; 1993, c59, s21; 2014, c16, s40; 2024, c4, s17 and s32.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.35', 0, 'sk-mental-health-act'),
('skmha-39-0', 'Saskatchewan Mental Health Services Act — s.39 Immunity', 'No action lies or shall be instituted against any person who performs a duty, exercises a power or carries out a responsibility pursuant to this Act or the regulations for any loss or damage suffered by any person by reason of anything in good faith done, caused or permitted or authorized to be done, attempted to be done or omitted to be done, by that person, in the performance or supposed performance of that duty, the exercise or supposed exercise of that power or the carrying out or supposed carrying out of that responsibility.

1993, c59, s23.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.39', 0, 'sk-mental-health-act'),
('skmha-40-0', 'Saskatchewan Mental Health Services Act — s.40 Limitation', 'No prosecution for an alleged contravention of this Act shall be commenced more than two years after the date of commission of the alleged contravention.

2004, cL16.1, s58; 2014, c16, s43.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.40', 0, 'sk-mental-health-act'),
('skmha-41-0', 'Saskatchewan Mental Health Services Act — s.41 Assisting unauthorized departure', 'No person shall aid, abet, counsel or wrongfully allow an involuntary patient to depart from a mental health centre except if the patient has been authorized to depart from the mental health centre pursuant to this Act.

19848586, cM13.1, s41; 2014, c16, s44.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.41', 0, 'sk-mental-health-act'),
('skmha-42-0', 'Saskatchewan Mental Health Services Act — s.42 Offence and penalty', 'Every person who violates any provision of this Act or the regulations is guilty of an offence and liable on summary conviction to a fine of not more than $5,000, and to a further fine of not more than $500 for each day or part of a day during which the offence continues.

19848586, cM13.1, s42; 2014, c16, s45.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.42', 0, 'sk-mental-health-act'),
('skmha-43-0', 'Saskatchewan Mental Health Services Act — s.43 Regulations', 'For the purpose of carrying out the provisions of this Act according to their intent, the Lieutenant Governor in Council may make regulations:

(a) Repealed. 2014, c16, s46.

(b) Repealed. 2014, c16, s46.

(c) Repealed. 2014, c16, s46.

(d) governing the operation and inspection of mental health centres;

36 cM-13.1

MENTAL HEALTH SERVICES

(e) governing the apprehension, admission, detention, care, maintenance, treatment, transfer and discharge of patients;

(e.1) for the purposes of section 18, prescribing health professionals who may provide an opinion and a certificate with respect to whether a person is suffering from a mental disorder and requires a psychiatric examination;

(f) governing the removal of involuntary patients from mental health centres pursuant to section 29;

(g) designating special treatments which are not to be administered to involuntary patients except in accordance with certain procedures, and prescribing those procedures;

(h) Repealed. 2014, c16, s46.

(i) Repealed. 2014, c16, s46.

(j) prescribing the forms required for carrying out the provisions of this Act and the regulations;

(k) governing the granting of licences with respect to mental health approved homes and the renewal, amendment, suspension and cancellation of those licences;

(l) establishing standards for the construction, operation and maintenance of mental health approved homes;

(l.1) respecting the eligibility of, and criteria to be met by, applicants for licences for mental health approved homes;

(l.2) respecting the terms and conditions to be contained in licences for mental health approved homes;

(l.3) respecting eligibility for residence in mental health approved homes;

(l.4) respecting the accommodation, services and programs to be made available to residents of mental health approved homes;

(l.5) respecting the personnel requirements for mental health approved homes and the qualifications of persons who operate or provide services in mental health approved homes;

(l.6) establishing and protecting the rights and privileges of persons who reside in mental health approved homes;

(l.7) respecting the records to be kept by persons who operate mental health approved homes;

(l.8) respecting the confidentiality of information concerning mental health approved homes and operators of mental health approved homes;

(l.9) respecting agreements between persons who operate mental health approved homes and the provincial health authority;

(m) governing payment by the ministry for the accommodation and supervision of persons receiving services provided pursuant to this Act in mental health approved home;

MENTAL HEALTH SERVICES

37 cM-13.1

(n) prescribing the fees payable by the ministry to persons acting pursuant to this Act;

(o) governing the amount of moneys belonging to patients mental health centres that may be held in trust by those mental health centres and governing the disposition of interest earned on those moneys;', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.43', 0, 'sk-mental-health-act'),
('skmha-43-1', 'Saskatchewan Mental Health Services Act — s.43 Regulations', '(p) governing the receiving and holding in trust by a mental health centre of moneys realized from donations or bequests or moneys otherwise connected with the operation of the mental health centre, and governing the disposition of such moneys;

(q) Repealed. 2014, c16, s46.

(r) prescribing the duties and responsibilities of the director, regional directors, officers in charge, chief psychiatrists and official representatives appointed or designated pursuant to this Act and the manner in which they are to perform their duties and responsibilities;

(s) establishing standards governing the provision of mental health services;

(s.1) with respect to any matter governed by this Act:

(i) adopting, as amended from time to time or otherwise, all or any part of any code, standard or guideline;

(ii) amending for the purposes of this Act or the regulations any code, standard or guideline adopted pursuant to subclause (i);

(iii) requiring compliance with a code, standard or guideline adopted pursuant to subclause (i);

(s.2) respecting the monitoring and enforcement of standards and other requirements established pursuant to this Act or the regulations;

(s.3) respecting the appointment of persons, including persons who are not employees of the ministry, to monitor and enforce standards and other requirements established pursuant to this Act or the regulations;

(s.4) defining, enlarging or restricting the meaning of any word or expression used in this Act but not defined in this Act;

(t) generally for carrying out the provisions of this Act.

19848586, cM13.1, s43; 2014, c16, s46; 2017, cP30.3, s1115.', 'Mental Health Services Act SS 1984-85-86 c.M-13.1 (Queen''s Printer — unofficial consolidation) — Saskatchewan statute', 'https://pubsaskdev.blob.core.windows.net/pubsask-prod/142925/M13-1.pdf', 'en', 'corpus', 's.43', 1, 'sk-mental-health-act');


-- Mental Health Act CCSM c.M110 (Manitoba Queen's Printer — unofficial consolidation) — Manitoba statute — generated by scripts/ingest_legal.py
-- (mbmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'mb-mental-health-act';

delete from public.portal_knowledge where source_key = 'mb-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('mbmha-1-0', 'Manitoba Mental Health Act — s.1 Definitions', 'In this Act,

"clinical record" means the clinical record compiled and maintained in a facility respecting a patient, and includes a part of a clinical record and any document prepared for the purpose of a disposition under Part XX.1 of the Criminal Code (Canada); (« dossier médical »)

"committee" means a committee appointed under this Act; (« curateur »)

"common-law partner" means

(a) with respect to a patient,

(i) a person who, with the patient, registered a common-law relationship under section 13.1 of The Vital Statistics Act, or

(ii) a person who, not being married to the patient, cohabited with him or her in a conjugal relationship for a period of at least six months immediately before the patient''s admission to the facility, and

(b) with respect to any other person,

(i) a person who, with the other person, registered a common-law relationship under section 13.1 of The Vital Statistics Act, or

(ii) a person who, not being married to the other person, is cohabiting with him or her in a conjugal relationship and has so cohabited for a period of at least six months; (« conjoint de fait »)

"court", for the purpose of an appeal under Part 7 and in Parts 8 to 10, means the Court of King''s Bench; (« tribunal »)

"director" means the psychiatrist appointed under section 114 as Director of Psychiatric Services for the province; (« directeur »)

"enduring power of attorney" means an enduring power of attorney as defined in The Powers of Attorney Act; (« procuration durable »)

"facility" means a place designated in the regulations as a facility for the observation, assessment, diagnosis and treatment of persons who suffer from mental disorders; (« établissement »)

"family" includes a common-law partner; (« famille »)

"guardian" means the parent of a minor, or a person appointed guardian of a minor by a court of competent jurisdiction; (« tuteur »)

"incapable person" means a person for whom a committee has been appointed under section 41, 61 or 75; (« personne incapable » ou « incapable »)

"medical director" means the psychiatrist responsible for the provision and direction of psychiatric services for a facility; (« directeur médical »)

"mental disorder" means a substantial disorder of thinking, mood, perception, orientation or memory that grossly impairs judgment, behaviour, capacity to recognize reality or ability to meet the ordinary demands of life, but does not include a disorder due exclusively to an intellectual disability as defined in The Adults Living with an Intellectual Disability Act; (« troubles mentaux »)

"minister" means the member of the Executive Council charged by the Lieutenant Governor in Council with the administration of this Act; (« ministre »)', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.1', 0, 'mb-mental-health-act'),
('mbmha-1-1', 'Manitoba Mental Health Act — s.1 Definitions', '"nearest relative" means, with respect to a patient or other person,

(a) the adult person listed first in the following clauses, relatives of the whole blood being preferred to relatives of the same description of the half-blood and the elder or eldest of two or more relatives described in any clause being preferred to the other of those relatives, regardless of gender:

(i) spouse or common-law partner,

(ii) son or daughter,

(iii) father or mother,

(iv) brother or sister,

(v) grandfather or grandmother,

(vi) grandson or granddaughter,

(vii) uncle or aunt,

(viii) nephew or niece, or

(b) the Public Guardian and Trustee, if there is no nearest relative within any description in clause (a) who is apparently mentally competent and available and willing to act on the patient''s behalf; (« parent le plus proche »)

"patient" means a person who is admitted to a facility as an in-patient, or is attending as an out-patient for diagnosis or treatment; (« malade »)

"physician", except in section 69, means a physician who holds a valid certificate of practice issued by the College of Physicians and Surgeons of Manitoba under The Regulated Health Professions Act; (« médecin »)

"prescribed" means prescribed in the regulations; (Version anglaise seulement)

"proxy" means a proxy appointed in a health care directive made in accordance with The Health Care Directives Act who is available and willing to act, but does not include a proxy to the extent he or she is restricted, by the terms of the directive, from making treatment decisions that fall within the scope of this Act; (« mandataire »)

"psychiatrist" means a person registered and certified to practise under The Regulated Health Professions Act and who

(a) is certified as a specialist in psychiatry by the Royal College of Physicians and Surgeons of Canada, or

(b) has practical experience and training in the diagnosis and treatment of mental disorders that the minister accepts as an equivalent qualification for the purpose of this Act; (« psychiatre »)

"Public Guardian and Trustee" means the Public Guardian and Trustee appointed under The Public Guardian and Trustee Act; (« tuteur et curateur public »)

"qualified health professional" means

(a) a physician, or

(b) a physician assistant or clinical assistant who is authorized under the College of Physicians and Surgeons of Manitoba General Regulation, Manitoba Regulation 163/2018, to conduct an examination and apply for an involuntary psychiatric assessment of a person under section 8; (« professionnel de la santé qualifié »)', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.1', 1, 'mb-mental-health-act'),
('mbmha-1-2', 'Manitoba Mental Health Act — s.1 Definitions', '"restrain", with respect to a patient, means to place under control when necessary to prevent harm to the patient or to another person by the minimal use of such force, mechanical means or medication as is reasonable having regard to the patient''s physical and mental condition; (« mettre en contention »)

"review board" means the Mental Health Review Board established in section 49; (« Commission d''examen »)

"spouse", with respect to a patient or other person, does not include a spouse from whom the patient or other person is living separate and apart. (« conjoint »)

S.M. 2002, c. 24, s. 41; S.M. 2002, c. 48, s. 17; S.M. 2005, c. 42, s. 23; S.M. 2009, c. 15, s. 240; S.M. 2013, c. 46, s. 46; S.M. 2023, c. 19, s. 99; S.M. 2026, c. 13, s. 2.

Définitions

1 Les définitions qui suivent s''appliquent à la présente loi.

« Commission d''examen » La Commission d''examen des questions liées à la santé mentale constituée à l''article 49. ("review board")

« conjoint » Est exclu le conjoint de qui le malade ou une autre personne est séparé. ("spouse")

« conjoint de fait »

a) Personne qui, selon le cas :

(i) a fait enregistrer avec le malade une union de fait en vertu de l''article 13.1 de la Loi sur les statistiques de l''état civil,

(ii) a vécu dans une relation maritale avec le malade, sans avoir été mariée avec lui, pendant la période d''au moins six mois qui a précédé l''admission de ce dernier dans l''établissement;

b) personne qui, selon le cas :

(i) a fait enregistrer avec une autre personne une union de fait en vertu de l''article 13.1 de la Loi sur les statistiques de l''état civil,

(ii) vit depuis au moins six mois dans une relation maritale avec une autre personne sans être mariée avec elle. ("common-law partner")

« curateur » Curateur nommé sous le régime de la présente loi. ("committee")

« directeur » Le psychiatre nommé directeur des Services psychiatriques de la province en application de l''article 114. ("director")

« directeur médical » Le psychiatre responsable de la prestation et de la direction des services psychiatriques dans un établissement. ("medical director")

« dossier médical » Le dossier médical d''un malade tenu et conservé dans un établissement; la présente définition vise notamment les parties de dossiers médicaux et les documents établis en vue d''une décision visée par la partie XX.1 du Code criminel (Canada). ("clinical record")

« établissement » Lieu que les règlements désignent à titre d''établissement pour l''observation, l''évaluation et le traitement des personnes ayant des troubles mentaux ainsi que pour la détermination d''un diagnostic à leur égard. ("facility")', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.1', 2, 'mb-mental-health-act'),
('mbmha-1-3', 'Manitoba Mental Health Act — s.1 Definitions', '« famille » Fait partie de la famille le conjoint de fait. ("family")

« malade » Personne admise dans un établissement à titre de malade en consultation interne ou qui s''y présente à titre de malade en consultation externe pour que soit établi un diagnostic ou que soit donné un traitement. ("patient")

« mandataire » Personne qui est nommée dans des directives établies en vertu de la Loi sur les directives en matière de soins de santé, qui est en mesure d''agir et qui est disposée à le faire. La présente définition exclut les mandataires qui, en vertu des stipulations des directives, ne peuvent prendre des décisions liées au traitement qui relèvent de la présente loi. ("proxy")

« médecin » Sauf à l''article 69, médecin titulaire d''un certificat d''exercice en cours de validité délivré par l''Ordre des médecins et chirurgiens du Manitoba en vertu de la Loi sur les professions de la santé réglementées. ("physician")

« mettre en contention » Fait pour quelqu''un de neutraliser un malade au besoin afin d''empêcher qu''il ne s''inflige ou qu''il n''inflige à autrui un dommage en recourant le moins possible à la force, à des moyens mécaniques ou à des médicaments, selon ce qui est raisonnable eu égard à l''état physique et mental du malade. ("restrain")

« ministre » Le membre du Conseil exécutif chargé par le lieutenant-gouverneur en conseil de l''application de la présente loi. ("minister")

« parent le plus proche » S''entend, relativement à un malade ou à une autre personne :

a) de l''adulte mentionné en premier lieu dans la liste de personnes qui suit, les parents germains ayant préséance sur les parents unilatéraux de la même catégorie et l''aîné d''au moins deux des parents visés par l''un des sous-alinéas ayant préséance sur les autres sans qu''il soit tenu compte de leur sexe :

(i) conjoint ou conjoint de fait,

(ii) fils ou fille,

(iii) père ou mère,

(iv) frère ou sœur,

(v) grand-père ou grand-mère,

(vi) petit-fils ou petite-fille,

(vii) oncle ou tante,

(viii) neveu ou nièce;

b) du tuteur et curateur public, si aucune des personnes que vise l''alinéa a) n''est, en apparence, mentalement capable, en mesure d''agir au nom du malade et disposée à le faire. ("nearest relative")

« personne incapable » ou « incapable » Personne à l''égard de laquelle un curateur a été nommé sous le régime de l''article 41, 61 ou 75. ("incapable person")

« procuration durable » Procuration durable au sens de la Loi sur les procurations. ("enduring power of attorney")

« professionnel de la santé qualifié »

a) Médecin;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.1', 3, 'mb-mental-health-act'),
('mbmha-1-4', 'Manitoba Mental Health Act — s.1 Definitions', 'b) auxiliaire médical ou assistant médical qui est autorisé en vertu du Règlement général sur l''Ordre des médecins et chirurgiens du Manitoba, R.M. 163/2018, à examiner une personne et à demander l''évaluation psychiatrique obligatoire de la personne conformément à l''article 8. ("qualified health professional")

« psychiatre » Personne qui est inscrite sous le régime de la Loi sur les professions de la santé réglementées, est titulaire d''un certificat d''exercice délivré sous le régime de cette loi et qui, selon le cas :

a) est titulaire d''un certificat en psychiatrie décerné par le Collège royal des médecins et chirurgiens du Canada;

b) possède une formation et une expérience pratiques dans le domaine du diagnostic et du traitement des troubles mentaux que le ministre juge équivalentes pour l''application de la présente loi. ("psychiatrist")

« tribunal » Aux fins de l''audition de l''appel que vise la partie 7 et dans les parties 8 à 10, la Cour du Banc du Roi. ("court")

« troubles mentaux » Troubles considérables de la pensée, de l''humeur, de la perception, de l''orientation ou de la mémoire qui nuisent fortement au jugement ou au comportement ou qui affaiblissent grandement la faculté de reconnaître la réalité ou le pouvoir de faire face aux exigences normales de la vie. La présente définition exclut les troubles attribuables uniquement à une déficience intellectuelle au sens de la Loi sur les adultes ayant une déficience intellectuelle. ("mental disorder")

« tuteur » Le parent d''un mineur ou toute personne nommée tuteur d''un mineur par un tribunal compétent. ("guardian")

« tuteur et curateur public » Le tuteur et curateur public nommé en application de la Loi sur le tuteur et curateur public. ("Public Guardian and Trustee")

L.M. 2002, c. 24, art. 41; L.M. 2002, c. 48, art. 17; L.M. 2009, c. 15, art. 240; L.M. 2013, c. 46, art. 46; L.M. 2023, c. 19, art. 99; L.M. 2026, c. 13, art. 2.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.1', 4, 'mb-mental-health-act'),
('mbmha-2-0', 'Manitoba Mental Health Act — s.2 Mental competence presumed at age 16', 'In the absence of evidence to the contrary, it shall be presumed

(a) that a person who is 16 years of age or more is mentally competent to make treatment decisions and to consent for the purpose of this Act; and

(b) that a person who is under 16 years of age is not mentally competent to make treatment decisions or to consent for the purpose of this Act.

Présomption

2 Il est présumé, sauf preuve du contraire :

a) que les personnes qui ont au moins 16 ans sont mentalement capables de prendre des décisions liées au traitement et de consentir à celui-ci pour l''application de la présente loi;

b) que les personnes qui ont moins de 16 ans sont mentalement incapables de prendre des décisions liées au traitement ou de consentir à celui-ci pour l''application de la présente loi.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.2', 0, 'mb-mental-health-act'),
('mbmha-3-0', 'Manitoba Mental Health Act — s.3 Meaning of incapacity for personal care', 'For the purpose of Parts 8 and 9, a person is incapable of personal care if he or she is repeatedly or continuously unable, because of mental incapacity,

(a) to care for himself or herself; and

(b) to make reasonable decisions about matters relating to his or her person or appreciate the reasonably foreseeable consequences of a decision or lack of decision.

Incapacité relative aux soins personnels

3 Pour l''application des parties 8 et 9, une personne est incapable de s''occuper de ses soins personnels si elle ne peut, de façon répétée ou continue, en raison de son incapacité mentale :

a) prendre soin d''elle-même;

b) prendre les décisions voulues au sujet des questions qui ont trait à sa personne ou évaluer les conséquences raisonnablement prévisibles d''une décision ou d''une absence de décision.

## PART 2

VOLUNTARY ADMISSION

## PARTIE 2

ADMISSION EN CURE VOLONTAIRE

Admission as a voluntary patient

4(1) A person may be admitted to a facility as a voluntary patient if the admitting physician is of the opinion that the person is suffering from a mental disorder and needs psychiatric assessment and treatment of a kind that can be provided only in a facility.

Admission en cure volontaire

4(1) Une personne peut être admise dans un établissement à titre de malade en cure volontaire si le médecin qui l''y admet est d''avis que cette personne a des troubles mentaux et a besoin d''une évaluation et d''un traitement psychiatriques du genre pouvant uniquement être offert dans un établissement.

Consent required

4(2) To be admitted as a voluntary patient, the person must consent to the admission and must be mentally competent to do so in the opinion of the admitting physician.

Consentement obligatoire

4(2) Pour être admise à titre de malade en cure volontaire, la personne doit consentir à son admission et être mentalement capable de le faire de l''avis du médecin qui l''admet dans l''établissement.

Patient''s right to leave facility

5(1) A voluntary patient who wishes to leave a facility contrary to medical advice must first sign a request for discharge.

Droit du malade de quitter l''établissement

5(1) Le malade en cure volontaire qui désire quitter l''établissement contrairement à un avis médical signe en premier lieu une demande de congé.

Patient may be detained if danger

5(2) A person on the treatment staff of a facility may detain and, if necessary, restrain a voluntary patient requesting to be discharged, if the staff member believes on reasonable grounds that the patient

(a) is suffering from a mental disorder;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.3', 0, 'mb-mental-health-act'),
('mbmha-3-1', 'Manitoba Mental Health Act — s.3 Meaning of incapacity for personal care', '(b) because of the mental disorder, is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, if he or she leaves the facility; and

(c) needs to be examined by a qualified health professional to determine if an application for an involuntary psychiatric assessment should be made under subsection 8(1).

Détention

5(2) Un membre du personnel traitant de l''établissement peut détenir et, au besoin, mettre en contention le malade en cure volontaire qui demande son congé, s''il a des motifs raisonnables de croire que le malade se trouve dans la situation suivante :

a) il a des troubles mentaux;

b) en raison de ses troubles mentaux, il risque de s''infliger ou d''infliger à autrui un dommage grave ou de subir une détérioration mentale ou physique importante s''il quitte l''établissement;

c) il a besoin d''être examiné par un professionnel de la santé qualifié afin qu''on puisse déterminer si une demande d''évaluation psychiatrique obligatoire devrait être faite en vertu du paragraphe 8(1).

Examination within 24 hours

5(3) A patient who is detained under subsection (2) must be examined by a qualified health professional within 24 hours.

S.M. 2026, c. 13, s. 3.

Examen dans les 24 heures

5(3) Un professionnel de la santé qualifié examine dans les 24 heures le malade détenu en vertu du paragraphe (2).

L.M. 2026, c. 13, art. 3.

Change of patient''s status to involuntary

6(1) The attending physician of a voluntary patient may apply to change the patient''s status to that of an involuntary patient by completing and filing an application for an involuntary psychiatric assessment under subsection 8(1).

Cure volontaire devenant obligatoire

6(1) Le médecin traitant d''un malade en cure volontaire peut demander que le malade soit placé en cure obligatoire en remplissant et en déposant une demande d''évaluation psychiatrique obligatoire en vertu du paragraphe 8(1).

Psychiatric assessment within 72 hours

6(2) A psychiatrist shall make an assessment within 72 hours after an application is made under subsection (1). However, if the patient has already been a patient for more than 72 hours, the assessment must be made within 24 hours.

Évaluation psychiatrique dans les 72 heures

6(2) Dans les 72 heures qui suivent le dépôt de la demande, le psychiatre procède à une évaluation. Toutefois, si la personne a été admise à titre de malade depuis plus de 72 heures, l''évaluation est faite dans les 24 heures.

Certificate

6(3) If the psychiatrist making the assessment is of the opinion that the requirements for involuntary admission under subsection 17(1) are met, he or she shall complete an involuntary admission certificate and file it with the medical director.

Certificat', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.3', 1, 'mb-mental-health-act'),
('mbmha-3-2', 'Manitoba Mental Health Act — s.3 Meaning of incapacity for personal care', '6(3) S''il est d''avis que les exigences énoncées au paragraphe 17(1) sont remplies, le psychiatre qui procède à l''évaluation remplit un certificat d''admission en cure obligatoire et le dépose auprès du directeur médical.

## PART 3

INVOLUNTARY ASSESSMENT AND ADMISSION

## PARTIE 3

ÉVALUATION OBLIGATOIRE ET ADMISSION EN CURE OBLIGATOIRE', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.3', 2, 'mb-mental-health-act'),
('mbmha-7-0', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', 'A person may be admitted to a facility as an involuntary patient only in accordance with the following procedures:

1.The person must be examined by a qualified health professional under section 8, whether under the general authority of that section or in accordance with a court order under section 11 or the power of a peace officer under section 12.

2.The qualified health professional must apply for an involuntary psychiatric assessment of the person in accordance with section 8.

3.A psychiatric examination and assessment must be made of the person''s mental condition in accordance with sections 16 and 17.

4.The psychiatrist who makes the assessment must complete and file an involuntary admission certificate for the person in accordance with section 18.

S.M. 2026, c. 13, s. 4.

Modalités relatives à l''admission en cure obligatoire

7 Il n''est permis d''admettre dans un établissement une personne à titre de malade en cure obligatoire qu''en conformité avec les modalités suivantes :

1.Un professionnel de la santé qualifié procède à l''examen que vise l''article 8, sous l''autorité générale de cet article ou en conformité avec l''ordonnance que rend le tribunal en vertu de l''article 11 ou avec le pouvoir que confère à un agent de la paix l''article 12.

2.Le professionnel de la santé qualifié demande, en conformité avec l''article 8, une évaluation psychiatrique obligatoire de la personne.

3.Un examen et une évaluation psychiatriques de l''état mental de la personne ont lieu en conformité avec les articles 16 et 17.

4.Le psychiatre qui procède à l''évaluation remplit et dépose à l''égard de la personne un certificat d''admission en cure obligatoire en conformité avec l''article 18.

L.M. 2026, c. 13, art. 4.

APPLICATION FOR AN INVOLUNTARY PSYCHIATRIC ASSESSMENT

DEMANDE D''ÉVALUATION PSYCHIATRIQUE OBLIGATOIRE

Qualified health professional may apply for involuntary psychiatric assessment

8(1) When a qualified health professional examines a person and is of the opinion that he or she

(a) is suffering from a mental disorder;

(b) because of the mental disorder, is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration; and

(c) is unwilling to undergo or is not mentally competent to consent to a voluntary psychiatric assessment;

the qualified health professional may apply to the medical director of a facility for an involuntary psychiatric assessment of the person.

Demande d''évaluation psychiatrique obligatoire

8(1) Le professionnel de la santé qualifié qui examine une personne peut demander au directeur médical d''un établissement l''évaluation psychiatrique obligatoire de la personne s''il est d''avis que celle-ci :

a) a des troubles mentaux;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 0, 'mb-mental-health-act'),
('mbmha-7-1', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', 'b) risque de s''infliger ou d''infliger à autrui un dommage grave ou de subir une détérioration mentale ou physique importante en raison des troubles mentaux;

c) refuse de subir une évaluation psychiatrique volontaire ou est mentalement incapable d''y consentir.

Examination may be conducted remotely

8(1.1) Subject to the regulations, the qualified health professional may conduct an examination without being in the presence of the person being examined if an in-person examination is not reasonably practicable.

Examen à distance

8(1.1) Sous réserve des règlements, le professionnel de la santé qualifié peut examiner la personne sans être en sa présence si un examen en personne n''est pas raisonnablement possible.

Determining competence to consent

8(2) In determining whether a person is mentally competent to consent to a voluntary assessment under clause (1)⁠(c), the qualified health professional shall consider whether the person understands the nature and purpose of an assessment and whether the person''s condition affects his or her ability to appreciate the consequences of giving or withholding consent.

Détermination de la capacité de consentir

8(2) Lorsqu''il détermine si une personne est mentalement capable de consentir à l''évaluation psychiatrique volontaire mentionnée à l''alinéa (1)c), le professionnel de la santé qualifié se demande si la personne comprend la nature et le but de l''évaluation et si l''état de cette personne influe sur sa capacité d''évaluer les conséquences d''un consentement ou d''un refus de consentir.

Application within 2 days of examination

8(3) The application must be made within two days after the examination.

Délai de présentation de la demande

8(3) La demande doit être faite dans les deux jours suivant l''examen.

Content of application

8(4) The application must be in the prescribed form and must indicate

(a) that the qualified health professional personally examined the person;

(b) the date of the examination;

(c) the facts on which the qualified health professional formed the opinion that the criteria under subsection (1) are met, distinguishing the facts the qualified health professional observed from the facts communicated to him or her by others; and

(d) that the qualified health professional inquired carefully into the facts necessary to form the opinion.

S.M. 2026, c. 13, s. 6.

Contenu de la demande

8(4) La demande revêt la forme réglementaire et indique :

a) que le professionnel de la santé qualifié a personnellement examiné la personne visée;

b) la date de l''examen;

c) les faits qui ont permis au professionnel de la santé qualifié de conclure que les critères énoncés au paragraphe (1) sont remplis, tout en établissant une distinction entre les faits qu''il a observés lui-même et les faits qui lui ont été communiqués par d''autres personnes;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 1, 'mb-mental-health-act'),
('mbmha-7-2', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', 'd) que le professionnel de la santé qualifié a examiné soigneusement les faits qui lui ont permis de se former une opinion.

L.M. 2026, c. 13, art. 6.

Application authorizes detention and assessment

9(1) The application by a qualified health professional under section 8 is sufficient authority

(a) for any peace officer to take the person into custody as soon as possible, and then promptly to a hospital, all or part of which is designated as a facility;

(b) for the person to be detained, restrained and observed in a facility for not more than 72 hours; and

(c) for a psychiatrist to examine and assess the person''s mental condition to determine whether involuntary admission is necessary under section 17.

Autorisation suffisante

9(1) La demande mentionnée à l''article 8 :

a) permet à un agent de la paix d''appréhender la personne dès que possible et de l''amener rapidement dans un hôpital qui est, en tout ou en partie, désigné à titre d''établissement;

b) permet la détention, la contention et l''observation de la personne dans un établissement pendant une période maximale de 72 heures;

c) permet à un psychiatre d''examiner et d''évaluer l''état mental de la personne afin de déterminer si est nécessaire l''admission en cure obligatoire prévue à l''article 17.

Application valid for 7 days

9(2) The authority to take a person into custody under clause (1)⁠(a) expires at the end of the seventh day after the day the qualified health professional signs the application.

S.M. 2026, c. 13, s. 7.

Période de validité de la demande

9(2) Le pouvoir prévu à l''alinéa (1)a) s''éteint à la fin du septième jour suivant la signature de la demande.

COURT ORDER FOR AN INVOLUNTARY EXAMINATION

ORDONNANCE D''EXAMEN OBLIGATOIRE

Justice may order examination

10(1) Any person may apply to a justice for an order that another person be examined involuntarily by a qualified health professional.

Requête en vue d''un examen obligatoire

10(1) Toute personne peut demander à un juge de rendre une ordonnance obligeant une autre personne à être examinée par un professionnel de la santé qualifié.

Reasons

10(2) The application must be made in writing, under oath, and must state reasons for the request.

Motifs

10(2) La requête est faite par écrit et sous serment et précise les motifs qui l''appuient.

Procedure

10(3) The justice shall consider the application as well as the evidence of any witnesses, and may do so without notice to the person named in the application.

S.M. 2026, c. 13, s. 9.

Procédure

10(3) Le juge étudie la requête de même que les dépositions des témoins; il peut le faire sans donner d''avis à la personne nommée dans la requête.

L.M. 2026, c. 13, art. 9.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 2, 'mb-mental-health-act'),
('mbmha-7-3', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', 'Order for an involuntary examination

11(1) After considering an application made under section 10 and the evidence of any witnesses, the justice may issue an order that the person named in it be examined involuntarily by a qualified health professional, if the justice believes on reasonable grounds that the person

(a) is apparently suffering from a mental disorder;

(b) because of the mental disorder, is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration;

(c) needs to be examined to determine whether the person should undergo a psychiatric assessment; and

(d) refuses to be examined.

Ordonnance d''examen obligatoire

11(1) Après avoir étudié la requête que vise l''article 10 et les dépositions des témoins, le juge peut rendre une ordonnance obligeant la personne qui y est nommée à être examinée par un professionnel de la santé qualifié s''il a des motifs raisonnables de croire que cette personne :

a) a, en apparence, des troubles mentaux;

b) risque de s''infliger ou d''infliger à autrui un dommage grave ou de subir une détérioration mentale ou physique importante en raison des troubles mentaux;

c) a besoin d''un examen afin qu''on détermine si elle doit subir une évaluation psychiatrique;

d) refuse l''examen.

Order to take into custody

11(2) An order under this section

(a) may be directed to an individual peace officer or to all peace officers of the area in which the justice has jurisdiction; and

(b) is authority for a peace officer to take the person named in the order into custody as soon as possible, and then promptly to a place where the person may be detained and examined involuntarily by a qualified health professional.

Ordonnance

11(2) L''ordonnance que vise le présent article :

a) peut être adressée à un agent de la paix désigné ou à tous les agents de la paix de la localité dans laquelle le juge a compétence;

b) permet à un agent de la paix d''appréhender dès que possible la personne qui y est nommée et de l''amener rapidement dans un lieu où elle peut être détenue et peut subir un examen obligatoire.

Order valid for 7 days

11(3) An order under this section expires at the end of the seventh day after the day it is made.

S.M. 2026, c. 13, s. 10.

Période de validité de l''ordonnance

11(3) L''ordonnance que vise le présent article cesse d''avoir effet à la fin du septième jour suivant celui où elle est rendue.

L.M. 2026, c. 13, art. 10.

PEACE OFFICER''S POWER TO TAKE INTO CUSTODY

POUVOIR D''ARRESTATION CONFÉRÉ AUX AGENTS DE LA PAIX

Peace officer''s power to take into custody', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 3, 'mb-mental-health-act'),
('mbmha-7-4', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', '12(1) A peace officer may take a person into custody and then promptly to a place to be examined involuntarily by a qualified health professional if

(a) the peace officer believes on reasonable grounds that the person

(i) has threatened or attempted to cause bodily harm to himself or herself,

(ii) has behaved violently towards another person or caused another person to fear bodily harm from him or her, or

(iii) has shown a lack of competence to care for himself or herself;

(b) the peace officer is of the opinion that the person is apparently suffering from a mental disorder of a nature that will likely result in serious harm to the person or to another person, or in the person''s substantial mental or physical deterioration; and

(c) the urgency of the situation does not allow for an order for an examination under section 11.

Arrestation

12(1) Tout agent de la paix peut appréhender une personne et l''amener rapidement dans un lieu pour qu''elle subisse un examen obligatoire, si les conditions suivantes sont réunies :

a) l''agent de la paix croit pour des motifs raisonnables que la personne, selon le cas :

(i) a menacé ou a tenté de s''infliger des blessures corporelles,

(ii) a agi de façon violente envers autrui ou a fait craindre à une autre personne qu''elle lui inflige des blessures corporelles,

(iii) a démontré qu''elle est incapable de prendre soin d''elle-même;

b) l''agent de la paix est d''avis que la personne paraît avoir des troubles mentaux de nature à entraîner, selon toute vraisemblance, un dommage grave pour elle-même ou pour autrui ou une détérioration mentale ou physique importante chez elle;

c) l''urgence de la situation ne permet pas l''obtention de l''ordonnance que vise l''article 11.

Reasonable measures

12(2) A peace officer may take any reasonable measures when acting under this section or section 9 or 11 or subsection 44(1) or 48(2), including entering any premises to take the person into custody.

S.M. 2026, c. 13, s. 11.

Mesures voulues

12(2) L''agent de la paix peut prendre toutes les mesures voulues lorsqu''il agit dans le cadre du présent article, de l''article 9 ou 11 ou du paragraphe 44(1) ou 48(2); il peut notamment pénétrer dans des lieux afin d''appréhender la personne.

L.M. 2026, c. 13, art. 11.

GENERAL REQUIREMENTS FOR INVOLUNTARY EXAMINATIONS AND ASSESSMENTS

EXIGENCES GÉNÉRALES APPLICABLES AUX EXAMENS ET AUX ÉVALUATIONS OBLIGATOIRES

Examination within 24 hours

13(1) A person who is taken into custody for an involuntary examination under section 11 or 12 must be examined as soon as reasonably possible, but not later than 24 hours after the person arrives at the place of examination.

Moment de l''examen', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 4, 'mb-mental-health-act'),
('mbmha-7-5', 'Manitoba Mental Health Act — s.7 Description of involuntary admission procedures', '13(1) La personne qui est appréhendée afin de subir l''examen obligatoire visé par l''article 11 ou 12 est examinée dès que possible, mais au plus tard dans les 24 heures suivant son arrivée au lieu de l''examen.

Place of examination

13(2) When practicable, the examination must take place in an appropriate health care setting.

S.M. 2026, c. 13, s. 12.

Lieu de l''examen

13(2) Si cela est possible au point de vue pratique, l''examen est fait dans un endroit approprié pour l''administration de soins de santé.

L.M. 2026, c. 13, art. 12.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.7', 5, 'mb-mental-health-act'),
('mbmha-14-0', 'Manitoba Mental Health Act — s.14 Peace officer''s duty to inform patient about examination', 'A peace officer who takes a person into custody for an involuntary examination under section 11 or 12 or an involuntary psychiatric assessment under section 9 shall promptly inform the person in writing as to

(a) where the person is being taken;

(b) that the person is being taken for an involuntary examination or psychiatric assessment and the reason why; and

(c) the person''s right to retain and instruct counsel.

S.M. 2026, c. 13, s. 12.

Obligation d''informer

14 L''agent de la paix qui appréhende une personne afin qu''elle subisse un examen obligatoire en vertu de l''article 11 ou 12 ou une évaluation psychiatrique obligatoire en vertu de l''article 9 l''informe rapidement par écrit :

a) du lieu où elle est amenée;

b) du fait qu''elle y est amenée afin de subir un examen obligatoire ou une évaluation psychiatrique obligatoire, et des raisons qui motivent cet examen ou cette évaluation;

c) de son droit d''avoir recours aux services d''un avocat.

L.M. 2026, c. 13, art. 12.

Peace officer''s duty during examination

15(1) A peace officer who takes a person into custody for an involuntary examination under section 11 or 12 or an involuntary psychiatric assessment under section 9 shall remain with the person and retain custody of them, or arrange for another peace officer or a qualified person to do so, until the examination or assessment is completed or the person is admitted to the facility.

Obligation de l''agent de la paix pendant l''examen

15(1) L''agent de la paix qui appréhende une personne afin qu''elle subisse un examen obligatoire en vertu de l''article 11 ou 12 ou une évaluation psychiatrique obligatoire en vertu de l''article 9 demeure avec la personne et conserve la garde de celle-ci, ou prend des mesures pour qu''un autre agent de la paix ou une personne compétente le fasse, jusqu''à ce que l''examen ou l''évaluation soit terminé ou que la personne soit admise dans l''établissement.

Exception

15(2) Subsection (1) does not apply if the qualified health professional conducting the examination or assessment advises the peace officer that continuing custody is not required.

Exception

15(2) Le paragraphe (1) ne s''applique pas si le professionnel de la santé qualifié qui procède à l''examen ou à l''évaluation avise l''agent de la paix que la garde continue de la personne n''est pas nécessaire.

Duty to return person

15(3) When a peace officer takes a person to a facility or other place for an involuntary examination under section 11 or 12 or an involuntary psychiatric assessment under section 9 and

(a) the qualified health professional does not apply for an involuntary psychiatric assessment of the person; or

(b) the person is not admitted to the facility;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.14', 0, 'mb-mental-health-act'),
('mbmha-14-1', 'Manitoba Mental Health Act — s.14 Peace officer''s duty to inform patient about examination', 'the peace officer shall, if practicable, arrange for the person to be returned to the place from which he or she was taken, or to another appropriate place.

Obligation de ramener la personne

15(3) S''il amène une personne dans un lieu, notamment dans un établissement, afin qu''elle subisse un examen obligatoire en vertu de l''article 11 ou 12 ou une évaluation psychiatrique obligatoire en vertu de l''article 9 et que le professionnel de la santé qualifié ne demande pas l''évaluation psychiatrique obligatoire de la personne ou que la personne ne soit pas admise dans l''établissement, l''agent de la paix prend, si cela est possible au point de vue pratique, des dispositions pour son retour au lieu où elle a été appréhendée ou à un autre endroit approprié.

Definition: "qualified person"

15(4) In this section, "qualified person" means a person who holds a position specified in the regulations or who has received training specified in the regulations.

S.M. 2016, c. 8, s. 2; S.M. 2026, c. 13, s. 13.

Définition — personne compétente

15(4) Dans le présent article, « personne compétente » s''entend d''une personne qui occupe un poste désigné par règlement ou qui a reçu une formation réglementaire.

L.M. 2016, c. 8, art. 2; L.M. 2026, c. 13, art. 13.

INVOLUNTARY PSYCHIATRIC ASSESSMENT AND ADMISSION

ÉVALUATION PSYCHIATRIQUE OBLIGATOIRE ET ADMISSION EN CURE OBLIGATOIRE

Involuntary psychiatric assessment

16(1) A medical director who receives an application under subsection 8(1) for an involuntary psychiatric assessment of a person shall ensure that a psychiatrist examines the person and assesses his or her mental condition.

Évaluation psychiatrique obligatoire

16(1) Le directeur médical qui reçoit la demande prévue au paragraphe 8(1) en vue de l''évaluation psychiatrique obligatoire d''une personne fait en sorte qu''un psychiatre examine cette personne et évalue son état mental.

Psychiatrist who applies cannot certify

16(2) If a psychiatrist applies for an involuntary psychiatric assessment of a person under subsection 8(1), the same psychiatrist must not conduct the involuntary psychiatric assessment of the person.

Exclusion du psychiatre à l''origine de la demande

16(2) Le psychiatre qui demande l''évaluation psychiatrique obligatoire d''une personne en vertu du paragraphe 8(1) ne peut effectuer l''évaluation lui-même.

Examination may be conducted remotely

16(2.1) Subject to the regulations, the psychiatrist may conduct an examination without being in the presence of the person being examined if an in-person examination is not reasonably practicable.

Évaluation à distance

16(2.1) Sous réserve des règlements, un psychiatre peut examiner la personne sans être en sa présence si un examen en personne n''est pas raisonnablement possible.

Duty of psychiatrist to admit or release

16(3) After examining the person and assessing his or her mental condition, the psychiatrist shall do one of the following:', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.14', 1, 'mb-mental-health-act'),
('mbmha-14-2', 'Manitoba Mental Health Act — s.14 Peace officer''s duty to inform patient about examination', '(a) admit the person to the facility as a voluntary patient under Part 2;

(b) admit the person to the facility as an involuntary patient under section 17;

(c) release the person under section 20.

S.M. 2026, c. 13, s. 14.

Obligation du psychiatre

16(3) Après avoir examiné la personne et avoir évalué son état mental, le psychiatre prend l''une des mesures suivantes :

a) il admet la personne dans l''établissement à titre de malade en cure volontaire en vertu de la partie 2;

b) il admet la personne dans l''établissement à titre de malade en cure obligatoire en vertu de l''article 17;

c) il libère la personne en application de l''article 20.

L.M. 2026, c. 13, art. 14.

Requirements for involuntary admission

17(1) After examining a person for whom an application has been made under subsection 8(1) and assessing his or her mental condition, the psychiatrist may admit the person to the facility as an involuntary patient if he or she is of the opinion that the person

(a) is suffering from a mental disorder;

(b) because of the mental disorder,

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration if not detained in a facility, and

(ii) needs continuing treatment that can reasonably be provided only in a facility; and

(c) cannot be admitted as a voluntary patient because he or she refuses or is not mentally competent to consent to a voluntary admission.

Exigences applicables à l''admission en cure obligatoire

17(1) Après avoir examiné la personne ayant fait l''objet de la demande que vise le paragraphe 8(1) et avoir évalué son état mental, le psychiatre peut admettre la personne dans l''établissement à titre de malade en cure obligatoire s''il est d''avis que celle-ci :

a) a des troubles mentaux;

b) en raison des troubles mentaux :

(i) risque de s''infliger ou d''infliger à autrui un dommage grave ou de subir une détérioration mentale ou physique importante si elle n''est pas détenue dans un établissement,

(ii) a besoin d''un traitement suivi qui ne peut raisonnablement être administré que dans un établissement;

c) ne peut être admise à titre de malade en cure volontaire pour le motif qu''elle refuse de consentir à son admission en cure volontaire ou est mentalement incapable d''y consentir.

Determining competence to consent

17(2) In determining whether a person is mentally competent to consent to a voluntary admission under clause (1)⁠(c), the psychiatrist shall consider whether the person understands the nature and purpose of admission and whether the person''s condition affects his or her ability to appreciate the consequences of giving or withholding consent.

Détermination de la capacité de consentir', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.14', 2, 'mb-mental-health-act'),
('mbmha-14-3', 'Manitoba Mental Health Act — s.14 Peace officer''s duty to inform patient about examination', '17(2) Lorsqu''il détermine si une personne est mentalement capable de consentir à son admission en cure volontaire en vertu de l''alinéa (1)c), le psychiatre se demande si la personne comprend la nature et le but de l''admission et si l''état de cette personne influe sur sa capacité d''évaluer les conséquences d''un consentement ou d''un refus de consentir.

Involuntary admission certificate

18(1) A psychiatrist who admits a person to a facility as an involuntary patient shall complete an involuntary admission certificate in the prescribed form and file it with the medical director.

Certificat d''admission en cure obligatoire

18(1) Le psychiatre qui admet une personne dans un établissement à titre de malade en cure obligatoire remplit et dépose auprès du directeur médical le certificat réglementaire d''admission en cure obligatoire.

Content of certificate

18(2) An involuntary admission certificate must indicate

(a) that the psychiatrist personally examined the person;

(b) the date or dates of the examination;

(c) the psychiatrist''s diagnosis or provisional diagnosis of the person''s mental disorder;

(d) the facts on which the psychiatrist formed the opinion that the criteria under subsection 17(1) are met, distinguishing the facts the psychiatrist observed from the facts communicated to him or her by others; and

(e) that the psychiatrist inquired carefully into the facts necessary to form the opinion.

Contenu du certificat

18(2) Le certificat d''admission en cure obligatoire indique :

a) que le psychiatre a personnellement examiné la personne;

b) la ou les dates de l''examen;

c) le diagnostic, même provisoire, du psychiatre relativement aux troubles mentaux de la personne;

d) les faits qui ont permis au psychiatre de conclure que les critères énoncés au paragraphe 17(1) sont remplis, tout en établissant une distinction entre les faits qu''il a observés lui-même et les faits qui lui ont été communiqués par d''autres personnes;

e) que le psychiatre a examiné soigneusement les faits qui lui ont permis de se former une opinion.

Medical director to examine certificate

18(3) Promptly after an involuntary admission certificate is filed, the medical director shall ensure that it has been completed in accordance with this Act.

Examen du certificat

18(3) Une fois que le certificat d''admission en cure obligatoire est déposé, le directeur médical s''assure rapidement qu''il a été rempli en conformité avec la présente loi.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.14', 3, 'mb-mental-health-act'),
('mbmha-19-0', 'Manitoba Mental Health Act — s.19 Duration of involuntary admission certificate — 21 days', 'An involuntary admission certificate is authority to detain, restrain, observe, examine and treat an involuntary patient in a facility for not more than 21 days from the date of the certificate.

Période de validité du certificat

19 Le certificat d''admission en cure obligatoire permet de détenir, de mettre en contention, d''observer, d''examiner et de traiter un malade en cure obligatoire dans un établissement pendant une période maximale de 21 jours à compter de la date qu''il porte.

Release if admission requirements not met

20(1) A psychiatrist shall release a person for whom an application has been made under subsection 8(1) if, after examining the person and assessing his or her mental condition, the psychiatrist is of the opinion that neither the requirements for voluntary admission under section 4 nor the requirements for involuntary admission under subsection 17(1) are met.

Libération obligatoire

20(1) Le psychiatre libère la personne qui a fait l''objet de la demande que vise le paragraphe 8(1) si, après l''avoir examinée et avoir évalué son état mental, il est d''avis que ni les exigences énoncées à l''article 4 ni celles prévues au paragraphe 17(1) ne sont remplies.

Release after 72 hours

20(2) A person must be released within 72 hours of being first detained in the facility unless, within that time, he or she is admitted as a patient.

Libération après 72 heures

20(2) La personne doit être libérée dans les 72 heures suivant le début de sa détention dans l''établissement sauf si, au cours de cette période, elle est admise à titre de malade.

Detention under another law

20(3) Release under this section is subject to any detention lawfully authorized otherwise than under this Act.

Détention sous le régime d''une autre loi

20(3) La libération prévue au présent article est assujettie à toute détention légalement autorisée autrement qu''en vertu de la présente loi.

RENEWAL CERTIFICATE

CERTIFICAT DE RENOUVELLEMENT

Renewal certificate

21(1) Shortly before an involuntary admission certificate or any renewal certificate expires, the attending psychiatrist shall examine the patient and assess his or her mental condition to determine if the requirements for involuntary admission under subsection 17(1) continue to be met. If so, the psychiatrist may renew the patient''s status as an involuntary patient by completing a renewal certificate.

Certificat de renouvellement

21(1) Peu de temps avant l''expiration du certificat d''admission en cure obligatoire ou de tout certificat de renouvellement, le psychiatre traitant examine le malade et évalue son état mental afin de déterminer si les exigences énoncées au paragraphe 17(1) continuent d''être remplies. Dans l''affirmative, le psychiatre peut renouveler le statut du malade en cure obligatoire en remplissant un certificat de renouvellement.

Examination may be conducted remotely', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.19', 0, 'mb-mental-health-act'),
('mbmha-19-1', 'Manitoba Mental Health Act — s.19 Duration of involuntary admission certificate — 21 days', '21(1.1) Subject to the regulations, the psychiatrist may conduct an examination without being in the presence of the patient being examined if an in-person examination is not reasonably practicable.

Évaluation à distance

21(1.1) Sous réserve des règlements, le psychiatre peut examiner le malade sans être en sa présence si un examen en personne n''est pas raisonnablement possible.

Content of certificate

21(2) A renewal certificate must be filed with the medical director and must contain the same information as an involuntary admission certificate under subsection 18(2).

Contenu du certificat

21(2) Le certificat de renouvellement est déposé auprès du directeur médical et contient les mêmes renseignements que le certificat d''admission en cure obligatoire visé par le paragraphe 18(2).

Duty of medical director

21(3) Promptly after a renewal certificate is filed, the medical director shall ensure that it has been completed in accordance with this Act.

Obligation du directeur médical

21(3) Une fois que le certificat de renouvellement est déposé, le directeur médical s''assure rapidement qu''il a été rempli en conformité avec la présente loi.

Duration of renewal certificate — 3 months

21(4) A renewal certificate is authority to continue to detain, restrain, observe, examine and treat an involuntary patient in a facility for not more than three months from the date of the certificate, and each subsequent renewal certificate is authority for a further period of not more than three months.

Période de validité du certificat de renouvellement

21(4) Le certificat de renouvellement et les certificats de renouvellement subséquents permettent de continuer de détenir, de mettre en contention, d''observer, d''examiner et de traiter un malade en cure obligatoire dans un établissement pendant des périodes maximales de trois mois à compter de la date qu''ils portent.

Patient''s status if no renewal certificate issued

21(5) A psychiatrist who assesses a patient under subsection (1) and does not renew the patient''s status as an involuntary patient shall promptly inform the patient that he or she is now a voluntary patient.

S.M. 2026, c. 13, s. 15.

Absence de certificat de renouvellement

21(5) Le psychiatre qui évalue un malade en application du paragraphe (1) et qui ne renouvelle pas le statut de celui-ci à titre de malade en cure obligatoire l''informe rapidement du fait qu''il est dorénavant un malade en cure volontaire.

L.M. 2026, c. 13, art. 15.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.19', 1, 'mb-mental-health-act'),
('mbmha-22-0', 'Manitoba Mental Health Act — s.22 Patient''s status on expiry of involuntary admission certificate', 'An involuntary patient whose authorized period of detention under an involuntary admission certificate or a renewal certificate has expired is deemed to be a voluntary patient.

Conséquences de l''expiration du certificat

22 Le malade en cure obligatoire dont a pris fin la période de détention autorisée par un certificat d''admission en cure obligatoire ou un certificat de renouvellement est réputé être un malade en cure volontaire.

CHANGE OF PATIENT''S STATUS TO VOLUNTARY

CURE OBLIGATOIRE DEVENANT UNE CURE VOLONTAIRE

Change of status of involuntary patient to voluntary

23(1) The attending physician of an involuntary patient shall change the patient''s status to that of a voluntary patient if at any time he or she is of the opinion that the requirements for involuntary admission under subsection 17(1) are no longer met but the requirements for voluntary admission under section 4 are met.

Cure obligatoire devenant une cure volontaire

23(1) Le médecin traitant d''un malade en cure obligatoire le place en cure volontaire s''il est d''avis que les exigences énoncées au paragraphe 17(1) ne sont plus remplies, mais que celles prévues à l''article 4 le sont.

Change of status certificate

23(2) The attending physician referred to in subsection (1) shall complete and file a certificate of change of status with the medical director, who shall ensure that the patient is promptly informed of the change.

Certificat de changement de statut

23(2) Le médecin traitant remplit et dépose un certificat de changement de statut auprès du directeur médical; celui-ci fait en sorte que le malade soit rapidement informé du changement.

CRIMINAL CODE ADMISSION

ADMISSION EN VERTU DU CODE CRIMINEL

Admission under the Criminal Code

24(1) A person admitted to a hospital under Part XX.1 (Mental Disorder) of the Criminal Code (Canada) is deemed to be an involuntary patient, and while detained under that Part is subject to the provisions of this Act that concern involuntary patients, except that, notwithstanding any other provision of this Act,

(a) the provisions respecting the status of a patient do not apply to the person; and

(b) the person may leave or be discharged from the hospital only in accordance with Part XX.1 of the Criminal Code (Canada).

Admission en vertu du Code criminel

24(1) La personne admise dans un hôpital en vertu de la partie XX.1 du Code criminel (Canada) est réputée être un malade en cure obligatoire. Pendant sa détention en vertu de cette partie, elle est assujettie aux dispositions de la présente loi relatives à ce genre de cure. Toutefois, malgré les autres dispositions de la présente loi :

a) les dispositions concernant le statut du malade ne s''appliquent pas à la personne;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.22', 0, 'mb-mental-health-act'),
('mbmha-22-1', 'Manitoba Mental Health Act — s.22 Patient''s status on expiry of involuntary admission certificate', 'b) la personne ne peut quitter l''hôpital ou obtenir son congé de celui-ci qu''en conformité avec la partie XX.1 du Code criminel (Canada).

When detention expires under the Criminal Code

24(2) Shortly before a person''s detention under Part XX.1 of the Criminal Code (Canada) expires, a psychiatrist on the staff of a facility may examine the person and assess his or her mental condition and may, if the requirements for involuntary admission under subsection 17(1) are met, admit the person to the facility as an involuntary patient in accordance with that subsection.

Fin de la détention

24(2) Peu de temps avant la fin de la détention d''une personne en vertu de la partie XX.1 du Code criminel (Canada), un psychiatre qui fait partie du personnel d''un établissement peut procéder à l''examen de la personne et évaluer son état mental. Si les exigences énoncées au paragraphe 17(1) sont remplies, il peut admettre la personne dans l''établissement à titre de malade en cure obligatoire en conformité avec ce paragraphe.

Definition of "hospital"

24(3) In this section, "hospital" means a hospital as defined in section 672.1 of the Criminal Code (Canada).

Définition de « hôpital »

24(3) Dans le présent article, « hôpital » s''entend au sens de l''article 672.1 du Code criminel (Canada).

TRANSFER FROM A CORRECTIONAL FACILITY

TRANSFERT DES DÉTENUS D''UN ÉTABLISSEMENT CORRECTIONNEL

Transfer from correctional facility

25(1) When, in the opinion of a physician, a person confined in a correctional facility and charged with or convicted of an offence is mentally disordered, the director may have the person admitted to a facility for observation, assessment, diagnosis and treatment. The person must not be discharged from the facility or returned to the correctional facility unless, in the opinion of the director or the medical director, he or she is fit to be discharged or returned.

Transfert des détenus d''un établissement correctionnel

25(1) Le directeur peut faire admettre dans un établissement la personne qui est incarcérée dans un établissement correctionnel et qui est accusée ou déclarée coupable d''une infraction, pour l''observation, l''évaluation et le traitement de cette personne ou la détermination d''un diagnostic à son égard, si, de l''avis d''un médecin, elle a des troubles mentaux. Cette personne ne peut obtenir son congé de l''établissement ou retourner dans l''établissement correctionnel que si, de l''avis du directeur ou du directeur médical, elle est en état d''obtenir son congé ou de retourner dans l''établissement correctionnel.

No discharge of prisoner

25(2) Except to return a patient to a correctional facility, nothing in this section authorizes the discharge of a patient who is imprisoned for an offence and whose sentence has not expired.

Libération des prisonniers', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.22', 1, 'mb-mental-health-act'),
('mbmha-22-2', 'Manitoba Mental Health Act — s.22 Patient''s status on expiry of involuntary admission certificate', '25(2) Le présent article n''autorise la libération ou mise en congé d''un malade qui a été emprisonné pour la perpétration d''une infraction et dont la peine n''est pas terminée qu''aux fins de son retour dans un établissement correctionnel.

## PART 4

TREATMENT DECISIONS

## PARTIE 4

DÉCISIONS LIÉES AU TRAITEMENT

PATIENT''S RIGHT TO MAKE TREATMENT DECISIONS

DROIT DU MALADE DE PRENDRE DES DÉCISIONS LIÉES AU TRAITEMENT', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.22', 2, 'mb-mental-health-act'),
('mbmha-26-0', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', 'Except as provided in this Act, a patient of a facility has the right to consent to or refuse psychiatric and other medical treatment.

Droit de refuser le traitement

26 Sauf disposition contraire de la présente loi, les malades d''un établissement ont le droit d''accepter ou de refuser un traitement médical, notamment un traitement psychiatrique.

DETERMINING COMPETENCE

DÉTERMINATION DE LA CAPACITÉ

Competence to make treatment decisions

27(1) As soon as reasonably possible after a patient is admitted to a facility, the attending physician shall determine whether the patient is mentally competent to make treatment decisions.

Capacité de prendre des décisions liées au traitement

27(1) Dès que possible après l''admission d''un malade dans un établissement, le médecin traitant détermine s''il est mentalement capable de prendre des décisions liées au traitement.

Determining competence

27(2) In determining a patient''s mental competence to make treatment decisions, the attending physician shall consider

(a) whether the patient understands

(i) the condition for which the treatment is proposed,

(ii) the nature and purpose of the treatment,

(iii) the risks and benefits involved in undergoing the treatment, and

(iv) the risks and benefits involved in not undergoing the treatment; and

(b) whether the patient''s mental condition affects his or her ability to appreciate the consequences of making a treatment decision.

Détermination de la capacité du malade

27(2) Afin de déterminer si un malade est mentalement capable de prendre des décisions liées au traitement, le médecin traitant se demande à la fois :

a) si le malade comprend :

(i) l''état pour lequel le traitement est proposé,

(ii) la nature et le but du traitement,

(iii) les risques et les avantages découlant de l''administration du traitement,

(iv) les risques et les avantages découlant du défaut d''administrer le traitement;

b) si l''état mental du malade influe sur sa capacité d''évaluer les conséquences que comporte la prise d''une décision liée au traitement.

Certificate of incompetence

27(3) A physician who is of the opinion that a patient is not mentally competent to make treatment decisions shall complete a certificate to that effect, with reasons for the opinion, and file it with the medical director.

Certificat

27(3) Le médecin qui est d''avis qu''un malade est mentalement incapable de prendre des décisions liées au traitement remplit et dépose auprès du directeur médical un certificat en ce sens, lequel certificat expose ses motifs.

Notice', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 0, 'mb-mental-health-act'),
('mbmha-26-1', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '27(4) On receiving a certificate under subsection (3), the medical director shall, if satisfied that the physician''s opinion is supported by the reasons given, send a copy to the patient and the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) and inform them, in writing, of the right to apply to the review board for a review of the physician''s opinion.

Avis

27(4) S''il est convaincu que les motifs donnés appuient l''avis du médecin, le directeur médical doit, dès réception du certificat, en envoyer une copie au malade et à la personne autorisée à prendre en son nom des décisions liées au traitement en vertu du paragraphe 28(1) et les informer par écrit de leur droit de demander à la Commission d''examen de se pencher sur l''avis du médecin.

Review of certificate

27(5) After a certificate is filed under subsection (3), the attending physician shall periodically review the patient''s condition to determine if the patient has regained the mental competence to make treatment decisions. If so, the physician shall file with the medical director a statement of his or her opinion, with reasons, that the patient has regained the competence to make treatment decisions.

Examen périodique de l''état du malade

27(5) Après le dépôt d''un certificat en application du paragraphe (3), le médecin traitant évalue périodiquement l''état du malade afin de déterminer si celui-ci a retrouvé la capacité mentale de prendre des décisions liées au traitement; dans l''affirmative, il dépose auprès du directeur médical une déclaration contenant son avis motivé.

Notice

27(6) On receiving a statement under subsection (5), the medical director shall, if satisfied that the physician''s opinion is supported by the reasons given, cancel the certificate and notify the patient and the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) of the cancellation.

Avis

27(6) S''il est convaincu que les motifs donnés appuient l''avis du médecin, le directeur médical doit, dès réception de la déclaration, annuler le certificat et en aviser le malade et la personne autorisée à prendre au nom de celui-ci des décisions liées au traitement en vertu du paragraphe 28(1).

Duration of certificate

27(7) A certificate under this section continues in effect until it is cancelled under this section or under Part 7, or until the patient is discharged.

Durée du certificat

27(7) Le certificat demeure en vigueur jusqu''à ce qu''il soit annulé en application du présent article ou de la partie 7 ou jusqu''à ce que le malade obtienne son congé.

TREATMENT DECISIONS BY OTHERS

DÉCISIONS LIÉES AU TRAITEMENT PRISES PAR AUTRUI

Treatment decisions by others', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 1, 'mb-mental-health-act'),
('mbmha-26-2', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '28(1) If a patient is not mentally competent to make treatment decisions, treatment decisions may be made on the patient''s behalf by

(a) the patient''s proxy;

(b) if there is no proxy, the patient''s committee of both property and personal care appointed under subsection 75(2);

(c) if there is no proxy or committee of both property and personal care, the patient''s nearest relative; or

(d) if the patient is a minor, the patient''s guardian.

Décisions liées au traitement prises par autrui

28(1) Les décisions liées au traitement peuvent être prises, au nom du malade qui est mentalement incapable de prendre ces décisions, par :

a) le mandataire du malade;

b) le curateur à l''égard des biens et des soins personnels du malade nommé en vertu du paragraphe 75(2), en l''absence de mandataire;

c) le parent le plus proche du malade, en l''absence de mandataire et de curateur à l''égard des biens et des soins personnels;

d) le tuteur du malade, si celui-ci est mineur.

Person must be available and willing

28(2) To make a treatment decision on a patient''s behalf, a person referred to in subsection (1) must be apparently mentally competent and available and willing to make the decision.

Qualités requises

28(2) Afin de prendre au nom du malade une décision liée au traitement, la personne que vise le paragraphe (1) doit être mentalement capable, en apparence, de prendre la décision, en mesure de la prendre et disposée à le faire.

Requirements for nearest relative

28(3) A patient''s nearest relative, other than the Public Guardian and Trustee, shall not make treatment decisions on the patient''s behalf under subsection (1) unless he or she

(a) has been in personal contact with the patient within the previous 12 months;

(b) is willing to assume the responsibility for making treatment decisions; and

(c) makes a statement certifying his or her relationship to the patient and the facts mentioned in clauses (a) and (b).

Conditions

28(3) Le paragraphe (1) n''autorise le parent le plus proche du malade, à l''exclusion du tuteur et curateur public, à prendre en son nom des décisions liées au traitement que s''il remplit les conditions suivantes :

a) il a été en contact personnel avec le malade dans les 12 mois précédents;

b) il est disposé à assumer la responsabilité des décisions liées au traitement;

c) il fait une déclaration attestant ses liens avec le malade ainsi que les faits énoncés aux alinéas a) et b).

Decisions on patient''s behalf

28(4) A person who makes treatment decisions on a patient''s behalf under subsection (1) shall do so

(a) in accordance with the patient''s wishes, if the person knows that the patient expressed such wishes when apparently mentally competent; or', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 2, 'mb-mental-health-act'),
('mbmha-26-3', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(b) in accordance with what the person believes to be the patient''s best interests if

(i) the person has no knowledge of the patient''s expressed wishes, or

(ii) following the patient''s expressed wishes would endanger the physical or mental health or the safety of the patient or another person.

Décisions prises au nom du malade

28(4) La personne qui prend au nom du malade des décisions liées au traitement en vertu du paragraphe (1) le fait conformément, selon le cas :

a) aux volontés du malade, si elle sait que ce dernier a exprimé ses volontés lorsqu''il était mentalement capable en apparence;

b) à ce qu''elle croit être dans l''intérêt véritable du malade si :

(i) elle ne connaît pas les volontés que le malade a exprimées,

(ii) le fait de suivre les volontés que le malade a exprimées compromettrait la santé physique ou mentale ou la sécurité du malade ou d''autrui.

Determining best interests

28(5) In determining the patient''s best interests regarding treatment, a person referred to in subsection (1) shall have regard to all the relevant circumstances, including the following:

(a) whether the patient''s condition will be or is likely to be improved by the treatment;

(b) whether the patient''s condition will deteriorate or is likely to deteriorate without the treatment;

(c) whether the anticipated benefit from the treatment outweighs the risk of harm to the patient;

(d) whether the treatment is the least restrictive and least intrusive treatment that meets the criteria set out in clauses (a), (b) and (c).

Détermination de l''intérêt véritable

28(5) Afin de déterminer l''intérêt véritable du malade relativement à un traitement, la personne visée par le paragraphe (1) tient compte de toutes les circonstances pertinentes et se demande notamment :

a) si le traitement améliorera ou pourrait vraisemblablement améliorer l''état du malade;

b) si l''état du malade se détériorera ou pourrait vraisemblablement se détériorer sans le traitement;

c) si les avantages du traitement l''emportent sur les risques qu''il comporte pour le malade;

d) si le traitement est, parmi les traitements qui satisfont aux critères énoncés aux alinéas a), b) et c), celui qui est le moins contraignant et le moins perturbateur.

Physician may rely on nearest relative''s statement

28(6) When a patient''s nearest relative makes treatment decisions on a patient''s behalf under subsection (1), the physician may rely on the person''s statement as to his or her relationship with the patient and as to the facts mentioned in clauses (3)⁠(a) and (b).

Fiabilité de la déclaration', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 3, 'mb-mental-health-act'),
('mbmha-26-4', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '28(6) Si le parent le plus proche du malade prend en son nom des décisions liées au traitement en vertu du paragraphe (1), le médecin peut se fier à la déclaration de cette personne attestant ses liens avec le malade ainsi que les faits énoncés aux alinéas (3)a) et b).

Reasonable inquiries

28(7) If a physician acting on a treatment decision makes reasonable inquiries within a 72-hour period for persons entitled to make the decision, that physician is not liable for failure to request the decision from the person entitled to make the decision on the patient''s behalf.

Recherches sérieuses

28(7) Le médecin qui donne suite à une décision liée au traitement et qui fait des recherches sérieuses au cours d''une période de 72 heures afin de trouver la personne qui a le droit de prendre cette décision au nom du malade ne peut être tenu responsable d''avoir omis de demander à cette personne de prendre la décision en question.

No onus to inquire into existence of proxy or directive

28(8) Nothing in subsection (7) requires a physician to inquire as to whether a patient has appointed a proxy or made a health care directive.

S.M. 2013, c. 46, s. 46.

Existence de directives en matière de soins de santé

28(8) Le paragraphe (7) n''a pas pour effet d''obliger le médecin à vérifier si le malade a nommé un mandataire ou a établi des directives en matière de soins de santé.

L.M. 2013, c. 46, art. 46.

ADMINISTERING TREATMENT

ADMINISTRATION DU TRAITEMENT

No treatment without consent

29(1) Except as provided in this section, an attending physician shall not administer treatment to a patient

(a) who is mentally competent to make treatment decisions, without the patient''s consent;

(b) who is not mentally competent to make treatment decisions, without the consent of a person authorized to make treatment decisions on the patient''s behalf under subsection 28(1); or

(c) unless the review board or the court has made an order under subsection 30(3) or Part 7 authorizing the treatment to be given.

Traitement sans consentement

29(1) Sous réserve des autres dispositions du présent article, il est interdit au médecin traitant d''administrer un traitement à un malade :

a) qui est mentalement capable de prendre des décisions liées au traitement, sans son consentement;

b) qui est mentalement incapable de prendre des décisions liées au traitement, sans le consentement d''une des personnes autorisées en vertu du paragraphe 28(1) à prendre en son nom des décisions liées au traitement;

c) à moins que la Commission d''examen ou le tribunal n''ait rendu, en vertu du paragraphe 30(3) ou de la partie 7, une ordonnance autorisant le traitement.

Exception for psychiatric treatment to prevent harm', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 4, 'mb-mental-health-act'),
('mbmha-26-5', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '29(2) Pending consent on a patient''s behalf or an order of the review board or the court, psychiatric treatment may be given without consent to a patient in order to prevent harm to the patient or to another person.

Traitement psychiatrique

29(2) Jusqu''à ce que le consentement qui doit être donné au nom du malade soit obtenu ou que la Commission d''examen ou le tribunal rende une ordonnance, un traitement psychiatrique peut être administré sans consentement au malade afin d''empêcher que soit infligé à celui-ci ou à autrui un dommage.

Method of psychiatric treatment

29(3) Psychiatric treatment may be given under this section by the use of such force, mechanical means or medication as is reasonable having regard to the patient''s physical and mental condition.

Méthode utilisée pour le traitement psychiatrique

29(3) On peut administrer le traitement psychiatrique que vise le présent article en recourant à la force, aux moyens mécaniques ou aux médicaments raisonnables eu égard à l''état physique et mental du malade.

Detailed record of psychiatric treatment

29(4) Measures taken under subsection (2) to treat or restrain a patient without his or her consent must be recorded in detail in the patient''s clinical record, and must include the following:

(a) where medication is used, an entry of the medication used that includes the dosage and the method and frequency of administration; and

(b) where force or mechanical means are used to restrain the patient, a statement that the patient was restrained that includes

(i) a description of the means of restraint,

(ii) a statement of the period of time during which the patient was or is expected to be restrained, and

(iii) a description of the behaviour that required the patient to be restrained or to continue to be restrained.

Dossier détaillé

29(4) Les mesures prises sous le régime du paragraphe (2) afin que soit traité ou mis en contention un malade sans son consentement sont inscrites en détail dans son dossier médical, celui-ci devant notamment comprendre :

a) lorsque des médicaments sont utilisés, une mention des médicaments, la dose administrée, la façon dont les médicaments sont administrés et la fréquence selon laquelle ils le sont;

b) lorsque la force ou des moyens mécaniques sont utilisés pour mettre en contention le malade, une déclaration indiquant que le malade a été mis en contention et comportant :

(i) une mention des moyens utilisés pour le faire,

(ii) une déclaration indiquant la période durant laquelle la personne a été mise en contention ou le sera vraisemblablement,

(iii) une mention de la conduite qui a rendu nécessaire la contention ou la poursuite de la contention du malade.

Emergency medical treatment', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 5, 'mb-mental-health-act'),
('mbmha-26-6', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '29(5) Emergency medical treatment may be given to a patient, without consent, if there is imminent and serious danger to the patient''s life or to a limb or vital organ and the patient,

(a) in the opinion of a physician, is not mentally competent; or

(b) is otherwise unable to give consent.

Traitement médical d''urgence sans consentement

29(5) Un traitement médical d''urgence peut être administré, sans consentement, à un malade s''il existe un danger imminent et grave pour la vie, un membre ou un organe vital du malade et si celui-ci :

a) d''après l''avis d''un médecin, est mentalement incapable;

b) est par ailleurs incapable de consentir.

REVIEW OF TREATMENT DECISIONS

EXAMEN DES DÉCISIONS LIÉES AU TRAITEMENT

Application by physician

Présentation d''une demande par un médecin

Application to review board by physician

30(1) The attending physician of a patient who is not mentally competent may apply to the review board for an order authorizing specified psychiatric and related medical treatment to be given to the patient, if the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) has refused to consent to the treatment.

Présentation d''une demande à la Commission d''examen

30(1) Le médecin traitant d''un malade qui est mentalement incapable peut présenter une demande à la Commission d''examen afin qu''elle rende une ordonnance autorisant l''administration au malade d''un traitement psychiatrique et d''un traitement médical connexe précisés, si la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1) a refusé d''y consentir.

Content of application

30(2) An application under subsection (1) must be accompanied by statements signed by the attending physician and a psychiatrist, each stating that he or she has examined the patient and is of the opinion, each stating his or her reasons, that

(a) the patient''s mental condition will or is likely to be substantially improved by the specified treatment;

(b) the patient''s mental condition will not improve or is not likely to improve without the specified treatment;

(c) the anticipated benefit from the specified treatment outweighs the risk of harm to the patient; and

(d) the specified treatment is the least restrictive and least intrusive treatment that meets the criteria set out in clauses (a), (b) and (c).

Contenu de la demande

30(2) La demande présentée en vertu du paragraphe (1) est accompagnée de déclarations signées du médecin traitant et d''un psychiatre, dans lesquelles chacun affirme qu''il a examiné le malade et qu''il est d''avis, en donnant ses motifs, que :

a) le traitement précisé permettra ou est susceptible de permettre une nette amélioration de l''état mental du malade;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 6, 'mb-mental-health-act'),
('mbmha-26-7', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', 'b) l''état mental du malade ne s''améliorera pas ou risque de ne pas s''améliorer si ce dernier ne suit pas le traitement précisé;

c) les avantages prévus du traitement précisé l''emportent sur les risques qu''il comporte pour le malade;

d) le traitement précisé est, parmi les traitements qui satisfont aux critères énoncés aux alinéas a), b) et c), celui qui est le moins contraignant et le moins perturbateur.

Order

30(3) The review board may, by order, authorize the specified treatment to be given to the patient if it is satisfied that the criteria set out in clauses (2)⁠(a) to (d) have been met.

Ordonnance

30(3) La Commission d''examen peut, par ordonnance, autoriser l''administration au malade du traitement précisé si elle est convaincue que les critères énoncés aux alinéas (2)a) à d) ont été remplis.

Regard for patient''s expressed wishes

30(4) Before it makes an order under this section, the review board shall consider any wishes the patient expressed about the treatment while mentally competent, and whether or not the patient would now, given the circumstances, alter those wishes if competent to do so.

Volontés exprimées du malade

30(4) Avant de rendre une ordonnance en vertu du présent article, la Commission d''examen prend en considération les volontés que le malade a exprimées au sujet du traitement pendant qu''il était mentalement capable et se demande si le malade modifierait ses volontés, compte tenu des circonstances qui prévalent, s''il était mentalement capable de le faire.

Terms and conditions

30(5) An order under this section may include terms and conditions and may specify the period of time during which it is effective.

Conditions

30(5) Toute ordonnance rendue en vertu du présent article peut être assortie de conditions et préciser la période pendant laquelle elle est en vigueur.

No treatment if order appealed

30(6) If an order authorizing treatment under this section is appealed to the court, the treatment must not be administered before the appeal is concluded unless the court, on application, makes an interim order authorizing the treatment.

Appel

30(6) Si l''ordonnance qui autorise un traitement est portée en appel devant le tribunal, le traitement ne peut être administré avant qu''il ne soit statué sur l''appel, à moins que le tribunal, saisi d''une requête, ne rende une ordonnance provisoire autorisant ce traitement.

Application by patient

Présentation d''une demande par le malade

Application to review board by patient', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 7, 'mb-mental-health-act'),
('mbmha-26-8', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '31(1) If a person authorized to make treatment decisions on a patient''s behalf under subsection 28(1) makes a decision that is contrary to wishes the patient expressed in a health care directive, the patient may apply to the review board for an order requiring his or her attending physician and the facility to comply with those wishes in administering treatment.

Présentation d''une demande à la Commission d''examen

31(1) Si la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1) prend une décision contraire aux volontés qu''il a exprimées dans des directives en matière de soins de santé, le malade peut demander à la Commission d''examen de rendre une ordonnance enjoignant à son médecin traitant et à l''établissement de se conformer à ces volontés dans le cadre de l''administration du traitement.

Criteria for order

31(2) The review board must make an order under subsection (1) unless

(a) it is satisfied that the treatment decision made contrary to wishes the patient expressed in a health care directive is in the patient''s best interests, using the criteria set out in subsection 28(5); and

(b) it has considered all the relevant circumstances, including whether or not the patient would now, given the circumstances, alter his or her expressed wishes if competent to do so.

Critères

31(2) La Commission d''examen rend l''ordonnance prévue au paragraphe (1), à moins que :

a) d''une part, elle ne soit convaincue que la décision liée au traitement prise contrairement aux volontés que le malade a exprimées dans des directives en matière de soins de santé est dans l''intérêt véritable de celui-ci selon les critères énoncés au paragraphe 28(5);

b) d''autre part, elle n''ait examiné toutes les circonstances pertinentes, y compris la question de savoir si le malade modifierait ses volontés, compte tenu des circonstances qui prévalent, s''il était mentalement capable de le faire.

Order

31(3) Subsections 30(5) and (6) apply with necessary modifications to an order made under this section.

Ordonnance

31(3) Les paragraphes 30(5) et (6) s''appliquent, avec les adaptations nécessaires, à l''ordonnance rendue en application du présent article.

## PART 5

INFORMATION AND RECORDS

## PARTIE 5

RENSEIGNEMENTS ET DOSSIERS

PATIENT''S RIGHT TO INFORMATION

DROIT DU MALADE D''ÊTRE RENSEIGNÉ

General information to patients on admission

32(1) As soon as reasonably possible after a patient is admitted to a facility, the medical director shall give the patient a written statement of the following:

(a) the functions of the review board, including how and under what circumstances an application can be made;

(b) the patient''s right to be provided with reasonable means to communicate with others without the communication being examined, censored or withheld;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 8, 'mb-mental-health-act'),
('mbmha-26-9', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(c) the patient''s right to communicate with the Ombudsman and, if the patient is a child, the Advocate for Children and Youth; and

(d) the patient''s right to retain and instruct counsel.

Renseignements généraux

32(1) Le directeur médical remet au malade, aussitôt qu''il est raisonnablement possible de le faire après l''admission de celui-ci dans un établissement, une déclaration écrite faisant état :

a) des fonctions de la Commission d''examen, notamment des modalités et des circonstances relatives à la présentation d''une demande;

b) du droit du malade de se faire fournir les moyens voulus pour communiquer avec autrui sans que la communication soit examinée, censurée ou retenue;

c) du droit du malade de communiquer avec l''ombudsman et, s''il s''agit d''un enfant, avec le protecteur des enfants et des jeunes;

d) du droit du malade d''avoir recours aux services d''un avocat.

Posting the information

32(2) The medical director shall ensure that the information described in subsection (1) is prominently displayed in all wards of the facility.

S.M. 2017, c. 8, s. 50.

Affichage

32(2) Le directeur médical fait en sorte que les renseignements énoncés au paragraphe (1) soient affichés en évidence dans toutes les ailes de l''établissement.

L.M. 2017, c. 8, art. 50.

Duty to inform patient on admission and change of status

33(1) When a patient is admitted to a facility, or a renewal certificate is completed for the patient, or the patient''s status is changed, the medical director shall promptly inform the patient in writing of that fact. The medical director shall also inform the patient of the patient''s right to apply to the review board for a review of his or her status, if involuntary, and of the right to retain and instruct counsel.

Obligation du directeur médical de renseigner le malade

33(1) Si le malade est admis dans un établissement, qu''un certificat de renouvellement soit rempli à son égard ou que son statut change, le directeur médical l''informe rapidement par écrit de ce fait. Il l''informe également de son droit de demander à la Commission d''examen la révision de son statut, en cas de placement en cure obligatoire, et de son droit d''avoir recours aux services d''un avocat.

Duty to inform treatment decision maker

33(2) If the patient is not mentally competent to understand the information described in subsection (1), the medical director shall also

(a) give the information in writing to the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1); and

(b) give the information to the patient as soon as the patient regains the mental competence to understand or requests the information.

Obligation d''informer l''auteur de la décision', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 9, 'mb-mental-health-act'),
('mbmha-26-10', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '33(2) Si le malade est mentalement incapable de comprendre les renseignements mentionnés au paragraphe (1), le directeur médical les donne également :

a) par écrit à la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1);

b) au malade dès que celui-ci retrouve la capacité mentale de les comprendre ou les demande.

Duty of medical director to inform others

33(3) Unless a patient who is mentally competent objects, whenever a patient is admitted to a facility, or a renewal certificate is completed for the patient, or the patient''s status is changed, the medical director shall inform the person referred to in subsection 28(1) of that fact.

Obligation du directeur médical d''informer certaines personnes

33(3) Chaque fois qu''un malade est admis dans un établissement, qu''un certificat de renouvellement est rempli à son égard ou que son statut change, le directeur médical en informe l''une des personnes visées par le paragraphe 28(1) à moins que celui-ci ne soit mentalement capable et ne s''y oppose.

If language difficulty

33(4) The medical director shall make every reasonable effort to give a patient in a facility information in a language the patient understands.

Difficultés ayant trait à la langue

33(4) Le directeur médical fait tous les efforts possibles pour donner au malade qui se trouve dans un établissement les renseignements dans une langue qu''il comprend.

PATIENT''S RIGHT TO EXAMINE CLINICAL RECORD

DROIT DU MALADE D''EXAMINER SON DOSSIER MÉDICAL

Definitions

34(1) In this section and in sections 35 to 38,

"maintain", in relation to a clinical record, means to have custody or control of the record; (« tenir »)

"patient" includes a former patient. (« malade »)

Définitions

34(1) Les définitions qui suivent s''appliquent au présent article et aux articles 35 à 38.

« malade » Sont assimilés à un malade les anciens malades. ("patient")

« tenir » Avoir la garde ou la responsabilité d''un dossier médical. ("maintain")

Patient''s right to examine and copy clinical record

34(2) Subject to subsection (4), a patient has a right, on request, to examine and receive a copy of his or her clinical record.

Droit du malade d''examiner son dossier médical

34(2) Sous réserve du paragraphe (4), le malade a le droit, sur demande, d''examiner son dossier médical et d''en recevoir copie.

How to make a request

34(3) A request must be made in writing to the medical director of the facility that maintains the clinical record.

Modalités de la demande

34(3) La demande est adressée par écrit au directeur médical de l''établissement qui tient le dossier médical.

Application to review board', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 10, 'mb-mental-health-act'),
('mbmha-26-11', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '34(4) If the medical director wishes to refuse access to all or part of the clinical record, he or she shall, within seven days after receiving the request, apply to the review board for an order permitting all or part of the clinical record to be withheld.

Demande adressée à la Commission d''examen

34(4) S''il a l''intention de refuser de communiquer la totalité ou une partie du dossier médical, le directeur médical doit, dans les sept jours qui suivent la réception de la demande, demander à la Commission d''examen de rendre une ordonnance autorisant le refus de communication totale ou partielle du dossier médical.

Order by review board

34(5) On receiving an application under subsection (4), the review board shall review the clinical record and order the medical director to permit the patient to examine and receive a copy of it, unless the review board is of the opinion that

(a) disclosure of the record could reasonably be expected to endanger the mental or physical health or the safety of the patient or another person;

(b) disclosure of the record could reasonably be expected to identify a third party, other than a person who is providing or has provided health care to the patient, who supplied the information in confidence under circumstances in which confidentiality was reasonably expected; or

(c) disclosure of the record would reveal information about another person''s health or health care history and the disclosure would be an unreasonable invasion of that person''s privacy.

Ordonnance de la Commission d''examen

34(5) Saisie de la demande que vise le paragraphe (4), la Commission d''examen se penche sur le dossier médical et ordonne au directeur médical de permettre au malade de l''examiner et d''en recevoir copie, à moins qu''elle ne soit d''avis que :

a) la communication du dossier risquerait vraisemblablement de menacer la santé mentale ou physique ou la sécurité du malade ou d''autrui;

b) la communication du dossier risquerait vraisemblablement de révéler l''identité d''un tiers, à l''exception d''une personne qui fournit ou a fourni des soins de santé au malade, lequel tiers a fourni les renseignements sous le sceau du secret dans des circonstances où il était vraisemblable de s''attendre au respect de la confidentialité;

c) la communication du dossier révélerait des renseignements concernant la santé ou les antécédents médicaux d''une autre personne et constituerait une atteinte injustifiée à la vie privée de cette personne.

Severance of information', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 11, 'mb-mental-health-act'),
('mbmha-26-12', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '34(6) If the review board is of the opinion that disclosure of part of the clinical record is likely to have a result mentioned in subsection (5), it shall, to the extent possible, sever the information that cannot be examined or copied and make an order permitting the patient to examine and receive a copy of the remainder of the clinical record.

Prélèvements

34(6) Si elle est d''avis que la communication d''une partie du dossier médical risque d''entraîner les résultats mentionnés au paragraphe (5), la Commission d''examen prélève, dans la mesure du possible, les renseignements exclus et rend une ordonnance permettant au malade d''examiner le reste du dossier et d''en recevoir copie.

Submissions

34(7) The patient and the medical director are each entitled to make submissions to the review board before it makes its decision, and each is entitled to do so in the absence of the other.

Observations

34(7) Le malade et le directeur médical ont tous deux le droit de présenter, en l''absence de l''autre partie, des observations à la Commission d''examen avant que celle-ci prenne sa décision.

PATIENT''S RIGHT TO CORRECT CLINICAL RECORD

DROIT DU MALADE DE FAIRE CORRIGER SON DOSSIER MÉDICAL

Right to request a correction

35(1) For purposes of accuracy or completeness, a patient may request the medical director of a facility that maintains the patient''s clinical record to correct any part of the record that the patient has a right to examine and copy under this Act.

Droit du malade de faire corriger son dossier médical

35(1) Afin que son dossier médical soit exact et complet, le malade peut demander au directeur médical de l''établissement qui tient le dossier d''en corriger toute partie qu''il a le droit d''examiner et de reproduire sous le régime de la présente loi.

Written request

35(2) A request must be in writing.

Demande écrite

35(2) La demande est présentée par écrit.

Medical director''s response

35(3) As promptly as required in the circumstances but no later than 30 days after receiving a request, the medical director shall do one of the following:

(a) make the requested correction by adding the correcting information to the clinical record in such a manner that it will be read with and form part of the record or be adequately cross-referenced to it;

(b) inform the patient in writing if the clinical record no longer exists or cannot be found;

(c) if the medical director does not maintain the clinical record, so inform the patient in writing and provide him or her with the name and address, if known, of the facility that maintains it;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 12, 'mb-mental-health-act'),
('mbmha-26-13', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(d) inform the patient in writing of his or her refusal to correct the record as requested, the reason for the refusal, and the patient''s right to add a statement of disagreement to the record.

Réponse du directeur médical

35(3) Aussi rapidement que le commandent les circonstances, mais au plus tard 30 jours après avoir reçu la demande, le directeur médical :

a) effectue la correction demandée en ajoutant les correctifs au dossier médical de manière telle qu''ils en fassent partie ou fassent l''objet de renvois convenables;

b) informe le malade par écrit si le dossier médical n''existe plus ou ne peut être trouvé;

c) s''il ne tient pas le dossier médical, en informe le malade par écrit et lui fournit, s''il les connaît, les nom et adresse de l''établissement qui le tient;

d) informe le malade par écrit de son refus de corriger le dossier en conformité avec la demande, des motifs de son refus et du droit du malade d''ajouter une déclaration de désaccord au dossier.

Refusal to correct

35(4) A medical director who refuses to make a correction that is requested under this section shall

(a) permit the patient to file a concise statement of disagreement stating the correction requested and the reason for the correction; and

(b) add the statement of disagreement to the clinical record in such a manner that it will be read with and form part of the clinical record or be adequately cross-referenced to it.

Refus de faire la correction

35(4) S''il refuse de faire la correction demandée, le directeur médical :

a) permet au malade de déposer une brève déclaration de désaccord indiquant la correction demandée et les motifs pour lesquels elle l''est;

b) ajoute la déclaration de désaccord au dossier médical de manière telle qu''elle fasse partie du dossier ou fasse l''objet de renvois convenables.

Notifying others of a correction or statement of disagreement

35(5) When a medical director makes a correction or adds a statement of disagreement under this section, he or she shall, if practicable, notify any other person or organization to whom the clinical record has been disclosed during the year before the correction was requested about the correction or statement of disagreement.

Avis

35(5) S''il fait une correction ou ajoute une déclaration de désaccord en application du présent article, le directeur médical en avise, si la chose est possible au point de vue pratique, les autres personnes ou organismes à qui le dossier médical a été communiqué au cours de l''année précédant la demande de correction.

No fee

35(6) No fee shall be charged in connection with a request for a correction made under this section.

Droit', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 13, 'mb-mental-health-act'),
('mbmha-26-14', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '35(6) Aucun droit n''est exigé relativement à la demande de correction du dossier médical.

CONFIDENTIALITY OF CLINICAL RECORDS

CONFIDENTIALITÉ

DES DOSSIERS MÉDICAUX

Disclosure prohibited without patient''s consent

36(1) Except as permitted under subsection (2), no medical director, and no person on the staff of a facility or otherwise involved in the assessment or treatment of a patient, shall disclose information in a clinical record without first obtaining

(a) the patient''s consent, if the patient is mentally competent;

(b) the consent of the patient''s guardian, if the patient is a minor who is not mentally competent; or

(c) the consent of the patient''s committee of both property and personal care.

Interdiction de communication

36(1) Sous réserve du paragraphe (2), il est interdit au directeur médical et aux personnes qui font partie du personnel d''un établissement ou qui s''occupent autrement de l''évaluation ou du traitement d''un malade de communiquer les renseignements que contient un dossier médical sans avoir d''abord obtenu le consentement :

a) du malade, si celui-ci est mentalement capable;

b) du tuteur du malade, si celui-ci est un mineur qui est mentalement incapable;

c) du curateur à l''égard des biens et des soins personnels du malade.

Disclosure without patient''s consent

36(2) The medical director of a facility in which a clinical record is maintained may disclose information in the record without the patient''s consent or consent on the patient''s behalf under subsection (1), if the disclosure is

(a) to a person on the staff of the facility or a student directly involved in the patient''s care, for the purpose of assessing or treating the patient;

(b) to the medical director of another facility or other health facility currently involved in the patient''s direct care, on that person''s written request;

(c) to a person who is providing health care to the patient, to the extent necessary to provide that care, unless the patient, while competent, has instructed the medical director not to make the disclosure;

(d) to the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1), for the sole purpose of making treatment decisions on the patient''s behalf;

(e) to any person, if the medical director reasonably believes that the disclosure is necessary to prevent or lessen

(i) a risk of harm to the health or safety of a minor, or

(ii) a risk of serious harm to the mental or physical health or the safety of the patient or another person;

(f) to the review board for the purpose of a hearing under Part 7;

(g) to the director for the purpose of carrying out his or her duties under this Act;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 14, 'mb-mental-health-act'),
('mbmha-26-15', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(h) to a Review Board established or designated for Manitoba under Part XX.1 of the Criminal Code (Canada);

(i) to a person for research purposes, if the medical director determines that

(i) the research is of sufficient importance to outweigh the intrusion into privacy that would result from the disclosure,

(ii) the research purpose cannot reasonably be accomplished unless the information is provided in a form that identifies or may identify the patient,

(iii) it is unreasonable or impractical for the person proposing the research to obtain the patient''s consent,

(iv) the research project contains reasonable safeguards to protect the confidentiality of the information and procedures to destroy the information or remove all identifying information at the earliest opportunity consistent with the purposes of the project,

(v) the research project has been approved by a research review committee acceptable to the medical director, and

(vi) the person proposing the research project has entered into an agreement with the facility in which the person agrees not to publish the information requested in a form that could reasonably be expected to identify the patient, to use the information solely for the purposes of the project, and to ensure that the project complies with the safeguards described in subclause (iv);

(j) required for the planning, delivery, evaluation or monitoring of a program that relates to providing health care to the patient or the payment for health care;

(k) required for the purpose of peer review by a standards committee established or designated under section 23.1 of The Health System Governance and Accountability Act, or to a medical staff committee established to study or evaluate medical practice in the facility;

(k.1) required by a critical incident review committee established under Part 4.1 of The Health System Governance and Accountability Act;

(l) to a body with statutory responsibility for the discipline of members of a health profession or for the quality or standards of professional services provided by members of a health profession;

(m) if the patient has died,

(i) to the executor or administrator of the patient''s estate, or

(ii) to a relative of the patient if the medical director is of the opinion that disclosure would not be an unreasonable invasion of the deceased patient''s privacy and would not endanger the mental or physical health of another person;

(n) to a lawyer acting on behalf of the facility or on behalf of a person on the staff of the facility.

Exceptions

36(2) Le directeur médical de l''établissement dans lequel est tenu un dossier médical peut communiquer les renseignements que contient le dossier sans obtenir l''un des consentements que vise le paragraphe (1) :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 15, 'mb-mental-health-act'),
('mbmha-26-16', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', 'a) à tout membre du personnel de l''établissement ou à un étudiant qui s''occupe directement des soins donnés au malade, afin que celui-ci soit évalué ou traité;

b) au directeur médical d''un autre établissement de santé, y compris un établissement, où des soins sont en train d''être donnés directement au malade, à la demande écrite de cette personne;

c) à toute personne qui donne des soins au malade, dans la mesure nécessaire à la fourniture des soins, à moins que le malade n''ait, lorsqu''il était mentalement capable, donné pour instructions au directeur médical de ne pas communiquer les renseignements;

d) à la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1), afin uniquement que soient prises de telles décisions en son nom;

e) à toute personne, s''il croit pour des motifs raisonnables que la communication est nécessaire pour prévenir ou atténuer :

(i) un risque d''atteinte à la santé ou à la sécurité d''un mineur,

(ii) un risque d''atteinte grave à la santé mentale ou physique ou à la sécurité du malade ou d''autrui;

f) à la Commission d''examen aux fins de la tenue d''une audience visée par la partie 7;

g) au directeur aux fins de l''exercice des fonctions que lui confie la présente loi;

h) à une commission d''examen constituée ou désignée pour le Manitoba en application de la partie XX.1 du Code criminel (Canada);

i) à une personne pour des travaux de recherche, s''il détermine :

(i) que la recherche a une importance suffisante pour justifier l''atteinte à la vie privée qui résulterait de la communication des renseignements,

(ii) que le but des travaux de recherche ne peut être normalement atteint que si les renseignements sont donnés sous une forme qui permet ou peut permettre d''identifier le malade,

(iii) qu''il est déraisonnable ou peu pratique pour la personne qui se propose d''effectuer la recherche d''obtenir le consentement du malade,

(iv) que le projet de recherche contient des garanties suffisantes pour protéger la confidentialité des renseignements et des dispositions en vue de la destruction des renseignements ou du retrait des renseignements identificateurs le plus tôt possible en conformité avec les fins du projet,

(v) que le projet de recherche a été approuvé par un comité de révision que le directeur médical juge acceptable,', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 16, 'mb-mental-health-act'),
('mbmha-26-17', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(vi) que la personne qui se propose de réaliser le projet de recherche a conclu avec l''établissement un accord dans lequel elle consent à ne pas publier les renseignements demandés sous une forme qui pourrait vraisemblablement permettre d''identifier le malade, à n''utiliser les renseignements demandés qu''aux fins visées par le projet de recherche et à faire en sorte que le projet de recherche respecte les garanties prévues au sous-alinéa (iv);

j) si cette mesure est nécessaire à la planification, à l''application, à l''évaluation ou à la surveillance d''un programme ayant trait à la fourniture de soins de santé au malade ou au paiement de ces soins;

k) aux fins d''une inspection professionnelle par un comité des normes constitué ou désigné en vertu de l''article 23.1 de la Loi sur la gouvernance et l''obligation redditionnelle au sein du système de santé ou à un comité du conseil des médecins ayant pour mandat d''étudier ou d''évaluer l''exercice de la médecine dans l''établissement;

k.1) si un comité d''examen des incidents critiques constitué sous le régime de la partie 4.1 de la Loi sur la gouvernance et l''obligation redditionnelle au sein du système de santé l''exige;

l) à un organisme qui est, en vertu d''une loi, responsable de la discipline chez les membres d''une profession médicale ou de la qualité ou des normes relatives aux services professionnels fournis par ces membres;

m) si le malade est décédé :

(i) soit à son exécuteur testamentaire ou à son administrateur successoral,

(ii) soit à un membre de sa parenté, si le directeur médical est d''avis que la communication ne constituerait pas une atteinte injustifiée à la vie privée du défunt et ne menacerait pas la santé mentale ou physique d''une autre personne;

n) à un avocat agissant soit au nom de l''établissement, soit au nom d''un membre de son personnel.

Limit on amount of information disclosed

36(3) Every disclosure under subsection (2) must be limited to the minimum amount of information necessary to accomplish the purpose for which the information is disclosed.

Nombre de renseignements

36(3) La communication que vise le paragraphe (2) se limite au nombre minimal de renseignements nécessaires à la réalisation de la fin à laquelle ils sont destinés.

Clinical records kept confidential

36(4) Notwithstanding anything in this Act or any other law, when information from a clinical record is used as evidence in an investigatory or disciplinary proceeding by a body referred to in clause (2)⁠(k) or (l),', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 17, 'mb-mental-health-act'),
('mbmha-26-18', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '(a) the information, except by order of a court, must be treated as private and confidential and not be disclosed or made available to any person other than the parties to the proceeding, the members of the body conducting the proceeding and their legal advisors and assistants;

(b) the proceeding, or the part of it that concerns the information, must be held in private; and

(c) on completion of the proceeding, the clinical record must be returned without delay to the medical director.

Confidentialité des dossiers médicaux

36(4) Malgré les autres dispositions de la présente loi ou toute autre règle de droit, si un organisme que vise l''alinéa (2)k) ou l) utilise en preuve des renseignements provenant d''un dossier médical au cours d''une instance disciplinaire, y compris une enquête :

a) les renseignements sont, sauf ordonnance contraire d''un tribunal, confidentiels et ne peuvent être communiqués qu''aux parties à l''instance, qu''aux membres de l''organisme devant lequel se déroule l''instance et qu''à leurs conseillers et assistants juridiques;

b) l''instance ou la partie de l''instance qui touche les renseignements se déroule à huis clos;

c) le dossier médical est renvoyé sans délai au directeur médical à la fin de l''instance.

Definition of "health profession"

36(5) In this section, "health profession" means the practice of medicine under The Regulated Health Professions Act and the practice of any other profession that is prescribed by the regulations.

S.M. 2005, c. 24, s. 6; S.M. 2009, c. 15, s. 240; S.M. 2016, c. 17, s. 14; S.M. 2019, c. 4, s. 1; S.M. 2021, c. 15, s. 96.

Définition de « profession médicale »

36(5) Dans le présent article, « profession médicale » s''entend de l''exercice de la médecine en vertu de la Loi sur les professions de la santé réglementées et de l''exercice de toute autre profession prévue par règlement.

L.M. 2005, c. 24, art. 6; L.M. 2009, c. 15, art. 240; L.M. 2016, c. 17, art. 14; L.M. 2019, c. 4, art. 1; L.M. 2021, c. 15, art. 96.

DISCLOSURE OF CLINICAL RECORD UNDER

SUBPOENA OR COURT ORDER

COMMUNICATION DU DOSSIER MÉDICAL EN CONFORMITÉ AVEC UNE ASSIGNATION OU UNE ORDONNANCE DU TRIBUNAL

Disclosure under a subpoena or court order

37(1) Subject to subsections (2) to (4), the medical director shall disclose information in a patient''s clinical record when required to do so by a subpoena, order or direction of a court.

Assignation ou ordonnance du tribunal

37(1) Sous réserve des paragraphes (2) à (4), le directeur médical communique les renseignements que contient le dossier médical d''un malade si une assignation, une ordonnance ou des directives émanant du tribunal l''obligent à le faire.

Statement by attending physician', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 18, 'mb-mental-health-act'),
('mbmha-26-19', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '37(2) When a patient''s attending physician states in writing that he or she is of the opinion that disclosure of information in the patient''s clinical record in response to a subpoena, order or direction of the court could reasonably be expected to endanger the mental or physical health or the safety of the patient or another person, the medical director shall not disclose the information except in accordance with an order of the court.

Déclaration du médecin traitant

37(2) Le directeur médical ne communique les renseignements que contient le dossier médical du malade qu''en conformité avec une ordonnance du tribunal si le médecin traitant du malade déclare, par écrit, qu''il est d''avis que la communication de ces renseignements en réponse à une assignation, à une ordonnance ou à des directives du tribunal pourrait vraisemblablement menacer la santé mentale ou physique ou la sécurité du malade ou d''autrui.

Hearing by the court

37(3) Before making an order requiring disclosure, the court shall hold a hearing, after first giving notice of the hearing to the patient''s attending physician.

Audience du tribunal

37(3) Avant de rendre une ordonnance de communication, le tribunal tient une audience après en avoir d''abord donné un préavis au médecin traitant du malade.

Matters to be considered by court

37(4) On a hearing, the court shall consider whether or not disclosure of the information could reasonably be expected to endanger the mental or physical health or the safety of the patient or another person. For that purpose, the court may examine the clinical record, and, if satisfied that such a result is likely, it shall not order disclosure unless it is satisfied that to do so is essential in the interests of justice.

Questions à considérer

37(4) Au moment de l''audience, le tribunal se demande si la communication des renseignements pourrait vraisemblablement menacer la santé mentale ou physique ou la sécurité du malade ou d''autrui. À cette fin, il peut examiner le dossier médical et, s''il est persuadé qu''un tel résultat est probable, il ne peut ordonner la communication que s''il est convaincu qu''une telle mesure est essentielle dans l''intérêt de la justice.

Clinical record to be returned

37(5) When information in a clinical record is required to be disclosed by an order of the court under this section, the clerk of the court in which the clinical record is admitted in evidence, or, if it is not admitted, the person to whom the clinical record is provided, shall return it to the medical director immediately after the matter is concluded.

Remise du dossier médical', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 19, 'mb-mental-health-act'),
('mbmha-26-20', 'Manitoba Mental Health Act — s.26 Right to refuse treatment', '37(5) Si une ordonnance du tribunal exige la communication des renseignements que contient un dossier médical, le greffier du tribunal devant lequel le dossier médical est admis en preuve ou, si le dossier n''est pas admis en preuve, la personne à laquelle il est transmis le restitue au directeur médical dès qu''il est statué sur l''affaire.

NO DISCLOSURE OF INFORMATION BY EMPLOYEES OR OTHERS

INTERDICTION DE COMMUNICATION TOUCHANT LES EMPLOYÉS OU D''AUTRES PERSONNES

No disclosure by employees or others

38(1) No person shall disclose, in an action or proceeding in any court or before any body, any knowledge or information about a patient obtained while assessing or treating, or assisting in assessing or treating, the patient in a facility, or in the course of employment in the facility, except with the patient''s consent or consent on the patient''s behalf under subsection 36(1).

Interdiction de communication touchant les employés ou d''autres personnes

38(1) Nul ne peut communiquer dans une action ou une instance introduite devant un tribunal ou un organisme un renseignement quelconque concernant un malade obtenu à l''occasion de l''évaluation ou du traitement du malade dans un établissement ou au cours d''un emploi dans l''établissement, sauf avec le consentement du malade ou avec celui d''une des personnes que vise le paragraphe 36(1).

Exception

38(2) Subsection (1) does not apply

(a) if the knowledge or information relates to information in a clinical record that has been admitted into evidence under section 37;

(b) to a proceeding before the review board, the Review Board established under Part XX.1 of the Criminal Code (Canada), or a committee or body referred to in clause 36(2)⁠(k) or (l); or

(c) to a proceeding before a court or any other body begun by or on behalf of a patient that relates to the patient''s assessment or treatment in a facility.

Exception

38(2) Le paragraphe (1) ne s''applique pas :

a) si les renseignements ont trait aux renseignements que contient un dossier médical admis en preuve sous le régime de l''article 37;

b) aux instances qui ont lieu devant la Commission d''examen, devant la commission d''examen constituée en application de la partie XX.1 du Code criminel (Canada) ou devant un comité ou un organisme que vise l''alinéa 36(2)k) ou l);

c) aux instances qui ont lieu devant un tribunal ou un autre organisme, qui ont été introduites par ou pour un malade et qui ont trait à son évaluation ou à son traitement dans un établissement.

ACTS THAT DO NOT APPLY

INAPPLICABILITÉ DE CERTAINES LOIS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.26', 20, 'mb-mental-health-act'),
('mbmha-39-0', 'Manitoba Mental Health Act — s.39 Acts that do not apply', 'The Freedom of Information and Protection of Privacy Act and The Protecting and Supporting Children (Information Sharing) Act do not apply to a clinical record to which this Act applies.

S.M. 2016, c. 17, s. 14; S.M. 2020, c. 21, s. 228.

Inapplicabilité de certaines lois

39 La Loi sur l''accès à l''information et la protection de la vie privée et la Loi sur la protection des enfants et les services qui leur sont destinés (communication de renseignements) ne s''appliquent pas aux dossiers médicaux visés par la présente loi.

L.M. 2016, c. 17, art. 14; L.M. 2020, c. 21, art. 228.

## PART 6

ADMINISTRATION

## PARTIE 6

APPLICATION

CERTIFICATE OF INCOMPETENCE TO MANAGE PROPERTY

CERTIFICAT D''INCAPACITÉ DE GÉRER DES BIENS

Determining competence to manage property

40(1) As soon as reasonably possible after a person is admitted to a facility, the attending physician shall determine if the patient is competent to manage his or her property.

Détermination de la capacité de gérer des biens

40(1) Dès que possible après l''admission d''une personne dans un établissement, le médecin traitant détermine si elle a la capacité de gérer ses biens.

Considerations

40(2) In determining a patient''s competence to manage property, the physician shall consider all the relevant circumstances, including the following:

(a) the nature and severity of the patient''s mental condition;

(b) the effect of the patient''s mental condition on his or her ability to manage property;

(c) the nature of the patient''s property and any arrangements known to the physician that the patient made, while competent, for its management;

(d) whether or not decisions need to be made on the patient''s behalf about that property.

Circonstances dont il doit être tenu compte

40(2) Afin de déterminer si un malade a la capacité de gérer ses biens, le médecin tient compte de toutes les circonstances pertinentes, y compris :

a) la nature et la gravité de l''état mental du malade;

b) l''effet de l''état mental du malade sur sa capacité de gérer ses biens;

c) la nature des biens du malade et les mesures dont il a connaissance et que le malade a prises, alors qu''il était mentalement capable, en vue de leur gestion;

d) la question de savoir si des décisions doivent être prises au nom du malade au sujet de ces biens.

Certificate of incompetence

40(3) A physician who is of the opinion that a patient is not competent to manage his or her property shall complete a certificate of incompetence, with reasons for the opinion, and file it with the medical director.

Certificat d''incapacité', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.39', 0, 'mb-mental-health-act'),
('mbmha-39-1', 'Manitoba Mental Health Act — s.39 Acts that do not apply', '40(3) Le médecin qui est d''avis qu''un malade n''a pas la capacité de gérer ses biens remplit et dépose auprès du directeur médical un certificat d''incapacité, lequel certificat expose ses motifs.

Notice

40(4) On receiving a certificate under subsection (3), the medical director shall, if satisfied that the physician''s opinion is supported by the reasons given,

(a) send a copy to the Public Guardian and Trustee, the patient and the patient''s nearest relative; and

(b) inform the patient and his or her nearest relative, in writing, as to the following:

(i) the effect of the certificate,

(ii) the right to apply to the review board to cancel the certificate,

(iii) that the Public Guardian and Trustee should be informed if the patient has given an enduring power of attorney.

S.M. 2013, c. 46, s. 46.

Avis

40(4) S''il est convaincu que les motifs donnés appuient l''avis du médecin, le directeur médical doit, dès réception du certificat :

a) en envoyer une copie au tuteur et curateur public, au malade et à son parent le plus proche;

b) informer par écrit le malade et son parent le plus proche :

(i) de l''effet du certificat,

(ii) du droit de demander à la Commission d''examen l''annulation du certificat,

(iii) que le tuteur et curateur public devrait être informé si le malade a donné une procuration durable.

L.M. 2013, c. 46, art. 46.

Effect of certificate: Public Guardian and Trustee as committee

41(1) On receiving a certificate of incompetence, or on being notified by a physician that one is being sent, the Public Guardian and Trustee becomes committee of both property and personal care for the patient, unless the patient already has another committee appointed under this Act.

Effet du certificat

41(1) Dès qu''il reçoit le certificat d''incapacité ou qu''un médecin l''avise de son envoi, le tuteur et curateur public devient le curateur à l''égard des biens et des soins personnels du malade, à moins qu''un autre curateur n''ait déjà été nommé à l''égard du malade sous le régime de la présente loi.

Powers and duties of Public Guardian and Trustee

41(2) As committee, the Public Guardian and Trustee has the following powers:

(a) with respect to property, the same powers as a committee of property has under Divisions 3 and 5 of Part 9;

(b) with respect to personal care, only the power described in clause 63(2)⁠(d) to commence, continue, settle or defend any claim or legal proceeding that relates to the person.

S.M. 2013, c. 46, s. 46.

Attributions du tuteur et curateur public

41(2) Le tuteur et curateur public a :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.39', 1, 'mb-mental-health-act'),
('mbmha-39-2', 'Manitoba Mental Health Act — s.39 Acts that do not apply', 'a) à l''égard des biens, les pouvoirs que les sections 3 et 5 de la partie 9 confèrent au curateur aux biens;

b) à l''égard des soins personnels, uniquement le pouvoir prévu à l''alinéa 63(2)d).

L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.39', 2, 'mb-mental-health-act'),
('mbmha-42-0', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'A certificate of incompetence continues in effect until the patient is discharged or until one of the following occurs:

(a) the certificate is cancelled under section 43 or by the review board under Part 7;

(b) the court makes an order under Part 9 appointing someone other than the Public Guardian and Trustee as the patient''s committee;

(c) in a case where the patient has given an enduring power of attorney, the Public Guardian and Trustee gives notice under subsection 67(5) that the person appointed as attorney may act under the power.

S.M. 2013, c. 46, s. 46.

Durée de validité du certificat

42 Le certificat d''incapacité demeure en vigueur jusqu''à ce que le malade reçoive son congé ou jusqu''à l''arrivée de l''un des événements suivants :

a) le certificat est annulé en vertu de l''article 43 ou la Commission d''examen l''annule en vertu de la partie 7;

b) le tribunal rend, en vertu de la partie 9, une ordonnance prévoyant la nomination d''une autre personne que le tuteur et curateur public à titre de curateur du malade;

c) dans le cas où le malade a donné une procuration durable, le tuteur et curateur public donne, en vertu du paragraphe 67(5), un avis selon lequel la personne nommée procureur peut agir en vertu de la procuration.

L.M. 2013, c. 46, art. 46.

Cancellation if patient regains competence

43(1) The attending physician of a patient for whom a certificate of incompetence has been filed shall periodically review the patient''s condition to determine if the patient has regained the competence to manage his or her property. If so, the physician shall file with the medical director a statement of his or her opinion, with reasons, that the patient has regained the competence to manage his or her property.

Annulation si le malade redevient capable de gérer ses biens

43(1) Le médecin traitant d''un malade à l''égard duquel un certificat d''incapacité a été déposé examine périodiquement l''état du malade afin de déterminer si celui-ci est redevenu capable de gérer ses biens. Dans l''affirmative, il dépose auprès du directeur médical une déclaration contenant son avis motivé.

Notice

43(2) On receiving a statement under subsection (1), the medical director shall, if satisfied that the physician''s opinion is supported by the reasons given, cancel the certificate and notify the patient, the patient''s nearest relative and the Public Guardian and Trustee of the cancellation.

S.M. 2013, c. 46, s. 46.

Avis

43(2) S''il est convaincu que les motifs donnés appuient l''avis du médecin, le directeur médical doit, dès réception de la déclaration, annuler le certificat et en aviser le malade, le parent le plus proche de celui-ci et le tuteur et curateur public.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 0, 'mb-mental-health-act'),
('mbmha-42-1', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'L.M. 2013, c. 46, art. 46.

UNAUTHORIZED ABSENCE FROM A FACILITY

ABSENCE NON AUTORISÉE

Patient absent without permission

44(1) If a patient is absent from a facility without the attending physician''s permission, the medical director may issue an order to have the patient taken into custody and returned to the facility by a peace officer, and the order is sufficient authority for a peace officer to do so.

Absence du malade sans permission

44(1) Dans le cas où le malade s''absente de l''établissement sans la permission du médecin traitant, le directeur médical peut donner un ordre afin qu''un agent de la paix l''appréhende et le ramène dans l''établissement. Cet ordre constitue, pour l''agent de la paix, une autorisation suffisante pour agir.

Requirements for voluntary patient

44(2) An order under subsection (1) must not be issued for a voluntary patient unless there are reasonable and probable grounds for concern, documented by the facility''s treatment staff, that the patient

(a) may constitute a danger to himself or herself or to another person; or

(b) may suffer substantial mental or physical deterioration if not detained in a facility.

Absence sans permission d''un malade en cure volontaire

44(2) L''ordre que vise le paragraphe (1) ne peut être donné à l''égard d''un malade en cure volontaire que si le personnel traitant de l''établissement a des motifs raisonnables, avec preuve à l''appui, de croire que le malade peut, selon le cas :

a) constituer un danger pour lui-même ou pour autrui;

b) subir une détérioration mentale ou physique importante s''il n''est pas détenu dans un établissement.

Examination on return

44(3) A physician shall promptly examine a voluntary patient who has been returned under subsection (1) to determine whether the patient''s status should be changed to that of an involuntary patient under section 6.

Examen dès le retour du malade

44(3) Un médecin examine rapidement le malade en cure volontaire qui a été ramené en application du paragraphe (1) afin de déterminer s''il devrait être placé en cure obligatoire en vertu de l''article 6.

TRANSFER OF INVOLUNTARY PATIENTS OUT OF AND INTO MANITOBA

TRANSFERT DES MALADES EN CURE OBLIGATOIRE

Transfer of involuntary patients out of Manitoba

45(1) The director may in writing authorize the transfer of an involuntary patient to another jurisdiction if

(a) hospitalization has been arranged in the other jurisdiction;

(b) the director is satisfied that

(i) the patient has come or been brought into Manitoba from elsewhere and the patient''s hospitalization is the responsibility of the other jurisdiction, or

(ii) it would be in the patient''s best interests to be hospitalized in the other jurisdiction; and', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 1, 'mb-mental-health-act'),
('mbmha-42-2', 'Manitoba Mental Health Act — s.42 Duration of certificate', '(c) the patient consents to the transfer or, if the patient is not mentally competent to consent, the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) consents.

Transfert en dehors de la province

45(1) Le directeur peut, par écrit, autoriser le transfert d''un malade en cure obligatoire dans un autre ressort si les conditions suivantes sont réunies :

a) des dispositions concernant l''hospitalisation du malade ont été prises dans l''autre ressort;

b) le directeur est convaincu, selon le cas :

(i) que le malade vient de l''extérieur du Manitoba ou a été amené au Manitoba et que son hospitalisation relève de l''autre ressort,

(ii) qu''il serait dans l''intérêt véritable du malade d''être hospitalisé dans l''autre ressort;

c) le malade ou, s''il est mentalement incapable de consentir, la personne autorisée à prendre en son nom des décisions liées au traitement en vertu du paragraphe 28(1) y consent.

Transfer of involuntary patient into Manitoba

45(2) When an involuntary patient is in a psychiatric facility in another jurisdiction, the director may in writing authorize the patient''s transfer to a facility in Manitoba as an involuntary patient if the director is satisfied that

(a) Manitoba is responsible for the patient''s hospitalization; or

(b) it would be in the patient''s best interests to be in a facility in Manitoba.

Accueil de malades en cure obligatoire

45(2) Si un malade en cure obligatoire se trouve dans un établissement psychiatrique dans un autre ressort, le directeur peut par écrit autoriser le transfert du malade dans un établissement situé au Manitoba, s''il est convaincu, selon le cas :

a) qu''il incombe au Manitoba d''hospitaliser le malade;

b) qu''il serait dans l''intérêt véritable du malade d''être placé dans un établissement au Manitoba.

LEAVE CERTIFICATE

CERTIFICAT D''AUTORISATION

Leave certificate

46(1) To provide a patient with psychiatric treatment that is less restrictive and less intrusive to the patient than being detained in a facility, a psychiatrist may issue a leave certificate that allows the patient to live outside the facility.

Certificat d''autorisation

46(1) Afin de fournir au malade un traitement psychiatrique qui soit moins contraignant et moins perturbateur que la détention dans un établissement, un psychiatre peut délivrer un certificat d''autorisation permettant au malade de vivre en dehors de l''établissement.

Patient for whom a leave certificate may be issued

46(2) A leave certificate may be issued for a patient who, during the previous two-year period,

(a) has been a patient in a facility for at least 60 days, whether the days are consecutive or not;

(b) has been a patient in a facility on three or more separate occasions; or

(c) has been the subject of a previous leave certificate.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 2, 'mb-mental-health-act'),
('mbmha-42-3', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'Malade qui peut faire l''objet d''un certificat

46(2) Un certificat d''autorisation peut être délivré à l''égard du malade qui au cours de la période précédente de deux ans, selon le cas :

a) a fait partie des malades d''un établissement pendant au moins 60 jours, consécutifs ou non;

b) a fait partie des malades d''un établissement à trois reprises au moins;

c) a déjà fait l''objet d''un certificat d''autorisation.

Collaborative development of treatment plan

46(3) A leave certificate may be issued only if

(a) the patient, the patient''s representative, if any, the patient''s attending psychiatrist and other health professionals and persons involved in the patient''s care or treatment, develop a treatment plan for the patient that will form the basis of the leave certificate; and

(b) the patient consents to its issuance and to the proposed treatment plan or, if the patient is not mentally competent to consent, if the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) consents.

Élaboration du plan de traitement

46(3) Le certificat d''autorisation ne peut être délivré que si :

a) d''une part, le malade, son représentant, le cas échéant, son psychiatre traitant et les autres personnes, y compris les professionnels de la santé, qui s''occupent des soins ou du traitement du malade élaborent pour celui-ci un plan de traitement qui servira de fondement au certificat d''autorisation;

b) d''autre part, le malade consent à sa délivrance et au plan de traitement projeté ou, si le malade est mentalement incapable d''y consentir, que si la personne autorisée à prendre en son nom des décisions liées au traitement en vertu du paragraphe 28(1) y consent.

Patient to be informed

46(4) The patient''s attending psychiatrist shall inform the patient of his or her right to have a representative involved in the development of a treatment plan under clause (3)⁠(a).

Participation d''un représentant à l''élaboration du plan

46(4) Le psychiatre traitant informe le malade du droit de celui-ci de permettre à un représentant de participer à l''élaboration du plan de traitement mentionné à l''alinéa (3)a).

Criteria for issuing a leave certificate

46(5) A psychiatrist may issue a leave certificate for a patient referred to in subsection (2) if he or she has examined the patient during the 72-hour period before the certificate is issued and is of the opinion, based on the examination and any other relevant facts communicated to the psychiatrist, that

(a) the patient is suffering from a mental disorder for which he or she needs continuing treatment or care and supervision while living in the community;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 3, 'mb-mental-health-act'),
('mbmha-42-4', 'Manitoba Mental Health Act — s.42 Duration of certificate', '(b) if the patient does not receive continuing treatment or care and supervision while living in the community, he or she is likely, because of the mental disorder, to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration;

(c) the patient is capable of complying with the requirements for treatment or care and supervision contained in the leave certificate; and

(d) the treatment or care and supervision described in the leave certificate exist in the community and can and will be provided in the community.

Critères

46(5) Un psychiatre peut délivrer un certificat d''autorisation à l''égard du malade que vise le paragraphe (2) s''il l''a examiné dans les 72 heures précédant la délivrance du certificat et s''il est d''avis, en fonction de l''examen et des autres faits pertinents qui lui ont été communiqués, à la fois :

a) que le malade a des troubles mentaux nécessitant un traitement ou des soins et une surveillance suivis pendant qu''il vit au sein de la collectivité;

b) qu''en raison des troubles mentaux, le malade risque de s''infliger ou d''infliger à autrui un dommage grave ou de subir une détérioration mentale ou physique importante en l''absence du traitement ou des soins et de la surveillance suivis;

c) que le malade est en mesure d''observer les exigences du certificat d''autorisation applicables au traitement ou aux soins et à la surveillance;

d) que le traitement ou les soins et la surveillance mentionnés dans le certificat d''autorisation existent au sein de la collectivité, peuvent être assurés dans celle-ci et le seront dans les faits.

Content of certificate

46(6) A leave certificate must be in the prescribed form and must indicate

(a) the facts on which the psychiatrist formed the opinion that the criteria set out in subsection (5) are met;

(b) a description of the treatment or care and supervision to be provided to the patient;

(c) a description of the patient''s obligations under subsection (7); and

(d) the date of the examination.

Contenu du certificat

46(6) Le certificat d''autorisation est établi à l''aide de la formule réglementaire et fait état :

a) des faits qui ont permis au psychiatre de conclure que les critères énoncés au paragraphe (5) sont remplis;

b) du traitement ou des soins et de la surveillance dont le malade doit faire l''objet;

c) des obligations du malade énoncées au paragraphe (7);

d) de la date de l''examen.

Patient''s obligations

46(7) A patient for whom a leave certificate is issued shall

(a) attend appointments with the attending psychiatrist, or with any other health professional referred to in the certificate, at the times and places scheduled from time to time; and', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 4, 'mb-mental-health-act'),
('mbmha-42-5', 'Manitoba Mental Health Act — s.42 Duration of certificate', '(b) comply with the psychiatric treatment described in the certificate.

Obligations du malade

46(7) Le malade à l''égard duquel un certificat d''autorisation est délivré :

a) se présente à ses rendez-vous chez son psychiatre traitant ou chez tout autre professionnel de la santé mentionné dans le certificat, aux dates, heures et lieux prévus;

b) suit le traitement psychiatrique mentionné dans le certificat.

Notice to patient and others

46(8) A psychiatrist who issues a leave certificate shall give a copy of it to

(a) the patient;

(b) any person authorized to make treatment decisions on the patient''s behalf under subsection 28(1) who consented to the issuance of the certificate under subsection (3);

(c) the medical director;

(d) the director; and

(e) any other health professional involved in the treatment plan.

Avis au malade et à d''autres personnes

46(8) Le psychiatre qui délivre un certificat d''autorisation en remet une copie :

a) au malade;

b) à la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1), si elle a consenti à la délivrance du certificat en conformité avec le paragraphe (3);

c) au directeur médical;

d) au directeur;

e) à tout autre professionnel de la santé que concerne le plan de traitement.

Duration of certificate — 6 months

46(9) The period of leave under a certificate may not be more than six months but may, if the requirements of clauses (3)⁠(a) and (b) and subsection (5) are met, be extended for additional periods of not more than six months each.

Période de validité du certificat

46(9) La période d''autorisation prévue au certificat ne peut dépasser six mois; toutefois, si les exigences énoncées aux alinéas (3)a) et b) et au paragraphe (5) sont remplies, cette période peut être prorogée d''autres périodes d''au plus six mois chacune.

Status of patient on leave

46(10) A patient for whom a leave certificate is issued has the status of a voluntary patient.

Statut du malade

46(10) Le malade à l''égard duquel un certificat d''autorisation est délivré a le statut d''un malade en cure volontaire.

Review of leave certificate

47(1) At the request of the patient or a person involved in the patient''s care or treatment, the attending psychiatrist shall

(a) review the patient''s condition to determine if the criteria set out in clauses 46(5)⁠(a) and (b) continue to be met; or

(b) review the requirements for treatment or care and supervision contained in the leave certificate.

Examen du certificat d''autorisation

47(1) À la demande du malade ou d''une personne qui s''occupe de ses soins ou de son traitement, le psychiatre traitant :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 5, 'mb-mental-health-act'),
('mbmha-42-6', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'a) examine l''état du malade afin de déterminer si les critères énoncés aux alinéas 46(5)a) et b) continuent d''être remplis;

b) examine les exigences du certificat d''autorisation applicables au traitement ou aux soins et à la surveillance.

If criteria are no longer met

47(2) If the psychiatrist determines that the criteria are no longer met, he or she shall revoke the leave certificate and notify the patient in writing that he or she may live in the community without being subject to the leave certificate. In addition, the attending psychiatrist shall inform the persons referred to in subsection 46(8) of the revocation.

Cas où les critères cessent d''être remplis

47(2) S''il détermine que les critères ne sont plus remplis, le psychiatre traitant révoque le certificat d''autorisation et avise le malade par écrit qu''il peut vivre au sein de la collectivité sans être assujetti au certificat. De plus, il informe les personnes mentionnées au paragraphe 46(8) de la révocation.

If requirements need amendment

47(3) If the psychiatrist determines that the requirements of the leave certificate should be amended, he or she shall amend the certificate and notify the patient, in writing, and the persons referred to in subsection 46(8) of the amendment.

Modification des exigences

47(3) Le psychiatre qui détermine que les exigences du certificat d''autorisation doivent être modifiées modifie le certificat, en avise le patient par écrit et en avise les personnes mentionnées au paragraphe 46(8).

Cancellation of leave certificate

48(1) A patient''s attending psychiatrist may, by filing a cancellation certificate with the medical director, cancel a leave certificate if he or she believes on reasonable grounds that

(a) because of the patient''s condition, the patient

(i) may constitute a danger to himself or herself or to another person, or

(ii) may suffer substantial mental or physical deterioration if he or she remains in the community; and

(b) the patient has failed to comply with the psychiatric treatment described in the leave certificate or failed to attend the required appointments after reasonable efforts have been made to

(i) locate the patient,

(ii) inform the patient of the failure or, if the patient is not mentally competent, inform the person authorized to make treatment decisions on the patient''s behalf under subsection 28(1),

(iii) inform the patient of the possible issuance of a cancellation certificate, which would result in the patient''s return to the facility for assessment, and

(iv) provide assistance to the patient to comply with the requirements of the leave certificate.

Annulation du certificat d''autorisation

48(1) Le psychiatre traitant du malade peut, en déposant un certificat d''annulation auprès du directeur médical, annuler le certificat d''autorisation s''il croit, pour des motifs raisonnables :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 6, 'mb-mental-health-act'),
('mbmha-42-7', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'a) qu''en raison de son état, le malade peut :

(i) soit représenter un danger pour lui-même ou pour autrui,

(ii) soit subir une détérioration mentale ou physique importante s''il demeure au sein de la collectivité;

b) que le malade a omis de suivre le traitement psychiatrique mentionné dans le certificat d''autorisation ou de se présenter à ses rendez-vous obligatoires après que des efforts sérieux ont été faits pour :

(i) le trouver,

(ii) l''informer de son omission ou, si le malade est mentalement incapable, pour en informer la personne autorisée à prendre au nom du malade des décisions liées au traitement en vertu du paragraphe 28(1),

(iii) l''informer de la délivrance possible d''un certificat d''annulation entraînant son retour à l''établissement à des fins d''évaluation,

(iv) lui fournir l''aide lui permettant d''observer les exigences du certificat d''autorisation.

Return to facility

48(2) A cancellation certificate issued under this section is sufficient authority, for 30 days after it is signed, for a peace officer to take the patient named in it into custody and then promptly to the facility where the psychiatrist who completed the cancellation certificate attends.

Retour à l''établissement

48(2) Pendant une période de 30 jours suivant sa signature, le certificat d''annulation permet à un agent de la paix d''appréhender la personne qui y est nommée et de l''amener rapidement à l''établissement où se trouve le psychiatre qui l''a rempli.

Assessment on return

48(3) Promptly on the patient''s return, the attending psychiatrist shall examine the patient to determine whether

(a) he or she should be admitted to the facility in accordance with Part 2 or 3;

(b) another leave certificate should be issued for the patient; or

(c) the patient should be discharged from the facility without being subject to a leave certificate.

Évaluation dès le retour du malade

48(3) Le psychiatre traitant examine le malade rapidement après son retour afin de déterminer :

a) s''il doit être admis dans l''établissement en conformité avec la partie 2 ou 3;

b) si un autre certificat d''autorisation devrait être délivré à son égard;

c) s''il devrait recevoir son congé de l''établissement sans être assujetti à un certificat d''autorisation.

## PART 7

MENTAL HEALTH REVIEW BOARD

## PARTIE 7

COMMISSION D''EXAMEN DES QUESTIONS LIÉES À LA SANTÉ MENTALE

Mental Health Review Board

49(1) There shall be a Mental Health Review Board to hear and consider applications under this Act.

Commission d''examen des questions liées à la santé mentale

49(1) Est constituée la Commission d''examen des questions liées à la santé mentale, organisme chargé de statuer sur les demandes présentées sous le régime de la présente loi.

Roster of members', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 7, 'mb-mental-health-act'),
('mbmha-42-8', 'Manitoba Mental Health Act — s.42 Duration of certificate', '49(2) The Lieutenant Governor in Council shall appoint a roster of psychiatrists, lawyers, and persons who are not psychiatrists or lawyers as members of the review board.

Liste de membres

49(2) Le lieutenant-gouverneur en conseil nomme des psychiatres, des avocats et des personnes qui ne sont ni psychiatres ni avocats à titre de membres de la Commission d''examen.

Panels

49(3) The review board must sit in panels of three members and each panel is to be composed of

(a) a lawyer who is to be chairperson of the panel;

(b) a psychiatrist; and

(c) a member who is neither a lawyer nor a psychiatrist.

Comités

49(3) La Commission d''examen siège en comités de trois membres dont chacun est composé des personnes suivantes :

a) un avocat qui assure la présidence du comité;

b) un psychiatre;

c) une personne qui n''est ni avocat ni psychiatre.

Assigning members to panel

49(4) The minister, or a person designated by the minister for the purpose, shall assign members to sit on the various panels of the review board from the roster appointed by the Lieutenant Governor in Council.

Assignation de fonctions

49(4) Le ministre, ou la personne qu''il désigne à cette fin, choisit parmi les personnes nommées par le lieutenant-gouverneur en conseil les membres des divers comités de la Commission d''examen.

Quorum

49(5) A quorum for a panel of the review board is the three members referred to in subsection (3).

Quorum

49(5) Le quorum des comités de la Commission d''examen est constitué par les trois membres que vise le paragraphe (3).

Voting

49(6) A decision of a majority of the members of a panel is the decision of the review board.

Vote

49(6) La décision de la majorité des membres d''un comité vaut décision de la Commission d''examen.

Panel acts as the board

49(7) A reference in this Act to the review board means a panel of the review board.

Mention de la Commission d''examen

49(7) Dans la présente loi, toute mention de la Commission d''examen vaut mention d''un de ses comités.

Persons prohibited as members

49(8) A member of the review board is not eligible to sit on a panel of the review board for an application relating to a person if he or she

(a) is the person''s spouse;

(a.1) is the person''s common-law partner;

(b) is related to the person by blood or marriage;

(b.1) is connected to the person by common-law relationship;

(c) is a qualified health professional who is treating or has treated the person;

(c.1) is a qualified health professional who has conducted an examination of the person under this Act;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 8, 'mb-mental-health-act'),
('mbmha-42-9', 'Manitoba Mental Health Act — s.42 Duration of certificate', '(d) is an officer, employee or staff member of the facility in which the person is being treated;

(e) is a lawyer who is acting for or has acted for the person or for the facility in which the person is being treated;

(f) is a member of a law firm who is acting for the person or for the facility in which the person is being treated; or

(g) is a lawyer who is acting for or has acted for a party opposite in interest to the person in any proceeding in which the person was a party.

Admissibilité

49(8) Ne peut faire partie d''un comité de la Commission d''examen chargé d''étudier une demande le membre de la Commission qui est :

a) le conjoint de la personne qui fait l''objet de la demande;

a.1) le conjoint de fait de la personne qui fait l''objet de la demande;

b) apparenté, par le sang ou le mariage, à la personne qui fait l''objet de la demande;

b.1) lié par une union de fait à la personne qui fait l''objet de la demande;

c) le professionnel de la santé qualifié qui traite ou qui a traité la personne qui fait l''objet de la demande;

c.1) le professionnel de la santé qualifié qui a examiné la personne qui fait l''objet de la demande en vertu de la présente loi;

d) un cadre, un salarié ou un membre du personnel de l''établissement dans lequel est traitée la personne qui fait l''objet de la demande;

e) l''avocat qui représente ou qui a déjà représenté la personne qui fait l''objet de la demande ou l''établissement dans lequel est traitée cette personne;

f) un membre du cabinet d''avocats qui représente la personne qui fait l''objet de la demande ou l''établissement dans lequel est traitée cette personne;

g) l''avocat qui représente ou qui a déjà représenté une partie adverse dans le cadre d''une instance à laquelle était partie la personne qui fait l''objet de la demande.

Meaning of connected by common-law relationship

49(8.1) Persons are connected by common-law relationship if one is the common-law partner of a person who is connected by blood relationship to the other.

S.M. 2002, c. 24, s. 41; S.M. 2026, c. 13, s. 16.

Personnes liées par une union de fait

49(8.1) Des personnes sont liées par une union de fait si l''une d''elles est le conjoint de fait d''une personne qui est unie à l''autre par les liens du sang.

L.M. 2002, c. 24, art. 41; L.M. 2026, c. 13, art. 16.

APPLICATIONS

DEMANDES

Applications

50(1) The following applications may be made to the review board:', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 9, 'mb-mental-health-act'),
('mbmha-42-10', 'Manitoba Mental Health Act — s.42 Duration of certificate', '(a) an application by a patient to cancel an involuntary admission certificate filed under section 18 or a renewal certificate filed under section 21;

(b) an application by a patient to review a physician''s opinion under section 27 that the patient is not mentally competent to make treatment decisions;

(c) an application by a patient under section 31 for an order requiring his or her attending physician and the facility to comply with wishes the patient expressed in a health care directive when administering treatment;

(d) an application by a patient to review a physician''s opinion under section 40 that the patient is not competent to manage property;

(e) an application by a patient to review the extension of a leave certificate under section 46;

(f) an application by a patient to review the cancellation of a leave certificate under section 48;

(g) an application by a physician under section 30 for an order authorizing specified treatment to be given to a patient;

(h) an application by a medical director under section 34 for an order permitting all or part of a patient''s clinical record to be withheld from the patient.

Demandes

50(1) Les demandes suivantes peuvent être présentées à la Commission d''examen :

a) une demande présentée par un malade en vue de l''annulation d''un certificat d''admission en cure obligatoire déposé en application de l''article 18 ou d''un certificat de renouvellement déposé en application de l''article 21;

b) une demande présentée par un malade en vue de l''examen de l''avis prévu à l''article 27;

c) une demande présentée par un malade en vertu de l''article 31 en vue de l''obtention d''une ordonnance enjoignant à son médecin traitant et à l''établissement de se conformer, dans le cadre de l''administration du traitement, aux volontés que le malade a exprimées dans des directives en matière de soins de santé;

d) une demande présentée par un malade en vue de l''examen de l''avis prévu à l''article 40;

e) une demande présentée par un malade en vue de l''examen de la prorogation du certificat d''autorisation prévue à l''article 46;

f) une demande présentée par un malade en vue de l''examen de l''annulation d''un certificat d''autorisation prévue à l''article 48;

g) une demande présentée par un médecin en vertu de l''article 30 en vue de l''obtention d''une ordonnance autorisant l''administration d''un traitement précisé à un malade;

h) une demande présentée par un directeur médical en vertu de l''article 34 en vue de l''obtention d''une ordonnance autorisant le refus de communication au malade de tout ou partie de son dossier médical.

Application on patient''s behalf

50(2) An application may be made to the review board by a person on a patient''s behalf.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 10, 'mb-mental-health-act'),
('mbmha-42-11', 'Manitoba Mental Health Act — s.42 Duration of certificate', 'Demande présentée au nom du malade

50(2) Une personne peut présenter une demande à la Commission d''examen au nom du malade.

Application in prescribed form

50(3) An application must be in the prescribed form.

Formule réglementaire

50(3) La demande est faite à l''aide de la formule réglementaire.

Deemed application for long term patients

50(4) An involuntary patient is deemed to have applied to the review board under clause (1)⁠(a) on the filing of the third renewal certificate, and annually thereafter if the patient has remained an involuntary patient during that period.

Présomption

50(4) Le malade en cure obligatoire est réputé avoir présenté la demande que vise l''alinéa (1)a) dès le dépôt du troisième certificat de renouvellement et annuellement par la suite s''il est demeuré placé en cure obligatoire au cours de cette période.

Deemed application for patients on leave

50(5) A patient who is the subject of a leave certificate under section 46 is deemed to have applied to the review board under clause (1)⁠(e) when the certificate is extended for the second time and annually thereafter.

Présomption applicable au malade qui fait l''objet d''un certificat d''autorisation

50(5) Le malade qui fait l''objet du certificat d''autorisation que vise l''article 46 est réputé avoir présenté la demande que vise l''alinéa (1)e) au moment où le certificat est prorogé pour la deuxième fois et annuellement par la suite.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.42', 11, 'mb-mental-health-act'),
('mbmha-51-0', 'Manitoba Mental Health Act — s.51 Determination to be made as of the day of the hearing', 'In considering an application, it is the responsibility of the review board to determine whether or not the criteria or requirements of this Act continue to be met in relation to the patient at the time of the hearing.

Obligation de la Commission d''examen

51 Lorsqu''elle se penche sur la demande, la Commission d''examen détermine si les critères ou les exigences de la présente loi continuent d''être remplis relativement au malade au moment de l''audience.

Parties

52(1) The parties to an application are the patient, any person who has applied on the patient''s behalf, and the patient''s attending physician. The medical director is also entitled to be a party.

Parties

52(1) Sont parties à la demande le malade, la personne qui a présenté la demande en son nom et le médecin traitant de celui-ci. Le directeur médical a également le droit d''y être partie.

Treatment decision maker a party

52(2) In the case of an application under section 30 or 31 to review a treatment decision made on a patient''s behalf, the person who made the treatment decision is also a party.

Auteur de la décision

52(2) Est également partie à la demande présentée en vertu de l''article 30 ou 31 en vue de l''examen d''une décision liée au traitement prise au nom du malade, l''auteur de cette décision.

Board may add parties

52(3) The review board may add as a party any person who in its opinion has a substantial interest in the application.

Autres parties choisies par la Commission d''examen

52(3) La Commission d''examen peut ajouter à titre de partie quiconque a, selon elle, un intérêt important dans l''objet de la demande.

Counsel

52(4) Each party may be represented by counsel or an agent at the hearing.

Avocat

52(4) À l''audience, chaque partie peut se faire représenter par avocat ou agent.

HEARINGS

AUDIENCES

Hearing

53(1) There shall be a hearing in every proceeding before the review board.

Audience

53(1) La Commission d''examen tient une audience à l''égard de chaque instance introduite devant elle.

Notice of hearing

53(2) The review board shall give seven days written notice of the date, time, place and manner of the hearing to the parties and the medical director, and to any person who in its opinion has a substantial interest in the application.

Avis d''audience

53(2) La Commission d''examen donne un préavis écrit de sept jours de la date, de l''heure, du lieu et du mode de tenue de l''audience aux parties, au directeur médical et aux personnes qui ont, à son avis, un intérêt important dans l''objet de la demande.

When hearing must begin', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.51', 0, 'mb-mental-health-act'),
('mbmha-51-1', 'Manitoba Mental Health Act — s.51 Determination to be made as of the day of the hearing', '53(3) A hearing must begin as soon as reasonably possible after an application is received, and in any case within the period of time prescribed by regulation.

Début de l''audience

53(3) L''audience commence aussitôt que possible après la réception de la demande, mais toujours dans le délai fixé par règlement.

Record of hearing

53(4) A hearing must be recorded, and copies of documents filed in evidence or a transcript of the oral evidence are to be given only to the parties on the same terms as in the court.

Enregistrement de l''audience

53(4) L''audience est enregistrée. Des copies des documents déposés en preuve ou la transcription des témoignages oraux ne peuvent toutefois être remises qu''aux parties, aux mêmes conditions que devant le tribunal.

Private hearing

53(5) A hearing must be held in private, but the review board may permit the public to be present during all or part of a hearing if the patient consents and the board is of the opinion that there is no risk of serious harm or injustice to any person.

Huis clos

53(5) L''audience a lieu à huis clos; toutefois, la Commission d''examen peut permettre la présence du public durant la totalité ou une partie de l''audience si le malade y consent et si, selon elle, personne ne risque de subir une injustice ou un dommage sérieux.

Remote hearing

53(6) The review board may conduct a hearing partially or completely by electronic means if those means enable the participants to hear and speak to each other.

S.M. 2026, c. 13, s. 17.

Audience à distance

53(6) La Commission d''examen peut tenir tout ou partie d''une audience par voie électronique, pourvu que la technologie utilisée à cette fin permette aux participants de s''entendre et de se parler.

L.M. 2026, c. 13, art. 17.

Parties may examine evidence

54(1) Before a hearing, each party shall be given an opportunity to examine and copy any recorded information that will be produced and any report the contents of which will be given in evidence at the hearing.

Examen de la preuve documentaire

54(1) Chaque partie doit, avant l''audience, avoir l''occasion d''examiner la preuve documentaire qui y sera produite et les rapports dont le contenu sera présenté en preuve, et d''en obtenir copie.

Parties may present evidence

54(2) Each party may present any evidence that the review board considers relevant and may question witnesses.

Preuve

54(2) Chaque partie peut présenter la preuve que la Commission d''examen estime pertinente et interroger des témoins.

Powers and duties of the board', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.51', 1, 'mb-mental-health-act'),
('mbmha-51-2', 'Manitoba Mental Health Act — s.51 Determination to be made as of the day of the hearing', '55(1) The review board shall inform itself fully of the facts concerning each application for which a hearing is held, and for this purpose it may require the attendance of witnesses and the production of documents in addition to the witnesses called and documents produced by the parties, and it has the powers of a commissioner appointed under Part V of The Manitoba Evidence Act.

Attributions de la Commission d''examen

55(1) Il incombe à la Commission d''examen de s''informer pleinement de tous les faits concernant chaque demande qui fait l''objet d''une audience. À cette fin, outre les témoins appelés et les documents produits par les parties, la Commission peut assigner d''autres témoins et exiger la production d''autres documents. La Commission est également investie des pouvoirs des commissaires nommés en application de la partie V de la Loi sur la preuve au Manitoba.

Second opinion

55(2) For the purpose of a hearing, the review board may arrange for the patient to be examined by a second psychiatrist.

Autre avis

55(2) La Commission d''examen peut, aux fins de la tenue d''une audience, faire examiner le malade par un autre psychiatre.

ORDERS

ORDONNANCES

Orders

56(1) After a hearing, the review board may make an order as to the following:

1.If the application is to cancel an involuntary admission certificate or a renewal certificate, the review board may cancel the certificate and change the patient''s status to that of a voluntary patient, or may refuse to do so.

2.If the application is to review a physician''s opinion that the patient is not mentally competent to make treatment decisions, the review board may cancel the certificate of incompetence filed under section 27, or may refuse to do so.

3.If the application is to order a patient''s attending physician and the facility to comply with wishes the patient expressed in a health care directive when administering treatment, the review board may order the physician and the facility to comply with the patient''s wishes, or may refuse to do so in the circumstances described in section 31.

4.If the application is to review a physician''s opinion that a patient is not competent to manage his or her property, the review board may cancel the certificate of incompetence filed under section 40, or may refuse to do so.

5.If the application is to review a leave certificate, the review board may revoke the leave certificate and allow the patient to live in the community without being subject to the leave certificate, or may refuse to do so.

6.If the application is to review the cancellation of a leave certificate, the review board may confirm the cancellation or may refuse to do so.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.51', 2, 'mb-mental-health-act'),
('mbmha-51-3', 'Manitoba Mental Health Act — s.51 Determination to be made as of the day of the hearing', '7.If the application is to authorize specified treatment under section 30, the review board may make an order under that section or may refuse to do so.

8.If the application is to withhold all or part of a patient''s clinical record under section 34, the review board may make an order under that section or may refuse to do so.

Ordonnances

56(1) Après l''audience, la Commission d''examen peut, par ordonnance, prendre les mesures suivantes :

1.Si la demande a pour but l''annulation d''un certificat d''admission en cure obligatoire ou d''un certificat de renouvellement, soit annuler le certificat en question et donner au malade le statut de malade en cure volontaire, soit refuser de le faire.

2.Si la demande a pour but l''examen de l''avis d''un médecin portant que le malade est mentalement incapable de prendre des décisions liées au traitement, soit annuler le certificat d''incapacité déposé en application de l''article 27, soit refuser de le faire.

3.Si la demande a pour but d''obliger le médecin traitant du malade et l''établissement à se conformer aux volontés que le malade a exprimées dans des directives en matière de soins de santé dans le cadre de l''administration du traitement, soit enjoindre au médecin et à l''établissement de se conformer à ces volontés, soit refuser de le faire dans les circonstances prévues à l''article 31.

4.Si la demande a pour but l''examen de l''avis d''un médecin portant que le malade n''a pas la capacité de gérer ses biens, soit annuler le certificat d''incapacité déposé en application de l''article 40, soit refuser de le faire.

5.Si la demande a pour but l''examen d''un certificat d''autorisation, soit révoquer le certificat et permettre au malade de vivre au sein de la collectivité sans être assujetti au certificat, soit refuser de le faire.

6.Si la demande a pour but l''examen de la décision d''annuler un certificat d''autorisation, soit confirmer l''annulation, soit refuser de le faire.

7.Si la demande a pour but l''autorisation d''un traitement précisé en vertu de l''article 30, soit rendre l''ordonnance que vise cet article, soit refuser de le faire.

8.Si la demande a pour but le refus de communication totale ou partielle du dossier médical d''un malade en vertu de l''article 34, soit rendre l''ordonnance que vise cet article, soit refuser de le faire.

Notice of order and right to appeal

56(2) The review board shall give the patient and other parties a copy of its order and inform them of their right to appeal it to the court.

Avis de l''ordonnance et du droit d''interjeter appel

56(2) La Commission d''examen donne au malade et aux autres parties une copie de son ordonnance et les informe de leur droit d''en appeler devant le tribunal.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.51', 3, 'mb-mental-health-act'),
('mbmha-51-4', 'Manitoba Mental Health Act — s.51 Determination to be made as of the day of the hearing', 'Written reasons

56(3) The review board shall provide written reasons for its order.

Ordonnance motivée

56(3) La Commission d''examen fournit les motifs écrits de son ordonnance.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.51', 4, 'mb-mental-health-act'),
('mbmha-57-0', 'Manitoba Mental Health Act — s.57 Standard of proof', 'In a hearing before the review board or the court under this Part, the standard of proof is proof on the balance of probabilities.

Norme de preuve

57 Dans le cadre des audiences que tient la Commission d''examen ou le tribunal sous le régime de la présente partie, la norme de preuve correspond à la preuve selon la prépondérance des probabilités.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.57', 0, 'mb-mental-health-act'),
('mbmha-58-0', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', 'A patient is deemed to have the capacity to instruct counsel for the purpose of a hearing before the review board or the court under this Part.

Services d''avocat

58 Le malade est réputé avoir la capacité de retenir les services d''un avocat à l''occasion de l''audience que la Commission d''examen ou le tribunal tient sous le régime de la présente partie.

APPEAL TO COURT

APPEL AU TRIBUNAL

Appeal to court

59(1) A party to an application before the review board may appeal an order of the review board to the court on a question of law or fact or both.

Appel

59(1) Toute partie à une demande dont est saisie la Commission d''examen peut interjeter appel de l''ordonnance de celle-ci au tribunal sur une question de droit ou de fait ou les deux.

Time for appeal

59(2) An appeal must be made within 30 days after the party receives a copy of the review board''s order.

Délai

59(2) L''appel est présenté dans les 30 jours suivant la date à laquelle la partie reçoit une copie de l''ordonnance de la Commission d''examen.

Powers of court on appeal

59(3) On hearing an appeal, the court may

(a) make any order that in its opinion ought to have been made;

(b) quash, vary or confirm the order of the review board;

(c) refer the matter back to the review board for further consideration in accordance with any direction of the court.

Pouvoirs du tribunal

59(3) Après avoir entendu l''appel, le tribunal peut :

a) rendre toute ordonnance qui, selon lui, aurait dû avoir été rendue;

b) annuler, modifier ou confirmer l''ordonnance de la Commission d''examen;

c) renvoyer la question à la Commission d''examen pour qu''elle l''examine de nouveau en conformité avec ses directives.

Appeal heard in private

59(4) An appeal under this section shall be heard in private unless the Court directs otherwise.

Huis clos

59(4) Sauf ordonnance contraire du tribunal, l''appel se déroule à huis clos.

## PART 8

COMMITTEESHIP WITHOUT

A COURT ORDER

## PARTIE 8

CURATELLE SANS ORDONNANCE DU TRIBUNAL

PHYSICIAN''S CERTIFICATE OF INCAPACITY

CERTIFICAT MÉDICAL D''INCAPACITÉ

Physician''s certificate of incapacity

60(1) When a physician examines a patient who is about to be discharged from a facility, or a person who is not a patient in a facility, and is of the opinion that

(a) because of a mental condition, the person is incapable of managing his or her property or of personal care; and

(b) the incapacity is not due exclusively to an intellectual disability as defined in The Adults Living with an Intellectual Disability Act;

the physician may complete a certificate of incapacity, with reasons for the opinion.

Certificat médical d''incapacité', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 0, 'mb-mental-health-act'),
('mbmha-58-1', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '60(1) Peut remplir un certificat d''incapacité le médecin qui examine un malade sur le point d''obtenir son congé d''un établissement ou une personne qui n''est pas un malade dans un établissement, s''il est d''avis à la fois :

a) qu''en raison de son état mental, la personne touchée est incapable de gérer ses biens ou de s''occuper de ses soins personnels;

b) que l''incapacité n''est pas uniquement attribuable à une déficience intellectuelle au sens de la Loi sur les adultes ayant une déficience intellectuelle.

L''avis du médecin doit être motivé.

Considerations

60(2) In forming an opinion under subsection (1), the physician shall consider all the relevant circumstances, including the following:

(a) the nature and severity of the person''s mental condition;

(b) the effect of the person''s mental condition on his or her ability to manage property and capacity for personal care;

(c) the nature of the person''s property and personal care requirements and any arrangements known to the physician that the person made, while competent, for the management of property and the appointment of a proxy; and

(d) whether or not decisions need to be made on the person''s behalf about that property or with respect to personal care.

Circonstances dont le médecin doit tenir compte

60(2) Afin de se former une opinion, le médecin tient compte de toutes les circonstances pertinentes, et notamment :

a) de la nature et de la gravité de l''état mental de la personne;

b) des conséquences de l''état mental de la personne sur sa capacité de gérer ses biens et de s''occuper de ses soins personnels;

c) de la nature des biens de la personne et de ses besoins en matière de soins personnels ainsi que des dispositions dont il a connaissance et que la personne a prises, pendant qu''elle était capable, en vue de la gestion de ses biens et de la nomination d''un mandataire;

d) de la question de savoir si des décisions doivent être prises au nom de la personne au sujet de ses biens ou à l''égard de ses soins personnels.

Certificate of incapacity

60(3) A physician who completes a certificate of incapacity shall file it with the director as soon as reasonably possible but not later than 30 days after the person is examined.

Certificat d''incapacité

60(3) Le médecin qui remplit un certificat d''incapacité le dépose auprès du directeur dès que possible, mais au plus tard 30 jours après avoir examiné la personne.

Review of certificate

60(4) The director shall review each certificate filed under subsection (3).

Examen du certificat d''incapacité

60(4) Le directeur examine chaque certificat déposé en application du paragraphe (3).

Director may require information', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 1, 'mb-mental-health-act'),
('mbmha-58-2', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '60(5) To assist the director in deciding whether to give notice of an intent to issue an order under subsection (6), the director may require any person with relevant information about the person who is the subject of the certificate of incapacity to provide that information to the director.

Renseignements

60(5) Afin qu''il puisse décider s''il doit donner l''avis d''intention que vise le paragraphe (6), le directeur peut enjoindre à toute personne qui possède des renseignements pertinents au sujet de la personne qui fait l''objet du certificat d''incapacité de lui fournir ces renseignements.

Notice of intent to issue an order

60(6) If the director is satisfied from a review of the certificate and any information provided under subsection (5) that a committee should be appointed, he or she shall inform the person who is the subject of the certificate of incapacity, and his or her proxy and nearest relative, of the following:

(a) that the director intends to issue an order appointing the Public Guardian and Trustee as committee of both property and personal care;

(b) what the effect of such an order will be; and

(c) that the person and his or her proxy and nearest relative may make a written objection to the director within seven days after receiving the notice.

Avis d''intention

60(6) S''il est convaincu après l''examen du certificat et des renseignements fournis en vertu du paragraphe (5) qu''un curateur devrait être nommé, le directeur informe la personne qui fait l''objet du certificat d''incapacité, son mandataire et son parent le plus proche :

a) de son intention de nommer, par ordre, le tuteur et curateur public à titre de tuteur et curateur public à l''égard des biens et des soins personnels de la personne;

b) des conséquences de l''ordre;

c) de la possibilité pour la personne, son mandataire et son parent le plus proche de lui présenter une opposition écrite dans les sept jours suivant la réception de l''avis.

Director to consider any objections

60(7) The director shall consider any objection received and review all of the information that the person or someone on his or her behalf, and the person''s proxy or nearest relative, wishes to provide as to why an order should not be issued.

S.M. 2013, c. 46, s. 46; S.M. 2023, c. 19, s. 99.

Obligation du directeur de se pencher sur les oppositions

60(7) Le directeur se penche sur toute opposition qu''il reçoit et examine les renseignements que la personne, quelqu''un agissant en son nom, son mandataire ou son parent le plus proche désire lui fournir quant aux raisons pour lesquelles l''ordre ne devrait pas être donné.

L.M. 2013, c. 46, art. 46; L.M. 2023, c. 19, art. 99.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 2, 'mb-mental-health-act'),
('mbmha-58-3', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', 'ORDER APPOINTING PUBLIC GUARDIAN AND TRUSTEE AS COMMITTEE OF BOTH PROPERTY AND PERSONAL CARE

ORDRE DE NOMINATION DU TUTEUR ET CURATEUR PUBLIC À TITRE DE CURATEUR À L''ÉGARD DES BIENS ET DES SOINS PERSONNELS

Order appointing Public Guardian and Trustee as committee

61(1) If, after considering any objection and any additional information, the director is satisfied that it would be in the best interests of the person, he or she shall make an order appointing the Public Guardian and Trustee as committee of both property and personal care for that person.

Ordre de nomination du tuteur et curateur public à titre de curateur

61(1) Le directeur donne un ordre portant nomination du tuteur et curateur public à titre de curateur à l''égard des biens et des soins personnels de la personne si, après avoir examiné, le cas échéant, l''opposition et les renseignements supplémentaires, il est convaincu qu''il serait dans l''intérêt véritable de la personne de le faire.

Exception

61(2) Before making an order, the director must be satisfied that the person''s incapacity is not due exclusively to an intellectual disability as defined in The Adults Living with an Intellectual Disability Act.

Exception

61(2) Avant de donner un ordre, le directeur doit être convaincu que l''incapacité de la personne n''est pas uniquement attribuable à une déficience intellectuelle au sens de la Loi sur les adultes ayant une déficience intellectuelle.

Notice to the Public Guardian and Trustee

61(3) The director shall send the order and a copy of the certificate of incapacity completed by the physician to the Public Guardian and Trustee.

Avis au curateur public

61(3) Le directeur envoie au tuteur et curateur public l''ordre et une copie du certificat d''incapacité rempli par le médecin.

Notice to person and person''s proxy

61(4) In addition, the director shall send a copy of the order and certificate to the person and the person''s proxy and nearest relative, and shall inform them of the right to apply to the court to cancel the order under section 62. The notice may be sent by ordinary first class mail, and is deemed to have been received five days after it is sent.

Avis à la personne et à son mandataire

61(4) Le directeur envoie une copie de l''ordre et du certificat à la personne, au mandataire et au parent le plus proche de celle-ci, et les informe de leur droit de présenter une requête au tribunal, en vertu de l''article 62, en vue de l''annulation de l''ordre. L''avis peut être expédié par courrier ordinaire de première classe et est réputé avoir été reçu cinq jours après son envoi.

Duration of order', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 3, 'mb-mental-health-act'),
('mbmha-58-4', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '61(5) On receiving an order under this section, the Public Guardian and Trustee becomes the committee of both property and personal care for the person until the court orders otherwise under section 62 or 62.1, or the order is cancelled under section 66 or subclause 67(5)⁠(b)⁠(ii).

Durée de l''ordre

61(5) Dès réception de l''ordre que vise le présent article, le tuteur et curateur public devient le curateur à l''égard des biens et des soins personnels de la personne, jusqu''à ce que le tribunal rende une ordonnance contraire en vertu des articles 62 ou 62.1 ou que l''ordre soit annulé en vertu de l''article 66 ou du sous-alinéa 67(5)b)⁠(ii).

Order cancelled if substitute decision maker appointed

61(6) An order under this section is deemed to be cancelled if a substitute decision maker is subsequently appointed for the incapable person under The Adults Living with an Intellectual Disability Act.

Annulation de l''ordre en cas de nomination d''un subrogé

61(6) L''ordre que vise le présent article est réputé annulé si un subrogé est nommé subséquemment pour la personne incapable en vertu de la Loi sur les adultes ayant une déficience intellectuelle.

Emergency order

61(7) If the director believes on reasonable grounds that a person for whom a certificate of incapacity has been completed under subsection 60(1) needs a committee on an urgent basis because

(a) there is immediate danger of death or serious harm or deterioration to the physical or mental health of the person, or of serious loss to his or her property; and

(b) the person needs decisions to be made on his or her behalf to prevent that danger;

the director may make an order appointing the Public Guardian and Trustee as committee under this section without giving notice under subsection 60(6) or considering objections under subsection 60(7).

S.M. 2013, c. 46, s. 45; S.M. 2013, c. 46, s. 46; S.M. 2023, c. 19, s. 99.

Situation d''urgence

61(7) Le directeur peut, par ordre, nommer le tuteur et curateur public à titre de curateurs visés par le présent article sans donner l''avis prévu au paragraphe 60(6) ni examiner l''opposition que vise le paragraphe 60(7) s''il croit, pour des motifs raisonnables, qu''un curateur doit être nommé d''urgence à l''égard d''une personne qui fait l''objet du certificat d''incapacité mentionné au paragraphe 60(1) pour le motif que cette personne est en danger de mort immédiat, qu''elle court le risque immédiat de subir une atteinte grave à sa santé physique ou mentale, de voir sa santé physique ou mentale se détériorer grandement ou de subir des pertes matérielles importantes et qu''elle a besoin que des décisions soient prises en son nom pour prévenir ce danger ou ce risque.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 4, 'mb-mental-health-act'),
('mbmha-58-5', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', 'L.M. 2013, c. 46, art. 45; L.M. 2013, c. 46, art. 46; L.M. 2023, c. 19, art. 99.

Application to court to cancel order

62(1) A person who is notified under subsection 61(4) that the Public Guardian and Trustee has been appointed as committee, or any other person with leave of the court, may apply to the court for an order

(a) cancelling the order; or

(b) appointing a person other than the Public Guardian and Trustee as committee under Part 9.

Requête en annulation

62(1) La personne qui est avisée en application du paragraphe 61(4) de la nomination du tuteur et curateur public à titre de curateur ou une autre personne avec l''autorisation du tribunal peut demander à celui-ci une ordonnance :

a) d''annulation de l''ordre;

b) de nomination d''une personne autre que le tuteur et curateur public à titre de curateur en vertu de la partie 9.

When application must be made

62(2) The application must be made within 30 days after the order is received, or within such further period as the court allows.

Délai de présentation de la requête

62(2) La requête est présentée dans les 30 jours suivant la réception de l''ordre, ou dans le délai supplémentaire qu''accorde le tribunal.

Notice to the Public Guardian and Trustee

62(3) Notice of the application must be served on the director and the Public Guardian and Trustee at least 10 days before the application is heard.

Avis au directeur et au tuteur et curateur public

62(3) L''avis de la requête est signifié au directeur et au tuteur et curateur public au moins 10 jours avant l''audition de la requête.

Public Guardian and Trustee''s role when application pending

62(4) After receiving notice of an application, the Public Guardian and Trustee shall not administer the person''s property pending the court''s decision, except to the extent necessary to

(a) gather in the assets and preserve the property;

(b) pay debts; and

(c) provide for the person''s maintenance and that of his or her family.

Rôle du curateur public

62(4) Après avoir reçu avis de la requête, le tuteur et curateur public ne peut administrer les biens de la personne tant que le tribunal n''a pas statué sur la requête, sauf dans la mesure nécessaire :

a) au rassemblement de l''actif et à la préservation des biens;

b) au paiement des dettes;

c) à l''entretien de la personne et de sa famille.

Order

62(5) On hearing the application, the court may make any order under this Act that it considers appropriate.

S.M. 2013, c. 46, s. 46; S.M. 2014, c. 32, s. 17.

Ordonnance', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 5, 'mb-mental-health-act'),
('mbmha-58-6', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '62(5) Après avoir entendu la requête, le tribunal peut rendre toute ordonnance que prévoit la présente loi et qu''il estime indiquée.

L.M. 2013, c. 46, art. 46; L.M. 2014, c. 32, art. 17.

Public Guardian and Trustee may apply to court to cancel order

62.1(1) If the Public Guardian and Trustee has been appointed as the committee under section 61, the Public Guardian and Trustee may apply to the court for an order

(a) cancelling the order; or

(b) appointing a person other than the Public Guardian and Trustee as the committee under Part 9.

Requête en annulation présentée par le tuteur et curateur public

62.1(1) Le tuteur et curateur public peut, lorsqu''il est nommé curateur en vertu de l''article 61, demander au tribunal une ordonnance :

a) d''annulation de l''ordre;

b) de nomination d''une personne autre que lui-même à titre de curateur en vertu de la partie 9.

Notice to the director

62.1(2) Notice of the application must be served on the director at least 10 days before the application is heard.

Préavis au directeur

62.1(2) Un préavis de la requête du tuteur et curateur public est signifié au directeur au moins 10 jours avant l''audience.

Order

62.1(3) On hearing the application, the court may make any order under this Act that it considers appropriate.

S.M. 2013, c. 46, s. 45.

Ordonnance

62.1(3) Après avoir entendu la requête, le tribunal peut rendre toute ordonnance que prévoit la présente loi et qu''il estime indiquée.

L.M. 2013, c. 46, art. 45.

POWERS OF PUBLIC GUARDIAN AND TRUSTEE

POUVOIRS DU TUTEUR

ET CURATEUR PUBLIC

Powers of Public Guardian and Trustee as committee

63(1) As committee of both property and personal care under section 61, the Public Guardian and Trustee has the following powers, without reference to the court:

(a) with respect to property, the same powers as a committee of property has under Division 3 of Part 9;

(b) with respect to personal care, the powers described in subsections (2) to (5) and section 64;

(c) the powers under Division 5 of Part 9.

Pouvoirs du tuteur et curateur public

63(1) Le tuteur et curateur public a, en qualité de curateur à l''égard des biens et des soins personnels nommé en application de l''article 61, les pouvoirs suivants sans renvoi au tribunal :

a) à l''égard des biens, les pouvoirs que la sections 3 de la partie 9 confèrent à un curateur aux biens;

b) à l''égard des soins personnels, les pouvoirs énoncés aux paragraphes (2) à (5) et à l''article 64;

c) les pouvoirs que prévoit la section 5 de la partie 9.

Powers re personal care', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 6, 'mb-mental-health-act'),
('mbmha-58-7', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '63(2) The Public Guardian and Trustee may, for a person for whom an order is issued under section 61,

(a) determine where and with whom the incapable person shall live, either temporarily or permanently;

(b) subject to subsections (3) and (4), consent or refuse to consent to medical or psychiatric treatment or health care on the incapable person''s behalf, if a physician informs the Public Guardian and Trustee that the person is not mentally competent to make treatment decisions using the criteria set out in subsection 27(2);

(c) make decisions about daily living on the incapable person''s behalf; and

(d) commence, continue, settle or defend any claim or legal proceeding that relates to the person.

Pouvoirs relatifs aux soins personnels

63(2) Le tuteur et curateur public peut, pour la personne faisant l''objet de l''ordre visé par l''article 61 :

a) déterminer l''endroit où l''incapable doit demeurer et la personne avec qui il doit le faire, de façon temporaire ou permanente;

b) sous réserve des paragraphes (3) et (4), consentir ou refuser de consentir à un traitement médical ou psychiatrique ou à des soins de santé au nom de l''incapable, si un médecin l''informe que celui-ci est mentalement incapable de prendre des décisions liées au traitement selon les critères énoncés au paragraphe 27(2);

c) prendre des décisions au sujet de la vie quotidienne au nom de l''incapable;

d) introduire, continuer, régler ou contester une demande ou une instance ayant trait à l''incapable.

Limitation re treatment and health care

63(3) The Public Guardian and Trustee may not give or refuse consent to treatment or health care under clause (2)⁠(b) if the incapable person, when capable, made a health care directive that appoints a proxy to exercise that power or expresses a decision of the incapable person about the proposed treatment or health care.

Restriction applicable au traitement et aux soins de santé

63(3) Le tuteur et curateur public ne peut consentir ou refuser de consentir à un traitement ou à des soins de santé en vertu de l''alinéa (2)b) si l''incapable a, lorsqu''il était capable, établi des directives en matière de soins de santé qui nomment un mandataire à cette fin ou qui expriment la décision de l''incapable au sujet du traitement ou des soins de santé projetés.

Treatment decisions: best interests

63(4) When exercising the power conferred by clause (2)⁠(b), the Public Guardian and Trustee shall do so in accordance with the person''s best interests as described in subsections 28(4) and (5).

Intérêt véritable

63(4) Le tuteur et curateur public exerce le pouvoir que lui confère l''alinéa (2)b) en fonction de l''intérêt véritable de la personne, comme le prévoient les paragraphes 28(4) et (5).', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 7, 'mb-mental-health-act'),
('mbmha-58-8', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', 'When Public Guardian and Trustee are nearest relative

63(5) For greater certainty, nothing in clause (2)⁠(b) affects the Public Guardian and Trustee''s right to make treatment decisions under Part 4 on behalf of a patient in a facility when the Public Guardian and Trustee is acting as the patient''s nearest relative.

Cas où le tuteur et curateur public est le parent le plus proche

63(5) Il demeure entendu que l''alinéa (2)b) ne porte pas atteinte au droit du tuteur et curateur public de prendre, sous le régime de la partie 4, des décisions liées au traitement au nom d''un malade qui se trouve dans un établissement lorsqu''il agit à titre de plus proche parent de ce malade.

Limitations on personal care powers

63(6) Sections 93 to 96 apply to the Public Guardian and Trustee when acting as committee under this Part.

S.M. 2013, c. 46, s. 46.

Restrictions applicables aux pouvoirs concernant les soins personnels

63(6) Les articles 93 à 96 s''appliquent au tuteur et curateur public lorsqu''il agit à titre de curateur sous le régime de la présente partie.

L.M. 2013, c. 46, art. 46.

Public Guardian and Trustee may intervene in emergency

64(1) As committee under section 61, the Public Guardian and Trustee may take any emergency intervention action that is necessary to protect the incapable person, including removing him or her to a place of safety, if the Public Guardian and Trustee believes on reasonable grounds that

(a) the incapable person is or is likely to be abused or to suffer neglect; and

(b) there is immediate danger of death or serious harm or deterioration to the physical or mental health of the person.

Intervention du tuteur et curateur public dans les cas d''urgence

64(1) Le tuteur et curateur public peut, en qualité de curateur nommé en vertu de l''article 61, prendre les mesures d''intervention d''urgence nécessaires à la protection de l''incapable, et notamment le placer en lieu sûr, s''il croit pour des motifs raisonnables que :

a) l''incapable est ou risque d''être victime de mauvais traitements ou de négligence;

b) l''incapable est en danger de mort immédiat ou qu''il court le risque immédiat de subir une atteinte grave à sa santé physique ou mentale ou de voir sa santé physique ou mentale se détériorer grandement.

Authority to enter

64(2) When taking action under this section, the Public Guardian and Trustee may enter any place and take any steps necessary to protect the incapable person, and may use reasonable force to do so, if required.

Pouvoir de pénétrer dans des lieux', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 8, 'mb-mental-health-act'),
('mbmha-58-9', 'Manitoba Mental Health Act — s.58 Patient deemed able to instruct counsel', '64(2) Pour l''application du présent article, le tuteur et curateur public peut pénétrer dans tout lieu et prendre les dispositions nécessaires à la protection de l''incapable, et peut, au besoin, utiliser la force voulue pour le faire.

Peace officer to assist

64(3) The Public Guardian and Trustee may request the assistance of a peace officer when taking action under this section, and the peace officer shall provide such assistance.

Assistance des agents de la paix

64(3) Le tuteur et curateur public peut demander à un agent de la paix de leur prêter assistance à l''occasion de la prise des mesures visées par le présent article, auquel cas l''agent de la paix prête l''assistance demandée.

Court order not required

64(4) The Public Guardian and Trustee may take action under this section without a court order.

S.M. 2013, c. 46, s. 46.

Ordonnance du tribunal non nécessaire

64(4) Le tuteur et curateur public peut prendre les mesures visées par le présent article sans ordonnance du tribunal.

L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.58', 9, 'mb-mental-health-act'),
('mbmha-65-0', 'Manitoba Mental Health Act — s.65 Records', 'As committee under section 61, the Public Guardian and Trustee is entitled to be provided with all of the incapable person''s personal and financial records, whether made before or after the Public Guardian and Trustee becomes committee, and every person who has custody or control of such records shall provide them to the Public Guardian and Trustee on request.

S.M. 2013, c. 46, s. 46.

Documents

65 En qualité de curateur nommé en vertu de l''article 61, le tuteur et curateur public a le droit de se faire remettre les documents personnels et financiers de l''incapable, qu''ils aient été établis avant ou après sa nomination. Toute personne de qui relèvent les documents les lui remet sur demande.

L.M. 2013, c. 46, art. 46.

REVIEW OF PERSON''S CONDITION

RÉÉVALUATION DE L''ÉTAT DE LA PERSONNE

Physician to review person''s condition

66(1) At the director''s request, a physician shall review the condition of a person for whom an order has been made under section 61 and, if appropriate, file with the director a statement of his or her opinion, with reasons, that the person is no longer incapable.

Réévaluation de l''état de la personne

66(1) À la demande du directeur, un médecin réévalue l''état de la personne qui fait l''objet de l''ordre que vise l''article 61 et, le cas échéant, dépose auprès du directeur une déclaration contenant son avis motivé, avis selon lequel la personne n''est plus incapable.

Review at patient''s request

66(2) In addition, a physician may review the person''s condition under subsection (1) at any time at the request of the person or his or her proxy or nearest relative.

Réévaluation à la demande du malade

66(2) Le médecin peut réévaluer à tout moment l''état de la personne à la demande de celle-ci, de son mandataire ou de son parent le plus proche.

Review of statement

66(3) The director shall review each statement filed under subsection (1).

Examen de la déclaration

66(3) Le directeur examine chaque déclaration déposée en vertu du paragraphe (1).

Director may require information

66(4) To assist the director in deciding whether to cancel the certificate of incapacity, the director may require any person with relevant information about the person who is the subject of the certificate to provide that information to the director.

Renseignements

66(4) Afin qu''il puisse déterminer s''il doit annuler le certificat d''incapacité, le directeur peut exiger que toute personne qui possède des renseignements pertinents au sujet de la personne faisant l''objet du certificat les lui fournisse.

Director to cancel certificate and order', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.65', 0, 'mb-mental-health-act'),
('mbmha-65-1', 'Manitoba Mental Health Act — s.65 Records', '66(5) If the director is satisfied from the review of the statement and any information provided under subsection (4), he or she shall cancel the certificate of incapacity and the order appointing the Public Guardian and Trustee as committee, and notify the person, the person''s proxy and nearest relative and the Public Guardian and Trustee of the cancellation.

S.M. 2013, c. 46, s. 46.

Annulation du certificat et de l''ordre

66(5) Si l''examen de la déclaration et des renseignements fournis en vertu du paragraphe (4) s''avère satisfaisant, le directeur annule le certificat d''incapacité et l''ordre portant nomination du tuteur et curateur public à titre de curateurs, puis en avise la personne, son mandataire, son parent le plus proche et le tuteur et curateur public.

L.M. 2013, c. 46, art. 46.

RELATIONSHIP BETWEEN COMMITTEESHIP AND AN ENDURING POWER OF ATTORNEY

RAPPORT ENTRE LA CURATELLE ET LA PROCURATION DURABLE

Power of attorney suspended

67(1) The operation of an enduring power of attorney is suspended from the day the Public Guardian and Trustee is appointed committee under section 41 or 61 for the person who gave the power. The suspension continues until the Public Guardian and Trustee makes a decision about the person''s best interests under clause (3)⁠(b).

Suspension de la procuration

67(1) L''effet de la procuration durable est suspendu à partir du jour où le tuteur et curateur public est nommé, sous le régime de l''article 41 ou 61, curateur de la personne qui a donné la procuration. La suspension se poursuit jusqu''à ce que le tuteur et curateur public prenne la décision que vise l''alinéa (3)b).

Public Guardian and Trustee to inquire about enduring power of attorney

67(2) On becoming a person''s committee under section 41 or 61, the Public Guardian and Trustee shall make reasonable enquiries to determine if the person has given a valid enduring power of attorney.

Existence d''une procuration durable

67(2) Dès qu''il devient le curateur d''une personne sous le régime de l''article 41 ou 61, le tuteur et curateur public fait les recherches voulues afin de déterminer si la personne a donné une procuration durable valide.

Duty of Public Guardian and Trustee if attorney exists

67(3) If the person has given a valid enduring power of attorney, the Public Guardian and Trustee shall

(a) notify the person, the person''s nearest relative, and the person appointed as attorney under the power about the effect of this section; and

(b) decide whether the person''s best interests would be better served by the Public Guardian and Trustee acting as committee or by the attorney acting under the power.

Obligation du tuteur et curateur public', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.65', 1, 'mb-mental-health-act'),
('mbmha-65-2', 'Manitoba Mental Health Act — s.65 Records', '67(3) Si la personne a donné une procuration durable valide, le tuteur et curateur public :

a) avise la personne, son parent le plus proche et la personne nommée procureur en vertu de la procuration de l''effet du présent article;

b) décide si l''intérêt véritable de la personne serait mieux servi par le tuteur et curateur public agissant en qualité de curateur ou par le procureur agissant en vertu de la procuration.

Attorney acting in good faith

67(4) Any action taken by an attorney under an enduring power of attorney after the Public Guardian and Trustee is appointed committee is valid if

(a) the attorney reasonably believed the power of attorney was in effect when the action was taken; and

(b) the action would have been lawful had the Public Guardian and Trustee not been appointed.

Bonne foi du procureur

67(4) Les mesures que prend un procureur en vertu d''une procuration durable après la nomination du tuteur et curateur public à titre de curateur sont valides si :

a) d''une part, le procureur croyait sincèrement que la procuration était en vigueur lorsqu''il a pris les mesures;

b) d''autre part, les mesures auraient été licites si le tuteur et curateur public n''avait pas été nommé.

Notice of decision

67(5) On making a decision under clause (3)⁠(b), the Public Guardian and Trustee shall give notice to the persons referred to in clause (3)⁠(a), and to either the physician who completed the certificate under section 40 or, if the Public Guardian and Trustee was appointed under section 61, to the director, as to the following:

(a) that the Public Guardian and Trustee will continue to act as committee, in which case the power of attorney is terminated when the notice is given; or

(b) that the Public Guardian and Trustee will not continue to act as committee, in which case

(i) the attorney may act under the power as of the day the notice is served on the attorney, or any later day specified in the notice or agreed on by the attorney and the Public Guardian and Trustee, and

(ii) the physician shall cancel the certificate of incompetence filed under section 40 or the director shall cancel the order made under section 61.

Avis de décision

67(5) S''il prend la décision que vise l''alinéa (3)b), le tuteur et curateur public avise les personnes mentionnées à l''alinéa (3)a) et soit le médecin qui a rempli le certificat que vise l''article 40, soit, s''il a été nommé en vertu de l''article 61, le directeur :

a) qu''il continuera à agir à titre de tuteur et curateur public, auquel cas la procuration est révoquée au moment de la remise de l''avis;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.65', 2, 'mb-mental-health-act'),
('mbmha-65-3', 'Manitoba Mental Health Act — s.65 Records', 'b) qu''il ne continuera pas à agir à titre de tuteur et curateur public, auquel cas :

(i) le procureur peut agir en vertu de la procuration à compter de la date à laquelle il reçoit signification de l''avis ou à la date ultérieure que précise celui-ci ou dont conviennent le procureur et le tuteur et curateur public,

(ii) le médecin annule le certificat d''incapacité déposé en application de l''article 40 ou le directeur annule l''ordre donné en application de l''article 61.

More than one attorney

67(5.1) For the purpose of subclause (5)⁠(b)⁠(i), if the power of attorney names more than one attorney as joint attorneys or alternate attorneys, and the Public Guardian and Trustee wishes to terminate the power with respect to one of the attorneys ("former attorney") and the other attorney wishes to act under the power, the other attorney may do so and the power with respect to the former attorney is terminated.

Pluralité de procureurs

67(5.1) Pour l''application du sous-alinéa (5)b)⁠(i), si la procuration nomme plusieurs procureurs à titre de procureurs conjoints ou suppléants, que le tuteur et curateur public souhaitent mettre fin à la procuration à l''égard de l''un d''eux et que l''autre procureur souhaite continuer à exercer ses fonctions, ce dernier peut le faire et la procuration se termine uniquement à l''égard du premier procureur.

Public Guardian and Trustee protected from liability

67(6) No action or proceeding may be commenced against the Public Guardian and Trustee respecting a decision made under this section.

Immunité

67(6) Le tuteur et curateur public bénéficie de l''immunité pour les décisions qu''il prend sous le régime du présent article.

Application to court

67(7) A person to whom a notice is given under subsection (5), or any other person with leave of the court, may apply to the court for

(a) an order cancelling the termination of the enduring power of attorney, and confirming the attorney''s appointment; or

(b) subject to the power, an order appointing another person as the attorney under the power.

Présentation d''une requête

67(7) La personne à qui est donné un avis en application du paragraphe (5) ou toute autre personne avec l''autorisation du tribunal peut présenter une requête au tribunal afin que soit rendue une ordonnance :

a) annulant la révocation de la procuration durable et confirmant la nomination du procureur;

b) sous réserve de la procuration, nommant une autre personne à titre de procureur en vertu de la procuration.

Time for application

67(8) The application to the court must be made within 30 days after the person receives the notice under subsection (5), or within such further period as the court allows.

Délai de présentation de la requête', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.65', 3, 'mb-mental-health-act'),
('mbmha-65-4', 'Manitoba Mental Health Act — s.65 Records', '67(8) La requête est présentée au tribunal dans les 30 jours suivant la réception de l''avis mentionné au paragraphe (5) ou dans le délai supplémentaire qu''accorde le tribunal.

Objection, application to court

67(9) A person to whom a notice is given under subsection (5) may object to the Public Guardian and Trustee''s decision under clause (3)⁠(b) if the person does so in writing and within 30 days after receiving the notice (which is deemed to have been received five days after it has been sent if sent by regular mail). The Public Guardian and Trustee must then apply to the court for an order seeking direction as to whether the person''s best interests would be better served by the Public Guardian and Trustee continuing to act as the committee or by the attorney acting under the valid enduring power of attorney.

S.M. 2013, c. 46, s. 45 and 46.

Requête du tuteur et curateur public

67(9) Le destinataire de l''avis remis en vertu du paragraphe (5) peut s''opposer à la décision prise par le tuteur et curateur public en vertu de l''alinéa (3)b) à la condition de le faire par écrit et dans les 30 jours qui suivent la réception de l''avis, lequel est réputé avoir été reçu le cinquième jour suivant son envoi lorsqu''il lui est envoyé par courrier ordinaire. Le tuteur et curateur public peut alors présenter une requête au tribunal pour qu''il décide si l''intérêt véritable de la personne serait mieux servi par le tuteur et curateur public agissant en qualité de curateur ou par le procureur agissant en vertu de la procuration.

L.M. 2013, c. 46, art. 45 et 46.

COMMITTEE OF PERSON OUTSIDE MANITOBA

NOMINATION D''UN CURATEUR À L''EXTÉRIEUR DE LA PROVINCE', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.65', 4, 'mb-mental-health-act'),
('mbmha-68-0', 'Manitoba Mental Health Act — s.68 Order cancelled if committee appointed in another jurisdiction', 'On the recommendation of the Public Guardian and Trustee, the director shall cancel an order appointing the Public Guardian and Trustee as committee under section 61 if a committee or a person having similar authority is appointed for the incapable person in another jurisdiction.

S.M. 2013, c. 46, s. 46.

Annulation de l''ordre si un curateur est nommé dans un autre ressort

68 Sur la recommandation du tuteur et curateur public, le directeur annule l''ordre portant nomination du tuteur et curateur public à titre de curateur en application de l''article 61 si un curateur ou une personne ayant des pouvoirs similaires est nommé pour l''incapable dans un autre ressort.

L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.68', 0, 'mb-mental-health-act'),
('mbmha-69-0', 'Manitoba Mental Health Act — s.69 Order cancelled if person regains competence outside Manitoba', 'The director shall cancel an order appointing the Public Guardian and Trustee as committee under section 61 if the incapable person is residing in another jurisdiction and a physician licensed to practice medicine in that jurisdiction completes a statement acceptable to the director which indicates that the person is now capable of managing property and of personal care.

S.M. 2013, c. 46, s. 46.

Annulation de l''ordre si la personne retrouve sa capacité à l''extérieur du Manitoba

69 Le directeur annule l''ordre portant nomination du tuteur et curateur public à titre de curateur en application de l''article 61 si la personne incapable réside dans un autre ressort et qu''un médecin autorisé à exercer la médecine dans ce ressort remplisse une déclaration qu''il juge acceptable et qui indique que la personne est capable de gérer ses biens et de s''occuper de ses soins personnels.

L.M. 2013, c. 46, art. 46.

## PART 9

COURT-APPOINTED COMMITTEES

## PARTIE 9

CURATEURS NOMMÉS PAR LE TRIBUNAL

### DIVISION 1

DEFINITIONS

### SECTION 1

DÉFINITION', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.69', 0, 'mb-mental-health-act'),
('mbmha-70-0', 'Manitoba Mental Health Act — s.70 Definition', 'In this Part, "committee" means a committee of property appointed under subsection 75(1) or a committee of both property and personal care appointed under subsection 75(2).

Définition

70 Dans la présente partie, « curateur » s''entend du curateur aux biens nommé en vertu du paragraphe 75(1) ou du curateur à l''égard des biens et des soins personnels nommé en vertu du paragraphe 75(2).

### DIVISION 2

APPLICATION AND APPOINTMENT

### SECTION 2

REQUÊTE ET NOMINATION

APPLICATION

REQUÊTE

Application to court for committee

71(1) Any person resident in the province may apply to the court for an order appointing, in respect of another person,

(a) a committee of property; or

(b) a committee of both property and personal care.

Requête au tribunal

71(1) Tout résident de la province peut présenter une requête au tribunal afin que soit rendue une ordonnance portant nomination, pour une autre personne :

a) d''un curateur aux biens;

b) d''un curateur à l''égard des biens et des soins personnels.

Criteria for committee of property

71(2) An application for an order appointing a committee of property may be made for a person who,

(a) because of mental incapacity, is incapable of managing his or her property; and

(b) needs decisions to be made on his or her behalf about that property.

Critères applicables au curateur aux biens

71(2) La requête en vue de l''obtention d''une ordonnance portant nomination d''un curateur aux biens peut être présentée pour une personne qui :

a) en raison de son incapacité mentale, est incapable de gérer ses biens;

b) a besoin que des décisions soient prises en son nom au sujet des biens en question.

Criteria for committee of both property and personal care

71(3) An application for an order appointing a committee of both property and personal care may be made for a person who meets the criteria set out in clauses (2)⁠(a) and (b) and, in addition,

(a) is incapable of personal care; and

(b) needs decisions to be made on his or her behalf concerning personal care.

Critères applicables au curateur à l''égard des biens et des soins personnels

71(3) La requête en vue de l''obtention d''une ordonnance portant nomination d''un curateur à l''égard des biens et des soins personnels peut être présentée pour une personne qui remplit les critères énoncés aux alinéas (2)a) et b) et qui :

a) est incapable de s''occuper de ses soins personnels;

b) a besoin que des décisions soient prises en son nom au sujet de ses soins personnels.

If another person is already committee

71(4) An application may be made even though the Public Guardian and Trustee or another person is already committee.

S.M. 2013, c. 46, s. 46.

Autre curateur', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.70', 0, 'mb-mental-health-act'),
('mbmha-70-1', 'Manitoba Mental Health Act — s.70 Definition', '71(4) Il est permis de présenter la requête même si le tuteur et curateur public ou une autre personne est déjà curateur.

L.M. 2013, c. 46, art. 46.

Form of application: required documents

72(1) Unless the court directs otherwise, an application under section 71 shall include the following:

(a) an affidavit by the applicant, the proposed committee, or another knowledgeable person, stating

(i) the name and address of the person alleged to be incapable,

(ii) the circumstances that give rise to the application,

(iii) the name and address of the proposed committee,

(iv) the relationship, if any, of the proposed committee to the person,

(v) if the proposed committee is related to the person, the name and address of the person''s spouse, common-law partner, children and any other relatives who are of equal or closer relationship than the proposed committee,

(vi) if the proposed committee is not related to the person, the name and address of the person''s spouse, common-law partner, children, parents and siblings,

(vii) the proposed committee''s consent to act as committee,

(viii) evidence, including age, showing the proposed committee''s capacity to act, and

(ix) the value of the person''s property;

(b) if the person alleged to be incapable is competent to consent, a signed consent from that person to the appointment of the proposed committee and to dispensing with security under section 77;

(c) a signed consent from each person mentioned in subclause (a)⁠(v) or (vi) to the appointment of the proposed committee and to dispensing with security under section 77;

(d) affidavits by at least two physicians describing the mental condition of the person alleged to be incapable.

Documents à l''appui de la requête

72(1) Sauf directives contraires du tribunal, la requête que vise l''article 71 est accompagnée :

a) d''un affidavit du requérant, du curateur proposé ou d''une autre personne bien informée faisant état :

(i) du nom et de l''adresse du présumé incapable,

(ii) des circonstances qui ont donné lieu à la requête,

(iii) du nom et de l''adresse du curateur proposé,

(iv) du lien de parenté, le cas échéant, du curateur proposé avec le présumé incapable,

(v) si le curateur proposé est apparenté au présumé incapable, du nom et de l''adresse du conjoint ou du conjoint de fait du présumé incapable, de ses enfants et de ses autres parents ayant au moins le même degré de consanguinité que le curateur proposé,

(vi) si le curateur proposé n''est pas apparenté au présumé incapable, du nom et de l''adresse du conjoint ou du conjoint de fait du présumé incapable, de ses enfants, de son père et de sa mère et de ses frères et sœurs,', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.70', 1, 'mb-mental-health-act'),
('mbmha-70-2', 'Manitoba Mental Health Act — s.70 Definition', '(vii) du fait que le curateur proposé consent à agir en tant que tel,

(viii) de la preuve, y compris l''âge, démontrant la capacité d''agir du curateur proposé,

(ix) de la valeur des biens du présumé incapable;

b) du consentement signé du présumé incapable à la nomination du curateur proposé et à la dispense de fournir la sûreté prévue à l''article 77, s''il est en état de donner son consentement;

c) du consentement signé de chaque personne mentionnée au sous-alinéa a)⁠(v) ou (vi) à la nomination du curateur proposé et à la dispense de fournir la sûreté prévue à l''article 77;

d) des affidavits d''au moins deux médecins indiquant l''état mental du présumé incapable.

Notice of application

72(2) Unless the court directs otherwise, at least 10 days before an application is heard, the applicant shall serve notice of the application, and a copy of the affidavit in clause (1)⁠(a), on

(a) the person alleged to be incapable;

(b) each person mentioned in subclause (1)⁠(a)⁠(v) or (vi) who has not consented under clause (1)⁠(c);

(c) the Public Guardian and Trustee; and

(d) any other person the court requires to be served.

Avis de la requête

72(2) Sauf directives contraires du tribunal, au moins 10 jours avant l''audition de la requête, le requérant signifie avis de celle-ci et une copie de l''affidavit mentionné à l''alinéa (1)a) :

a) au présumé incapable;

b) à chacune des personnes que vise le sous-alinéa (1)a)⁠(v) ou (vi) qui ne produit pas le consentement prévu à l''alinéa (1)c);

c) au tuteur et curateur public;

d) à toute autre personne qu''indique le tribunal.

Court may dispense with notice

72(3) The court may dispense with the requirement for service on a person referred to in clauses (2)⁠(a) and (b).

S.M. 2002, c. 24, s. 41; S.M. 2013, c. 46, s. 46.

Dispense

72(3) Le tribunal peut accorder une dispense de signification aux personnes que visent les alinéas (2)a) et b).

L.M. 2002, c. 24, art. 41; L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.70', 2, 'mb-mental-health-act'),
('mbmha-73-0', 'Manitoba Mental Health Act — s.73 Public Guardian and Trustee entitled to be heard', 'The Public Guardian and Trustee has a right to be heard respecting an application under section 71.

S.M. 2013, c. 46, s. 46.

Droit du tuteur et curateur public de se faire entendre

73 Le tuteur et curateur public a le droit de se faire entendre au sujet de la requête.

L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.73', 0, 'mb-mental-health-act'),
('mbmha-74-0', 'Manitoba Mental Health Act — s.74 Medical examination', 'Before making an order appointing a committee, the court may require the person alleged to be incapable to submit to an examination by a physician or a psychiatrist, at a time and place to be directed by the court.

Examen médical

74 Avant de rendre une ordonnance portant nomination d''un curateur, le tribunal peut exiger que la personne présumée incapable se fasse examiner par un médecin ou un psychiatre, à la date, à l''heure et au lieu qu''il fixe.

ORDER APPOINTING COMMITTEE

ORDONNANCE PORTANT NOMINATION D''UN CURATEUR

Order appointing committee of property

75(1) The court may make an order appointing a committee of property for a person named in an application under subsection 71(2) if it is satisfied that the person,

(a) because of mental incapacity, is incapable of managing his or her property; and

(b) needs decisions to be made on his or her behalf about that property.

Ordonnance portant nomination d''un curateur aux biens

75(1) Le tribunal peut rendre une ordonnance portant nomination d''un curateur aux biens d''une personne nommée dans la requête que vise le paragraphe 71(2), s''il est convaincu que la personne :

a) d''une part, en raison de son incapacité mentale, est incapable de gérer ses biens;

b) d''autre part, a besoin que des décisions soient prises en son nom au sujet de ses biens.

Order appointing committee of both property and personal care

75(2) The court may make an order appointing a person as committee of both property and personal care for a person named in an application under subsection 71(3) if it is satisfied that the person meets the criteria set out in clauses (1)⁠(a) and (b) and, in addition,

(a) is incapable of personal care; and

(b) needs decisions to be made on his or her behalf concerning personal care.

Ordonnance portant nomination d''un curateur à l''égard des biens et des soins personnels

75(2) Le tribunal peut rendre une ordonnance portant nomination d''un curateur à l''égard des biens et des soins personnels de la personne nommée dans la requête que vise le paragraphe 71(3) s''il est convaincu que cette personne remplit les critères énoncés aux alinéas (1)a) et b) et, à la fois :

a) est incapable de s''occuper de ses soins personnels;

b) a besoin que des décisions soient prises en son nom au sujet de ses soins personnels.

Court to consider enduring power of attorney

75(3) In considering whether a person needs decisions to be made on his or her behalf about property, the court shall have regard to any enduring power of attorney the person has given.

Obligation de tenir compte de la procuration durable', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.74', 0, 'mb-mental-health-act'),
('mbmha-74-1', 'Manitoba Mental Health Act — s.74 Medical examination', '75(3) Afin de déterminer si la personne a besoin que des décisions soient prises en son nom au sujet de ses biens, le tribunal tient compte de toute procuration durable que cette personne a donnée.

Court to consider health care directive

75(4) In considering whether a person needs decisions to be made on his or her behalf concerning personal care, the court shall have regard to whether the person has made a health care directive appointing a proxy.

Obligation de tenir compte des directives en matière de soins de santé

75(4) Afin de déterminer si la personne a besoin que des décisions soient prises en son nom au sujet de ses soins personnels, le tribunal se demande si la personne a établi des directives en matière de soins de santé portant nomination d''un mandataire.

No order for an adult living with an intellectual disability

75(5) The court shall not make an order appointing a committee for a person whose incapacity is due exclusively to an intellectual disability as defined in The Adults Living with an Intellectual Disability Act.

Adulte ayant une déficience intellectuelle

75(5) Le tribunal ne peut rendre une ordonnance portant nomination d''un curateur à l''égard d''une personne dont l''incapacité est exclusivement attribuable à une déficience intellectuelle au sens de la Loi sur les adultes ayant une déficience intellectuelle.

Contents of order

75(6) An order appointing a committee under this section may

(a) be for a limited period as the court considers appropriate; and

(b) contain any other conditions that the court considers appropriate.

Contenu de l''ordonnance

75(6) L''ordonnance portant nomination d''un curateur peut :

a) n''être en vigueur que pendant la période limitée que le tribunal estime appropriée;

b) contenir les autres conditions que le tribunal estime appropriées.

When order takes effect

75(7) An order takes effect immediately unless security is required, in which case the order, or the part of it for which security is required, takes effect when the security is provided.

Prise d''effet de l''ordonnance

75(7) L''ordonnance prend effet immédiatement à moins qu''une sûreté ne soit nécessaire, auquel cas l''ordonnance ou la partie de celle-ci devant faire l''objet d''une sûreté prend effet lorsqu''est fournie la sûreté en question.

Service of order

75(8) A committee appointed by an order under this section shall serve a copy of the order on

(a) the incapable person, unless the court dispenses with service;

(b) each person served with notice of the application under subsection 72(2); and

(c) any other person the court requires to be served.

Signification de l''ordonnance

75(8) Le curateur nommé par ordonnance en vertu du présent article en signifie une copie :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.74', 1, 'mb-mental-health-act'),
('mbmha-74-2', 'Manitoba Mental Health Act — s.74 Medical examination', 'a) à l''incapable, à moins que le tribunal ne lui accorde une dispense de signification;

b) aux personnes à qui est signifié un avis de la requête en application du paragraphe 72(2);

c) à toute autre personne qu''indique le tribunal.

Costs and expenses

75(9) The court may order the costs and expenses of an application under this Division to be paid by a party to the application or out of the property of the person who is or is alleged to be incapable, or partly in one way and partly in another.

Frais et débours

75(9) Le tribunal peut ordonner que les frais et débours qu''entraîne la requête présentée sous le régime de la présente section soient versés par une partie à la requête ou sur les biens de la personne qui est ou serait incapable, ou à la fois par la partie et sur les biens visés.

Court may delegate power to associate judge

75(10) The court may delegate the power to make an order under this section, and any other power it has under this Part, to an associate judge of the court.

S.M. 2023, c. 19, s. 99; S.M. 2023, c. 34, s. 61.

Délégation de pouvoirs à un juge adjoint

75(10) Le tribunal peut déléguer à un juge adjoint le pouvoir de rendre l''ordonnance prévue au présent article et les autres pouvoirs que lui confère la présente partie.

L.M. 2023, c. 19, art. 99; L.M. 2023, c. 34, art. 61; L.M. 2024, c. 9, art. 48.

Two or more committees

76(1) The court may appoint two or more persons jointly as committees of property, or as committees of both property and personal care.

Nombre de curateurs

76(1) Le tribunal peut nommer au moins deux personnes conjointement afin qu''elles agissent à titre de curateurs aux biens ou à titre de curateurs à l''égard des biens et des soins personnels.

Joint committees

76(2) In the event of the death of a joint committee, the surviving committee may exercise all the powers that were granted jointly.

Curateurs conjoints

76(2) Lorsque des curateurs conjoints ont été nommés et que l''un d''eux décède, le ou les survivants peuvent exercer tous les pouvoirs accordés aux curateurs conjoints.

Alternate committee

76(3) The court may appoint an alternate committee to act

(a) in the event of the death of the committee; or

(b) during the temporary absence of the committee.

Autre curateur

76(3) Le tribunal peut nommer un autre curateur afin qu''il agisse :

a) en cas de décès du curateur;

b) en cas d''absence temporaire du curateur.

SECURITY

SÛRETÉ

Security', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.74', 2, 'mb-mental-health-act'),
('mbmha-74-3', 'Manitoba Mental Health Act — s.74 Medical examination', '77(1) Unless the court orders otherwise, a committee shall provide security, with at least two sureties, in an amount double the value of the incapable person''s property.

Sûreté

77(1) Sauf ordonnance contraire du tribunal, le curateur fournit une sûreté, consentie par au moins deux garants, dont le montant correspond au double de la valeur des biens de l''incapable.

Bond

77(2) The security shall be in the form of a bond or other security and be provided on any terms and conditions imposed by the court.

Cautionnement

77(2) La sûreté revêt la forme d''un cautionnement ou une autre forme et est fournie aux conditions que fixe le tribunal.

Public Guardian and Trustee need not provide security

77(3) This section does not apply if the committee is the Public Guardian and Trustee.

S.M. 2013, c. 46, s. 46.

Inapplication du présent article

77(3) Le présent article ne s''applique pas si le curateur est le tuteur et curateur public.

L.M. 2013, c. 46, art. 46.

### DIVISION 3

POWERS AND DUTIES OF COMMITTEES OF PROPERTY

### SECTION 3

ATTRIBUTIONS DES CURATEURS AUX BIENS

POWERS OF COMMITTEE OF PROPERTY

POUVOIRS DU CURATEUR AUX BIENS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.74', 3, 'mb-mental-health-act'),
('mbmha-78-0', 'Manitoba Mental Health Act — s.78 Power to manage property', 'A committee of property shall take into his or her custody or control all of the incapable person''s property that is subject to the committeeship order and may, subject to this Part and the committeeship order, manage, handle, administer and otherwise deal with the property in the same manner as the incapable person could if he or she were capable.

Gestion des biens

78 Le curateur aux biens assume la garde ou la charge des biens de l''incapable qui font l''objet de l''ordonnance de curatelle et peut, sous réserve des autres dispositions de la présente partie et de l''ordonnance, les gérer, s''en occuper et faire toutes autres opérations à leur égard de la même façon que l''incapable pourrait le faire s''il était capable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.78', 0, 'mb-mental-health-act'),
('mbmha-79-0', 'Manitoba Mental Health Act — s.79 Duty of others to provide information and deliver property', 'Any person who has custody or control of property belonging to an incapable person shall

(a) provide the incapable person''s committee of property with any information the committee requests about the property that is known to the person who has custody or control of it; and

(b) deliver the property to the committee when required to do so by the committee.

Obligation de remettre les biens

79 La personne qui assume la garde ou la charge des biens appartenant à l''incapable :

a) fournit au curateur aux biens de l''incapable les renseignements qu''elle possède et que celui-ci lui demande au sujet des biens;

b) remet les biens au curateur lorsque celui-ci lui enjoint de le faire.

Powers of committee

80(1) A committee of property may, in respect of the property of the incapable person that is subject to the committeeship order, and without obtaining the authority or direction of the court, do any or all of the following:

(a) receive, deposit and invest money;

(a.1) make a designation in accordance with section 2.1 of The Beneficiary Designation Act (Retirement, Savings and Other Plans);

(b) purchase, sell, dispose of, encumber or transfer personal property having a fair market value that is not greater than $10,000. or any higher amount prescribed by the regulations;

(c) transfer property held in trust by the incapable person, either solely or jointly with another, to the person beneficially entitled to it;

(d) execute any document on behalf of the incapable person that is necessary to comply with The Homesteads Act;

(e) commence, continue, settle or defend any claim or proceeding respecting the incapable person''s property;

(f) draw, accept and endorse bills of exchange and promissory notes, endorse bonds, debentures, coupons and other negotiable instruments and securities, and assign a right of action;

(g) give or receive a notice on behalf of an incapable person that relates to his or her property;

(h) grant or accept a lease of real property for a term not exceeding three years;

(i) give a consent to the transfer or assignment of a lease if the consent is required;

(j) pay periodically, as may be required, a reasonable amount for the maintenance of the incapable person;

(k) perform a contract entered into by the incapable person before he or she became incapable.

Pouvoirs du curateur

80(1) Le curateur aux biens peut, à l''égard des biens de l''incapable qui font l''objet de l''ordonnance de curatelle et sans autorisation ou directives du tribunal :

a) recevoir, déposer et placer des sommes;

a.1) faire une désignation en vertu de l''article 2.1 de la Loi sur la désignation de bénéficiaires (régimes de retraite, d''épargne et autres);', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.79', 0, 'mb-mental-health-act'),
('mbmha-79-1', 'Manitoba Mental Health Act — s.79 Duty of others to provide information and deliver property', 'b) acheter, vendre, aliéner, grever ou transférer des biens personnels dont la juste valeur marchande ne dépasse pas 10 000 $ ou la somme supérieure que fixent les règlements;

c) transférer des biens que l''incapable détient en fiducie, soit seul, soit conjointement avec quelqu''un d''autre, à la personne qui a un droit bénéficiaire sur ces biens;

d) signer au nom de l''incapable tout document nécessaire à l''observation de la Loi sur la propriété familiale;

e) introduire, continuer, régler ou contester une demande ou une instance ayant trait aux biens de l''incapable;

f) tirer, accepter et endosser des lettres de change et des billets à ordre, endosser des obligations, des débentures, des coupons ainsi que d''autres valeurs mobilières et effets de commerce négociables et céder des droits d''action;

g) donner ou recevoir au nom de l''incapable un avis ayant trait à ses biens;

h) accorder ou accepter des baux à l''égard de biens réels pour une période maximale de trois ans;

i) consentir au transfert ou à la cession d''un bail si son consentement est nécessaire;

j) verser périodiquement, au besoin, une somme raisonnable pour l''entretien de l''incapable;

k) exécuter un contrat que l''incapable a conclu avant de devenir incapable.

Restrictions and conditions

80(2) The powers granted by subsection (1) are subject to any restrictions or conditions imposed by the court.

S.M. 2022, c. 17, s. 8.

Restrictions et conditions

80(2) Les pouvoirs prévus au paragraphe (1) sont assortis des restrictions ou conditions qu''impose le tribunal.

L.M. 2022, c. 17, art. 8.

Powers of committee specifically conferred by court

81(1) The court may, on application by a committee of property, authorize the committee to do any or all of the following in respect of the property of an incapable person under his or her committeeship:

(a) purchase, sell, dispose of, encumber or transfer personal property having a fair market value greater than the amount referred to in clause 80(1)⁠(b);

(b) purchase, sell, dispose of except by way of lease, mortgage, encumber, or transfer real property;

(c) grant or accept a lease of real property for more than three years;

(d) exchange or partition property or give or receive money for equality of exchange or partition;

(e) surrender a lease, with or without accepting a new lease, or accept a surrender of a lease;

(f) carry on the incapable person''s trade or business;

(g) exercise a power or give a consent required for the exercise of a power vested in the incapable person;

(h) exercise a right or obligation to elect belonging to or imposed on the incapable person;

(i) compromise or settle a debt owing by or to the incapable person;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.79', 1, 'mb-mental-health-act'),
('mbmha-79-2', 'Manitoba Mental Health Act — s.79 Duty of others to provide information and deliver property', '(j) make expenditures from the incapable person''s property for gifts, donations or loans;

(k) with or without consideration, surrender, transfer or otherwise dispose of onerous real property of the incapable person.

Pouvoirs conférés par le tribunal

81(1) Le tribunal peut, sur requête du curateur aux biens, autoriser celui-ci à accomplir l''ensemble ou certains des actes suivants à l''égard des biens de l''incapable assujettis à sa curatelle :

a) acheter, vendre, aliéner, grever ou transférer des biens personnels dont la juste valeur marchande est supérieure à la somme mentionnée à l''alinéa 80(1)b);

b) acheter, vendre, aliéner, sauf par bail, hypothéquer, grever ou transférer des biens réels;

c) accorder ou accepter des baux à l''égard de biens réels pour une période de plus de trois ans;

d) échanger ou partager des biens et donner ou recevoir une soulte;

e) résigner un bail, même en n''acceptant pas un nouveau bail, ou accepter une résignation de bail;

f) exploiter le commerce ou l''entreprise de l''incapable;

g) exercer un pouvoir ou donner un consentement nécessaire à l''exercice d''un pouvoir conféré à l''incapable;

h) exercer tout choix que peut ou doit exercer l''incapable;

i) faire une transaction à l''égard de sommes dues à l''incapable ou que celui-ci doit ou régler ces sommes;

j) engager des dépenses sur les biens de l''incapable en vue de dons, de donations ou de prêts;

k) moyennant contrepartie ou non, rétrocéder ou transférer des biens réels de valeur de l''incapable ou en disposer autrement.

Restrictions and conditions

81(2) The powers under subsection (1) may be granted subject to any restrictions and conditions that the court considers appropriate.

Restrictions et conditions

81(2) Les pouvoirs prévus au paragraphe (1) peuvent être assujettis aux restrictions et conditions que le tribunal estime indiquées.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.79', 2, 'mb-mental-health-act'),
('mbmha-82-0', 'Manitoba Mental Health Act — s.82 Compensation', 'A committee of property may, out of the incapable person''s property, receive compensation for services rendered, if he or she has obtained approval to do so from the court. The Public Guardian and Trustee is entitled to compensation without such approval.

S.M. 2013, c. 46, s. 46.

Rémunération

82 Le curateur aux biens peut, sur les biens de l''incapable, recevoir une rémunération pour ses services s''il en a obtenu l''autorisation du tribunal. Le tuteur et curateur public a droit à une rémunération sans cette autorisation.

L.M. 2013, c. 46, art. 46.

DUTIES OF COMMITTEE OF PROPERTY

FONCTIONS DU CURATEUR AUX BIENS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.82', 0, 'mb-mental-health-act'),
('mbmha-83-0', 'Manitoba Mental Health Act — s.83 Fiduciary duties', 'A committee of property is a fiduciary whose powers and duties must be exercised and performed diligently, with honesty and integrity and in good faith, for the benefit of the incapable person.

Obligations de fiduciaire

83 Le curateur aux biens est un fiduciaire dont les attributions doivent être exercées diligemment, honnêtement, de façon intègre et de bonne foi au profit de l''incapable.

Required expenditures

84(1) Subject to any terms and conditions imposed by the court, a committee of property shall make the following expenditures from the incapable person''s property:

(a) expenditures that are reasonably necessary for the incapable person''s support, education and care;

(b) expenditures that are reasonably necessary for the support, education and care of the incapable person''s dependants;

(c) expenditures that are necessary to satisfy the incapable person''s other legal obligations.

Dépenses nécessaires

84(1) Sous réserve des conditions qu''impose le tribunal, le curateur aux biens engage les dépenses suivantes sur les biens de l''incapable :

a) les dépenses qui sont normalement nécessaires à l''entretien, à l''éducation et aux soins de l''incapable;

b) les dépenses qui sont normalement nécessaires à l''entretien, à l''éducation et aux soins des personnes à charge de l''incapable;

c) les dépenses qui sont nécessaires afin que soient remplies les autres obligations légales de l''incapable.

Guiding principles

84(2) The following rules apply to expenditures:

(a) the value of the property, the accustomed standard of living of the incapable person and his or her dependants and the nature of other legal obligations shall be taken into account;

(b) expenditures under clause (1)⁠(b) may be made only if the property is and will remain more than sufficient to provide for expenditures under clause (1)⁠(a);

(c) expenditures under clause (1)⁠(c) may be made only if the property is and will remain more than sufficient to provide for expenditures under clauses (1)⁠(a) and (b).

Principes directeurs

84(2) Les règles suivantes s''appliquent aux dépenses :

a) la valeur des biens, le niveau de vie habituel de l''incapable et de ses personnes à charge ainsi que la nature d''autres obligations légales doivent être pris en considération;

b) les dépenses que vise l''alinéa (1)b) peuvent être engagées uniquement si les biens sont et demeureront plus que suffisants pour le paiement des dépenses que vise l''alinéa (1)a);

c) les dépenses que vise l''alinéa (1)c) peuvent être engagées uniquement si les biens sont et demeureront plus que suffisants pour le paiement des dépenses que visent les alinéas (1)a) et b).

ACCOUNTING BY COMMITTEE OF PROPERTY

REDDITION DE COMPTES DU CURATEUR AUX BIENS

Filing of inventory on appointment

85(1) Unless the court directs otherwise, a committee of property shall,', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.83', 0, 'mb-mental-health-act'),
('mbmha-83-1', 'Manitoba Mental Health Act — s.83 Fiduciary duties', '(a) within six months after being appointed, file with the court an inventory and account of the incapable person''s property, including debts and liabilities, for which he or she is appointed committee;

(b) immediately file a revised inventory and account if any property, including debts and liabilities, is discovered after the inventory and account is filed under clause (a); and

(c) bring in and pass his or her accounts when required to do so by the court.

Dépôt d''un inventaire

85(1) Sauf ordonnance contraire du tribunal, le curateur aux biens :

a) dépose auprès du tribunal, dans les six mois suivant sa nomination, un inventaire et un compte des biens de l''incapable, y compris les dettes, à l''égard desquels il a été nommé curateur;

b) dépose immédiatement un inventaire et un compte révisés si des biens, y compris des dettes, sont découverts après le dépôt de l''inventaire et du compte que vise l''alinéa a);

c) dépose et rend ses comptes lorsque le tribunal lui ordonne de le faire.

Public Guardian and Trustee need not file inventory, etc.

85(2) Subsection (1) does not apply if the committee is the Public Guardian and Trustee.

Exception

85(2) Le paragraphe (1) ne s''applique pas si le curateur est le tuteur et curateur public.

Accounting

85(3) A creditor or a relative of an incapable person, or another interested person with the approval of the court, may, not more often than once a year, apply to the court for an order that the committee of property do one or more of the following:

(a) bring in and pass his or her accounts;

(b) file an inventory of the incapable person''s property, including debts and liabilities;

(c) pay into the court the balance of any property in his or her hands;

(d) do some other thing that the circumstances require.

S.M. 2013, c. 46, s. 46.

Reddition de comptes

85(3) Un des créanciers ou des parents de l''incapable, ou tout autre intéressé avec l''autorisation du tribunal, peut, au maximum une fois par an, présenter une requête au tribunal afin que soit rendue une ordonnance enjoignant au curateur aux biens :

a) de déposer et de rendre ses comptes;

b) de déposer un inventaire des biens de l''incapable, y compris ses dettes;

c) de consigner au tribunal le reste des sommes qu''il possède;

d) d''accomplir tout autre acte que commandent les circonstances.

L.M. 2013, c. 46, art. 46.

Separate account in a financial institution

86(1) A committee of property who deposits money shall open and keep a separate account in his or her name in a bank, trust company or credit union for each incapable person for whom the money so deposited is held.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.83', 1, 'mb-mental-health-act'),
('mbmha-83-2', 'Manitoba Mental Health Act — s.83 Fiduciary duties', 'Compte distinct dans un établissement financier

86(1) Le curateur aux biens qui dépose des sommes ouvre et garde un compte distinct en son nom dans une banque, une compagnie de fiducie ou une caisse populaire pour chaque incapable pour qui les sommes déposées sont détenues.

If committee is the Public Guardian and Trustee or a trust company

86(2) Subsection (1) does not apply if the committee is the Public Guardian and Trustee or a trust company, who may, pending the investment of money held for an incapable person or persons, deposit it in a single account in their own name in a bank, trust company or credit union. The Public Guardian and Trustee may also deposit money in a single account with the Minister of Finance.

S.M. 2013, c. 46, s. 46.

Cas où le curateur est le tuteur et curateur public ou une compagnie de fiducie

86(2) Le paragraphe (1) ne s''applique pas si le curateur est le tuteur et curateur public ou une compagnie de fiducie, qui peut, jusqu''au placement des sommes détenues pour un ou des incapables, les déposer dans un seul compte en leur nom dans une banque, une compagnie de fiducie ou une caisse populaire. Le tuteur et curateur public peut également déposer ces sommes dans un seul compte auprès du ministre des Finances.

L.M. 2013, c. 46, art. 46.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.83', 2, 'mb-mental-health-act'),
('mbmha-87-0', 'Manitoba Mental Health Act — s.87 Accounting on death of committee', 'If a committee of property dies, the executor under the committee''s will or the administrator of his or her estate shall

(a) pass the committee''s accounts; and

(b) deliver any property of the incapable person in his or her custody or under his or her control, and any relevant documents or information, to the incapable person''s new committee of property or as directed by the court.

Reddition de comptes au décès du curateur

87 Au décès du curateur aux biens, l''exécuteur testamentaire ou l''administrateur successoral du curateur :

a) rend des comptes en son nom;

b) remet les biens de l''incapable dont il a la garde ou la charge et les documents ou les renseignements pertinents au nouveau curateur aux biens de l''incapable ou suivant les directives du tribunal.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.87', 0, 'mb-mental-health-act'),
('mbmha-88-0', 'Manitoba Mental Health Act — s.88 Accounting on death of incapable person', 'If an incapable person dies, the committee of property shall

(a) provide an accounting to the executor under the incapable person''s will or the administrator of his or her estate; and

(b) deliver any property of the incapable person in his or her custody or under his or her control, and any relevant documents or information, to the executor or administrator.

Reddition de comptes au décès de l''incapable

88 Au décès de l''incapable, le curateur aux biens :

a) fournit un compte rendu comptable à l''exécuteur testamentaire ou à l''administrateur successoral de l''incapable;

b) remet les biens de l''incapable dont il a la garde ou la charge et les documents ou les renseignements pertinents à l''exécuteur ou à l''administrateur.

Accounting to include notice of designation

88.1 A committee must include notice of any designation made by the committee under section 2.1 of The Beneficiary Designation Act (Retirement, Savings and Other Plans) with an accounting provided under this Part.

S.M. 2022, c. 17, s. 8.

Avis des désignations joint au compte rendu comptable

88.1 Le curateur est tenu de joindre au compte rendu comptable qu''il fournit sous le régime de la présente partie un avis des désignations qu''il a faites en vertu de l''article 2.1 de la Loi sur la désignation de bénéficiaires (régimes de retraite, d''épargne et autres).

L.M. 2022, c. 17, art. 8.

### DIVISION 4

POWERS AND DUTIES OF COMMITTEE OF BOTH PROPERTY AND PERSONAL CARE

### SECTION 4

ATTRIBUTIONS DU CURATEUR À L''ÉGARD DES BIENS ET DES SOINS PERSONNELS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.88', 0, 'mb-mental-health-act'),
('mbmha-89-0', 'Manitoba Mental Health Act — s.89 Powers re property', 'A committee of both property and personal care appointed under subsection 75(2) has the same duties and powers concerning the incapable person''s property as does a committee of property under Division 3.

Pouvoirs concernant les biens

89 Le curateur à l''égard des biens et des soins personnels nommé en vertu du paragraphe 75(2) a, à l''égard des biens de l''incapable, les attributions que la section 3 confère à un curateur aux biens.

Powers re personal care

90(1) Subject to this Division, a committee of both property and personal care appointed under subsection 75(2) has the following powers concerning an incapable person''s personal care:

(a) to determine where and with whom the incapable person shall live, either temporarily or permanently;

(b) subject to section 91, to consent or refuse to consent to medical or psychiatric treatment or health care on the incapable person''s behalf, if a physician informs the committee that the person is not mentally competent to make treatment decisions using the criteria set out in subsection 27(2);

(c) to make decisions about daily living on the incapable person''s behalf; and

(d) to commence, continue, settle or defend any claim or legal proceeding that relates to the incapable person.

Pouvoirs relatifs aux soins personnels

90(1) Sous réserve des autres dispositions de la présente section, le curateur à l''égard des biens et des soins personnels nommé en vertu du paragraphe 75(2) a, à l''égard des soins personnels de l''incapable, les pouvoirs suivants :

a) le pouvoir de déterminer l''endroit où l''incapable doit demeurer et la personne avec qui il doit le faire, de façon temporaire ou permanente;

b) sous réserve de l''article 91, le pouvoir de consentir ou de refuser de consentir à un traitement médical ou psychiatrique ou à des soins de santé au nom de l''incapable si un médecin l''informe que celui-ci est mentalement incapable de prendre des décisions liées au traitement selon les critères énoncés au paragraphe 27(2);

c) le pouvoir de prendre des décisions au sujet de la vie quotidienne au nom de l''incapable;

d) le pouvoir d''introduire, de continuer, de régler ou de contester une demande ou une instance ayant trait à l''incapable.

Restrictions and conditions

90(2) The powers under subsection (1) are subject to any restrictions or conditions imposed by the court.

Restrictions et conditions

90(2) Les pouvoirs prévus au paragraphe (1) sont assortis des restrictions ou conditions qu''impose le tribunal.

LIMITATIONS ON POWERS

RESTRICTIONS CONCERNANT LES POUVOIRS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.89', 0, 'mb-mental-health-act'),
('mbmha-91-0', 'Manitoba Mental Health Act — s.91 Limitation re treatment and health care', 'A committee of both property and personal care may not give or refuse consent to treatment or health care under clause 90(1)⁠(b) if the incapable person, when capable, made a health care directive that appoints a proxy to exercise that power or expresses a decision of the incapable person about the proposed treatment or health care.

Restriction concernant le traitement et les soins de santé

91 Le curateur à l''égard des biens et des soins personnels ne peut exercer le pouvoir prévu à l''alinéa 90(1)b) si l''incapable a, alors qu''il était capable, établi des directives en matière de soins de santé qui nomment un mandataire à cette fin ou qui expriment la décision de l''incapable au sujet du traitement ou des soins de santé projetés.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.91', 0, 'mb-mental-health-act'),
('mbmha-92-0', 'Manitoba Mental Health Act — s.92 Limitation re custody and divorce', 'A committee of both property and personal care may not

(a) change arrangements in respect of custody of or access to a child; or

(b) commence divorce proceedings on behalf of the incapable person;

unless the court has specifically granted that power at the committee''s request.

Restriction concernant la garde et le divorce

92 À moins que le tribunal ne lui ait accordé explicitement, à sa demande, le pouvoir de le faire, le curateur à l''égard des biens et des soins personnels ne peut :

a) modifier des arrangements pris à l''égard de la garde d''un enfant ou à l''égard des droits d''accès se rapportant à un enfant;

b) intenter une action en divorce au nom de l''incapable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.92', 0, 'mb-mental-health-act'),
('mbmha-93-0', 'Manitoba Mental Health Act — s.93 Matters excluded absolutely', 'A committee of both property and personal care may not give consent on the incapable person''s behalf

(a) to medical treatment for the primary purpose of research, if the treatment offers little or no potential benefit to the person;

(b) to sterilization that is not medically necessary for the protection of the incapable person''s health;

(c) to the removal of tissue for transplant or medical education or medical research;

(d) to voluntary admission to a facility; or

(e) to the adoption or guardianship of a child.

Questions exclues de façon absolue

93 Le curateur à l''égard des biens et des soins personnels ne peut consentir au nom de l''incapable à :

a) des traitements médicaux dont le but principal est la recherche, si les traitements ne présentent que peu d''avantages potentiels pour l''incapable ou n''en présentent pas;

b) la stérilisation, si celle-ci n''est pas nécessaire à la protection de la santé de l''incapable du point de vue médical;

c) l''excision de tissus à des fins de transplantation ou de formation ou recherche médicale;

d) l''admission volontaire dans un établissement;

e) l''adoption ou à la tutelle d''un enfant.

DUTIES OF COMMITTEE RESPECTING PERSONAL CARE

FONCTIONS DU CURATEUR À L''ÉGARD DES SOINS PERSONNELS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.93', 0, 'mb-mental-health-act'),
('mbmha-94-0', 'Manitoba Mental Health Act — s.94 Good faith', 'A committee of both property and personal care shall exercise his or her powers and perform his or her duties relating to personal care diligently and in good faith.

Bonne foi

94 Le curateur à l''égard des biens et des soins personnels exerce celles de ses attributions qui ont trait aux soins personnels de façon diligente et de bonne foi.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.94', 0, 'mb-mental-health-act'),
('mbmha-95-0', 'Manitoba Mental Health Act — s.95 Least restrictive and intrusive course of action', 'A committee of both property and personal care shall choose the least restrictive and least intrusive course of action relating to personal care that is available and is appropriate in any particular situation.

Ligne de conduite la moins restrictive possible

95 Le curateur à l''égard des biens et des soins personnels choisit, parmi les lignes de conduite qu''il peut adopter et qui sont appropriées dans une situation donnée, celle qui, relativement aux soins personnels, est la moins restrictive et la moins gênante possible.

Criteria for making health care decisions

96(1) A committee of both property and personal care shall exercise the power to give or refuse consent to treatment or health care under clause 90(1)⁠(b) in accordance with the incapable person''s best interests as described in subsections 28(4) and (5).

Critères applicables à la prise de décisions

96(1) Le curateur à l''égard des biens et des soins personnels exerce le pouvoir prévu à l''alinéa 90(1)b) en fonction de l''intérêt véritable de l''incapable, comme le prévoient les paragraphes 28(4) et (5).

Criteria for making other personal care decisions

96(2) In making decisions about personal care, other than treatment or health care decisions under subsection (1), a committee of both property and personal care shall be guided by the following considerations:

(a) the incapable person''s wishes;

(b) the incapable person''s values and beliefs, if the committee has no knowledge of the incapable person''s wishes and has used reasonable diligence to ascertain whether there are such wishes;

(c) the best interests of the incapable person, if

(i) the committee has no knowledge of the incapable person''s wishes, values and beliefs, and has used reasonable diligence to ascertain whether there are such wishes, values or beliefs, or

(ii) the committee cannot follow those wishes, values or beliefs without endangering the health or safety of the incapable person or another person.

Autres décisions en matière de soins de santé

96(2) À l''occasion de la prise de décisions touchant les soins personnels, à l''exclusion des décisions visées par le paragraphe (1), le curateur à l''égard des biens et des soins personnels tient compte des considérations suivantes :

a) les volontés de l''incapable;

b) les valeurs et les croyances de l''incapable, si le curateur ne connaît pas les volontés de l''incapable et a fait preuve de diligence raisonnable pour déterminer l''existence de telles volontés;

c) l''intérêt véritable de l''incapable, si :

(i) le curateur ne connaît pas les volontés, les valeurs et les croyances de l''incapable et a fait preuve de diligence raisonnable pour déterminer l''existence de telles volontés, de telles valeurs ou de telles croyances,', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.95', 0, 'mb-mental-health-act'),
('mbmha-95-1', 'Manitoba Mental Health Act — s.95 Least restrictive and intrusive course of action', '(ii) le curateur ne peut se conformer à ces volontés, à ces valeurs ou à ces croyances sans mettre en danger la santé ou la sécurité de l''incapable ou d''autrui.

### DIVISION 5

COMMON PROVISIONS RESPECTING ALL COMMITTEES

### SECTION 5

DISPOSITIONS APPLICABLES À TOUS LES CURATEURS', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.95', 1, 'mb-mental-health-act'),
('mbmha-97-0', 'Manitoba Mental Health Act — s.97 Effect of decision by committee', 'Any decision made, action taken, consent given or thing done by a committee in accordance with the order appointing the committee and the requirements of this Part is deemed for all purposes to have been decided, taken, given or done by the incapable person as though he or she were capable.

Effet des actes du curateur

97 Les actes qu''accomplit le curateur en conformité avec l''ordonnance qui le nomme et les exigences de la présente partie sont réputés avoir été accomplis par l''incapable comme s''il était capable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.97', 0, 'mb-mental-health-act'),
('mbmha-98-0', 'Manitoba Mental Health Act — s.98 Contracts binding', 'When a committee enters into a contract on behalf of an incapable person, the contract is binding on the incapable person after the committee''s appointment ends in the same manner and to the same extent as if the incapable person had made the contract when capable.

Caractère obligatoire des contrats

98 Tout contrat conclu par le curateur au nom de l''incapable lie ce dernier après la fin du mandat du curateur comme s''il avait conclu le contrat au moment où il était capable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.98', 0, 'mb-mental-health-act'),
('mbmha-99-0', 'Manitoba Mental Health Act — s.99 Completion of transactions', 'A committee has the power to complete a transaction that the incapable person entered into before becoming incapable.

Achèvement des opérations

99 Le curateur a le pouvoir de mener à terme les opérations que l''incapable a conclues avant de devenir incapable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.99', 0, 'mb-mental-health-act'),
('mbmha-100-0', 'Manitoba Mental Health Act — s.100 Incidental powers', 'A committee may do whatever is necessarily incidental to the exercise of any powers conferred on the committee by or under this Part.

Pouvoirs connexes

100 Le curateur peut accomplir les actes qui sont nécessairement connexes à l''exercice des pouvoirs qui lui sont conférés sous le régime de la présente partie.

### DIVISION 6

TERMINATION, REPLACEMENT AND VARIATION OF APPOINTMENT

### SECTION 6

RÉVOCATION, REMPLACEMENT ET MODIFICATION DE LA NOMINATION

Application for termination, replacement or variation

101(1) Any person may apply to the court for one or more of the following:

(a) termination of a committee''s appointment;

(b) appointment of a person to replace a committee whose appointment has been terminated or who has died;

(c) variation of the committee''s appointment.

Demande de révocation, de remplacement ou de modification

101(1) Toute personne peut présenter une requête au tribunal en vue de l''obtention de l''une ou plusieurs des mesures suivantes :

a) la révocation de la nomination d''un curateur;

b) la nomination d''une personne afin qu''elle remplace un curateur dont la nomination a été révoquée ou qui est décédé;

c) la modification de la nomination d''un curateur.

Notice

101(2) At least 10 days before an application is heard, the applicant shall serve notice of the application on

(a) the committee, if the applicant is not the committee;

(b) the Public Guardian and Trustee; and

(c) any other person the court requires to be served.

Avis

101(2) Au moins 10 jours avant l''audition de la requête, le requérant signifie avis de la requête :

a) au curateur, s''il n''est pas lui-même le curateur;

b) au tuteur et curateur public;

c) à toute autre personne qu''indique le tribunal.

TERMINATION

RÉVOCATION

Decision to terminate

102(1) On an application under clause 101(1)⁠(a), the court

(a) shall make an order terminating the committee''s appointment if it is satisfied that any of the criteria for the appointment of a committee of property under subsection 75(1), or a committee of both property and personal care under subsection 75(2), as the case may be, are no longer met; and

(b) may make an order terminating the committee''s appointment if it is satisfied that terminating the appointment would be in the best interests of the incapable person or that the committee

(i) is unable or unwilling or refuses to act or to continue to act as committee,

(ii) has failed to act in accordance with this Act or the terms and conditions of the appointment,

(iii) has acted in an improper manner or in a manner that has endangered or that may endanger the well-being or property of the incapable person, or

(iv) is no longer a suitable person to act as a committee.

Révocation', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.100', 0, 'mb-mental-health-act'),
('mbmha-100-1', 'Manitoba Mental Health Act — s.100 Incidental powers', '102(1) Saisi de la requête que vise l''alinéa 101(1)a), le tribunal :

a) révoque par ordonnance la nomination du curateur s''il est convaincu que l''un des critères de nomination prévus au paragraphe 75(1) ou 75(2), selon le cas, n''est plus rempli;

b) peut révoquer par ordonnance la nomination du curateur s''il est convaincu que cette mesure serait dans l''intérêt véritable de l''incapable ou que le curateur :

(i) n''est pas en mesure de remplir ses fonctions, n''est pas disposé à les remplir ou refuse de les remplir ou de continuer à le faire,

(ii) a fait défaut de remplir ses fonctions en conformité avec la présente loi ou avec les conditions de sa nomination,

(iii) a agi d''une façon irrégulière ou d''une façon qui a mis ou peut mettre en danger le bien-être ou les biens de l''incapable,

(iv) n''est plus apte à remplir ses fonctions.

Court to be satisfied about alternative arrangements

102(2) Before making an order under subsection (1), the court shall satisfy itself that, if necessary,

(a) suitable arrangements have been made regarding the incapable person''s property or personal care, as the case may be; or

(b) an application has been made to appoint another committee.

S.M. 2013, c. 46, s. 46.

Mesures de rechange

102(2) Avant de rendre l''ordonnance prévue au paragraphe (1), le tribunal doit être convaincu qu''au besoin :

a) des mesures appropriées ont été prises à l''égard des biens ou des soins personnels de l''incapable;

b) une demande a été présentée en vue de la nomination d''un autre curateur.

L.M. 2013, c. 46, art. 46.

Accounting on termination of appointment

103(1) When the court terminates a committeeship order under section 102, it shall direct the committee to pass his or her accounts. However, the court may dispense with the requirement to pass accounts if the termination is ordered because the incapable person has regained capacity.

Reddition de comptes en cas de révocation de la nomination

103(1) S''il révoque la nomination du curateur en vertu de l''article 102, le tribunal ordonne au curateur de rendre ses comptes. Toutefois, le tribunal peut passer outre à cette exigence s''il ordonne la révocation pour le motif que l''incapable a retrouvé sa capacité.

Time for providing accounting

103(2) An accounting required under subsection (1) must be provided within 30 days after the appointment is terminated, or within such further time as the court allows.

Délai prévu pour la reddition de comptes

103(2) La reddition de comptes que vise le paragraphe (1) est fournie dans les 30 jours suivant la révocation de la nomination, ou dans le délai supplémentaire que le tribunal accorde.

Delivery of property', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.100', 1, 'mb-mental-health-act'),
('mbmha-100-2', 'Manitoba Mental Health Act — s.100 Incidental powers', '103(3) A committee whose appointment is terminated shall, as soon as reasonably possible, deliver any property of the incapable person in his or her custody or under his or her control and any relevant records or information to the incapable person if he or she has regained capacity, or to the incapable person''s new committee.

Remise des biens

103(3) Le curateur dont la nomination est révoquée remet, dès que possible, les biens de la personne incapable dont il assume la garde ou la charge ainsi que les documents et les renseignements pertinents à la personne si elle a retrouvé sa capacité ou au nouveau curateur de celle-ci.

REPLACEMENT

REMPLACEMENT

Order to appoint replacement committee

104(1) If, on application under clause 101(1)⁠(b), the court is satisfied that the criteria for the appointment of a committee of property under subsection 75(1), or of both property and personal care under subsection 75(2), as the case may be, continue to be met, the court may appoint a person to replace a committee

(a) whose appointment has been terminated under clause 102(1)⁠(b); or

(b) who has died, where there is no surviving joint committee and where no alternate committee has been appointed.

Nomination d''un curateur suppléant

104(1) Saisi de la requête que vise l''alinéa 101(1)b), le tribunal, s''il est convaincu que les critères de nomination prévus au paragraphe 75(1) ou 75(2), selon le cas, continuent d''être remplis, peut nommer une personne afin qu''elle remplace un curateur :

a) dont la nomination a été révoquée en vertu de l''alinéa 102(1)b);

b) qui est décédé, en l''absence de curateur conjoint survivant et dans le cas où aucun autre curateur n''a été nommé.

Powers of replacement committee

104(2) Unless the court directs otherwise, a committee appointed under subsection (1) has the same powers and duties as the committee he or she replaces, and the appointment is subject to the same terms and conditions as the original appointment.

Pouvoirs du curateur suppléant

104(2) Sauf directives contraires du tribunal, le curateur suppléant nommé en vertu du paragraphe (1) a les attributions du curateur qu''il remplace et sa nomination est assujettie aux mêmes conditions que la nomination initiale.

VARIATION

MODIFICATION', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.100', 2, 'mb-mental-health-act'),
('mbmha-105-0', 'Manitoba Mental Health Act — s.105 Decision to vary appointment', 'On an application under clause 101(1)⁠(c) to vary an appointment, the court may, in accordance with this Part, make a decision to do one or more of the following:

(a) vary the powers conferred or the duties imposed on the committee in the appointment;

(b) vary the terms and conditions of the appointment;

(c) vary the duration of the appointment;

(d) appoint an additional or alternate committee in accordance with section 76 on any terms and conditions that the court considers appropriate.

Modification du mandat

105 Saisi de la requête que vise l''alinéa 101(1)c), le tribunal peut, en conformité avec la présente partie, prendre une ou plusieurs des mesures suivantes :

a) modifier les attributions conférées au curateur dans l''acte de nomination;

b) modifier les conditions de la nomination;

c) modifier la durée du mandat;

d) nommer un curateur supplémentaire ou suppléant en conformité avec l''article 76, aux conditions qu''il estime indiquées.

## PART 10

GENERAL PROVISIONS CONCERNING THE PUBLIC GUARDIAN AND TRUSTEE AS COMMITTEE

## PARTIE 10

DISPOSITIONS GÉNÉRALES CONCERNANT LE TUTEUR ET CURATEUR PUBLIC AGISSANT EN QUALITÉ DE CURATEUR

CONVEYING TITLE TO LAND

TRANSPORT DU TITRE RELATIF À UN BIEN-FONDS

Conveying title to land

106(1) If the Public Guardian and Trustee, acting as an incapable person''s committee of property, sells land on the person''s behalf, the Public Guardian and Trustee may convey title even if he or she no longer acts as committee or the person dies before a conveyance or transfer is executed or registered.

Transport du titre relatif à un bien-fonds

106(1) Le tuteur et curateur public peut, s''il vend un bien-fonds au nom d''une personne incapable en qualité de curateur aux biens de celle-ci, transporter le titre même s''il n''agit plus à titre de curateur ou si la personne décède avant la signature ou l''enregistrement d''un transport ou d''un transfert.

Evidence in documents of sale

106(2) If the Public Guardian and Trustee executes a conveyance of land under subsection (1) after the registered owner''s death, a statement in the conveyance that the land has been sold while the Public Guardian and Trustee was appointed committee for the owner is evidence of the stated facts.

Preuve dans les documents de vente

106(2) Si le tuteur et curateur public signe le transport du titre de bien-fonds que vise le paragraphe (1) après le décès du propriétaire inscrit, toute déclaration que contient le transport et selon laquelle le bien-fonds a été vendu pendant que le tuteur et curateur public était curateur du propriétaire fait foi de leur contenu.

Deemed execution

106(3) For the purpose of registration in a land titles office, a conveyance under this section is deemed to have been executed during the person''s lifetime.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.105', 0, 'mb-mental-health-act'),
('mbmha-105-1', 'Manitoba Mental Health Act — s.105 Decision to vary appointment', 'S.M. 2013, c. 46, s. 46.

Signature présumée

106(3) Aux fins d''un enregistrement dans un bureau des titres fonciers, le transport que vise le présent article est réputé avoir été signé du vivant de l''incapable.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.105', 1, 'mb-mental-health-act'),
('mbmha-107-0', 'Manitoba Mental Health Act — s.107 L.M. 2013, c. 46, art. 46.', 'to 110 [Repealed]

S.M. 2013, c. 46, s. 45.

107 à 110 [Abrogés]

L.M. 2013, c. 46, art. 45.

NON-RESIDENT INCAPABLE PERSONS

INCAPABLES NON-RÉSIDENTS

Administration of estates of persons detained in other provinces

111(1) When a person who has been declared incapable of managing his or her property in another province or territory of Canada has property in Manitoba, the court, upon application by the Public Guardian and Trustee, may appoint, as committee of the person''s property in Manitoba, an official who is administering the person''s property in that other province or territory.

Administration de la succession de personnes détenues dans d''autres ressorts

111(1) Si une personne qui a été déclarée incapable de gérer ses biens dans une autre province ou un territoire du Canada a des biens au Manitoba, le tribunal, sur requête présentée par le tuteur et curateur public, peut nommer, à titre de curateur aux biens de cette personne au Manitoba, un agent qui administre ces biens dans l''autre ressort.

Duties and powers of person appointed

111(2) A person appointed under an order in council under this section has the same powers, duties and protections as does the Public Guardian and Trustee under this Act.

S.M. 2013, c. 46, s. 45 and 46.

Attributions de la personne nommée

111(2) La personne nommée par décret en vertu du présent article jouit des attributions et de l''immunité conférées au tuteur et curateur public sous le régime de la présente loi.

L.M. 2013, c. 46, art. 45 et 46.

MISCELLANEOUS

DISPOSITIONS DIVERSES', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.107', 0, 'mb-mental-health-act'),
('mbmha-112-0', 'Manitoba Mental Health Act — s.112 Evidence of Public Guardian and Trustee''s committeeship', 'A statement in a lease, mortgage, conveyance or other document that the Public Guardian and Trustee acts as committee for a person is evidence of the fact stated.

S.M. 2013, c. 46, s. 46.

Preuve de la curatelle

112 Fait foi de son contenu toute déclaration que contient un document, y compris un bail, une hypothèque ou un transport, selon laquelle le tuteur et curateur public agit à titre de curateur d''une personne.

L.M. 2013, c. 46, art. 46.

Unclaimed money held by Public Guardian and Trustee

113(1) Money that has remained in the Public Guardian and Trustee''s possession or control as committee of property for six years because, in his or her opinion, no person is entitled to it, must be paid over to the Minister of Finance to be paid into the Consolidated Fund.

Sommes non réclamées

113(1) Les sommes qui, pendant une période de six ans, sont demeurées en la possession ou sous la responsabilité du tuteur et curateur public agissant en qualité de curateur aux biens pour le motif que, selon eux, personne n''y a droit sont remises au ministre des Finances afin d''être versées au Trésor.

Payment over of money claimed

113(2) If a person claims to be entitled to money paid over under subsection (1), the Minister of Finance shall, if satisfied as to the claimant''s right and if authorized by an order of the Lieutenant Governor in Council, pay the money to the claimant with any interest that is specified in the order.

S.M. 2013, c. 46, s. 46.

Paiement des sommes réclamées

113(2) Si une personne prétend avoir droit à des sommes remises en application du paragraphe (1), le ministre des Finances, s''il est convaincu du droit de la personne et qu''il soit autorisé par décret du lieutenant-gouverneur en conseil, paie à la personne les sommes ainsi que l''intérêt précisé dans le décret.

L.M. 2013, c. 46, art 46.

## PART 11

GENERAL PROVISIONS

## PARTIE 11

DISPOSITIONS GÉNÉRALES

DIRECTORS AND OTHER STAFF

DIRECTEURS ET AUTRES EMPLOYÉS

Appointment of director and others

114(1) A Director of Psychiatric Services and any other employees required for the administration of this Act may be appointed under Part 3 of The Public Service Act.

Nomination d''un directeur et d''autres employés

114(1) Peuvent être nommés en conformité avec la partie 3 de la Loi sur la fonction publique un directeur des Services psychiatriques et les autres employés nécessaires à l''application de la présente loi.

Authority of Director of Psychiatric Services

114(2) The director may

(a) authorize in writing the transfer of a patient from one facility to another;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.112', 0, 'mb-mental-health-act'),
('mbmha-112-1', 'Manitoba Mental Health Act — s.112 Evidence of Public Guardian and Trustee''s committeeship', '(b) interview relatives of patients and any other persons as to the history and circumstances of a patient or a person for whom a committee may be appointed under Part 8;

(c) require any person to provide information to the director when the information is required for the purpose of carrying out the director''s duties under this Act;

(d) consult with any medical and other experts that he or she considers advisable concerning a patient or a person for whom a committee may be appointed under Part 8;

(e) direct that a person be admitted to a facility when the requirements for admission under this Act are met;

(f) delegate to any suitably qualified person any of the director''s powers, duties or functions under this Act; and

(g) perform any other duties assigned by the minister.

S.M. 2021, c. 11, s. 65.

Pouvoir du directeur des Services psychiatriques

114(2) Le directeur peut :

a) autoriser par écrit le transfert d''un malade d''un établissement à un autre;

b) interroger les parents de malades et d''autres personnes quant aux antécédents et à la situation d''un malade ou d''une personne à l''égard duquel un curateur peut être nommé en vertu de la partie 8;

c) exiger qu''une personne lui fournisse les renseignements nécessaires à l''accomplissement des fonctions que lui confie la présente loi;

d) consulter les spécialistes qu''il estime indiqués, notamment dans le domaine de la médecine, au sujet d''un malade ou d''une personne à l''égard duquel un curateur peut être nommé en vertu de la partie 8;

e) ordonner qu''une personne soit admise dans un établissement lorsque sont remplies les exigences prévues par la présente loi relativement à l''admission;

f) déléguer à toute personne compétente les attributions que lui confère la présente loi;

g) accomplir les autres fonctions que lui confie le ministre.

L.M. 2021, c. 11, art. 65.

Appointment of medical directors

115(1) Each facility shall appoint a medical director for the facility and advise the director promptly of the appointment.

Nomination de directeurs médicaux

115(1) Chaque établissement nomme un directeur médical et avise rapidement le directeur de la nomination.

Authority of medical director

115(2) The medical director of a facility has responsibility for the provision and direction of psychiatric services for that facility, and may

(a) admit and detain mentally disordered persons for examination and treatment in the facility;

(b) consult with any medical and other experts that he or she considers advisable concerning patients in the facility;

(c) unless otherwise directed by the director, refuse to admit or detain any person as a voluntary patient;

(d) delegate to any suitably qualified person any of the medical director''s powers, duties or functions under this Act.

Pouvoir du directeur médical', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.112', 1, 'mb-mental-health-act'),
('mbmha-112-2', 'Manitoba Mental Health Act — s.112 Evidence of Public Guardian and Trustee''s committeeship', '115(2) Le directeur médical d''un établissement est responsable de la prestation et de la direction des services psychiatriques dans l''établissement en question et peut :

a) y admettre et y détenir, aux fins d''examen et de traitement, des personnes ayant des troubles mentaux;

b) consulter les spécialistes qu''il estime indiqués, notamment dans le domaine de la médecine, au sujet des malades de l''établissement;

c) sauf ordre contraire du directeur, refuser d''admettre ou de détenir une personne à titre de malade en cure volontaire;', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.112', 2, 'mb-mental-health-act'),
('mbmha-116-0', 'Manitoba Mental Health Act — s.116 d) déléguer à toute personne compétente les attributions que lui confère la présente loi.', '[Repealed]

S.M. 2021, c. 15, s. 96.

116 [Abrogé]

L.M. 2021, c. 15, art. 96.

REPORTS BY FACILITIES

REMISE DE RAPPORTS PAR LES ÉTABLISSEMENTS

Reports

117(1) The medical director of a facility shall, when requested to do so by the director, provide the director with any information the director requests concerning the detention, care and treatment of persons in the facility and concerning the operation of the facility.

Rapports

117(1) Le directeur médical d''un établissement remet au directeur, sur demande, les renseignements que celui-ci exige concernant le fonctionnement de l''établissement et la détention, les soins et le traitement des personnes qui s''y trouvent.

Form of information

117(2) Information requested under subsection (1) shall be provided in the form and at the time required by the director.

Forme des renseignements

117(2) Les renseignements demandés en vertu du paragraphe (1) sont fournis en la forme et au moment que fixe le directeur.

PROTECTION FROM LIABILITY

IMMUNITÉ', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.116', 0, 'mb-mental-health-act'),
('mbmha-118-0', 'Manitoba Mental Health Act — s.118 Protection from liability', 'No action for damages or other proceeding lies or may be brought personally against the director, a medical director, a psychiatrist, a physician, a member of the review board or of the Review Board established or designated for Manitoba under Part XX.1 of the Criminal Code (Canada), or any other person acting under the authority of, or engaged in the administration of this Act or the regulations for anything done or omitted in good faith in the performance or exercise, or the intended performance or exercise, of any duty or power under this Act or the regulations, or for any neglect or default in the performance or exercise, or intended performance or exercise in good faith of such a duty or power.

Immunité

118 Bénéficient de l''immunité le directeur, les directeurs médicaux, les psychiatres, les médecins, les membres de la Commission d''examen ou de la commission d''examen constituée ou désignée pour le Manitoba en application de la partie XX.1 du Code criminel (Canada) et les autres personnes qui agissent sous l''autorité de la présente loi ou des règlements ou dans le cadre de l''application de ces textes pour les gestes — actes, omissions ou manquements — accomplis de bonne foi dans l''exercice effectif ou censé tel des attributions que leur confèrent les mêmes textes.

OFFENCES

INFRACTIONS

Supply of intoxicants forbidden

119(1) A person who, having been warned by a person under whose charge a patient of a facility has been placed not to supply intoxicants to the patient, knowingly gives or otherwise supplies an intoxicant to the patient is guilty of an offence.

Interdiction de fournir des substances intoxicantes

119(1) Commet une infraction la personne qui, ayant été avertie de ne pas fournir de substance intoxicante à un malade d''un établissement par la personne qui assume la charge de ce malade, lui en donne ou lui en fournit de toute autre manière sciemment.

Definition of "intoxicant"

119(2) In subsection (1), "intoxicant" means liquor as defined in The Liquor, Gaming and Cannabis Control Act, cannabis (marijuana) and a controlled substance as defined in the Controlled Drugs and Substances Act (Canada).

S.M. 2013, c. 51, Sch. B, s. 195; S.M. 2017, c. 22, s. 17; S.M. 2018, c. 9, s. 47.

Définition de « substance intoxicante »

119(2) Au paragraphe (1), « substance intoxicante » s''entend de toute boisson alcoolisée au sens de la Loi sur la réglementation des alcools, des jeux et du cannabis, du cannabis (marijuana) et de toute substance désignée au sens de la Loi réglementant certaines drogues et autres substances (Canada).

L.M. 2013, c. 51, ann. B, art. 195; L.M. 2017, c. 22, art. 17; L.M. 2018, c. 9, art. 47.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.118', 0, 'mb-mental-health-act'),
('mbmha-120-0', 'Manitoba Mental Health Act — s.120 Assisting a patient to leave a facility without permission', 'A person who knowingly assists a patient in a facility to leave the facility without permission is guilty of an offence.

Interdiction d''aider un malade à quitter l''établissement sans permission

120 Commet une infraction quiconque aide sciemment un malade qui se trouve dans un établissement à quitter l''établissement sans permission.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.120', 0, 'mb-mental-health-act'),
('mbmha-121-0', 'Manitoba Mental Health Act — s.121 Obstructing officials', 'A person who obstructs the director, a medical director or any other person in the exercise of powers conferred on him or her by or under this Act, is guilty of an offence.

Entrave

121 Commet une infraction quiconque entrave l''action du directeur, d''un directeur médical ou de toute autre personne agissant dans l''exercice des pouvoirs qui lui sont conférés sous le régime de la présente loi.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.121', 0, 'mb-mental-health-act'),
('mbmha-122-0', 'Manitoba Mental Health Act — s.122 Ill-treating mentally disordered persons', 'A person employed by or on the staff of a facility, or any person having charge, care, control, or supervision of a person with a mental disorder who ill-treats or wilfully neglects the mentally disordered person is guilty of an offence.

Mauvais traitements

122 Commet une infraction quiconque travaille pour un établissement ou fait partie du personnel de celui-ci ou assume la charge, les soins, la garde ou la surveillance d''une personne ayant des troubles mentaux et maltraite ou néglige volontairement cette personne.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.122', 0, 'mb-mental-health-act'),
('mbmha-123-0', 'Manitoba Mental Health Act — s.123 Giving wrong information', 'A person who, for the purpose of obtaining a certificate, the renewal of a certificate or an order under this Act, wilfully supplies the director, a medical director, a psychiatrist, a physician, or any person having the custody, care, control, or supervision of a person with a mental disorder, with any untrue or incorrect information, is guilty of an offence.

Faux renseignements

123 Commet une infraction quiconque, pour obtenir un certificat, le renouvellement d''un certificat ou un ordre ou une ordonnance sous le régime de la présente loi, fournit sciemment des renseignements faux ou inexacts au directeur, à un directeur médical, à un psychiatre, à un médecin ou à toute personne assumant la garde, les soins ou la surveillance d''une personne ayant des troubles mentaux.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.123', 0, 'mb-mental-health-act'),
('mbmha-124-0', 'Manitoba Mental Health Act — s.124 Penalty', 'A person who contravenes any provision of this Act is guilty of an offence and is liable, on summary conviction, to a fine of not more than $2,000. or to imprisonment for a term not exceeding one year, or to both a fine and imprisonment.

Peine

124 Quiconque contrevient à la présente loi commet une infraction et encourt, sur déclaration de culpabilité par procédure sommaire, une amende maximale de 2 000 $ et un emprisonnement maximal d''un an, ou l''une de ces peines.

REGULATIONS

RÈGLEMENTS

Regulations

125(1) The minister may make regulations

(a) designating facilities for the observation, assessment, diagnosis and treatment of persons who are mentally disordered;

(b) governing the operation of facilities;

(c) respecting the cost of maintenance of, and charges to be paid by or on behalf of, patients of facilities;

(d) prescribing forms for use under this Act;

(d.1) for the purposes of subsections 8(1.1), 16(2.1) and 21(1.1), respecting examinations conducted without being in the presence of the person being examined, including

(i) setting out factors to be considered when determining an in-person examination is not reasonably practicable, and

(ii) specifying the manner in which the examination must be conducted;

(d.2) for the purpose of the definition "qualified person" in subsection 15(4), specifying a position or category of positions that a person may hold in order to be qualified, or the training required to be qualified;

(e) prescribing health professions for the purpose of subsection 36(5);

(f) respecting the maximum fees that may be charged to patients for the examination and copying of their clinical records, including providing for circumstances in which fees may be waived;

(g) respecting the accuracy, retention and destruction of clinical records and security safeguards for such records;

(h) governing the review board, including but not limited to,

(i) prescribing the manner in which applications may be made to the review board,

(ii) prescribing the period of time within which a hearing of the review board must begin for the purpose of subsection 53(3),

(iii) prescribing the period of time within which decisions of the review board must be made,

(iv) providing for the remuneration and expenses of members of the review board;

(i) prescribing the fair market value of personal property for the purpose of clause 80(1)⁠(b);

(j) respecting any matter the minister considers necessary or advisable connected with the duties of the Public Guardian and Trustee under this Act;

(k) defining any word or expression used in this Act but not defined in this Act;

(l) generally for the purpose of carrying out the provisions of this Act.

Règlements

125(1) Le ministre peut, par règlement :', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.124', 0, 'mb-mental-health-act'),
('mbmha-124-1', 'Manitoba Mental Health Act — s.124 Penalty', 'a) désigner des établissements pour l''observation, l''évaluation et le traitement des personnes ayant des troubles mentaux et pour la détermination d''un diagnostic à leur égard;

b) régir la gestion des établissements;

c) prendre des mesures concernant le coût de l''entretien des malades qui se trouvent dans des établissements et les frais qu''ils doivent payer ou qui doivent être payés en leur nom;

d) prévoir les formules à utiliser dans le cadre de la présente loi;

d.1) pour l''application des paragraphes 8(1.1), 16(2.1) et 21(1.1), prendre des mesures concernant les examens effectués sans la présence de la personne examinée, notamment :

(i) prévoir les facteurs à prendre en considération pour déterminer qu''un examen en personne n''est pas raisonnablement possible,

(ii) préciser le déroulement de l''examen;

d.2) pour l''application de la définition de « personne compétente » figurant au paragraphe 15(4), désigner des postes ou des catégories de postes ou des types de formation;

e) désigner des professions médicales pour l''application du paragraphe 36(5);

f) prendre des mesures concernant les droits maximaux qui peuvent être exigés des malades pour l''examen et la reproduction de leur dossier médical, et prévoir notamment les circonstances dans lesquelles il peut y avoir dispense de paiement des droits;

g) prendre des mesures concernant l''exactitude, la conservation et la destruction des dossiers médicaux et les dispositions qui doivent être prises en vue de la protection de ces dossiers;

h) régir les activités de la Commission d''examen et, notamment :

(i) prévoir les modalités selon lesquelles les demandes peuvent lui être présentées,

(ii) fixer le délai à l''intérieur duquel ses audiences doivent débuter pour l''application du paragraphe 53(3),

(iii) fixer le délai à l''intérieur duquel ses décisions doivent être rendues,

(iv) prévoir la rémunération et les frais de ses membres;

i) fixer la juste valeur marchande de biens personnels pour l''application de l''alinéa 80(1)b);

j) prendre toute mesure qu''il estime nécessaire ou utile relativement aux fonctions que la présente loi confère au tuteur et curateur public;

k) définir les termes ou les expressions qui sont utilisés dans la présente loi, mais qui n''y sont pas définis;

l) prendre toute autre mesure d''application de la présente loi.

Regulations prescribing charges

125(2) A regulation under clause (1)⁠(c) may prescribe or determine different charges to be paid by different classes of persons.

S.M. 2013, c. 46, s. 46; S.M. 2016, c. 8, s. 3; S.M. 2026, c. 13, s. 18.

Règlement prévoyant des frais

125(2) Un règlement pris en application de l''alinéa (1)c) peut prévoir ou fixer des frais divers que doivent payer différentes catégories de personnes.

L.M. 2013, c. 46, art. 46; L.M. 2016, c. 8, art. 3; L.M. 2026, c. 13, art. 18.

## PART 12', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.124', 1, 'mb-mental-health-act'),
('mbmha-124-2', 'Manitoba Mental Health Act — s.124 Penalty', 'TRANSITIONAL, CONSEQUENTIAL AMENDMENTS, REPEAL AND COMING INTO FORCE

## PARTIE 12

DISPOSITIONS TRANSITOIRES, MODIFICATIONS CORRÉLATIVES, ABROGATION ET ENTRÉE EN VIGUEUR

TRANSITIONAL

DISPOSITIONS TRANSITOIRES

Transitional: definition of "former Act"

126(1) In this section, "former Act" means The Mental Health Act, R.S.M. 1987, c. M110.

Définition de « ancienne loi »

126(1) Dans le présent article, « ancienne loi » désigne la Loi sur la santé mentale, c. M110 des L.R.M. 1987.

Committees continued

126(2) On the coming into force of this Act,

(a) a person who is a committee of the estate of a person under the former Act is deemed to be a committee of property appointed under this Act; and

(b) a person who is a committee of the estate and of the person under the former Act is deemed to be a committee of both property and personal care appointed under this Act.

Maintien des curateurs

126(2) Dès l''entrée en vigueur de la présente loi :

a) toute personne qui est curateur aux biens d''une personne sous le régime de l''ancienne loi est réputée être un curateur aux biens nommé sous le régime de la présente loi;

b) toute personne qui est curateur aux biens et à la personne sous le régime de l''ancienne loi est réputée être un curateur à l''égard des biens et des soins personnels nommé sous le régime de la présente loi.

Certificates continued

126(3) A certificate filed or issued under the former Act and in effect on the coming into force of this Act continues in effect as if filed or issued under this Act.

Maintien des certificats', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.124', 2, 'mb-mental-health-act'),
('mbmha-127-0', 'Manitoba Mental Health Act — s.127 126(3) Les certificats déposés ou délivrés sous le régime de l''ancienne loi et qui ont effet au moment de l''entrée en vigueur de la présente loi conservent leur effet comme s''ils avaient été déposés ou délivrés sous le régime de la présente loi.', 'to 137 NOTE: These sections contained consequential amendments to other Acts which are now included in those Acts.

127 à 137 NOTE : Les modifications corrélatives que contenaient les articles 127 à 137 ont été intégrées aux lois auxquelles elles s''appliquaient.

REPEAL AND COMING INTO FORCE

ABROGATION ET ENTRÉE EN VIGUEUR', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.127', 0, 'mb-mental-health-act'),
('mbmha-138-0', 'Manitoba Mental Health Act — s.138 Repeal', 'The Mental Health Act, R.S.M. 1987, c. M110, is repealed.

Abrogation

138 La Loi sur la santé mentale, c. M110 des L.R.M. 1987, est abrogée.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.138', 0, 'mb-mental-health-act'),
('mbmha-139-0', 'Manitoba Mental Health Act — s.139 C.C.S.M. reference', 'This Act may be cited as The Mental Health Act and referred to as chapter M110 of the Continuing Consolidation of the Statutes of Manitoba.

Codification permanente

139 La présente loi peut être citée sous le titre : Loi sur la santé mentale. Elle constitue le chapitre M110 de la Codification permanente des lois du Manitoba.', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.139', 0, 'mb-mental-health-act'),
('mbmha-140-0', 'Manitoba Mental Health Act — s.140 Coming into force', 'This Act comes into force on a day fixed by proclamation.

Entrée en vigueur

140 La présente loi entre en vigueur à la date fixée par proclamation.

NOTE:S.M. 1998, c. 36 came into force by proclamation on October 29, 1999.

NOTE :Le chapitre 36 des L.M. 1998 est entré en vigueur par proclamation le 29 octobre 1999.

Accessibility

Disclaimer

Copyright

Privacy

Contact Us', 'Mental Health Act CCSM c.M110 (Manitoba Queen''s Printer — unofficial consolidation) — Manitoba statute', 'https://web2.gov.mb.ca/laws/statutes/ccsm/m110.php', 'en', 'corpus', 's.140', 0, 'mb-mental-health-act');


-- Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen's Printer — unofficial consolidation) — New Brunswick statute — generated by scripts/ingest_legal.py
-- (nbmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'nb-mental-health-act';

delete from public.portal_knowledge where source_key = 'nb-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('nbmha-1-0', 'New Brunswick Mental Health Act — s.1 Definitions and interpretation', 'In this Act

“administrator” means the person who is responsible for the administration and management of a psychiatric facility and includes persons designated by the administrator under section 6.2 to act on the administrator’s behalf;(administrateur)

“approved home” means a building, premises or place in relation to which a certificate is issued under section 22;(foyer agréé)

“attending psychiatrist” means the psychiatrist to whom responsibility for the observation, examination, assessment, restraint, care and treatment of a patient has been assigned;(psychiatre traitant)

“Department” means the Department of Health;(Ministère)

“Executive Director” means the person appointed as Executive Director under section 3.2;(directeur général)

“involuntary patient” means a person who is detained in a psychiatric facility under an order made by a tribunal under section 8.1;(malade en placement non volontaire)

“judge” Repealed: 1993, c.50, s.1

“mental disorder” Repealed: 2017, c.4, s.1

“Minister” means the Minister of Health and includes persons designated by the Minister under section 3.1 to act on the Minister’s behalf;(ministre)

“nearest relative” means, in the case of a child or youth under the Minister’s care as defined in the Child and Youth Well-Being Act, the Minister of Social Development, and in any other case(parent le plus proche)

(a)

the guardian appointed by a court of competent jurisdiction, or

(a.1)

if none, the attorney for personal care under the Enduring Powers of Attorney Act, or

(a.2)

Repealed: 2019, c.30, s.31

(b)

if none, the spouse regardless of age, or

(c)

if none or if the spouse is not available, any one of the children who has reached the age of sixteen years, or

(d)

if none or if none is available, either of the parents, or a person who has lawful authority to stand in the place of a parent, or

(e)

if none or if none is available, any one of the brothers or sisters who has reached the age of sixteen years, or

(f)

if none or if none is available, any other next of kin who has reached the age of sixteen years;

“patient” means a person who is under observation, examination, assessment, restraint, care or treatment in a psychiatric facility;(malade)

“peace officer” means(agent de la paix)

(a)

a member of the Royal Canadian Mounted Police,

(b)

a police officer as defined in the Police Act, and

(c)

for the purposes of section 9, a sheriff appointed under the Sheriffs Act;

“physician” means a medical practitioner duly registered under the Medical Act;(médecin)

“prescribed form” Repealed: 2014, c.19, s.1

“psychiatric facility” means a facility for the observation, examination, assessment, restraint, care and treatment of persons suffering from a serious mental illness, and designated as such by the regulations;(établissement psychiatrique)', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.1', 0, 'nb-mental-health-act'),
('nbmha-1-1', 'New Brunswick Mental Health Act — s.1 Definitions and interpretation', '“psychiatrist” means a physician who holds a specialist’s certificate in psychiatry issued by The Royal College of Physicians and Surgeons of Canada or equivalent qualification acceptable to the Minister;(psychiatre)

“Public Trustee” means the Public Trustee appointed under the Public Trustee Act;(curateur public)

“review board” means a review board appointed under section 30;(commission de recours)

“routine clinical medical treatment” means generally recognized and acceptable psychiatric treatment and other generally recognized and acceptable medical treatment that is necessary to effectively treat a serious mental illness;(traitement médical clinique de routine)

“serious mental illness” means a substantial disorder of thought, mood, perception, orientation or memory that grossly impairs a person’s behaviour, judgment, capacity to recognize reality or ability to meet the ordinary demands of life, but does not include an intellectual disability;(maladie mentale grave)

“supervised community care plan” means an individualized plan of care, treatment and supervision established under section 34.01 to support a person who is living in the community or receiving addiction and mental health services under the Regional Health Authorities Act in a live-in setting or who is an inmate in a correctional institution as those terms are defined in the Corrections Act;(plan de soins communautaires supervisés)

“tribunal” means a tribunal appointed under section 7.5.(tribunal)', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.1', 1, 'nb-mental-health-act'),
('nbmha-1.1-0', 'New Brunswick Mental Health Act — s.1.1 Purposes of Part II', 'The purposes of Part II of this Act, as it relates to involuntary custody, detention, restraint, observation, examination, assessment, care and treatment, are

(a)

to protect persons from dangerous behaviour caused by a serious mental illness,

(b)

to provide treatment for persons suffering from a serious mental illness that is likely to result in dangerous behaviour, and

(c)

to provide when necessary for such involuntary custody, detention, restraint, observation, examination, assessment, care and treatment as are the least restrictive and intrusive for the achievement of the purposes set out in paragraphs (a) and (b).

23, s.2; 2017, c.4, s.1

Powers with respect to custody

19, s.2', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.1.1', 0, 'nb-mental-health-act'),
('nbmha-1.2-0', 'New Brunswick Mental Health Act — s.1.2 2025, c.19, s.2', 'For greater certainty, a peace officer, if acting on reasonable grounds, is justified in using the force necessary to take a person into custody and to detain the person, regardless of whether the authority to take the person into custody and to detain the person originates with a certificate issued by a physician or psychiatrist.

19, s.2

I

ADMINISTRATION

Application of the Act', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.1.2', 0, 'nb-mental-health-act'),
('nbmha-3-0', 'New Brunswick Mental Health Act — s.3 Act and regulations prevail', 'Every psychiatric facility has power to carry on its undertaking as authorized by any Act, but, where the provisions of any Act conflict with the provisions of this Act or the regulations, the provisions of this Act and the regulations prevail.

13, s.3

Administration of the Act', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.3', 0, 'nb-mental-health-act'),
('nbmha-3.2-0', 'New Brunswick Mental Health Act — s.3.2 Appointment of Executive Director', 'The Minister shall appoint a person as Executive Director for the purposes of this Act.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.3.2', 0, 'nb-mental-health-act'),
('nbmha-5-0', 'New Brunswick Mental Health Act — s.5 Agreement with the Government of Canada', 'The Minister may, with the authorization of the Lieutenant-Governor in Council, enter into an agreement with the Government of Canada respecting the payment of federal aid in respect to psychiatric facilities or programs.

13, s.5

Forms', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.5', 0, 'nb-mental-health-act'),
('nbmha-5.1-0', 'New Brunswick Mental Health Act — s.5.1 Forms', 'Subject to subsection 9(1), a document required for the purposes of this Act or the regulations shall be on a form provided by the Minister.

19, s.2

II

HOSPITALIZATION PROCEDURES

23, s.5

Refusal of admission', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.5.1', 0, 'nb-mental-health-act'),
('nbmha-6-0', 'New Brunswick Mental Health Act — s.6 Refusal of admission', 'Notwithstanding this or any other Act, but subject to subsection (2), admission to a psychiatric facility may be refused by the authorities at the facility if the immediate needs in the case of the proposed patient are such that hospitalization is not urgent or necessary.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.6', 0, 'nb-mental-health-act'),
('nbmha-6.1-0', 'New Brunswick Mental Health Act — s.6.1 Access to a psychiatric facility', 'Authorities at a psychiatric facility shall not refuse a person who is the subject of an examination certificate issued under section 7.1 access to the facility.

23, s.5

Persons to act on administrator’s behalf', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.6.1', 0, 'nb-mental-health-act'),
('nbmha-6.2-0', 'New Brunswick Mental Health Act — s.6.2 Persons to act on administrator’s behalf', 'An administrator may designate persons to act on the administrator’s behalf for the purposes of this Act.

23, s.5

Admission as a voluntary patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.6.2', 0, 'nb-mental-health-act'),
('nbmha-7-0', 'New Brunswick Mental Health Act — s.7 Admission as a voluntary patient', 'If a physician examines a person and is of the opinion that the person is in need of the observation, examination, assessment, care or treatment provided in a psychiatric facility, the physician may apply to a psychiatric facility to have the person admitted to the facility as a voluntary patient.

13, s.7; 1989, c.23, s.5

Issuance of and authority and duties under an examination certificate', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7', 0, 'nb-mental-health-act'),
('nbmha-7.1-0', 'New Brunswick Mental Health Act — s.7.1 Issuance of and authority and duties under an examination certificate', 'A physician may issue an examination certificate on a form provided by the Minister if the physician examines a person and is of the opinion that the person

(a)

may be suffering from a serious mental illness of a nature or degree so as to require hospitalization in the interests of the person’s own safety or the safety of others, and

(b)

is not suitable for admission as a voluntary patient.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.1', 0, 'nb-mental-health-act'),
('nbmha-7.2-0', 'New Brunswick Mental Health Act — s.7.2 Observation, examination and assessment under an examination certificate', 'A psychiatrist shall observe, examine and assess a person detained in a psychiatric facility under an examination certificate issued under section 7.1 as soon as reasonably possible.

23, s.5

Obligation to notify nearest relative of detention under an examination certificate', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.2', 0, 'nb-mental-health-act'),
('nbmha-7.3-0', 'New Brunswick Mental Health Act — s.7.3 Obligation to notify nearest relative of detention under an examination certificate', 'If a person is detained in a psychiatric facility under an examination certificate issued under section 7.1, the administrator shall in writing notify the person’s nearest relative

(a)

of the detention and of the reasons for and the place of detention, and

(b)

of the person’s right to retain and instruct counsel without delay.

23, s.5

Obligation to inform person detained under an examination certificate', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.3', 0, 'nb-mental-health-act'),
('nbmha-7.4-0', 'New Brunswick Mental Health Act — s.7.4 Obligation to inform person detained under an examination certificate', 'If a person is detained in a psychiatric facility under an examination certificate issued under section 7.1, the attending psychiatrist shall inform the person, when the person is initially detained in the psychiatric facility, of the reasons for and the place of detention and of the person’s right to retain and instruct counsel without delay.

23, s.5

Tribunals', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.4', 0, 'nb-mental-health-act'),
('nbmha-7.5-0', 'New Brunswick Mental Health Act — s.7.5 Tribunals', 'There shall be one or more tribunals appointed by the Lieutenant-Governor in Council in accordance with the regulations.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.5', 0, 'nb-mental-health-act'),
('nbmha-7.6-0', 'New Brunswick Mental Health Act — s.7.6 Psychiatric patient advocate services – duties and rights', 'The Lieutenant-Governor in Council may designate persons, services or organizations as psychiatric patient advocate services.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.6', 0, 'nb-mental-health-act'),
('nbmha-7.7-0', 'New Brunswick Mental Health Act — s.7.7 Psychiatric patient advocate services – alleged negligence', 'If it is alleged that a psychiatric patient advocate service or a psychiatric patient advocate has been negligent in respect of any act, deed, matter or thing made, done, permitted or omitted by the psychiatric patient advocate service or psychiatric patient advocate in or about the execution or intended execution of duties or authorities under this Act, the Province shall defend, negotiate or settle any claim and shall, when necessary, pay all losses, damages, costs and expenses if the psychiatric patient advocate service or psychiatric patient advocate has acted in good faith.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.7.7', 0, 'nb-mental-health-act'),
('nbmha-8-0', 'New Brunswick Mental Health Act — s.8 Release, admission as a voluntary patient or application to tribunal for an order to admit a person as an involuntary patient', 'An attending psychiatrist, after observing, examining and assessing a person who is the subject of an examination certificate issued under section 7.1 or of an order for examination made by a judge under this Act,

(a)

shall release the person from the psychiatric facility if the attending psychiatrist is of the opinion that the person is not in need of the observation, examination, assessment, restraint, care or treatment provided in a psychiatric facility;

(b)

shall admit the person as a voluntary patient if the attending psychiatrist is of the opinion that the person is in need of the observation, examination, assessment, restraint, care or treatment provided in a psychiatric facility and is suitable for admission as a voluntary patient; or

(c)

shall file an application on a form provided by the Minister with the chair of the tribunal having jurisdiction for an order that the person be admitted to a psychiatric facility as an involuntary patient if the attending psychiatrist is of the opinion that

(i)

the person suffers from a serious mental illness,

(ii)

the person’s recent behaviour demonstrates that, because of the serious mental illness, the person is likely to cause serious harm to themselves or to another person or to suffer substantial mental or physical deterioration,

(iii)

the person is not suitable for admission as a voluntary patient, and

(iv)

less restrictive alternatives would be inappropriate.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8', 0, 'nb-mental-health-act'),
('nbmha-8.01-0', 'New Brunswick Mental Health Act — s.8.01 Application to tribunal for an order authorizing the giving of routine clinical medical treatment without consent', 'Before filing an application with the chair of a tribunal under section 8, the attending psychiatrist shall assess the capacity of the person who is the subject of the application, if the person has reached the age of sixteen years, to determine whether, in the attending psychiatrist’s opinion, the person has the capacity to give or refuse to give consent in relation to routine clinical medical treatment.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.01', 0, 'nb-mental-health-act'),
('nbmha-8.1-0', 'New Brunswick Mental Health Act — s.8.1 Order to admit a person as an involuntary patient', 'If the tribunal is of the opinion on an application under section 8 that

(a)

the person suffers from a serious mental illness,

(b)

the person’s recent behaviour demonstrates that, because of the serious mental illness, the person is likely to cause serious harm to themselves or to another person or to suffer substantial mental or physical deterioration,

(c)

the person is not suitable for admission as a voluntary patient,

(d)

less restrictive alternatives would be inappropriate, and

(e)

the person requires hospitalization in the interests of the person’s own safety or the safety of others,

the tribunal shall in writing order that the person be admitted to a psychiatric facility as an involuntary patient.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.1', 0, 'nb-mental-health-act'),
('nbmha-8.11-0', 'New Brunswick Mental Health Act — s.8.11 Order authorizing the giving of routine clinical medical treatment without consent', 'If an application filed with the chair of a tribunal under section 8 includes a request for an order authorizing the giving of routine clinical medical treatment without consent to a person who has not reached the age of sixteen years, the tribunal may make an order in writing authorizing the giving of routine clinical medical treatment without consent to the person if

(a)

it makes an order under section 8.1 in relation to the person,

(b)

it is of the opinion that the treatment is in the best interests of the person, and

(c)

it is of the opinion that, without the treatment, the person would continue to be detained as an involuntary patient with no reasonable prospect of discharge.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.11', 0, 'nb-mental-health-act'),
('nbmha-8.2-0', 'New Brunswick Mental Health Act — s.8.2 Obligation to notify nearest relative of admission as an involuntary patient', 'If a person is admitted to a psychiatric facility as an involuntary patient under an order made by a tribunal under section 8.1, the administrator of the psychiatric facility to which the person is admitted shall in writing notify the person’s nearest relative of the admission.

23, s.5

Care for involuntary patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.2', 0, 'nb-mental-health-act'),
('nbmha-8.3-0', 'New Brunswick Mental Health Act — s.8.3 Care for involuntary patient', 'If a person is admitted to a psychiatric facility as an involuntary patient under an order made by a tribunal under section 8.1, the psychiatric facility to which the person is admitted shall care for the person.

23, s.5

Rights in relation to treatment', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.3', 0, 'nb-mental-health-act'),
('nbmha-8.4-0', 'New Brunswick Mental Health Act — s.8.4 Rights in relation to treatment', 'Subject to subsections (2) and (3), an involuntary patient who has reached the age of sixteen years and who has, in the opinion of the attending psychiatrist, the capacity to give or refuse to give consent in relation to treatment has a right not to be given psychiatric or other medical treatment if the patient does not give consent to the treatment.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.4', 0, 'nb-mental-health-act'),
('nbmha-8.5-0', 'New Brunswick Mental Health Act — s.8.5 2025, c.19, s.13', 'An attending psychiatrist who is of the opinion that an involuntary patient who has reached the age of sixteen years does not have the capacity to give or refuse to give consent in relation to medical treatment that is not routine clinical medical treatment or other psychiatric treatment or for the purposes of section 20 or 27 shall complete and file with the administrator a certificate on a form provided by the Minister to the effect that the involuntary patient does not have the capacity to give or refuse to give consent.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.5', 0, 'nb-mental-health-act'),
('nbmha-8.6-0', 'New Brunswick Mental Health Act — s.8.6 Substitute consent', 'For the purposes of sections 20 and 27, consent may be given or refused on behalf of an involuntary patient who has not reached the age of sixteen years, or who has reached the age of sixteen years but does not have the capacity to give or refuse to give consent, by a person who has reached the age of sixteen years, has the apparent capacity to give or refuse to give consent, is available and willing to make the decision to give or refuse to give the consent and is in one of the following categories:

(a)

in the case of a child or youth under the Minister’s care as defined in the Child and Youth Well-Being Act, the Minister of Social Development;

(b)

the patient’s guardian appointed by a court of competent jurisdiction;

(b.01)

the patient’s decision-making supporter or representative under the Supported Decision-Making and Representation Act;

(b.1)

the patient’s attorney for personal care under the Enduring Powers of Attorney Act;

(b.2)

Repealed: 2019, c.30, s.31

(c)

the patient’s spouse;

(d)

a child of the patient;

(e)

a parent of the patient or a person who has lawful authority to stand in the place of a parent;

(f)

a brother or sister of the patient;

(g)

any other next of kin of the patient;

(h)

Repealed: 2017, c.4, s.1

(i)

the Public Trustee.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.8.6', 0, 'nb-mental-health-act'),
('nbmha-9-0', 'New Brunswick Mental Health Act — s.9 Order for examination', 'A person who believes that another person is suffering from a serious mental illness and should be examined in the interests of the person’s own safety or the safety of others may give information on oath or solemn affirmation to a judge of the Provincial Court and the judge may issue an order for examination on a form prescribed by regulation if the judge is satisfied, after an inquiry, that the examination is necessary and the person refuses to submit to a medical examination.

9(1.1)Where an order for examination is directed to one or more peace officers, the court may, in the order, authorize the peace officer or officers to enter a dwelling described in the order for the purposes of subsection (5), if the judge is satisfied by information on oath or solemn affirmation that the person named or described in the order is or will be present in the dwelling.

9(1.2)An authorization to enter a dwelling granted under subsection (1.1) is subject to the condition that a peace officer to whom the order is directed may not enter the dwelling unless that officer has, immediately before entering the dwelling, reasonable grounds to believe that the person named or described in the order for examination is present in the dwelling.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.9', 0, 'nb-mental-health-act'),
('nbmha-10-0', 'New Brunswick Mental Health Act — s.10 2025, c.19, s.17', 'If a peace officer has reasonable grounds to believe that a person

(a)

has threatened or attempted, or is threatening or attempting, to cause harm to themselves,

(b)

has behaved or is behaving in a way that causes or is likely to cause another person harm or is causing another person to fear harm from the person,

(c)

has shown or is showing a lack of competence to care for themselves,

and if the peace officer is of the opinion that the person is apparently suffering from a serious mental illness of a nature or degree that likely will result in harm to the person or harm to another person and that it would not be reasonable to proceed in accordance with section 9, the peace officer

(d)

may take the person into custody and take the person to a medical facility, physician’s office or psychiatric facility for examination, and

(e)

may require any assistance the peace officer considers necessary from any other peace officer or other person.

13, s.10; 1985, c.4, s.43; 1989, c.23, s.5; 2017, c.4, s.1; 2025, c.19, s.18

Duties of peace officer or other person who takes person into custody

19, s.19', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.10', 0, 'nb-mental-health-act'),
('nbmha-10.1-0', 'New Brunswick Mental Health Act — s.10.1 2025, c.19, s.19', 'A peace officer or other person who takes a person into custody under section 9 or 10 for the purpose of taking the person to a medical facility, physician’s office or psychiatric facility for examination shall promptly

(a)

inform the person of the reasons for the detention and of the person’s right to retain and instruct counsel without delay, and

(b)

tell the person where the person is being taken.

23, s.5; 2025, c.19, s.20

Idem', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.10.1', 0, 'nb-mental-health-act'),
('nbmha-10.2-0', 'New Brunswick Mental Health Act — s.10.2 Idem', 'Subject to sections 10.21 and 10.3, a peace officer or other person who takes a person into custody under section 9 or 10 for the purpose of taking the person to a medical facility, physician’s office or psychiatric facility for examination shall

(a)

retain custody of the person until the person has been examined by a physician or psychiatrist, and

(b)

with the person’s consent, return the person to the person’s residence or, if that is not practicable, to the place where the person was taken into custody, if a physician or psychiatrist advises the peace officer or other person that, in the opinion of the physician or psychiatrist, the person does not require hospitalization for the person’s mental condition.

23, s.5; 2025, c.19, s.21

Transfer by peace officer or other person

19, s.22', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.10.2', 0, 'nb-mental-health-act'),
('nbmha-10.21-0', 'New Brunswick Mental Health Act — s.10.21 2025, c.19, s.22', 'A peace officer or other person who takes a person into custody may transfer custody of the person to a peace officer, a special constable appointed under the Police Act, a sheriff appointed under the Sheriffs Act or an agent as defined in the Private Investigators and Security Services Act.

19, s.22

Authority of peace officer or other person who takes persons into custody

19, s.23', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.10.21', 0, 'nb-mental-health-act'),
('nbmha-10.3-0', 'New Brunswick Mental Health Act — s.10.3 2025, c.19, s.23', 'A person who has custody of another person under section 10.2 or 10.21 may release the person three hours after the person has been taken to a medical facility, physician’s office or psychiatric facility.

23, s.5; 2025, c.19, s.24

Conduct of examination under section 9 or 10', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.10.3', 0, 'nb-mental-health-act'),
('nbmha-11-0', 'New Brunswick Mental Health Act — s.11 Conduct of examination under section 9 or 10', 'An examination referred to in section 9 or 10 shall be conducted as soon as reasonably possible.

13, s.11; 1989, c.23, s.5

Order to admit a voluntary patient as an involuntary patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.11', 0, 'nb-mental-health-act'),
('nbmha-12-0', 'New Brunswick Mental Health Act — s.12 Order to admit a voluntary patient as an involuntary patient', 'An attending psychiatrist shall file an application on a form provided by the Minister with the chair of the tribunal having jurisdiction for an order that a voluntary patient be admitted to a psychiatric facility as an involuntary patient, and in any such case paragraph 8(3)(b), subsections 8(4) and (5) and sections 8.01, 8.1 and 8.11 apply with the necessary modifications, if the attending psychiatrist is of the opinion that

(a)

the voluntary patient in a psychiatric facility suffers from a serious mental illness,

(b)

the voluntary patient’s recent behaviour demonstrates that, because of the serious mental illness, the patient is likely to cause serious harm to themselves or to another person or to suffer substantial mental or physical deterioration,

(c)

the voluntary patient is not suitable to be continued as a voluntary patient, and

(d)

less restrictive measures would be inappropriate.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.12', 0, 'nb-mental-health-act'),
('nbmha-13-0', 'New Brunswick Mental Health Act — s.13 Review, continuation and expiration of detention as an involuntary patient', 'The detention of a person admitted to a psychiatric facility as an involuntary patient shall be reviewed in accordance with the provisions of this Act and, subject to subsections (2) and (3), the period of detention of an involuntary patient may be continued on the completion of a certificate of detention on a form provided by the Minister

(a)

in the case of a first certificate of detention, by the attending psychiatrist on personal examination,

(b)

in the case of a second certificate of detention, by two psychiatrists, one being the attending psychiatrist, on personal examination, or

(c)

in the case of a third or subsequent certificate of detention, by a review board on the recommendation of the attending psychiatrist.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.13', 0, 'nb-mental-health-act'),
('nbmha-13.1-0', 'New Brunswick Mental Health Act — s.13.1 Effect of certificate of detention', 'Subject to subsections 13(8), 13(9) and 13(10), a certificate of detention preserves in full force and effect

(a)

an order made by a tribunal under section 8.1,

(b)

all authorities and responsibilities resulting from an order made by a tribunal under section 8.1,

(c)

an order made by a tribunal under section 8.11 or by a review board under section 30.1 or 30.2 in relation to routine clinical medical treatment, and

(d)

all authorities resulting from an order made by a tribunal under section 8.11 or by a review board under section 30.1 or 30.2 in relation to routine clinical medical treatment.

23, s.5

Transitional provision', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.13.1', 0, 'nb-mental-health-act'),
('nbmha-13.2-0', 'New Brunswick Mental Health Act — s.13.2 Transitional provision', 'A person who is detained under the authority of this Act in a psychiatric facility on an involuntary basis immediately before the commencement of this section shall be deemed, on the commencement of this section, to have been admitted under an order made by a tribunal under section 8.1, to be the subject of an order made by a tribunal under section 8.11 authorizing the giving of routine clinical medical treatment without consent, and to be an involuntary patient for the purposes of this Act, and the provisions of this Act in relation to involuntary patients apply to such persons.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.13.2', 0, 'nb-mental-health-act'),
('nbmha-16-0', 'New Brunswick Mental Health Act — s.16 Repealed', 'Repealed: 1990, c.22, s.30

13, s.16; 1989, c.23, s.5; 1990, c.22, s.30

Access to clinical record', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.16', 0, 'nb-mental-health-act'),
('nbmha-16.1-0', 'New Brunswick Mental Health Act — s.16.1 Access to clinical record', 'A person who has reached the age of sixteen years and has capacity is entitled to examine and to copy the clinical record of, or a copy of the clinical record of, the observation, examination, assessment, restraint, care and treatment of that person in a psychiatric facility.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.16.1', 0, 'nb-mental-health-act'),
('nbmha-17-0', 'New Brunswick Mental Health Act — s.17 Repealed', 'Repealed: 2017, c.29, s.6

13, s.17; 1989, c.23, s.5; 1993, c.50, s.2; 1999, c.32, s.10; 2004, c.8, s.4; 2005, c.P-26.5, s.28; 2013, c.47, s.5; 2017, c.29, s.6

Orders and dispositions under the Provincial Offences Procedure Act and the Criminal Code (Canada)', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.17', 0, 'nb-mental-health-act'),
('nbmha-18-0', 'New Brunswick Mental Health Act — s.18 Orders and dispositions under the Provincial Offences Procedure Act and the Criminal Code (Canada)', 'Any person in relation to whom an order for examination has been made under the Provincial Offences Procedure Act or in relation to whom an assessment order or a disposition has been made under the Criminal Code (Canada), may be admitted to, detained in and discharged from a psychiatric facility in accordance with the law.

13, s.18; 1989, c.23, s.5; 1993, c.50, s.2

Communication written by or sent to a patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.18', 0, 'nb-mental-health-act'),
('nbmha-19-0', 'New Brunswick Mental Health Act — s.19 Communication written by or sent to a patient', 'No person shall open, examine, withhold or in any way obstruct or delay any communication written by or sent to a patient.

13, s.19; 1989, c.23, s.5

Leave of absence from psychiatric facility', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.19', 0, 'nb-mental-health-act'),
('nbmha-20-0', 'New Brunswick Mental Health Act — s.20 Leave of absence from psychiatric facility', 'The administrator of a psychiatric facility may, on the advice of the attending psychiatrist and on such terms and conditions as the administrator may establish, place a patient on leave of absence from the psychiatric facility for a designated period of not more than ten days, if the intention is that the patient shall return to the psychiatric facility.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.20', 0, 'nb-mental-health-act'),
('nbmha-21-0', 'New Brunswick Mental Health Act — s.21 Application of section 20', 'Section 20 does not apply to a patient who is subject to detention other than under this Act.

13, s.21; 1989, c.23, s.5

Approved home', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.21', 0, 'nb-mental-health-act'),
('nbmha-22-0', 'New Brunswick Mental Health Act — s.22 Approved home', 'The Minister may issue a certificate approving a building, premises or place as an approved home for the placement of discharged patients.

13, s.22; 1989, c.23, s.5; 2014, c.19, s.26

Payments re discharged patients in approved homes', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.22', 0, 'nb-mental-health-act'),
('nbmha-23-0', 'New Brunswick Mental Health Act — s.23 Payments re discharged patients in approved homes', 'Payments for the care and maintenance of discharged patients in approved homes may be made in accordance with the regulations.

13, s.23; 1989, c.23, s.5

Absence from psychiatric facility without authorization', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.23', 0, 'nb-mental-health-act'),
('nbmha-24-0', 'New Brunswick Mental Health Act — s.24 Absence from psychiatric facility without authorization', 'If an involuntary patient is absent from a psychiatric facility without authorization, the patient may be apprehended without a warrant by a peace officer or other person at any time within forty-eight hours after the patient’s absence becomes known to the administrator.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.24', 0, 'nb-mental-health-act'),
('nbmha-25-0', 'New Brunswick Mental Health Act — s.25 Transfer to another psychiatric facility', 'On the advice of the attending psychiatrist, the administrator of a psychiatric facility may, if otherwise permitted by law and subject to arrangements being made with the administrator of another psychiatric facility, transfer a patient to that other psychiatric facility upon completing a memorandum of transfer on a form provided by the Minister.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.25', 0, 'nb-mental-health-act'),
('nbmha-26-0', 'New Brunswick Mental Health Act — s.26 Transfer to another facility', 'On the advice of the attending psychiatrist that a patient requires care or treatment that cannot be supplied in the psychiatric facility, the administrator may, if otherwise permitted by law, transfer the patient for that purpose to a facility where such care or treatment is available and return the patient to the psychiatric facility upon the conclusion of such care or treatment.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.26', 0, 'nb-mental-health-act'),
('nbmha-27-0', 'New Brunswick Mental Health Act — s.27 Transfer to a psychiatric facility in another jurisdiction', 'If the Executive Director has reason to believe that it would be in the best interests of an involuntary patient in a psychiatric facility in the Province to be hospitalized in a psychiatric facility in another jurisdiction, the Executive Director, with the approval of a review board and on compliance with the laws respecting hospitalization in that jurisdiction, may by order on a form provided by the Minister authorize the patient’s transfer to and detention in that facility.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.27', 0, 'nb-mental-health-act'),
('nbmha-28-0', 'New Brunswick Mental Health Act — s.28 Admission of a patient from another jurisdiction', 'If the Executive Director has reason to believe that it would be in the best interests of a patient in a psychiatric facility in another jurisdiction to be hospitalized in a psychiatric facility in the Province, the Executive Director may by order on a form provided by the Minister authorize the patient’s transfer and admission to a psychiatric facility in the Province.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.28', 0, 'nb-mental-health-act'),
('nbmha-29-0', 'New Brunswick Mental Health Act — s.29 Discharge of a patient from a psychiatric facility', 'A patient shall be discharged from a psychiatric facility when the patient is no longer in need of the observation, examination, assessment, restraint, care and treatment provided in the facility.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.29', 0, 'nb-mental-health-act'),
('nbmha-30-0', 'New Brunswick Mental Health Act — s.30 Review Boards', 'There shall be one or more review boards appointed by the Lieutenant-Governor in Council in accordance with the Regulations.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.30', 0, 'nb-mental-health-act'),
('nbmha-30.1-0', 'New Brunswick Mental Health Act — s.30.1 Order by review board authorizing the giving of routine clinical medical treatment without consent', 'If a tribunal refuses to make an order under section 8.11 authorizing the giving of routine clinical medical treatment without consent, the attending psychiatrist may file an application on a form provided by the Minister with the chair of the review board having jurisdiction for an inquiry into whether routine clinical medical treatment should be given to an involuntary patient without consent.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.30.1', 0, 'nb-mental-health-act'),
('nbmha-30.2-0', 'New Brunswick Mental Health Act — s.30.2 Idem', 'If an involuntary patient who had reached the age of 16 years at the time of admission, who had the capacity to give or refuse to give consent in relation to routine clinical medical treatment at that time and who gave that consent later refuses to give that consent or loses the capacity to give or to refuse to give that consent, the attending psychiatrist may file an application on a form provided by the Minister with the chair of the review board having jurisdiction for an inquiry into whether routine clinical medical treatment should be given without consent.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.30.2', 0, 'nb-mental-health-act'),
('nbmha-30.3-0', 'New Brunswick Mental Health Act — s.30.3 Order by review board authorizing the giving of specified psychiatric treatment without consent', 'An attending psychiatrist may file an application on a form provided by the Minister with the chair of the review board having jurisdiction for an inquiry into whether specified psychiatric treatment, other than routine clinical medical treatment, should be given without consent if the attending psychiatrist is of the opinion that specified psychiatric treatment other than routine clinical medical treatment should be given to an involuntary patient

(a)

who has not reached the age of 16 years,

(b)

who has reached the age of 16 years but who does not have, in the attending psychiatrist’s opinion, capacity to give or refuse to give consent in relation to the treatment, or

(c)

who has reached the age of 16 years and has, in the attending psychiatrist’s opinion, the capacity to give or refuse to give consent in relation to the treatment, but who refuses to do so.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.30.3', 0, 'nb-mental-health-act'),
('nbmha-31-0', 'New Brunswick Mental Health Act — s.31 Application for inquiry by review board', 'An involuntary patient, or any person on behalf of an involuntary patient, may file an application on a form provided by the Minister with the chair of the review board having jurisdiction for an inquiry into whether

(a)

the involuntary patient suffers from a serious mental illness,

(b)

the involuntary patient’s recent behaviour demonstrates that, because of the serious mental illness, the patient is likely to cause serious harm to themselves or to another person or to suffer substantial mental or physical deterioration,

(c)

the involuntary patient is not suitable for admission as a voluntary patient,

(d)

less restrictive alternatives would be inappropriate, and

(e)

the involuntary patient requires hospitalization in the interests of the patient’s own safety or the safety of others.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.31', 0, 'nb-mental-health-act'),
('nbmha-31.1-0', 'New Brunswick Mental Health Act — s.31.1 Inquiry by review board re routine clinical medical treatment', 'If an involuntary patient or any other person is of the opinion that a treatment being given to the involuntary patient is not routine clinical medical treatment as authorized under section 8.11, 30.1 or 30.2 or is not the specified psychiatric treatment authorized under section 30.3, the involuntary patient or other person may file an application on a form provided by the Minister with the chair of the review board having jurisdiction for an inquiry into whether the treatment being given to the involuntary patient is the treatment authorized.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.31.1', 0, 'nb-mental-health-act'),
('nbmha-32-0', 'New Brunswick Mental Health Act — s.32 Inquiry by review board', 'On receipt by the chair of a review board of an application in writing, the chair shall give notice of the application to the administrator, to the patient and the patient’s nearest relative if the patient or someone acting on behalf of the patient is not the applicant, and to the person to whom the application relates if that person is not a patient, and the review board shall conduct such inquiry as it considers necessary to reach a decision and may hold a hearing, which in the discretion of the review board may be in camera, for the purpose of receiving oral testimony.

32(1.1)The review board shall conduct an inquiry as follows:

(a)

if an application is received under section 31, within five days; or

(b)

if an application is received under section 13, within ten days.

32(1.2)If a hearing is held, the chair of the review board shall give notice of the date, time and place of the hearing to

(a)

the administrator,

(b)

the patient,

(c)

the patient’s nearest relative,

(d)

the attending psychiatrist,

(e)

if the person to whom the application relates is not a patient, that person, and

(f)

the applicant if the applicant is not one of the persons referred to in paragraphs (a) to (e).', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.32', 0, 'nb-mental-health-act'),
('nbmha-33-0', 'New Brunswick Mental Health Act — s.33 Written report of decision of review board', 'On the conclusion of an inquiry, the chair of the review board shall prepare a written report of the decision of the review board and within the time prescribed by regulation transmit a copy of the report to the persons referred to in subsection 32(1.2) and to the Executive Director.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.33', 0, 'nb-mental-health-act'),
('nbmha-34-0', 'New Brunswick Mental Health Act — s.34 Persons subject to detention other than under the Act', 'Nothing in section 33 shall permit the discharge into the community of a person who is subject to detention other than under this Act.

13, s.34; 1989, c.23, s.5

II.I

SUPERVISED COMMUNITY CARE PLAN

4, s.1

Supervised community care plan

4, s.1', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34', 0, 'nb-mental-health-act'),
('nbmha-34.01-0', 'New Brunswick Mental Health Act — s.34.01 2017, c.4, s.1', 'After evaluating a person, an attending psychiatrist, in the case of a person who is hospitalized, or a community psychiatrist, in the case of a person who is not hospitalized, who is responsible for the care of a person may establish a supervised community care plan for the person if the person meets the following conditions:

(a)

the person is suffering from a serious mental illness that

(i)

is continuous in nature,

(ii)

severely limits the person’s functioning in the community, and

(iii)

requires care and treatment;

(b)

the person is a patient or former patient who was admitted to a psychiatric facility or, in the opinion of the psychiatrist, the person has a pattern of behaviour that demonstrates that, because of the serious mental illness, the person is likely to cause serious harm to themselves or to another person or to suffer substantial mental or physical deterioration; and

(c)

in the opinion of the psychiatrist, the person does not have the capacity to give or refuse to give consent to treatment.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.01', 0, 'nb-mental-health-act'),
('nbmha-34.02-0', 'New Brunswick Mental Health Act — s.34.02 2017, c.4, s.1; 2025, c.19, s.38', 'Repealed: 2025, c.19, s.39

4, s.1; 2025, c.19, s.39

Application to review board

19, s.40', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.02', 0, 'nb-mental-health-act'),
('nbmha-34.021-0', 'New Brunswick Mental Health Act — s.34.021 2025, c.19, s.40', 'The psychiatrist referred to in subsection 34.01(1) may make an application to the chair of the review board having jurisdiction to have a person who does not have the capacity to give or refuse to give consent to treatment be made subject to a supervised community care plan if the psychiatrist is of the opinion that it is in the best interests of the person.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.021', 0, 'nb-mental-health-act'),
('nbmha-34.022-0', 'New Brunswick Mental Health Act — s.34.022 2025, c.19, s.40', 'It is the duty of a psychiatric patient advocate service to offer advice and assistance and to provide psychiatric patient advocates to meet, confer with, advise and assist a person who is the subject of an application under subsection 34.021(1) or who is subject to a supervised community care plan.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.022', 0, 'nb-mental-health-act'),
('nbmha-34.03-0', 'New Brunswick Mental Health Act — s.34.03 2017, c.4, s.1', 'If a supervised community care plan is approved by a review board at a hearing, the plan comes into effect on the date indicated by the review board.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.03', 0, 'nb-mental-health-act'),
('nbmha-34.04-0', 'New Brunswick Mental Health Act — s.34.04 2017, c.4, s.1', 'A supervised community care plan shall be developed in collaboration with the person who is subject to the plan, the nearest relative of the person and the health professionals who have agreed to provide care, treatment or supervision in accordance with the plan.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.04', 0, 'nb-mental-health-act'),
('nbmha-34.041-0', 'New Brunswick Mental Health Act — s.34.041 2025, c.19, s.43', 'A supervised community care plan is sufficient authority for a psychiatrist or physician to provide care, treatment and supervision, including conducting diagnostic procedures and administering medication, as outlined in the plan, without the consent of the person who is subject to the plan, and to administer the restraint as is necessary in the opinion of the psychiatrist or physician for this purpose.

19, s.43

Copy of plan

4, s.1', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.041', 0, 'nb-mental-health-act'),
('nbmha-34.05-0', 'New Brunswick Mental Health Act — s.34.05 2017, c.4, s.1', 'Before a supervised community care plan comes into effect, a copy of the plan shall be provided to

(a)

the person who is subject to the plan,

(b)

the nearest relative of the person who is subject to the plan,

(c)

the health professionals named in the plan, and

(d)

the psychiatric patient advocate.

4, s.1; 2025, c.19, s.44

Failure to comply with plan

4, s.1', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.05', 0, 'nb-mental-health-act'),
('nbmha-34.06-0', 'New Brunswick Mental Health Act — s.34.06 2017, c.4, s.1', 'A psychiatrist referred to in subsection 34.01(1), or a health professional who has agreed to provide care, treatment or supervision in accordance with a supervised community care plan, who has reasonable grounds to believe that a person who is subject to the supervised community care plan is not meeting their obligations under the plan shall

(a)

make reasonable efforts to inform the person and the nearest relative of the person, and

(b)

provide reasonable assistance to the person to enable the person to meet their obligations.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.06', 0, 'nb-mental-health-act'),
('nbmha-34.08-0', 'New Brunswick Mental Health Act — s.34.08 2017, c.4, s.1', 'The psychiatrist referred to in subsection 34.01(1) may apply to the review board for a renewal of a supervised community care plan, with or without amendments, on a form provided by the Minister at least 30 days before the date the plan expires.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.08', 0, 'nb-mental-health-act'),
('nbmha-34.09-0', 'New Brunswick Mental Health Act — s.34.09 2017, c.4, s.1', 'If a person who is subject to a supervised community care plan no longer meets the criteria under subsection 34.01(1), in the opinion of the psychiatrist referred to in that subsection, the psychiatrist shall cancel the plan.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.09', 0, 'nb-mental-health-act'),
('nbmha-34.1-0', 'New Brunswick Mental Health Act — s.34.1 2017, c.4, s.1; 2025, c.19, s.50', 'The review board shall conduct a hearing within ten business days after the date an application is filed under subsection 34.021(1) or 34.08(1).', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.1', 0, 'nb-mental-health-act'),
('nbmha-34.2-0', 'New Brunswick Mental Health Act — s.34.2 2017, c.4, s.1; 2025, c.19, s.52', 'Repealed: 2025, c.19, s.53

4, s.1; 2025, c.19, s.53

III

ESTATES

Rights and powers of Public Trustee upon becoming committee of estate of patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.34.2', 0, 'nb-mental-health-act'),
('nbmha-36-0', 'New Brunswick Mental Health Act — s.36 Management of patient’s estate', 'Where a patient is admitted to a psychiatric facility, the patient shall be examined by the attending psychiatrist without delay to determine whether the patient has the capacity to manage their estate.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.36', 0, 'nb-mental-health-act'),
('nbmha-37-0', 'New Brunswick Mental Health Act — s.37 Committee of the estate of a patient', 'Even if a person other than the Public Trustee has been appointed as a representative under the Supported Decision-Making and Representation Act with powers in relation to the patient’s financial matters, The Court of King’s Bench of New Brunswick may, at any time, on the application of the Public Trustee, appoint the Public Trustee as committee of the estate of the patient instead of the person appointed as representative under that Act.

37(1.1)On appointment under subsection (1), the Public Trustee has all the powers, authority, rights, duties and responsibilities conferred or imposed on the Public Trustee under this Act and the Public Trustee Act with regard to the management of estates of patients and a certificate of incapacity shall be deemed to have been issued.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.37', 0, 'nb-mental-health-act'),
('nbmha-38-0', 'New Brunswick Mental Health Act — s.38 Idem', 'The Public Trustee becomes committee of the estate of the patient and shall assume management of the estate upon receipt of an appointment under subsection 36(5).', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.38', 0, 'nb-mental-health-act'),
('nbmha-39-0', 'New Brunswick Mental Health Act — s.39 2025, c.19, s.57', 'The attending psychiatrist may, after examining the patient for that purpose, cancel the patient’s certificate of incapacity, and in such case the administrator shall forward a notice of cancellation on a form provided by the Minister to the Public Trustee.

13, s.39; 1989, c.23, s.8; 2005, c.P-26.5, s.28; 2014, c.19, s.22; 2025, c.19, s.58

Notice of continuance', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.39', 0, 'nb-mental-health-act'),
('nbmha-40-0', 'New Brunswick Mental Health Act — s.40 Notice of continuance', 'A patient who is about to be discharged from a psychiatric facility and whose estate is being managed under this Act by the Public Trustee shall be examined by the patient’s attending psychiatrist to determine whether the patient will, on discharge, have the capacity to manage their estate.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.40', 0, 'nb-mental-health-act'),
('nbmha-41-0', 'New Brunswick Mental Health Act — s.41 When the Public Trustee ceases to be committee', 'The Public Trustee ceases to be committee of the estate of the patient under this Act and shall relinquish management of the estate under this Act

(a)

upon receipt of notice of cancellation of the certificate of incapacity of the patient,

(b)

upon receipt of a revocation in writing, signed and sealed by the patient, of an appointment referred to in subsection 36(5),

(c)

upon receipt of notice of discharge of the patient, unless he has at that time received a notice of continuance, or

(d)

upon the expiration of three months after the patient’s discharge, where a notice of continuance was received.

13, s.41; 2005, c.P-26.5, s.28; 2025, c.19, s.60

Inquiry by review board as to capacity to manage estate

19, s.61', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.41', 0, 'nb-mental-health-act'),
('nbmha-42-0', 'New Brunswick Mental Health Act — s.42 2025, c.19, s.61', 'When a certificate of incapacity or a notice of continuance has been issued, the patient or discharged patient may file an application on a form provided by the Minister with the chair of the review board having jurisdiction to inquire into whether the patient or discharged patient does not have the capacity to manage their estate.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.42', 0, 'nb-mental-health-act'),
('nbmha-43-0', 'New Brunswick Mental Health Act — s.43 Action as litigation guardian when the Public Trustee is committee', 'No person, other than the Public Trustee, shall bring an action as litigation guardian of a person of whose estate the Public Trustee is committee under this Act or by an order made under this Act without the leave of a judge of the court in which the action is intended to be brought, and the Public Trustee shall be served with notice of the application for such leave.

13, s.43; 1986, c.4, s.35; 2005, c.P-26.5, s.28

Service of documents on the Public Trustee and on patient', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.43', 0, 'nb-mental-health-act'),
('nbmha-44-0', 'New Brunswick Mental Health Act — s.44 Service of documents on the Public Trustee and on patient', 'When an action or proceeding is brought or taken against a patient in a psychiatric facility for whom a representative or committee has not been appointed by the court and such action or proceeding is in connection with the estate of such a person, the writ or other document by which the proceedings are commenced and any other document requiring personal service shall be served upon the Public Trustee endorsed with the written statement of the name of the psychiatric facility in which the patient is located, and shall also be served upon the patient, unless in the opinion of the attending psychiatrist personal service upon the patient would cause serious harm to the patient by reason of their mental condition, in which case it shall also be served upon the administrator.

13, s.44; 1989, c.23, s.11; 2005, c.P-26.5, s.28; 2022, c.60, s.76; 2025, c.19, s.63

Interest in proceeds of disposition of property by Public Trustee acting as committee', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.44', 0, 'nb-mental-health-act'),
('nbmha-45-0', 'New Brunswick Mental Health Act — s.45 Interest in proceeds of disposition of property by Public Trustee acting as committee', 'A person of whose estate the Public Trustee is committee under this Act or by an order made under this Act and his heirs, executors, administrators, next of kin, legatees, devisees and assigns shall have the same interest in any money or other property, real or personal, arising from a sale, mortgage, exchange or other disposition by the Public Trustee acting as such committee as they would have had in the property that is the subject of the sale, mortgage, exchange or other disposition if no sale, mortgage, exchange or other disposition had been made, and the surplus money or property shall be of the same nature as the property sold, mortgaged, exchanged or disposed of.

13, s.45; 2005, c.P-26.5, s.28

Suspending or voiding of power of attorney

30, s.31', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.45', 0, 'nb-mental-health-act'),
('nbmha-46-0', 'New Brunswick Mental Health Act — s.46 2019, c.30, s.31', 'On the Public Trustee becoming committee of the estate of a person by an order made under this Act or by an appointment under subsection 36(5)

(a)

the authority of any attorney for property appointed by the person under the Enduring Powers of Attorney Act is suspended until the Public Trustee ceases to be committee of the estate, and

(b)

any power of attorney of the person other than an enduring power of attorney under the Enduring Powers of Attorney Act is void.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.46', 0, 'nb-mental-health-act'),
('nbmha-47-0', 'New Brunswick Mental Health Act — s.47 Evidence that the Public Trustee is committee', 'Any recital in a lease, mortgage or conveyance that a person is a patient in a psychiatric facility and that the Public Trustee is the patient’s committee under this Act is admissible in evidence as prima facie proof of the facts recited.

13, s.47; 2005, c.P-26.5, s.28; 2025, c.19, s.64

When the powers of the Public Trustee as committee may be exercised', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.47', 0, 'nb-mental-health-act'),
('nbmha-48-0', 'New Brunswick Mental Health Act — s.48 When the powers of the Public Trustee as committee may be exercised', 'The powers conferred upon the Public Trustee as committee of the estate of the patient under this Act may be exercised

(a)

until the committeeship is terminated notwithstanding that the patient has been discharged from the psychiatric facility,

(b)

to carry out and complete any transaction entered into by the patient before he became a patient in a psychiatric facility,

(c)

to carry out and complete any transaction entered into by the committee before the committeeship has been terminated.

13, s.48; 2005, c.P-26.5, s.28

Fees and reimbursement for expenses of committeeship', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.48', 0, 'nb-mental-health-act'),
('nbmha-48.1-0', 'New Brunswick Mental Health Act — s.48.1 Fees and reimbursement for expenses of committeeship', 'With regard to acting as committee of the estate of a person under this Act, the Public Trustee may charge such fees as are provided for in the Public Trustee Act and the regulations under that Act and is entitled to be reimbursed for expenses in accordance with that Act.

P-26.5, s.28

Repealed', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.48.1', 0, 'nb-mental-health-act'),
('nbmha-49-0', 'New Brunswick Mental Health Act — s.49 Repealed', 'Repealed: 2005, c.P-26.5, s.28

13, s.49; 2005, c.P-26.5, s.28

Fraudulent and void gifts, grants, alienations, conveyances and transfers of property', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.49', 0, 'nb-mental-health-act'),
('nbmha-50-0', 'New Brunswick Mental Health Act — s.50 Fraudulent and void gifts, grants, alienations, conveyances and transfers of property', 'Every gift, grant, alienation, conveyance or transfer of property made by a person who is or becomes a patient shall be deemed to be fraudulent and void as against the Public Trustee if the same was not made for full and valuable consideration actually paid or sufficiently secured to that person or if the purchaser or transferee has notice of his mental condition.

13, s.50; 2005, c.P-26.5, s.28

Authority of Public Trustee to exercise powers of executor', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.50', 0, 'nb-mental-health-act'),
('nbmha-51-0', 'New Brunswick Mental Health Act — s.51 Authority of Public Trustee to exercise powers of executor', 'Upon the death of a patient and until letters probate of the will or letters of administration of the estate of the patient are granted to the Public Trustee or are granted to a person other than the Public Trustee and notice of the granting of the letters probate or letters of administration is given to the Public Trustee, the Public Trustee may continue to manage the estate under this Act, exercising in respect of the management of the estate all the powers that an executor would have if the property were devised or bequeathed to the executor in trust for payment of debts and distribution of the residue.

13, s.51; 2005, c.P-26.5, s.28; 2025, c.19, s.65

Liability of Public Trustee to account', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.51', 0, 'nb-mental-health-act'),
('nbmha-52-0', 'New Brunswick Mental Health Act — s.52 Liability of Public Trustee to account', 'The Public Trustee is liable to account as to the manner in which the Public Trustee has managed the property of the patient under this Act, in the same way and subject to the same responsibilities as any trustee, guardian or committee duly appointed for a similar purpose may be called upon to account.

13, s.52; 2005, c.P-26.5, s.28; 2025, c.19, s.66

Management of estate after discharge', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.52', 0, 'nb-mental-health-act'),
('nbmha-53-0', 'New Brunswick Mental Health Act — s.53 Management of estate after discharge', 'Where a person with respect to whom a notice of continuance has been received by the Public Trustee may not, based upon a report of the attending psychiatrist or other evidence available to the Public Trustee, have capacity to manage their estate upon the termination of the committeeship or a person discharged has refused or neglected to take their property or any part of their property from the Public Trustee, the Public Trustee may apply to The Court of King’s Bench of New Brunswick for directions as to the disposal of such property, and the court may make such order as it deems just, and may in its discretion order that the Public Trustee continue to manage the estate of such person with all the powers, authority, rights, duties and responsibilities that the Public Trustee would have had under this Act and the Public Trustee Act with regard to the management of the estate if the committeeship had not been terminated.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.53', 0, 'nb-mental-health-act'),
('nbmha-54-0', 'New Brunswick Mental Health Act — s.54 Payments to patient’s family and other dependants', 'The Public Trustee shall, out of the money in the Public Trustee’s hands belonging to a patient for whom the Public Trustee is committee under this Act, pay such sums as the Public Trustee considers advisable to the patient’s family or other persons dependent on the patient.

13, s.54; 1989, c.23, s.13; 2005, c.P-26.5, s.28

Money in court to be paid to the Public Trustee', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.54', 0, 'nb-mental-health-act'),
('nbmha-55-0', 'New Brunswick Mental Health Act — s.55 Money in court to be paid to the Public Trustee', 'If there is any money in court to the credit of the patient, it shall be paid out to the Public Trustee upon his written application, and it is not necessary to obtain an order of the Court or a judge for such purpose.

13, s.55; 2005, c.P-26.5, s.28

Repealed', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.55', 0, 'nb-mental-health-act'),
('nbmha-56-0', 'New Brunswick Mental Health Act — s.56 Repealed', 'Repealed: 2005, c.P-26.5, s.28

13, s.56; 2005, c.P-26.5, s.28

Estate of patient in a psychiatric facility in another jurisdiction', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.56', 0, 'nb-mental-health-act'),
('nbmha-57-0', 'New Brunswick Mental Health Act — s.57 Estate of patient in a psychiatric facility in another jurisdiction', 'Where a person who is suffering from a serious mental illness is a patient in a psychiatric facility in another province or territory of Canada and has estates situate in New Brunswick, the Lieutenant-Governor in Council may appoint the official of the other province or territory who is charged with the duty of managing the estate of that person in the other province or territory to be committee of the estate in New Brunswick.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.57', 0, 'nb-mental-health-act'),
('nbmha-58-0', 'New Brunswick Mental Health Act — s.58 Appointment of trust company', 'Upon the request of the Minister, or of any person having a financial interest in the estate of the patient, the Lieutenant-Governor in Council may appoint a trust company to act jointly with the Public Trustee under this Act as committee of the estate of the patient with respect to whose estate such request was made, and may arrange for suitable remuneration for such trust company, to be paid out of the estate of such patient.

13, s.58; 2005, c.P-26.5, s.28; 2014, c.19, s.26

IV

MAINTENANCE AND PROPERTY

Definitions', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.58', 0, 'nb-mental-health-act'),
('nbmha-59-0', 'New Brunswick Mental Health Act — s.59 Definitions', 'In this part

“child” includes a son and daughter;(enfant)

“maintenance” includes the cost and expenses connected with the apprehension, conveyance, examination, detention, care and treatment of a patient in a psychiatric facility;(entretien)

“person bound to provide or care for a patient” includes(personne tenue de subvenir aux besoins d’un malade ou d’en prendre soin)

(a)

a person whose spouse is the patient,

(b)

a person whose child is the patient, and

(c)

a person who is required by legal contract or by a statute of the Province to provide or care for the patient.

13, s.59; 2008, c.45, s.20; 2025, c.19, s.68

Liability for patient maintenance', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.59', 0, 'nb-mental-health-act'),
('nbmha-60-0', 'New Brunswick Mental Health Act — s.60 Liability for patient maintenance', 'Every patient admitted to a psychiatric facility who has at the time of their admission or subsequently comes into the possession of property is liable for their maintenance.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.60', 0, 'nb-mental-health-act'),
('nbmha-61-0', 'New Brunswick Mental Health Act — s.61 Destitute patient', 'Notwithstanding section 60 the costs and expenses of maintenance of a destitute patient shall be paid out of the Consolidated Fund on the order of the Minister where the Social Welfare Supervisor or Administrator certifies that such patient is destitute.

13, s.61; 2014, c.19, s.26

Costs respecting proceedings under sections 9, 10, 14, and 15', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.61', 0, 'nb-mental-health-act'),
('nbmha-62-0', 'New Brunswick Mental Health Act — s.62 Costs respecting proceedings under sections 9, 10, 14, and 15', 'The necessary costs and expenses incurred under section 9, 10, 14 or 15 in determining the mental condition of a person and in conveying the person to and from a psychiatric facility shall be paid out of the Consolidated Fund on the order of the Minister.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.62', 0, 'nb-mental-health-act'),
('nbmha-63-0', 'New Brunswick Mental Health Act — s.63 Inquiry of officer-in-charge respecting estate, agreement or bond', 'Where a patient is admitted to a psychiatric facility, the officer-in-charge shall make a full and thorough inquiry respecting the estate, either in existence or in prospect, of the patient and of its sufficiency, free from all claims of his family, to supply the means necessary for his maintenance in the psychiatric facility as provided in the regulations.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.63', 0, 'nb-mental-health-act'),
('nbmha-64-0', 'New Brunswick Mental Health Act — s.64 Notice of payment of maintenance, evidence', 'The officer-in-charge shall on the first day of each month, or quarterly, send a written notice to the person liable for the payment of the maintenance of any patient, giving the date of the patient’s admission to the psychiatric facility and the amount that is due and owing for his maintenance, as provided by the regulations, and in that notice a demand shall be made by the officer-in-charge upon the person liable for payment of maintenance for such sum as is due and owing, and the sum shall be paid forthwith on the demand.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.64', 0, 'nb-mental-health-act'),
('nbmha-65-0', 'New Brunswick Mental Health Act — s.65 Recovery of maintenance', 'In case of refusal or neglect to pay the sum so demanded, the Director or any officer whom he designates may apply to a judge of The Court of King’s Bench of New Brunswick for an order for the payment of the amount then due.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.65', 0, 'nb-mental-health-act'),
('nbmha-66-0', 'New Brunswick Mental Health Act — s.66 Limitation of actions', 'No action, prosecution or other proceedings shall be brought or be instituted against any officer, nurse, clerk, attendant or other employee of a psychiatric facility, or against any other person, for an act done in pursuance of execution or intended execution of any duty or authority under this Act or the regulations, or in respect of any alleged neglect or default in the execution of any such duty or authority, without the consent of the Attorney General.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.66', 0, 'nb-mental-health-act'),
('nbmha-67-0', 'New Brunswick Mental Health Act — s.67 Offences', 'A person who violates or fails to comply with any provision of the regulations commits an offence punishable under Part II of the Provincial Offences Procedure Act as a category B offence.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.67', 0, 'nb-mental-health-act'),
('nbmha-67.1-0', 'New Brunswick Mental Health Act — s.67.1 2025, c.19, s.72', 'The Minister shall periodically initiate a review of this Act, with the first review to be completed no later than November 1, 2032, and subsequent reviews to be completed every ten years after that.

19, s.72

Regulations', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.67.1', 0, 'nb-mental-health-act'),
('nbmha-68-0', 'New Brunswick Mental Health Act — s.68 Regulations', 'The Lieutenant-Governor in Council may make regulations

(a)

designating and classifying psychiatric facilities;

(b)

Repealed: 2004, c.16, s.1

(c)

prescribing further duties of inspectors appointed under this Act;

(d)

exempting any psychiatric facility or class thereof from the application of Part II;

(e)

classifying patients, and limiting the classes of patients that may be admitted to any psychiatric facility or class thereof;

(f)

respecting the examination and detention of persons and the admission, detention, leave of absence, absence without authorization, transfer, discharge and placement of patients;

(g)

providing for the issuance and revocation of certificates of approval to approved homes;

(h)

prescribing standards for approved homes;

(i)

providing for payments and prescribing the amounts thereof to be made to approved homes for the care and maintenance of discharged patients;

(i.01)

prescribing other information for the purposes of paragraph 34.04(2)(j);

(i.1)

prescribing interest rates for the purposes of subsection 35(4);

(i.2)

respecting the composition and appointment of tribunals, including the appointment of alternate members of tribunals to act in the place of members who for any reason cannot act;

(i.21)

respecting the terms of office of members of tribunals and their reappointment;

(i.22)

respecting quorums in relation to tribunals and making the decisions of a majority of the members the decision of the tribunal;

(i.23)

respecting the circumstances in which the chair of a tribunal may act alone, and the duties, authorities and powers of the chair when so acting;

(i.24)

respecting the duties, authorities and powers of tribunals in addition to those described in this Act;

(i.25)

prescribing the manner in which applications may be made to a tribunal;

(i.26)

governing and regulating hearings and other proceedings of tribunals;

(i.27)

prescribing the time within which decisions or orders of tribunals shall be made;

(i.28)

respecting the admissibility and evidentiary value of an examination report and of an attending psychiatrist’s certificates filed with the chair of a tribunal or of a review board on an application under this Act;

(i.29)

respecting the conditions under which the attendance of a person who is the subject of an application under section 8 or 12 may be waived by a tribunal;

(i.3)

Repealed: 2025, c.19, s.73

(i.4)

respecting the establishment and operation of psychiatric patient advocate offices;

(i.5)

respecting the duties, authorities and powers of psychiatric patient advocate services and psychiatric patient advocates in addition to those described in the Act;

(i.6)

providing for the remuneration and expenses of psychiatric patient advocate services and psychiatric patient advocates;

(i.61)

respecting the composition and appointment of review boards, including the appointment of alternate members of review boards to act in the place of members who for any reason cannot act;

(i.62)', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.68', 0, 'nb-mental-health-act'),
('nbmha-68-1', 'New Brunswick Mental Health Act — s.68 Regulations', 'respecting the terms of office of members of review boards and their reappointment;

(i.63)

respecting quorums in relation to review boards and making the decisions of a majority of the members the decision of the review board;

(i.7)

respecting the duties, authorities and powers of review boards in addition to those described in this Act;

(j)

prescribing the manner in which applications may be made to a review board;

(k)

governing and regulating hearings and other proceedings of review boards;

(l)

prescribing the time in which decisions or recommendations of review boards shall be transmitted;

(m)

Repealed: 2025, c.19, s.73

(n)

conferring auxiliary functions upon review boards;

(o)

exempting any psychiatric facility or class thereof from the application of Part III;

(o.1)

respecting records to be maintained for persons who receive services from a psychiatric facility, or class of psychiatric facility, including the contents of the records and the preparation, maintenance, storage, removal and destruction of records;

(p)

prescribing the form required for the purposes of subsection 9(1);

(q)

Repealed: 1989, c.23, s.18

(r)

generally, for the control of all other matters in any way relating to psychiatric facilities, or for the better carrying out of the provisions of this Act.', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.68', 1, 'nb-mental-health-act'),
('nbmha-69-0', 'New Brunswick Mental Health Act — s.69 Application of Provincial Hospital Act', 'A patient who immediately before this Act comes into force is in The Provincial Hospital by virtue of section 19, 21, 23, 26, 32 or 32A of the Provincial Hospital Act, chapter 179 of the Revised Statues, 1952, shall be deemed to be an involuntary patient under this Act.

13, s.69

Replacement of Official Committee by Administrator of Estates', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.69', 0, 'nb-mental-health-act'),
('nbmha-70-0', 'New Brunswick Mental Health Act — s.70 Replacement of Official Committee by Administrator of Estates', 'Where the Official Committee is immediately before the commencement of this Act committee of the estate of a patient, the Administrator of Estates shall continue as committee as if a certificate of incapacity had been issued and forwarded to the Administrator of Estates under subsection 36(3).

13, s.70; 2025, c.19, s.74

Repealed', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.70', 0, 'nb-mental-health-act'),
('nbmha-71-0', 'New Brunswick Mental Health Act — s.71 Repealed', 'Repealed: 1989, c.23, s.19

13, s.73; 1989, c.23, s.19

N.B. This Act is consolidated to September 30, 2025.

Copy

Select this element

Select parent element

Unselect all

Copy to Drafting

Copy to LAW

####

Copy to Clipboard

To copy : Ctrl+C

OK', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.71', 0, 'nb-mental-health-act'),
('nbmha-0-0', 'New Brunswick Mental Health Act — s.0 OK', 'Advanced search (includes point-in-time)

Consolidated Acts and Regulations

Acts

by title

by chapter

by Minister

Regulations

by regulation number

Annual Acts and Regulations

Acts

by year

Regulations

by year

Access Rules of Court

by rule number

Repealed Legislation (2011 onward)

Acts

by title

Drafted, consolidated and published with © Irosoft LIMS, 2026

Feedback

Disclaimer

Privacy Statement

#### Selections

####

Show

Selections in current document

All selections in the collection

Selected elements

Delete all selections

Show selections

Close

#### Cyberlex

Version 2.2.6.0', 'Mental Health Act SNB 1973 c.M-10 (New Brunswick Queen''s Printer — unofficial consolidation) — New Brunswick statute', 'https://laws.gnb.ca/en/document/cs/M-10', 'en', 'corpus', 's.0', 0, 'nb-mental-health-act');


-- Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen's Printer — unofficial consolidation) — Newfoundland & Labrador statute — generated by scripts/ingest_legal.py
-- (nlmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'nl-mental-health-act';

delete from public.portal_knowledge where source_key = 'nl-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('nlmha-2-0', 'Newfoundland Mental Health Care and Treatment Act — s.2 (1) In this Act', '(a)

"administrator" means the person in charge of administrative functions within a psychiatric unit and includes his or her designate;

(b)

"attending physician" means the physician who is given responsibility for the observation, care and treatment of a person during the period that a certificate or order in respect of the person is in effect and includes an attending psychiatrist;

(c)

"board" means the Mental Health Care and Treatment Review Board established under section 56;

(d)

"certificate" means a certificate issued under this Act and includes a certificate of involuntary admission and a certificate of renewal;

(e)

"community treatment order" means an order issued under subsection 40(2);

(f)

"community treatment plan" means the plan referred to in paragraph 40(2)(c) that is a required part of a community treatment order;

(g)

"court" means, unless the context indicates otherwise, the Provincial Court of Newfoundland and Labrador

and includes a judge of the Provincial Court

whether sitting in court or in chambers;

(h)

"facility" means a place where a psychiatric assessment may be conducted and includes a physician’s office;

(i)

"involuntary patient" means a person who is the subject of 2 certificates of involuntary admission issued in accordance with section 17 or a certificate of renewal issued in accordance with paragraph 30(2)(a);

(j)

"judge" means, unless the context indicates otherwise, a Provincial Court

judge appointed under the Provincial Court

Act, 1991

and includes the chief judge;

(k)

"mental disorder" means a disorder of thought, mood, perception, orientation or memory that impairs

(i)

judgment or behaviour,

(ii)

the capacity to recognize reality, or

(iii)

the ability to meet the ordinary demands of life,

and in respect of which psychiatric treatment is advisable;

(l)

"minister" means the minister appointed under the Executive Council Act

to administer this Act;

(m)

"next of kin" means the first named person or a member of the category of person on the following list who has reached the age of 19 years and is mentally competent and available:

(i)

a spouse or cohabiting partner,

(ii)

son or daughter,

(iii)

father or mother,

(iv)

brother or sister,

(v)

grandson or granddaughter,

(vi)

grandfather or grandmother,

(vii)

uncle or aunt, and

(viii)

nephew or niece;

(n)

"nurse practitioner" means a nurse practitioner as defined in the Nurses Act;

(o)

"peace officer" means

(i)

a member of the Royal Canadian Mounted Police,

(ii)

a member of the Royal Newfoundland Constabulary, and

(iii)

a sheriff, sub-sheriff, bailiff and deputy sheriff appointed under the Sheriff''s Act, 1991;

(p)

"physician" means a person who is licensed to engage in the practice of medicine in the province or is otherwise lawfully engaged in the practice of medicine in the province;

(q)', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.2', 0, 'nl-mental-health-act'),
('nlmha-2-1', 'Newfoundland Mental Health Care and Treatment Act — s.2 (1) In this Act', '"psychiatric unit" means a facility which is a hospital or part of a hospital and that has been designated by the minister for the observation, assessment, detention, custody, restraint, treatment, care and supervision of a person with a mental disorder;

(r)

"psychiatrist" means a physician who holds a specialist’s certificate in psychiatry issued by The Royal College of Physicians and Surgeons of Canada or equivalent qualification acceptable to the minister;

(s)

"psychosurgery" means a procedure that by direct access to the brain removes, destroys or interrupts the normal connections of the brain for the primary purpose of treating a mental disorder but does not include neurosurgical procedures designed to treat reliably diagnosed organic brain conditions or epilepsy;

(t)

"representative" means a person, other than a rights advisor, who has reached the age of 19 years and who is mentally competent and available who has been designated by, and who has agreed to act on behalf of, a person with a mental disorder and, where no person has been designated, the representative shall be considered to be the next of kin, unless the person with the mental disorder objects;

(u)

"rights advisor" means a person appointed under section 13; and

(v)

"voluntary patient" means a person who remains in a psychiatric unit with his or her consent or with the consent of a substitute decision-maker.

(2)

A person who has a duty to inform or to advise under this Act satisfies that duty by informing or advising another to the best of his or her ability and in a manner that addresses the special needs of the person receiving the information or advice, whether or not that person understands the information or advice.

(3)

For the purpose of this Act, except where otherwise indicated, a reference to "approved form" means a form approved by the minister.

2006 cM-9.1 s2; 2024 cN-5.1 s62

Back to Top

Purpose', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.2', 1, 'nl-mental-health-act'),
('nlmha-3-0', 'Newfoundland Mental Health Care and Treatment Act — s.3 (1) The purpose of the Act is as follows:', '(a)

to provide for the treatment, care and supervision of a person with a mental disorder that is likely to result in dangerous behaviour or in substantial mental or physical deterioration or serious physical impairment;

(b)

to protect a person with a mental disorder from causing harm to himself or herself or another and to prevent a person with a mental disorder from suffering substantial mental or physical deterioration or serious physical impairment;

(c)

to provide for the apprehension, detention, custody, restraint, observation, assessment, treatment and care and supervision of a person with a mental disorder by means that are the least restrictive and intrusive for the achievement of the purpose set out in paragraphs (a) and (b); and

(d)

to provide for the rights of persons apprehended, detained, restrained, admitted, assessed, treated and cared for and supervised under this Act.

(2)

Nothing in this Act shall be considered to affect the rights or privileges of a person except as specifically set out in this Act.

2006 cM-9.1 s3', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.3', 0, 'nl-mental-health-act'),
('nlmha-4-0', 'Newfoundland Mental Health Care and Treatment Act — s.4 (1) The minister may, by order published in Part I of the Gazette,', 'designate a facility or a part of a facility, a class or classes of facilities, a hospital or part of a hospital, or other place as a psychiatric unit for the assessment, treatment, care, supervision, custody or other purpose relating to persons having a mental disorder and upon publication of the order the facility, part of the facility, class or classes of facility, hospital or part of a hospital or other place described in the order shall operate and be used for the purpose specified in that order.

(2)

The minister may approve forms for the purpose of this Act.

2006 cM-9.1 s4

Back to Top

Agreements', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.4', 0, 'nl-mental-health-act'),
('nlmha-5-0', 'Newfoundland Mental Health Care and Treatment Act — s.5 The minister may enter into agreements with the Government of Canada or another province or territory', 'of Canada

or with a person, entity or organization with respect to

(a)

the provision and funding of mental health services;

(b)

the transfer, reception, observation, assessment, detention, custody, restraint, treatment, care and supervision of persons with a mental disorder in a psychiatric unit;

(c)

the assumption of all or part of the charges incurred by a resident of the province detained in or admitted to a hospital, mental health facility, psychiatric unit or treatment facility in another province or territory of Canada; and

(d)

the sharing of costs, the provision of services, and treatment, care and supervision of persons with a mental disorder.

2006 cM-9.1 s5

Back to Top

Review of Act', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.5', 0, 'nl-mental-health-act'),
('nlmha-7-0', 'Newfoundland Mental Health Care and Treatment Act — s.7 (1) An action shall not be brought against, and an administrator, a physician, a psychiatrist, a rights advisor, a nurse practitioner, a health care professional, the board, a panel appointed by the chairperson of the board, a member of the board, or another person or organization shall not be liable for an act or failure to act, or for a proceeding initiated or carried out or purportedly initiated or carried out in good faith under this Act, or for carrying out duties or obligations under this Act or for an application, decision, order, certificate, notice or other authorization made or enforced or purported to be made or enforced in good faith under this Act.', '(2)

An action shall not be brought against, and a facility, a psychiatric unit, a hospital authority, a peace officer or the Crown or an officer, employee, servant or agent of a facility, a psychiatric unit, a hospital authority, a peace officer or the Crown shall not be liable for a tort committed by a person who is subject to a certificate or order issued under this Act while that certificate or order is in effect.

2006 cM-9.1 s7

Back to Top

Regulations', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.7', 0, 'nl-mental-health-act'),
('nlmha-8-0', 'Newfoundland Mental Health Care and Treatment Act — s.8 The Lieutenant-Governor in Council may make regulations', '(a)

prescribing the duties, functions and powers of rights advisors in addition to the duties, functions and powers prescribed by this Act;

(b)

respecting appeals to the Trial Division from a decision of the board;

(c)

prescribing the duties of the board and panels appointed under this Act and of the chairperson and members of the board, in addition to the requirements of this Act;

(d)

respecting the assessment, admission, detention, custody, treatment, authorized leave, transfer, discharge and placement of persons having a mental disorder, including the specification of the contents of a certificate, order or other authorization or documentation in relation to the assessment, admission, detention, custody, treatment, leave, transfer or discharge of a person, in addition to the requirements of this Act;

(e)

respecting the annual report of the board;

(f)

respecting the proceedings of the board and of panels of the board, including the form and content of applications to the board, the conduct of hearings, the reception of evidence, the disposition of applications, the internal rules and procedures of the board and panels and the provision of notice and other communications to parties to an application and witnesses;

(g)

respecting and governing community treatment orders and community treatment plans, including the contents of orders and their administration and enforcement;

(h)

prescribing persons or classes of persons, in addition to physicians and nurse practitioners, who may complete and sign a certificate of involuntary admission;

(i)

prescribing a place or classes of place at which a person may be detained pending conveyance to a psychiatric unit as provided for in section 25 and the powers and duties of persons in charge of that place or class of place with respect to the detained person;

(j)

respecting the exercise of the rights set out in Part II of this Act;

(k)

defining a word or expression used but not defined in this Act;

(l)

re-defining or further defining a word or expression defined in this Act; and

(m)

generally

to give effect to the purpose of this Act.

2006 cM-9.1 s8; 2013 c13 s7

Back to Top

Offence', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.8', 0, 'nl-mental-health-act'),
('nlmha-9-0', 'Newfoundland Mental Health Care and Treatment Act — s.9 (1) A person who, for the purpose of obtaining a certificate, a renewal of a certificate, an order or other authorization under this Act, wilfully supplies an administrator, physician, nurse practitioner, psychiatrist or other person authorized by the regulations, a peace officer or another person having the custody, care, control or supervision of a person with a mental disorder, with untrue or incorrect information, is guilty of an offence.', '(2)

A person who commits an offence under subsection (1) is liable, on summary conviction, to a fine of not more than $2,000.

2006 cM-9.1 s9', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.9', 0, 'nl-mental-health-act'),
('nlmha-10-0', 'Newfoundland Mental Health Care and Treatment Act — s.10 Where a person is apprehended by a peace officer under the authority of subsection 18(2) or 19(4) or section 20, the peace officer shall promptly inform the person', '(a)

of the reasons for his or her apprehension or detention;

(b)

that he or she is being taken to a facility for an involuntary psychiatric assessment; and

(c)

that he or she has the right to retain and instruct counsel without delay.

2006 cM-9.1 s10

Back to Top

Duties of facility on apprehension or detention', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.10', 0, 'nl-mental-health-act'),
('nlmha-11-0', 'Newfoundland Mental Health Care and Treatment Act — s.11 (1) Where a person is conveyed to a facility for the purpose of an involuntary psychiatric assessment under the authority of subsection 18(2) or 19(4) or section 20, or is detained in a psychiatric unit under the authority of section 34 or 74 or subsection 81(4), upon arrival at the facility or at the time of detention, as the case may be, or if the person is apparently not able to understand, as soon as the person appears able to understand the information, the attending physician or his or her designate shall ensure that the person', '(a)

is informed

(i)

where he or she is being detained,

(ii)

the purpose of the detention, and

(iii)

that he or she has the right to retain and instruct counsel without delay; and

(b)

is provided with a copy of the certificate, order or other authorization under which he or she is apprehended or detained as soon as is reasonably practicable.

(2)

The person in charge of a facility shall make best efforts to determine whether a person referred to in subsection (1) has a representative and, where a representative has been ascertained,

(a)

ensure that the representative is informed as soon as is practicable following the person''s arrival at or detention in the facility that

(i)

the person is being detained in the facility for the purpose of an involuntary psychiatric assessment, and

(ii)

the person detained has the right to retain and instruct counsel without delay; and

(b)

provide the representative with a copy of the certificate, order or other authorization under which the person has been apprehended or detained.

(3)

A person who is detained in a facility for the purpose of an involuntary psychiatric assessment under section 18, 19, 20, 34, 74 or subsection 81(4) shall not be denied

(a)

access at any time to the person''s legal counsel and the right to consult with legal counsel in private either in person or by other means;

(b)

access to a telephone to make or receive calls;

(c)

access to the person''s representative and the right to meet in private with the representative either in person or by other means; and

(d)

where applicable, access to visitors during scheduled visiting hours.

(4)

The rights referred to in paragraphs (3)(b) to (d) may be subject to the reasonable limits that are prescribed in the regulations.

2006 cM-9.1 s11

Back to Top

Procedural rights of involuntary patient', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.11', 0, 'nl-mental-health-act'),
('nlmha-12-0', 'Newfoundland Mental Health Care and Treatment Act — s.12 (1) A person who is an involuntary patient shall not be denied', '(a)

the right to consult and instruct his or her legal counsel in private at any time either in person or by other means;

(b)

access to a telephone to make or receive calls;

(c)

access to visitors during scheduled visiting hours;

(d)

access to the rights advisor;

(e)

access to his or her representative; and

(f)

access to materials and resources necessary to write and send correspondence, and reasonable access to correspondence that has been sent to the person.

(2)

The rights referred to in paragraphs (1)(b) to (f) may be subject to the reasonable limits that are prescribed in the regulations.

(3)

The administrator shall ensure that an involuntary patient is provided, at the time of admission, with an oral explanation of, and a written statement setting out, the rights referred to in subsection (1) and that a notice of those rights is prominently displayed in all wards and in public reception areas of the psychiatric unit.

(4)

Where a person is admitted as an involuntary patient, or where the person''s status as an involuntary patient is renewed, the attending physician shall ensure that he or she is

(a)

informed of the reasons for the issuance of the certificates of involuntary admission or certificate of renewal;

(b)

provided with a copy of the certificates of involuntary admission or certificate of renewal;

(c)

advised of his or her right

(i)

to retain and instruct counsel without delay, and

(ii)

to meet with the rights advisor as provided for in paragraph 14(2)(a); and

(d)

provided with a written statement setting out

(i)

the functions of the board,

(ii)

the address of the board, and

(iii)

the right of the person or his or her representative acting on behalf of the person to apply to the board for a review of the certificates of involuntary admission or certificate of renewal.

(5)

Where the person does not appear able to understand the information provided under subsection (4) at the time it is provided, the attending physician shall ensure that the information is repeated at the request of the person and again as soon as the person appears able to understand it.

(6)

Where an involuntary patient does not understand or speak the language in which the information referred to in subsection (4) is provided, the attending physician shall advise the administrator

and the administrator shall ensure that the involuntary patient is provided with the assistance of an interpreter.

(7)

As soon as is practicable following the admission of a person as an involuntary patient or the renewal of a person''s status as an involuntary patient, the administrator shall ensure that the involuntary patient''s representative is informed

(a)', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.12', 0, 'nl-mental-health-act'),
('nlmha-12-1', 'Newfoundland Mental Health Care and Treatment Act — s.12 (1) A person who is an involuntary patient shall not be denied', 'of the person''s status as an involuntary patient and the reasons for the issuance of the certificates of involuntary admission or the certificate of renewal;

(b)

that the involuntary patient has the right to retain and instruct counsel without delay in private either in person or by other means;

(c)

that the involuntary patient or his or her representative acting on his or her behalf may apply to the board for a review of the certificates of involuntary admission or the certificate of renewal; and

(d)

that the representative has the right to meet with the rights advisor.

(8)

The administrator shall provide a copy of all notices and other information required to be given to the involuntary patient to the representative.

2006 cM-9.1 s12

Back to Top

Rights advisor', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.12', 1, 'nl-mental-health-act'),
('nlmha-13-0', 'Newfoundland Mental Health Care and Treatment Act — s.13 (1) The minister may appoint one or more rights advisors in accordance with the regulations.', '(2)

A rights advisor shall not be a person who is

(a)

involved in the direct clinical care of the person to whom the rights advice is to be given; or

(b)

providing treatment or care and supervision under a community treatment plan.

2006 cM-9.1 s13

Back to Top

Functions of rights advisor', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.13', 0, 'nl-mental-health-act'),
('nlmha-14-0', 'Newfoundland Mental Health Care and Treatment Act — s.14 (1) The rights advisor may offer advice and assistance in accordance with this Act to', '(a)

a person who is an involuntary patient;

(b)

a person who is residing in the community under a community treatment order or its renewal; and

(c)

the representative of a person referred to in paragraph (a) or (b).

(2)

The rights advisor shall

(a)

meet in person or by other means as soon as possible with a person referred to in paragraph (1)(a) or (b) and in any event within 24 hours of the person becoming an involuntary patient or the issuance of a community treatment order and meet after that at the request of the person referred to in paragraph (1)(a) or (b) or as required by this Act or the regulations;

(a.1)

contact a person referred to in paragraph (1)(a) or (b) and his or her representative within 10 days of the meeting referred to in paragraph (a) unless the person or the representative contacts the rights advisor first;

(b)

explain the significance of a certificate of involuntary admission or a community treatment order or the renewal of a certificate of involuntary admission or a community treatment order to the person who is subject to the certificate or order;

(c)

communicate information in a neutral, non-judgmental manner;

(d)

meet as soon as is practicable in person or by other means with the representative of a person referred to in paragraph (1)(a) or (b) and after that at the request of the representative or as required by this Act or the regulations;

(e)

at the request of the person or his or her representative, assist the person in making application to the board in accordance with this Act and the regulations;

(f)

at the request of the person or his or her representative, assist the person in obtaining legal counsel;

(g)

at the request of the person or his or her representative, accompany the person to board hearings;

(h)

maintain confidentiality; and

(i)

perform other functions prescribed by the regulations.

2006 cM-9.1 s14; 2014 c3 s1

Back to Top

Notice to rights advisor', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.14', 0, 'nl-mental-health-act'),
('nlmha-15-0', 'Newfoundland Mental Health Care and Treatment Act — s.15 (1) The administrator shall ensure that the rights advisor is given notice of', '(a)

a decision to admit or detain a person in a psychiatric unit;

(b)

the filing of each certificate in respect of an involuntary patient;

(c)

the cancellation or expiration of a certificate of involuntary admission and the release of an involuntary patient from a psychiatric unit;

(d)

the change in status of a voluntary patient to an involuntary patient; and

(e)

an application to the board under section 33.

(2)

The administrator or attending psychiatrist, as appropriate, shall ensure that the rights advisor is given notice of

(a)

the issuance, renewal, expiry, termination or revocation of a community treatment order; and

(b)

an application to the board under subsection 53(3).

2006 cM-9.1 s15', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.15', 0, 'nl-mental-health-act'),
('nlmha-17-0', 'Newfoundland Mental Health Care and Treatment Act — s.17 (1) A certificate of involuntary admission shall be in the approved form and shall contain the following information:', '(a)

a statement by a person described in subsection 17(2) that he or she has personally conducted a psychiatric assessment of the person who is named or described in the certificate within the immediately preceding 72 hours, making careful inquiry into all of the facts necessary for him or her to form an opinion as to the nature of the person''s mental condition;

(b)

a statement by the person who has conducted the psychiatric assessment referred to in paragraph (a) that, as a result of

the psychiatric assessment, he or she is of the opinion that the person who is named or described in the certificate

(i)

has a mental disorder, and

(ii)

as a result of

the mental disorder

(A)

is likely to cause harm to himself or herself or to others or to suffer substantial mental or physical deterioration or serious physical impairment if he or she is not admitted to and detained in a psychiatric unit as an involuntary patient,

(B)

is unable to fully appreciate the nature and consequences of the mental disorder or to make an informed decision regarding his or her need for treatment or care and supervision, and

(C)

is in need of

treatment or care and supervision that can be provided only in a psychiatric unit and is not suitable for admission as a voluntary patient;

(c)

a description of the facts upon which the person who has conducted the psychiatric assessment has formed the opinion described in subparagraphs (b)(i) and (ii), distinguishing between the facts observed by him or her and those that have been communicated by another person;

(d)

the time and date on which the psychiatric assessment was conducted;

(e)

the dated signature of the person completing the certificate of involuntary admission; and

(f)

another matter required by the regulations.

(2)

A certificate of involuntary admission shall be completed and signed as follows:

(a)

the first certificate of involuntary admission may be completed and signed by a physician, nurse practitioner or other person authorized by the regulations; and

(b)

the second certificate of admission shall be completed by a psychiatrist or, where a psychiatrist is not readily available to assess the person and complete and sign a second certificate, by a physician who is a person other than the person who completed and signed the first certificate.

2006 cM-9.1 s17

Back to Top

Effect of one certificate of admission', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.17', 0, 'nl-mental-health-act'),
('nlmha-18-0', 'Newfoundland Mental Health Care and Treatment Act — s.18 (1) Where a person has been the subject of a psychiatric assessment by a person described in paragraph 17(2)(a) and the person conducting the psychiatric assessment is of the opinion that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are met, he or she shall complete and sign a first certificate of involuntary admission in accordance with subsection 17(1).', '(2)

The completion and signing of the first certificate of involuntary admission under subsection (1) is sufficient authority

(a)

for a person acting under the authority of the certificate of involuntary admission

(i)

to apprehend the person who is named or described in the certificate and to convey him or her without his or her consent to a facility for an involuntary psychiatric assessment by a person described in paragraph 17(2)(b), and

(ii)

to observe, detain and control the person during his or her apprehension and conveyance to a facility;

(b)

for the person who completed the first certificate of involuntary admission to authorize treatment for the person who is named or described in the certificate during apprehension and conveyance;

(c)

for the person who is named or described in the certificate of involuntary admission to be detained, restrained, treated and assessed without his or her consent following his or her arrival at the facility for a period not to exceed 72 hours; and

(d)

for a person described in paragraph 17(2)(b) to conduct an involuntary psychiatric assessment.

(3)

The authority to apprehend and convey a person to a facility for a psychiatric assessment under subsection (2) shall expire 7 days after the date on which the first certificate of involuntary admission is completed and signed.

2006 cM-9.1 s18

Back to Top

Judge''s order for involuntary psychiatric assessment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.18', 0, 'nl-mental-health-act'),
('nlmha-19-0', 'Newfoundland Mental Health Care and Treatment Act — s.19 (1) Anyone who has reasonable grounds to believe that a person', '(a)

has a mental disorder;

(b)

as a result of

the mental disorder has caused or is likely to cause harm to himself or herself or others or is likely to suffer substantial physical or mental deterioration or serious physical impairment; and

(c)

refuses to submit to a psychiatric assessment

may apply to a judge for an order for a psychiatric assessment of the person.

(2)

An application under subsection (1) shall be in writing and under oath or affirmation and state reasons in support and may be made without notice to another person.

(3)

A judge, after considering the allegations of the person making the application and the evidence of any witnesses, may issue an order for an involuntary psychiatric assessment of a person where the judge is satisfied that

(a)

the allegations of the applicant are founded; and

(b)

the person who is the subject of the application

(i)

has a mental disorder,

(ii)

requires a psychiatric assessment to determine whether he or she should be admitted to a psychiatric unit as an involuntary patient, and

(iii)

has refused or is likely to refuse a psychiatric assessment.

(4)

An order granted under this section

(a)

shall direct a peace officer to apprehend and convey the person who is named or described in the order to a facility for an involuntary psychiatric assessment; and

(b)

is sufficient authority

(i)

for the peace officer to observe, detain and control the person named or described in the order during the apprehension and conveyance, and

(ii)

for a person described in paragraph 17(2)(a) to conduct an involuntary psychiatric assessment.

(5)

An order under subsection (3) shall expire 7 days after the date on which it is made.

(6)

The procedures respecting an application for an order, the hearing of the application, the making of an order under this section and any forms shall be in accordance with rules made under the Provincial Court

Act, 1991.

2006 cM-9.1 s19

Back to Top

Apprehension by a peace officer', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.19', 0, 'nl-mental-health-act'),
('nlmha-20-0', 'Newfoundland Mental Health Care and Treatment Act — s.20 Where a peace officer has reasonable grounds to believe that a person', '(a)

has a mental disorder;

(b)

as a result of

the mental disorder has caused or is likely to cause harm to himself or herself or another or is likely to suffer substantial physical or mental deterioration or serious physical impairment; and

(c)

refuses to submit to a psychiatric assessment

and it is not feasible in the circumstances to make an application for an order under section 19,

the peace officer may immediately apprehend that person and convey him or her to a facility for an involuntary psychiatric assessment.

2006 cM-9.1 s20

Back to Top

Powers and duties of person apprehending and conveying', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.20', 0, 'nl-mental-health-act'),
('nlmha-21-0', 'Newfoundland Mental Health Care and Treatment Act — s.21 (1) Where a person is apprehended and conveyed to a facility for an involuntary psychiatric assessment under section 18, 19, 20 or 51,', '(a)

the person effecting the apprehension and detention may take reasonable measures, including the entering of premises and the use of physical restraint, to apprehend the person and to take him or her into custody; and

(b)

the person who is apprehended and detained shall be conveyed to a facility for a psychiatric assessment as soon as practicable and by the least intrusive means possible without compromising the safety of that person or the public.

(2)

Where a person is apprehended and conveyed to a facility for an involuntary psychiatric assessment under section 18, 19 or 20, the person conducting the assessment shall be provided with

(a)

the first certificate of involuntary admission, where the person is apprehended and conveyed under subsection 18(2);

(b)

the judicial order made under subsection 19(3), where the person is apprehended and conveyed under subsection 19(4); or

(c)

a written statement from a peace officer, where the person is apprehended and conveyed under section 20, setting out

(i)

the name of the person conveyed, if known,

(ii)

the date, time and place at which the person was apprehended, and

(iii)

the grounds on which the peace officer formed his or her belief and any other information relating to the circumstances which led to the taking of the person into custody.

(3)

A person who has effected

an apprehension under section 18, 19, 20 or 51 shall remain at the facility and retain custody of the person who has been apprehended until the involuntary psychiatric assessment is completed.

(4)

Subsection (3) does not apply where the person conducting the involuntary psychiatric assessment advises that continuing custody is not required.

2006 cM-9.1 s21; 2008 c19 s1

Back to Top

Assessment of detained person', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.21', 0, 'nl-mental-health-act'),
('nlmha-22-0', 'Newfoundland Mental Health Care and Treatment Act — s.22 (1) Where a person is conveyed to or detained in a facility under section 18, 19, 20 or 51, a psychiatric assessment shall be conducted as soon as practicable and in any event within 72 hours of the arrival of the person at the facility.', '(2)

A person who is detained at a facility for a psychiatric assessment under subsection (1) may be treated without his or her consent during the period of detention.

2006 cM-9.1 s22; 2008 c19 s2

Back to Top

No assessment or no admission', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.22', 0, 'nl-mental-health-act'),
('nlmha-23-0', 'Newfoundland Mental Health Care and Treatment Act — s.23 (1) Where a person has been conveyed to a facility under section 18, 19, 20 or 51 and', '(a)

a psychiatric assessment has not been conducted within 72 hours of arrival at the facility; or

(b)

a psychiatric assessment has been conducted within 72 hours of arrival at the facility

and it is the conclusion of the person conducting the assessment that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are not met,

the person in charge of the facility or other responsible person shall ensure that the person is promptly informed that he or she has the right to leave the facility, subject to a detention that is lawfully authorized otherwise than under this Act.

(2)

Where a person is released from the facility under subsection (1), the person who brought the person to the facility or another person who has assumed custody shall, unless the detained person otherwise requests, arrange for the return of the person to the place where the person was when taken into custody or to another appropriate place.

2006 cM-9.1 s23; 2008 c19 s3

Back to Top

Admission on 2 certificates', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.23', 0, 'nl-mental-health-act'),
('nlmha-26-0', 'Newfoundland Mental Health Care and Treatment Act — s.26 (1) Notwithstanding section 24, where 2 certificates of involuntary admission have been completed but the attending physician is of the opinion that the person who is named in the certificates requires medical treatment or other health care services that cannot be supplied in a psychiatric unit, the person may be detained and treated at another place and shall be admitted to the psychiatric unit when the treatment is concluded, provided that the period of detention authorized by the certificates of involuntary admission has not expired.', '(2)

Where a person is detained in another place under subsection (1), the person in charge of the place where the person is detained has, in addition to the powers conferred upon him or her by the Act respecting that place, the powers and duties of an administrator under this Act in respect of the custody and control of the person and the person shall be considered to continue as an involuntary patient of the psychiatric unit in the same manner and to the same extent as if he or she were detained in the psychiatric unit.

2006 cM-9.1 s26

Back to Top

Certificates of involuntary admission to be filed', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.26', 0, 'nl-mental-health-act'),
('nlmha-29-0', 'Newfoundland Mental Health Care and Treatment Act — s.29 (1) During the period of detention referred to in section 28, the attending physician shall', '(a)

assess an involuntary patient on an ongoing basis; and

(b)

conduct an assessment of

the involuntary patient at the patient''s request, except where an assessment has been conducted in the immediately preceding 48 hours,

in order to

determine whether the criteria set out in subparagraphs 17(1)(b)(i) and (ii) continue to be met.

(2)

Where, as a result of

an assessment referred to in subsection (1), the attending physician is satisfied that the criteria referred to in subparagraphs 17(1)(b)(i) and (ii) do not continue to be met,

(a)

the certificates of involuntary admission shall be cancelled and the patient''s status as an involuntary patient shall be terminated; and

(b)

the administrator shall advise the person of his or her change in status and of his or her right to leave the psychiatric unit, subject to a detention that is lawfully authorized other than under this Act.

2006 cM-9.1 s29

Back to Top

Renewal or discharge', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.29', 0, 'nl-mental-health-act'),
('nlmha-30-0', 'Newfoundland Mental Health Care and Treatment Act — s.30 (1) Where a person''s status as an involuntary patient has not been terminated under subsection 29(2), within 72 hours immediately preceding the expiration of the 30 day period of detention referred to in section 28 the attending physician shall conduct a psychiatric assessment of the person in order to determine if the criteria set out in subparagraphs 17(1)(b)(i) and (ii) continue to be met.', '(2)

Where a psychiatric assessment of a person has been conducted under subsection (1) and the attending physician is satisfied

(a)

that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) continue to be met, he or she shall sign and complete a certificate of renewal; or

(b)

that the criteria referred to in subparagraphs 17(1)(b)(i) and (ii) are not met, the person shall be advised that his or her status as an involuntary patient has been terminated and that he or she has the right to leave the psychiatric unit subject to any detention that is lawfully authorized otherwise than under this Act.

(3)

The requirements of section 17 respecting a certificate of involuntary admission apply, with the necessary changes, to a certificate of renewal referred to in paragraph (2)(a), and, where a certificate of renewal has been completed and signed in accordance with this section, the original of the certificate of renewal shall be placed in the patient''s chart and a copy filed with the administrator of the psychiatric unit.

2006 cM-9.1 s30

Back to Top

Detention under certificate of renewal', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.30', 0, 'nl-mental-health-act'),
('nlmha-31-0', 'Newfoundland Mental Health Care and Treatment Act — s.31 (1) Where a certificate of renewal has been completed and filed under subsection 30(2), an involuntary patient may be detained in a psychiatric unit according to the following:', '(a)

not more than 30 days under the first certificate of renewal;

(b)

not more than 60 additional days under a second certificate of renewal; and

(c)

not more than 90 additional days under a third or subsequent certificate of renewal.

(2)

There are no limits upon the number of certificates of renewal which may be issued in respect of an involuntary patient.

(3)

The requirements of sections 29 and 30 apply, with the necessary changes, to the assessment of an involuntary patient detained under a certificate of renewal.

2006 cM-9.1 s31

Back to Top

Discharge', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.31', 0, 'nl-mental-health-act'),
('nlmha-33-0', 'Newfoundland Mental Health Care and Treatment Act — s.33 (1) On the filing of a second certificate of renewal and on the filing of each second certificate of renewal after that, the administrator shall apply to the board for a review of the person''s status as an involuntary patient.', '(2)

An application by an administrator under subsection (1) shall be considered to be

an application by the patient and may be determined by the board as if it were an application made under paragraph 64(1)(a).

2006 cM-9.1 s33

Back to Top

Change in status of a voluntary patient', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.33', 0, 'nl-mental-health-act'),
('nlmha-34-0', 'Newfoundland Mental Health Care and Treatment Act — s.34 (1) A member of the nursing staff of a psychiatric unit may detain and where necessary restrain a voluntary patient requesting to be discharged if the staff person believes on reasonable grounds that the patient', '(a)

has a mental disorder;

(b)

as a result of

the mental disorder is likely to cause harm to himself or herself or another, or to suffer substantial mental or physical deterioration or serious physical impairment if he or she leaves the psychiatric unit; and

(c)

requires a psychiatric assessment.

(2)

Where a psychiatric assessment of the voluntary patient has been conducted and the person conducting the assessment is of the opinion that the criteria set out in subparagraphs 17(1)(b) (i) and (ii) are met, that person shall complete and sign a certificate of involuntary admission in accordance with subsection 17(1) and sections 18, 22, 23 and 24 shall apply, with the necessary changes, to the person who is named in the certificate.

(3)

The psychiatric assessment referred to in subsection (2) shall be completed as soon as practicable and in no case more than 4 hours following the request for discharge by the voluntary patient.

2006 cM-9.1 s34

Back to Top

Treatment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.34', 0, 'nl-mental-health-act'),
('nlmha-35-0', 'Newfoundland Mental Health Care and Treatment Act — s.35 (1) Where a person is an involuntary patient, the attending physician or other person may, taking into account the best interests of the involuntary patient, perform or prescribe diagnostic procedures that he or she considers necessary to determine the existence or nature of a mental disorder, and administer or prescribe medication or other treatment relating to the mental disorder without the consent of the involuntary patient during the period of detention.', '(2)

For the purpose of subsection (1), in taking into account

the best interests of the involuntary patient, the attending physician or other person shall consider

(a)

whether the mental condition of the involuntary patient will be or is likely to be improved by the specified treatment;

(b)

whether the mental condition of the patient will improve or is likely to improve without the specified treatment;

(c)

whether the anticipated benefit from the specified treatment and other related medical treatment outweighs the risk of harm to the patient;

(d)

whether the specified treatment is the least restrictive and least intrusive treatment that meets the requirements of paragraphs (a), (b) and (c); and

(e)

the wishes of the involuntary patient expressed when the involuntary patient was competent.

(3)

In the course of the application of diagnostic procedures or the administration of treatment, the attending physician and another health care professional involved in the treatment of the involuntary patient shall, where appropriate,

(a)

consult with the involuntary patient and his or her representative;

(b)

explain to the involuntary patient and his or her representative the purpose, nature and effect of the diagnostic procedure or treatment; and

(c)

give consideration to

the views of the involuntary patient and his or her representative with respect to the diagnostic procedure or treatment and alternatives and the manner in which

diagnostic procedures or treatment may be provided.

2006 cM-9.1 s35

Back to Top

Prohibition on treatment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.35', 0, 'nl-mental-health-act'),
('nlmha-37-0', 'Newfoundland Mental Health Care and Treatment Act — s.37 (1) The attending physician or his or her designate may issue a pass, in the approved form, to an involuntary patient, permitting the patient to be absent from a ward or a psychiatric unit for a specified period of time', ', subject to the conditions specified in the pass and in the regulations.

(2)

A copy of a pass issued under subsection (1) shall be in the approved form and filed with the administrator and the original shall be placed on the patient''s chart.

(3)

The provisions of this Act respecting an involuntary patient continue to apply, with the necessary changes, to an involuntary patient who has been issued a pass under subsection (1).

2006 cM-9.1 s37

Back to Top

Unauthorized leave', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.37', 0, 'nl-mental-health-act'),
('nlmha-38-0', 'Newfoundland Mental Health Care and Treatment Act — s.38 (1) Where an involuntary psychiatric patient is absent from a psychiatric unit and', '(a)

a pass has not been issued under subsection 37(1); or

(b)

the period of leave authorized by the pass under subsection 37(1) has expired,

the administrator may issue an order, in writing, in the approved form and in accordance with the regulations, to a peace officer or other person designated by the administrator to apprehend the patient and return him or her to the psychiatric unit.

(2)

An order under subsection (1) is sufficient authority for the peace officer or other person designated by the administrator to

(a)

apprehend the person who is named or described in the order and to return him or her to the psychiatric unit; and

(b)

observe, detain and control the person during his or her apprehension and return to a psychiatrist or a psychiatric unit.

(3)

An order under subsection (1) expires 30 days after the day it is issued and where an involuntary patient has not been returned to the psychiatric unit within that time he or she shall be considered to have been discharged from the psychiatric unit.

(4)

A person who is returned to a psychiatric unit under this section may

(a)

be detained for the remainder of the authorized period of detention to which the person was subject when the person’s absence was discovered; or

(b)

where the authorized period of detention has expired during the period the person was absent from the psychiatric unit,

(i)

be subject to a psychiatric assessment in order to

determine whether a first certificate of involuntary admission should be completed in accordance with subsection 17(1); or

(ii)

be discharged from the psychiatric unit, subject to a detention that may be authorized otherwise than under this Act.

(5)

Where, as a result of a psychiatric assessment referred to in subparagraph (4)(b)(i), a certificate of involuntary admission is completed in accordance with subsection 17(1), sections 18, 22, 23 and 24 shall apply with respect to the admission of the person who is the subject of the certificate as an involuntary patient.

2006 cM-9.1 s38

Back to Top

Part does not apply', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.38', 0, 'nl-mental-health-act'),
('nlmha-40-0', 'Newfoundland Mental Health Care and Treatment Act — s.40 (1) For purpose of this Part, "in the community" means outside a psychiatric unit.', '(2)

A psychiatrist may issue or renew a community treatment order with respect to a person where the following criteria are met:

(a)

he or she has examined the person named in the order within the immediately preceding 72 hours and on the basis of

the examination and other pertinent facts respecting the person or the person’s condition that are known by or have been communicated to the psychiatrist, he or she is of the opinion that

(i)

the person is suffering from a mental disorder for which he or she is in need of

continuing treatment or care and supervision in the community,

(ii)

if the person does not receive continuing treatment or care and supervision while residing in the community, he or she is likely to cause harm to himself or herself or another, or to suffer substantial mental or physical deterioration or serious physical impairment,

(iii)

as a result of

the mental disorder, the person is unable to fully appreciate the nature and consequences of the mental disorder and is therefore unlikely to voluntarily participate in a comprehensive community treatment plan,

(iv)

the services that the person requires in order to

reside in the community so that he or she will not be likely to cause harm to himself or herself or to others, or to suffer substantial mental or physical deterioration or serious physical impairment,

(A)

exist in the community,

(B)

are available to the person, and

(C)

will be provided to the person, and

(v)

the person is capable of complying

with the requirements for treatment or care and supervision set out in the community treatment order;

(b)

during the immediately preceding 2 year

period the person

(i)

has been detained in a psychiatric unit as an involuntary patient on 3 or more separate occasions, or

(ii)

has been the subject of a prior community treatment order;

(c)

the person, the psychiatrist who is considering issuing the community treatment order or his or her designate and another health professional, person or organization involved in the person’s treatment or care and supervision have developed a community treatment plan for the person; and

(d)

the psychiatrist who is considering issuing the community treatment order or his or her designate has consulted with the health professionals, persons and organizations proposed to be named in the community treatment plan and each has agreed in writing to be named in the plan.

2006 cM-9.1 s40

Back to Top

Form and contents of community treatment order', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.40', 0, 'nl-mental-health-act'),
('nlmha-41-0', 'Newfoundland Mental Health Care and Treatment Act — s.41 (1) A community treatment order shall be in the approved form and shall be signed by the attending psychiatrist who issues the order.', '(2)

A community treatment order shall

(a)

set out the date on which the examination referred to in paragraph 40(2)(a) took place;

(b)

set out the facts on which the psychiatrist has formed the opinion referred to in paragraph 40(2)(a);

(c)

identify the psychiatrist who has issued the order and who is responsible for its general supervision and management;

(d)

describe the community treatment plan referred to in paragraph 40(2)(c);

(e)

identify the person who has agreed to accept responsibility for the general supervision and management of the community treatment plan and set out the reporting obligations of that person;

(f)

identify the health professionals, persons and organizations referred to in paragraph 40(2)(d) who have agreed to provide treatment and support services and set out the reporting obligations of those persons; and

(g)

[Rep. by 2014 c3 s2]

(h)

satisfy another requirement prescribed by the regulations.

(3)

In addition to the information required under subsection (1), a community treatment order shall also contain a notice in writing to the person who is the subject of the order advising him or her that

(a)

he or she has the right to retain and instruct counsel without delay in person or by other means;

(b)

he or she has the right to meet with a rights advisor as provided for in paragraph 14(2)(a); and

(c)

he or she or his or her representative has the right to apply to the board for a review of the issuance, renewal or revocation of the community treatment order, including in this notice the functions and address of the board.

2006 cM-9.1 s41; 2014 c3 s2

Back to Top

Community treatment plan', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.41', 0, 'nl-mental-health-act'),
('nlmha-42-0', 'Newfoundland Mental Health Care and Treatment Act — s.42 A community treatment plan referred to in paragraph 40(2)(c) shall contain', '(a)

a plan of treatment for the person subject to the community treatment order that describes the necessary medical and other supports, including income and housing, required for the person to live in the community;

(b)

conditions relating to the treatment or care and supervision of the person;

(c)

the obligations of the person who is the subject of the community treatment order;

(d)

the name of the psychiatrist who has issued the order and who is responsible for its general supervision and management;

(e)

the name of the person who has agreed to accept responsibility for the general supervision and management of the community treatment plan;

(f)

the names of the health care professionals, persons and organizations who have agreed to provide treatment or care and supervision under the community treatment plan and their obligations under the plan; and

(g)

another requirement prescribed by the regulations.

2006 cM-9.1 s42

Back to Top

Notice of issue or renewal', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.42', 0, 'nl-mental-health-act'),
('nlmha-43-0', 'Newfoundland Mental Health Care and Treatment Act — s.43 Where a community treatment order is issued or renewed, a copy of the issued or renewed order shall be provided to the person who is the subject of the order, the person''s representative, the rights advisor and each health care professional, person and organization named in the community treatment plan by', '(a)

the administrator, where the person who is the subject of the community treatment order was an involuntary patient at the time the order was issued; or

(b)

by the psychiatrist who issued the order, where the person who is the subject of the order was not an involuntary patient at the time the order was issued.

2006 cM-9.1 s43

Back to Top

Responsibility of attending psychiatrist', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.43', 0, 'nl-mental-health-act'),
('nlmha-44-0', 'Newfoundland Mental Health Care and Treatment Act — s.44 (1) Except as otherwise provided in subsection (2), the psychiatrist who issues a community treatment order is responsible for its general supervision and management.', '(2)

Where the psychiatrist who issues a community treatment order is unable to carry out his or her responsibilities under the order, he or she may designate another psychiatrist to act in his or her place with the consent of that psychiatrist, and the order shall be amended to reflect the transfer of responsibilities.

(3)

Where, under subsection (2), responsibility for the general supervision and management of a community treatment order is transferred to another psychiatrist and the order is amended, written notice of the transfer of supervision and management responsibilities shall be provided to the person who is the subject of the community treatment order, that person''s representative, the rights advisor and each health care professional, person and organization named in the community treatment plan by

(a)

the administrator, where the person who is the subject of the community treatment order was an involuntary patient at the time the order was issued; or

(b)

the psychiatrist who issued the order, where the person who is the subject of the order was not an involuntary patient at the time the order was issued.

2006 cM-9.1 s44

Back to Top

Responsibilities of persons named in the order', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.44', 0, 'nl-mental-health-act'),
('nlmha-45-0', 'Newfoundland Mental Health Care and Treatment Act — s.45 (1) The psychiatrist who is responsible for the general supervision and management of a community treatment order may require reports on the condition of the person who is the subject of the order from the health care professionals, persons and organizations who are responsible for providing treatment or care and supervision under the community treatment plan.', '(2)

A health care professional, person or organization providing treatment or care and supervision to the person who is the subject of the order is responsible for implementing the community treatment plan to the extent described in the order.

2006 cM-9.1 s45

Back to Top

Treatment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.45', 0, 'nl-mental-health-act'),
('nlmha-47-0', 'Newfoundland Mental Health Care and Treatment Act — s.47 (1) A community treatment order expires 6 months after the day it is made unless', '(a)

it is renewed in accordance with section 48; or

(b)

before its expiry it is terminated under section 50 or revoked under section 51.

(2)

Where a community treatment order expires and is not renewed, written notice that the order is no longer in effect shall be provided to the person who is the subject of the order, his or her representative, the rights advisor and each health care professional, person and organization named in the community treatment plan by

(a)

the administrator, where the person who is the subject of the community treatment order was an involuntary patient at the time the order was issued; or

(b)

by the psychiatrist responsible for the management and supervision of the community treatment order, where the person was not an involuntary patient at the time the order was issued.

2006 cM-9.1 s47

Back to Top

Renewal of community treatment order', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.47', 0, 'nl-mental-health-act'),
('nlmha-48-0', 'Newfoundland Mental Health Care and Treatment Act — s.48 (1) A community treatment order may be renewed at any time before its expiry for a period of 6 months.', '(2)

There are no limits on the number of renewals under subsection (1).

(3)

The requirements of sections 40, 41 and 42 apply, with the necessary changes, to the renewal of a community treatment order.

2006 cM-9.1 s48

Back to Top

Variation', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.48', 0, 'nl-mental-health-act'),
('nlmha-49-0', 'Newfoundland Mental Health Care and Treatment Act — s.49 (1) A community treatment plan may be varied by', '(a)

the psychiatrist who is responsible for the general supervision and management of the community treatment order; or

(b)

by a health care professional, person or organization named in the community treatment plan, with the approval of the psychiatrist who is responsible for the general supervision and management of the community treatment order.

(2)

Where a community treatment plan has been varied under subsection (1), the psychiatrist who is responsible for the management and supervision of the community treatment order shall provide written notice of the variation to the person who is the subject of the order, his or her representative, the rights advisor and each health care professional, person and organization named in the community treatment plan who is affected by the variation.

2006 cM-9.1 s49

Back to Top

Termination', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.49', 0, 'nl-mental-health-act'),
('nlmha-50-0', 'Newfoundland Mental Health Care and Treatment Act — s.50 (1) While a community treatment order is in effect, the psychiatrist who is responsible for the management and supervision of the order may at any time and shall, at the request of the person who is the subject of the order, conduct a psychiatric assessment to determine if the person is able to continue to live in the community without being subject to the order.', '(2)

A psychiatrist may refuse to conduct the psychiatric assessment referred to in subsection (1) upon the request of the patient at any time during the 3 months following the date of the last psychiatric assessment.

(3)

Where, as a result of

the assessment conducted under subsection (1), the psychiatrist determines that the criteria referred to in subparagraphs 40(2)(a)(i), (ii) and (iii) no longer continue to be met, he or she shall

(a)

terminate the community treatment order;

(b)

provide written notice to the person who is the subject of the order that the order is no longer in effect and that he or she may live in the community without being subject to the order; and

(c)

provide a copy of the notice referred to in paragraph (b) to the administrator, where appropriate, and to the person''s representative, the rights advisor and each health care professional, person and organization named in the community treatment plan.

(4)

A notice referred to in paragraph (3)(b) shall be in the approved form.

2006 cM-9.1 s50

Back to Top

Revocation of order', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.50', 0, 'nl-mental-health-act'),
('nlmha-51-0', 'Newfoundland Mental Health Care and Treatment Act — s.51 (1) Where the psychiatrist who is responsible for the management and supervision of a community treatment order has reasonable grounds to believe that the person who is the subject of the order has failed to comply with a condition of the community treatment order, he or she may issue an order in the approved form to a peace officer.', '(2)

The psychiatrist shall not issue an order under subsection (1) unless

(a)

he or she has reasonable grounds to believe that the criteria set out in subparagraphs 40(2)(a)(i), (ii) and (iii) continue to be met;

(b)

the person who is the subject of the community treatment order refuses to submit to a psychiatric assessment; and

(c)

reasonable efforts have been made to

(i)

inform the person of his or her failure to comply with the community treatment order,

(ii)

inform the person of the possibility that the psychiatrist may issue an order for an involuntary psychiatric assessment and the possible consequences of that assessment, and

(iii)

provide reasonable assistance to the person to comply with the terms of the community treatment order.

(3)

An order under subsection (1) is sufficient authority for a peace officer to

(a)

apprehend the person who is named in the order and to convey him or her to a facility named in the order for involuntary psychiatric assessment;

(b)

observe, detain and control the person during his or her apprehension and conveyance to the facility; and

(c)

take reasonable measures, including the entering of premises and the use of physical restraint, to apprehend the person who is the subject of the order and to take him or her into custody.

(4)

The authority to apprehend and convey the person under subsection (3) shall expire 30 days after the date of the issuance of the order.

(5)

Where a person is conveyed to a facility under the authority of an order under subsection (1), as soon as practicable, and in any event within 72 hours after arrival, a psychiatric assessment of the person shall be conducted to determine whether

(a)

the community treatment order should be terminated

and the person should be released without being subject to a community treatment order;

(b)

the community treatment order should be continued, with any necessary variations; or

(c)

where the person conducting the assessment is of the opinion that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are met, the community treatment order should be revoked and a first certificate of involuntary admission completed in accordance with subsection 17(1).

(6)

Sections 10 and 11 apply to a person who has been apprehended by a peace officer and conveyed to a facility for an involuntary psychiatric assessment under the authority of an order issued under subsection (1).

(7)

Where a first certificate of involuntary admission is completed under paragraph (5)(c), sections 18, 22, 23 and 24 shall apply with respect to the admission of the person who is the subject of the certificate as an involuntary patient.

2006 cM-9.1 s51

Back to Top

Protection from liability', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.51', 0, 'nl-mental-health-act'),
('nlmha-52-0', 'Newfoundland Mental Health Care and Treatment Act — s.52 (1) Where the psychiatrist who is responsible for the management and supervision of a community treatment order believes on reasonable grounds and in good faith that a health care professional, other person or organization that is responsible for providing treatment or care and supervision under a community treatment plan is doing so in accordance with the plan, an action shall not be brought against the psychiatrist and he or she is not liable for a failure by that health care professional, other person or organization to provide treatment or care and supervision or for a default or neglect by that health care professional, person or organization in providing the treatment or care and supervision.', '(2)

Where a health care professional, other person or organization that is responsible for providing an aspect of treatment or care and supervision under a community treatment plan believes on reasonable grounds and in good faith that the psychiatrist who is responsible for the management and supervision of the community treatment order, or a psychiatrist designated under subsection 44(2) or another health care professional, person or organization named in the community treatment plan, is providing treatment or care and supervision in accordance with the plan, an action shall not be brought against, and the health care professional, person or organization person is not liable for, a failure by the psychiatrist or his or her designate or another health care professional, person or organization to provide treatment or care and supervision or for a default or neglect by that psychiatrist, designate, health care professional, person or organization in providing the treatment or care and supervision.

2006 cM-9.1 s52

Back to Top

Board review of order', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.52', 0, 'nl-mental-health-act'),
('nlmha-53-0', 'Newfoundland Mental Health Care and Treatment Act — s.53 (1) A person who is the subject of a community treatment order or his or her representative may apply to the board to review whether the criteria for issuing or renewing an assisted community treatment order are met.', '(2)

An application under subsection (1) may be made each time a community treatment order is issued or renewed.

(3)

Where a community treatment order is renewed, and on the occasion of

each second renewal after that, an application shall be made to the board for a review of the order by

(a)

the administrator, where the person who is the subject of the community treatment order was an involuntary patient at the time the community treatment order was made; or

(b)

the psychiatrist responsible for the management and supervision of the order, where the person who is the subject of the order was not an involuntary patient at the time the order was made,

except where application for review has been made by the person who is the subject of the order in the preceding month.

(4)

An application under subsection (3) shall be considered to be

an application by the patient and may be determined by the board as if it were an application made under paragraph 64(1)(b).

2006 cM-9.1 s53

Back to Top

No limitation', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.53', 0, 'nl-mental-health-act'),
('nlmha-55-0', 'Newfoundland Mental Health Care and Treatment Act — s.55 For the purpose of', 'this Part, the following shall be considered to be

parties to an application to the board under section 64:

(a)

where an application is made to review the issuance of certificates of involuntary admission or a certificate of renewal, the involuntary patient and the administrator;

(b)

where an application is made to review the issuance or renewal of a community treatment order, the person who is subject to the community treatment order and

(i)

the administrator, where the person who is the subject of the community treatment order was an involuntary patient at the time the order was issued, or

(ii)

the psychiatrist who is responsible for the management and supervision of the community treatment order, where the person who is the subject of the order was not an involuntary patient at the time the order was issued; and

(c)

where an application is made alleging a violation of a right provided to a person under section 11 or 12, the person alleging the violation of the right and the person in charge of the facility.

2006 cM-9.1 s55

Back to Top

Mental Health Care and Treatment Review Board', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.55', 0, 'nl-mental-health-act'),
('nlmha-56-0', 'Newfoundland Mental Health Care and Treatment Act — s.56 (1) There shall be a Mental Health Care and Treatment Review Board to hear and decide applications under this Act.', '(2)

The board shall report annually to the minister on its operations and on another matter as required by the minister and perform the other functions that may be prescribed by the regulations.

2006 cM-9.1 s56

Back to Top

Appointment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.56', 0, 'nl-mental-health-act'),
('nlmha-57-0', 'Newfoundland Mental Health Care and Treatment Act — s.57 (1) The board shall comprise a minimum of 13 members appointed by the Lieutenant-Governor in Council and include', '(a)

a chairperson, who is a member in good standing of the Law Society of Newfoundland and Labrador

;

(b)

4 persons, each of whom is a member in good standing of the Law Society of Newfoundland and Labrador

and who expresses an interest in mental health issues;

(c)

4 persons, each of whom is a physician; and

(d)

4 persons, each of whom is neither a member of the Law Society of Newfoundland and Labrador

nor a physician and each of whom expresses an interest in mental health issues, with preference being given to a person who is or has been a consumer of mental health services.

(2)

A person appointed to the board shall have knowledge or experience that will assist the board to achieve its mandate and the composition of the board shall reflect the cultural, ethnic and regional diversity of the province.

2006 cM-9.1 s57; 2008 c19 s4

Back to Top

Term of appointment', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.57', 0, 'nl-mental-health-act'),
('nlmha-58-0', 'Newfoundland Mental Health Care and Treatment Act — s.58 (1) A member of the board shall be appointed for a term of 3 years.', '(1.1)

Where the term of a member expires, he or she continues to be a member until reappointed or replaced.

(2)

Notwithstanding subsection (1), members of the first board appointed under this Act shall be appointed to the following terms:

(a)

the chairperson and 2 persons referred to in each of paragraphs 57(1)(b), (c) and (d) shall be appointed for a term of 4 years; and

(b)

2 persons referred to in each of paragraphs 57(1)(b), (c) and (d) shall be appointed for a term of 3 years.

(3)

A member of the board is eligible for reappointment for an additional single term of 3 years immediately upon the expiry of his or her initial term of office.

(4)

Where a member has served 2 consecutive terms of office, that member shall not be eligible for reappointment to the board until one calendar year has elapsed from the date of expiry of his or her second term of office.

(5)

Where a vacancy occurs on the board, the Lieutenant-Governor in Council shall appoint a replacement member from the same group as that of the member whose leaving created the vacancy, to serve out the unexpired portion of the term.

(6)

The exercise of the powers of the board or of a panel shall not be impaired because of a vacancy in membership.

(7)

All acts done by the board or by a member of the board shall, notwithstanding that it is afterwards discovered that there was a defect in the appointment or qualification of a person purporting to be a member of the board, be as valid as if that defect had not existed.

2006 cM-9.1 s58; 2012 c33 s3

Back to Top

Remuneration', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.58', 0, 'nl-mental-health-act'),
('nlmha-60-0', 'Newfoundland Mental Health Care and Treatment Act — s.60 (1) The chairperson of the board shall', '(a)

prepare the annual report of the board referred to in subsection 56(2);

(b)

manage and plan the conduct of applications to the board and matters referred to it, including the assignment of members of the board to panels and the referral of applications to a panel; and

(c)

exercise the powers and perform the functions that may be conferred on him or her under this Act or the regulations.

(2)

The chairperson may delegate, in writing, his or her powers under this Act to a member of the board who is appointed under paragraph 57(1)(b), except the power to make an annual report.

(3)

A delegation under subsection (2) may be made subject to those conditions and restrictions as the chairperson considers appropriate.

(4)

Where the chairperson becomes permanently incapable of performing his or her responsibilities under this Act, the Lieutenant-Governor in Council shall appoint a new chairperson to serve out the unexpired portion of the chairperson''s term.

2006 cM-9.1 s60

Back to Top

Panels', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.60', 0, 'nl-mental-health-act'),
('nlmha-61-0', 'Newfoundland Mental Health Care and Treatment Act — s.61 (1) A panel of 3 members of the board shall be appointed by the chairperson to hear and decide an application under section 64 as follows:', '(a)

3 members of the board, one of each of whom shall be a person referred to in paragraphs 57(1)(b), (c) and (d); or

(b)

the chairperson of the board and 2 other members, one of each of whom shall be a person referred to in paragraph 57(1)(c) and (d).

(2)

A panel

(a)

appointed under paragraph (1)(a) shall be chaired by a member of the board who is a person referred to in paragraph 57(1)(b); and

(b)

appointed under paragraph (1)(b) shall be chaired by the chairperson of the board.

(3)

Where, as result of absence, incapacity or for another reason, a member of the board appointed to a panel under subsection (1) is unable to continue his or her participation on the panel, the chairperson of the board may appoint as a replacement member of the board a person who is of the same class as that of the member whose leaving created the vacancy on the panel.

2006 cM-9.1 s61

Back to Top

Decision making procedure of panel', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.61', 0, 'nl-mental-health-act'),
('nlmha-62-0', 'Newfoundland Mental Health Care and Treatment Act — s.62 (1) A quorum for a panel of the board is the 3 members referred to in subsection 61(1).', '(2)

A decision of a panel shall be made by majority vote.

(3)

Each member of a panel is entitled to one vote.

2006 cM-9.1 s62

Back to Top

Ineligibility to participate on panel', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.62', 0, 'nl-mental-health-act'),
('nlmha-63-0', 'Newfoundland Mental Health Care and Treatment Act — s.63 A member of the board shall not sit as a member of a panel where', '(a)

his or her participation in the panel would give rise to a reasonable apprehension of bias; or

(b)

he or she has sat on a Criminal Code

review board hearing in respect of a patient who is a party to an application under section 64.

2006 cM-9.1 s63

Back to Top

Jurisdiction of board', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.63', 0, 'nl-mental-health-act'),
('nlmha-64-0', 'Newfoundland Mental Health Care and Treatment Act — s.64 (1) In addition to the automatic reviews provided for in section 33 and subsection 53(3), the following applications may be made to the board:', '(a)

an application by an involuntary patient to review the issuance of certificates of involuntary admission or a certificate of renewal;

(b)

an application by a person who is the subject of a community treatment order to review its issuance or renewal; and

(c)

an application by a person detained in a facility alleging a denial of a right set out in section 11 or 12.

(2)

An application by a person under subsection (1) may be made by the person''s representative.

(3)

Where an application is made under paragraph (1)(a) or (b) to review the issuance of certificates of involuntary admission or a certificate of renewal or the issuance or renewal of a community treatment order, and the certificate or order expires before a decision is made, the application shall be considered to have been withdrawn whether or not the certificate or order is renewed.

(4)

An application to the board may be withdrawn at any time before a decision is made by serving a notice of withdrawal in the approved form on the chairperson of the panel and the other party to the application.

2006 cM-9.1 s64

Back to Top

Power to dismiss an application', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.64', 0, 'nl-mental-health-act'),
('nlmha-65-0', 'Newfoundland Mental Health Care and Treatment Act — s.65 (1) The chairperson of the board may', 'summarily dismiss an application without referring it to a panel where

(a)

the application, in the opinion of the chairperson, is vexatious, frivolous or is not made in good faith; or

(b)

a review of the matter has been considered by the board in the preceding 30 days.

(2)

A decision of the chairperson of the board under subsection (1) is not subject to appeal or review.

2006 cM-9.1 s65

Back to Top

Application', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.65', 0, 'nl-mental-health-act'),
('nlmha-66-0', 'Newfoundland Mental Health Care and Treatment Act — s.66 (1) An application under section 64 shall be made to the board in accordance with the regulations.', '(2)

Except where an application is dismissed under subsection 65(1), within 2 clear days of receipt of an application the chairperson of the board shall appoint a panel and designate a chairperson of the panel and refer the application to the chairperson of the panel.

2006 cM-9.1 s66

Back to Top

Referral of application', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.66', 0, 'nl-mental-health-act'),
('nlmha-67-0', 'Newfoundland Mental Health Care and Treatment Act — s.67 (1) A panel shall hear and determine an application as soon as is reasonably possible and in any event', 'no more than 10 clear days after receipt of the referral under subsection 66(2).

(2)

Within 2 clear days of receipt of the referral of the application under subsection 66(2), the chair of the panel shall give notice of the date, time, place and purpose of the hearing to the parties to the application.

(3)

The notice of application under subsection (2) shall

(a)

include a copy of the application; and

(b)

advise a party that he or she may make representations to the panel either in person or in writing and submit evidence relevant to the application by a date to be set out in the notice.

2006 cM-9.1 s67

Back to Top

Powers of panel', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.67', 0, 'nl-mental-health-act'),
('nlmha-68-0', 'Newfoundland Mental Health Care and Treatment Act — s.68 (1) A panel shall hear and consider applications in accordance with this Act and the regulations and for that purpose a member of the panel has all the powers, duties and immunities of a commissioner appointed under the Public Inquiries Act,', 'and the panel shall be considered to be an investigating body for the purpose of the Public Investigations Evidence Act

.

(2)

It is the duty of a panel to inform itself fully of the facts by means of the hearing, and for this purpose, a panel may

(a)

require the attendance of witnesses and the production of documents and records, in addition to the witnesses called and the documents and records produced by a party;

(b)

arrange for the patient to be examined by a psychiatrist; and

(c)

engage independent medical, psychiatric or other professional persons to present evidence and make submissions with regard to

a matter before the board and invite submissions from any other person who, in the opinion of the panel, has a material interest in or knowledge of matters relevant to the application.

2006 cM-9.1 s68

Back to Top

Conduct of proceedings', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.68', 0, 'nl-mental-health-act'),
('nlmha-69-0', 'Newfoundland Mental Health Care and Treatment Act — s.69 (1) Every proceeding before a panel shall be conducted in private and in as informal a manner as is appropriate in the circumstances and as is consistent with the regulations.', '(2)

Notwithstanding subsection (1), the panel may permit a person who is not a party to be present during all or part of a hearing where the patient requests or consents to the attendance of that person and where the chairperson of the panel is of the opinion that there is no risk of harm or injustice to a person.

(3)

In a proceeding before the panel

(a)

all evidence shall be given under oath or affirmation, and for this purpose, an oath or affirmation may be administered by electronic or other means;

(b)

a record shall be made of all evidence received or adduced in support of the application, and for this purpose, the record may be created in writing or by electronic recording; and

(c)

the standard of proof is on the balance of probabilities

and the onus of proof shall be on the administrator, the person in charge of the facility or the attending psychiatrist, as the case may be

.

2006 cM-9.1 s69

Back to Top

Rights of parties', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.69', 0, 'nl-mental-health-act'),
('nlmha-70-0', 'Newfoundland Mental Health Care and Treatment Act — s.70 (1) A party to the proceedings has the right to', '(a)

be personally present during the presentation of evidence to the panel;

(b)

be represented by counsel or another person;

(c)

examine documentary evidence placed before the panel;

(d)

present evidence; and

(e)

cross-examine witnesses.

(2)

Notwithstanding paragraph (1)(a), the person making an application may not be compelled to attend a hearing of the panel

but the panel or a member of the panel may interview that person in private for the purpose of assisting it in reaching a decision.

(3)

For the purpose of paragraph (1)(b), an involuntary patient or a person who is the subject of a community treatment order is considered to have the capacity to retain and instruct counsel for the purpose of a hearing before a panel and an appeal from the decision of a panel.

(4)

Notwithstanding paragraphs (1)(a) and (c), where a panel is of the opinion that disclosure of the information to the person making the application would seriously endanger the health or safety of that person or another person, the panel shall disclose the information to the legal counsel or representative of the person making the application but may refuse to disclose the information to the person making the application.

2006 cM-9.1 s70

Back to Top

Decision of the board', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.70', 0, 'nl-mental-health-act'),
('nlmha-71-0', 'Newfoundland Mental Health Care and Treatment Act — s.71 (1) Except in the case of a replacement member appointed under subsection 61(3), a member of a panel shall not participate in a decision unless he or she was present throughout the period the application was under review and heard the evidence of the parties.', '(2)

Within 3 clear days following the conclusion of its review, the chairperson of the panel shall deliver

(a)

to each party, its decision, in writing, signed by the members of the panel, together with reasons in support of the decision, and where the decision of the panel is not unanimous, any dissenting opinion; and

(b)

to the chairperson of the board, a copy of its decision, together with reasons, and any dissenting opinions, and a record of all evidence presented to the panel.

(3)

The record of evidence referred to in paragraph (2)(b) shall be retained by the board for a period of 7 years and shall be available for examination upon the request of a party.

(4)

In addition to the information referred to in paragraph (2)(a), the chairperson of the panel shall also advise each party of his or her right to appeal the decision of the panel in accordance with this Act and the regulations.

2006 cM-9.1 s71

Back to Top

Order of the panel', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.71', 0, 'nl-mental-health-act'),
('nlmha-72-0', 'Newfoundland Mental Health Care and Treatment Act — s.72 (1) In its decision, a panel may', '(a)

with respect to an application under paragraph 64(1)(a), confirm the person''s status as an involuntary patient if it determines that the criteria for admission as an involuntary patient set out in subparagraphs 17(1)(b)(i

) and (ii) were met at the time of the hearing of the application, notwithstanding a technical defect or error in a certificate of involuntary admission or certificate of renewal, or cancel the certificate, where it determines that the criteria for admission as an involuntary patient were not met at the time of the hearing of the application, and order the person to be released from the psychiatric unit, subject to a detention that is lawfully authorized otherwise than under this Act;

(b)

with respect to an application under paragraph 64(1)(b), confirm the issuance or renewal of a community treatment order, where the panel determines that the criteria set out in subsection 40(2) were met at the time of the hearing of the application, notwithstanding a technical defect or formal error in the community treatment order, or cancel the order, where it determines that the criteria were not met at the time of the hearing of the application, and allow the person to live in the community without being subject to the community treatment order; and

(c)

with respect to an application under paragraph 64(1)(c), determine whether the person''s rights were violated and recommend appropriate corrective action to the person in charge of the facility.

(2)

A recommendation under paragraph (1)(c) is not binding on the person in charge of the facility and a failure or refusal by that person to comply with the recommendation may not be appealed or reviewed.

(3)

A decision of the board confirming or cancelling a certificate or order applies to the certificate or order in force immediately before the making of the order by the board.

(4)

Nothing in this section shall permit the discharge or release of a person who is subject to detention otherwise than under this Act.

(5)

A decision of the panel shall be considered to be

a decision of the board and may be appealed in accordance with section 73, except that the findings of the panel on questions of fact are final and are not subject to appeal.

2006 cM-9.1 s72; 2013 c13 s7

Back to Top

Appeal', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.72', 0, 'nl-mental-health-act'),
('nlmha-73-0', 'Newfoundland Mental Health Care and Treatment Act — s.73 (1) A party to an application may, within 30 days after receiving notice of a decision of the board, appeal the decision on a question of law to the Trial Division by filing a notice of appeal with the court.', '(2)

An appeal under this section shall be conducted in accordance with the regulations.

(3)

An appeal under this section does not stay the decision being appealed unless the Trial Division orders otherwise.

2006 cM-9.1 s73; 2013 c16 s25', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.73', 0, 'nl-mental-health-act'),
('nlmha-74-0', 'Newfoundland Mental Health Care and Treatment Act — s.74 (1) Where a person', '(a)

is found not criminally responsible on account of mental disorder or unfit to stand trial under Part XX.1 of the Criminal Code; and

(b)

is detained in a psychiatric unit by a disposition or order under the Criminal Code,

within 72 hours of arrival at the psychiatric unit the person shall be assessed without his or her consent by 2 persons, one of whom shall be a person described in paragraph 17(2)(a) and the other of whom shall be a person described in paragraph 17(2)(b), and where each is of the opinion that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are met, each shall sign and complete a certificate of involuntary admission and the person shall be admitted to the psychiatric unit as an involuntary patient in accordance with section 24.

(2)

A person referred to in subsection (1) who is admitted to a psychiatric unit as an involuntary patient under subsection (1) is subject to the provisions of this Act respecting involuntary patients, except as follows:

(a)

there shall be no review under this Act of the order or disposition under the Criminal Code

authorizing the detention;

(b)

the provisions of this Act respecting the transfer of patients shall not apply where the terms of the committing order or disposition under the Criminal Code

conflict with those provisions;

(c)

the person may not be the subject of a community treatment order, including a renewal, while the detention under the Criminal Code

is in effect; and

(d)

the person may leave or be discharged from the psychiatric unit only in accordance with part XX.1 of the Criminal Code.

(3)

Where a person has been detained under part XX.1 of the Criminal Code

as unfit to stand trial or not criminally responsible on account of mental disorder or has been found not guilty by reason of insanity and the person''s detention under the Criminal Code

is about to expire, within 72 hours before the expiration of the detention the person shall be assessed without his or her consent by 2 persons, one of whom shall be a person described in paragraph 17(2)(a) and the other of whom shall be a person described in paragraph 17(2)(b), and where each is of the opinion that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are met, each shall sign and complete a certificate of involuntary admission and the person shall be admitted to the psychiatric unit as an involuntary patient in accordance with section 24 and the provisions of this Act respecting involuntary patients shall apply to that person.

2006 cM-9.1 s74

Back to Top

Transfer to another psychiatric unit', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.74', 0, 'nl-mental-health-act'),
('nlmha-75-0', 'Newfoundland Mental Health Care and Treatment Act — s.75 (1) Except as otherwise provided by the terms of an order or disposition under the Criminal Code, where an administrator believes that it is in the best interests of an involuntary patient to be treated in a psychiatric unit other than the psychiatric unit the patient is currently in, the administrator may authorize the transfer of the patient upon the agreement of the administrator of the other psychiatric unit.', '(2)

Where a patient is transferred to another psychiatric unit under subsection (1), the psychiatric unit receiving the patient has the same authority to detain or treat the patient as the psychiatric facility from which the patient was transferred had.

(3)

An authorization to transfer shall be in the approved form.

2006 cM-9.1 s75

Back to Top

Temporary removal or transfer', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.75', 0, 'nl-mental-health-act'),
('nlmha-76-0', 'Newfoundland Mental Health Care and Treatment Act — s.76 (1) Where an involuntary patient requires hospital treatment or other services that cannot as appropriately be provided in a psychiatric unit, the attending physician, may, if otherwise permitted by law and with the consent of a physician in the other facility, transfer the patient to that treatment facility and return him or her to the psychiatric unit on the conclusion of the treatment, in accordance with the regulations.', '(2)

Where an involuntary patient is transferred under subsection (1),

(a)

the administrator and the attending physician of the facility to which the patient is transferred have, in addition to the powers and duties conferred by another Act, the powers and duties under this Act in respect of the custody and control of the patient; and

(b)

the patient shall be considered to continue as an involuntary patient of the psychiatric unit in the same manner and to the same extent and is subject to the same control as if he or she were in the psychiatric unit.

2006 cM-9.1 s76

Back to Top

Notice of transfer', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.76', 0, 'nl-mental-health-act'),
('nlmha-78-0', 'Newfoundland Mental Health Care and Treatment Act — s.78 (1) Where 2 certificates of involuntary admission have been signed and completed in accordance with section 17 respecting a person imprisoned or detained in a', '(a)

correctional institution as defined in the Correctional Services Act; or

(b)

prison, jail or lockup operated by a police force,

the Minister of Justice or his or her deputy may order the removal of the person to a psychiatric unit.

(2)

Where an order is made under subsection (1), the person in charge of the correctional facility, prison, jail or lockup, shall in accordance with the order, cause the person to be transported to the psychiatric unit named in the order and provide the administrator with the completed certificates of involuntary admission and a copy of the order.

(3)

A person transported to a psychiatric unit under subsection (2) shall be detained in the psychiatric unit until the attending physician certifies that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) do not continue to be met and the Minister of Justice or his or her deputy may then order the person to be

(a)

returned to the correctional facility, prison, jail or lockup, as the case may be, where

the person continues to be liable to imprisonment or detention; or

(b)

discharged from custody.

(4)

An order under subsection (1) or (3) shall be in the form approved by the Minister of Justice.

(5)

Except for the purpose of returning the patient to his or her place of imprisonment, nothing in this section authorizes the discharge of a person who is imprisoned for an offence and whose sentence has not expired.

(6)

A person transferred under the authority of subsection (1) shall be considered to be

an involuntary patient admitted under section 24 of this Act and all the provisions respecting involuntary patients shall apply to that person except that legal custody over the person shall remain with the Minister of Justice.

2006 cM-9.1 s78; 2011 cC-37.00001 s50

Back to Top

Young offenders', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.78', 0, 'nl-mental-health-act'),
('nlmha-79-0', 'Newfoundland Mental Health Care and Treatment Act — s.79 (1) Where 2 certificates of involuntary admission have been signed and completed in accordance with section 17 in respect of a young person who is detained in a youth custody facility, the provincial director may authorize the removal of the young person to a psychiatric unit.', '(2)

Upon the issuance of an authorization under subsection (1), the provincial director shall, in accordance with that authorization, cause the young person to be transported to the psychiatric unit named in the order and provide the administrator with the completed certificates of involuntary admission and a copy of the order.

(3)

A young person transported to a psychiatric unit under subsection (2) shall be detained in the psychiatric unit until the attending physician certifies that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) do not continue to be met and the provincial director may then order the person to be

(a)

returned to a custody facility in accordance with the provisions of the Youth Criminal Justice Act

(Canada), where the person continues to be liable to a period of custody or detention; or

(b)

discharged from custody.

(4)

An order under subsection (3) shall be in the approved form and in accordance with the regulations.

(5)

Except for the purpose of returning the young person to his or her place of custody, nothing in this section authorizes the discharge of a person who is subject to detention or who has been sentenced to custody for an offence and whose custodial portion of the sentence has not expired.

(6)

A young person transported to a psychiatric unit under the authority of subsection (1) shall be considered to be

an involuntary patient admitted under section 24 of this Act and all the provisions respecting involuntary patients shall apply to that person except that legal custody over the person shall remain with the provincial director.

(7)

For the purpose of this section, the terms "young person", "youth custody facility" and "provincial director" have the meaning ascribed to them in the Youth Criminal Justice Act

(Canada).

2006 cM-9.1 s79

Back to Top

No appeal or review', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.79', 0, 'nl-mental-health-act'),
('nlmha-81-0', 'Newfoundland Mental Health Care and Treatment Act — s.81 (1) Where it appears to a physician', '(a)

that an involuntary patient in a psychiatric unit has come or been brought into the province and that the patient''s care and treatment is the responsibility of another jurisdiction; and

(b)

that it would be in the best interests of that patient to be cared for in another jurisdiction,

the attending physician may authorize the transfer of the patient to the other jurisdiction where the physician is satisfied that the patient will be the subject of a psychiatric assessment in the receiving jurisdiction.

(2)

Notwithstanding another provision of this Act, no review or appeal lies from a decision to transfer a person under subsection (1).

(3)

Where it appears to a physician

(a)

that there is in another jurisdiction an involuntary patient in a psychiatric facility and the province is responsible for the patient''s care and treatment; and

(b)

that it would be in the best interests of the involuntary patient in the other jurisdiction to be removed to a psychiatric unit in the province,

the physician may, where satisfied that suitable arrangements have been made for the transport, care and custody of the involuntary patient, authorize in writing the transfer of the person into the province.

(4)

Where a person has been transferred to the province under subsection (3), he or she may be detained and treated without his or her consent in a psychiatric unit for a period not to exceed 72 hours and shall be the subject of 2 psychiatric assessments in order to determine whether he or she should be admitted as an involuntary patient under section 24.

(5)

An authorization referred to in subsections (1) and (2) shall be in the approved form.

2006 cM-9.1 s81; 2008 c47 s12', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.81', 0, 'nl-mental-health-act'),
('nlmha-82-0', 'Newfoundland Mental Health Care and Treatment Act — s.82 (1) Except as otherwise provided in this section, the repeal of the Mental Health Act', 'and the coming into force of this Act shall not affect or invalidate an application, order, warrant, certificate or decision made under the authority of the Mental Health Act

or other predecessor legislation.

(2)

Where, on the day before the day on which this Act comes into force, a person is detained in a psychiatric unit as an involuntary patient under the Mental Health Act, a certificate of involuntary admission issued under that Act shall continue in force notwithstanding the repeal of that Act, but the provisions of this Act respecting involuntary patients shall apply to the person and, when the period of detention authorized under the Mental Health Act

expires, the person shall be discharged unless he or she is admitted to the psychiatric unit as an involuntary patient in accordance with Part III

of this Act.

(3)

Where, immediately before the coming into force of this Act, a person

(a)

has been found not criminally responsible on account of mental disorder or unfit to stand trial under Part XX.1 of the Criminal Code

or not guilty by reason of insanity; and

(b)

is detained in a psychiatric unit by a disposition or order under the Criminal Code

and, upon the coming into force of this Act, the person continues to be detained in a psychiatric unit by a disposition or order under the Criminal Code, within 30 days of the coming into force of this Act the person shall be assessed without his or her consent by 2 persons, one of whom shall be a person described in paragraph 17(2)(a) and the other of whom shall be a person described in paragraph 17(2)(b) and, where each is of the opinion that the criteria set out in subparagraphs 17(1)(b)(i) and (ii) are met, each shall sign and complete a certificate of involuntary admission in accordance with section 17 and the person shall be admitted to the psychiatric unit as an involuntary patient under section 24.

(4)

Notwithstanding the repeal of the Mental Health Act

and the abolition of the Mental Health Review Board established under that Act, that board is continued for the purpose of hearing and determining an application which was made to it before the coming into force of this Act.

(5)

An application referred to in subsection (4) shall be determined within 30 days after the day this Act comes into force and a person aggrieved by the decision of that board may, within 30 days of the decision, appeal from or against that decision as if the Mental Health Act

had not been repealed.

(6)

Where a person''s status as an involuntary patient under the Mental Health Act', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.82', 0, 'nl-mental-health-act'),
('nlmha-82-1', 'Newfoundland Mental Health Care and Treatment Act — s.82 (1) Except as otherwise provided in this section, the repeal of the Mental Health Act', 'continues in force under subsection (1), the person may apply to the board established under this Act for a review of his or her status under paragraph 64(1)(a) except where an application in relation to this matter has been continued under subsection (4).

2006 cM-9.1 s82

Back to Top

Consequential amendments', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.82', 1, 'nl-mental-health-act'),
('nlmha-83-0', 'Newfoundland Mental Health Care and Treatment Act — s.83 (1)', 'Subparagraph 2(g)(iv) of the Access to Information and Protection of Privacy Act

is amended by striking out the words "the Mental Health Review Board" and substituting the words "the Mental Health Care and Treatment Review Board".

(2)

Paragraph 2(b) of the Advance Health Care Directives Act

is repealed and the following substituted:

(b)

"health care decision" means a consent, refusal to consent, or withdrawal of consent of any care, treatment, service, medication, or procedure to maintain, diagnose, treat, or provide for an individual''s physical or mental health or personal care and includes

(i)

life-prolonging treatment,

(ii)

psychiatric treatment for a person other than a person admitted to a psychiatric unit as an involuntary patient under section 24 or detained in a psychiatric unit under subsection 81(4) or released into the community under a community treatment order under subsection 40(2) of the Mental Health Care and Treatment Act,

(iii)

the administration of nutrition and hydration, and

(iv)

admission to treatment facilities and removal from those institutions, other than the admission, transfer, removal or discharge of a person admitted as an involuntary patient under section 24 or detained in a psychiatric unit under subsection 81(3) or released into the community under an assisted community treatment order under subsection 40(2) of the Mental Health Care and Treatment Act;

(3)

The Schedule to the Child and Youth Advocate Act

is amended by striking out the words "Mental Health Review Board" and substituting the words "Mental Health Care and Treatment Review Board".

(4)

The Schedule to the Citizens'' Representative Act

is amended

(a)

by adding immediately after the words "Insurance Adjusters, Agents and Brokers Appeal Board" the words "Mental Health Care and Treatment Review Board"; and

(b)

by striking out the words "Mental Health Review Board".

(5)

Paragraph 7(b) of the Fatalities Investigations Act

is amended by striking out the words "Mental Health Act" and substituting the words "Mental Health Care and Treatment Act".

(6)

Paragraphs 2(c) and (f) of the Mentally Disabled Persons'' Estates Act

are amended by striking out the words "Mental Health Act" where they twice occur and substituting the words "Mental Health Care and Treatment Act".

(7)

Subsection 20(1) of the Mentally Disabled Persons'' Estates Act

is amended by striking out the words "who has been committed to the hospital under and in accordance with the Mental Health Act" and substituting the words "who has been admitted to the hospital as an involuntary patient under the Mental Health Care and Treatment Act".

(8)

Subsection 20(6) of the Mentally Disabled Persons'' Estates Act

is repealed and the following substituted:

(6)', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.83', 0, 'nl-mental-health-act'),
('nlmha-83-1', 'Newfoundland Mental Health Care and Treatment Act — s.83 (1)', 'Where, while a patient of the hospital, a person who is voluntarily a patient of the hospital is admitted as an involuntary patient under the Mental Health Care and Treatment Act, the date of admission for purpose of this section is the date on which the first certificate of involuntary admission was completed and signed.

(9)

Subparagraph 2(i)(ii) of the Neglected Adults Welfare Act

is amended by striking out the words "Mental Health Act" and substituting the words "Mental Health Care and Treatment Act".

2006 cM-9.1 s83

Back to Top

RSNL1990 cM-9 Rep.', 'Mental Health Care and Treatment Act SNL 2006 c.M-9.1 (Newfoundland Queen''s Printer — unofficial consolidation) — Newfoundland & Labrador statute', 'https://www.assembly.nl.ca/legislation/sr/statutes/m09-1.htm', 'en', 'corpus', 's.83', 1, 'nl-mental-health-act');


-- Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute — generated by scripts/ingest_legal.py
-- (pemha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'pe-mental-health-act';

delete from public.portal_knowledge where source_key = 'pe-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('pemha-1-0', 'PEI Mental Health Act 2023 — s.1 Definitions In this Act', 'a) "administrator" means the person in charge of the administrative functions in a psychiatric facility; (b) "attending psychiatrist" means the psychiatrist who is responsible for the care and treatment of a patient in a psychiatric facility; (c) "capable" means capable of making a decision to consent to, refuse or withdraw consent to treatment in accordance with the Consent to Treatment and Health Care Directives Act R.S.P.E.I. 1988, Cap. C-17.2; (d) "certificate of cancellation of leave" means a certificate issued under subsection 15(2); (e) "certificate of incapacity" means a certificate issued under subsection 17(2); (f) "certificate of involuntary admission" means a certificate issued under section 10; (g) "certificate of leave" means a certificate issued under subsection 15(1); (h) "certificate of renewal" means a certificate issued under section 11; (i) "community treatment" means treatment or care and supervision outside of a psychiatric facility; (j) "community treatment order" means a community treatment order issued under section 18 or renewed under section 20; (k) "community treatment plan" means a community treatment plan referred to in subsection 18(3); (l) "health facility" means a health facility as defined in the Health Services Act R.S.P.E.I. 1988, Cap. H-1.6; (m) "involuntary patient" means a person who is admitted to a psychiatric facility without the person''s consent under a certificate of involuntary admission or a certificate of renewal; (n) "medical examination" means an examination of a person''s mental and physical condition by a medical practitioner or nurse practitioner;

ct

Current to: February 1, 2024

Page 3', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.1', 0, 'pe-mental-health-act'),
('pemha-2-0', 'PEI Mental Health Act 2023 — s.2 Purposes', '(1) The purposes of this Act are

(a) to provide for the treatment, care and supervision of persons with a mental disorder who require care and treatment in a psychiatric facility or community treatment;

(b) to provide for the apprehension, detention, custody, restraint, observation, medical examination, psychiatric assessment and admission to a psychiatric facility of persons, where necessary, to determine a person''s mental condition or provide treatment, care and supervision; and

(c) to protect the rights of persons apprehended, detained, restrained, examined, assessed, admitted, treated, cared for and supervised pursuant to this Act.

Limitation on effect

(2) Nothing in this Act shall be considered to affect the rights or privileges of a person except as specifically set out in this Act. 2023,c.28,s.2.

Page 4

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.2', 0, 'pe-mental-health-act'),
('pemha-3-0', 'PEI Mental Health Act 2023 — s.3 Minister responsible for administration', '1) The Minister is responsible for the administration of this Act.

Duties of Minister (2) The Minister shall ensure

(a) the establishment and operation of psychiatric facilities for the purposes of this Act; (b) the staffing of psychiatric facilities by psychiatrists and other necessary personnel; and (c) the provision of services for the treatment of mental disorders and care and supervision

in the community. 2023,c.28,s.3.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.3', 0, 'pe-mental-health-act'),
('pemha-4-0', 'PEI Mental Health Act 2023 — s.4 Application to court', '1) A person may apply to a judge, with or without notice, for an order for an involuntary medical

examination of another person, where (a) the applicant has reasonable grounds to believe that

(i) the person may have a mental disorder, and (ii) as a result of a mental disorder, the person

(A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or

impairment; and (b) the person refuses or is unable to consent to a medical examination.

Order for involuntary medical examination (2) Where the judge is satisfied on hearing evidence under oath that the circumstances in

subclauses (1)(a)(i) and (ii) and clause (1)(b) have been established, the judge may order a peace officer or other person to apprehend the person named or described in the order and take the person to a health facility for an involuntary medical examination.

Duration of order (3) An order made under subsection (2) is valid for seven days. 2023,c.28,s.4.

5. Apprehension by peace officer without order A peace officer may apprehend a person and take the person to a health facility for an involuntary medical examination where (a) the peace officer has reasonable grounds to believe that (i) the person may have a mental disorder, and (ii) as a result of a mental disorder, the person (A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or impairment; (b) the person refuses or is unable to consent to a medical examination; and

ct

Current to: February 1, 2024

Page 5', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.4', 0, 'pe-mental-health-act'),
('pemha-7-0', 'PEI Mental Health Act 2023 — s.7 Involuntary medical examination', '1) Where a person is apprehended and taken to a health facility for an involuntary medical

examination under section 4 or 5, a medical practitioner or nurse practitioner may (a) detain, restrain and observe the person for not more than 24 hours; and (b) conduct an involuntary medical examination of the person.

Duty to inform (2) Where a medical practitioner or nurse practitioner detains a person under subsection (1), the

medical practitioner or nurse practitioner shall, as soon as is reasonably practicable, (a) inform the person and, where requested by the person or required by law, a

representative of (i) where the person has been taken and for what purpose, (ii) the reasons for the person''s detention, and (iii) the person''s right to retain and instruct legal counsel without delay; and (b) provide a copy of the order, if any, under which the person is detained to the person and, where requested by the person or required by law, a representative.

Actions by medical practitioner or nurse practitioner (3) On the completion of an involuntary medical examination of the person or the expiry of 24

hours after apprehension, whichever occurs first, the medical practitioner or nurse practitioner shall (a) refer the person to a psychiatrist for an involuntary psychiatric assessment under

section 8, where the criteria for a referral are met; or (b) immediately release the person from detention, subject to any detention that is lawfully

authorized otherwise than under this Act. 2023,c.28,s.7.

Referral for Involuntary Psychiatric Assessment', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.7', 0, 'pe-mental-health-act'),
('pemha-8-0', 'PEI Mental Health Act 2023 — s.8 Referral for involuntary psychiatric assessment', '1) A medical practitioner or nurse practitioner may, by order, refer a person to a psychiatrist for

an involuntary psychiatric assessment where (a) the medical practitioner or nurse practitioner examines the person and is of the opinion

that (i) the person has a mental disorder, and (ii) as a result of the mental disorder, the person

Page 6

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.8', 0, 'pe-mental-health-act'),
('pemha-9-0', 'PEI Mental Health Act 2023 — s.9 Voluntary admission', '1) A psychiatrist may admit a person to a psychiatric facility with the person''s consent, where the

psychiatrist has conducted a psychiatric assessment of the person within the previous 72 hours and is of the opinion that (a) the person has a mental disorder; and (b) the person requires care and treatment in a psychiatric facility.

Detention of voluntary patient (2) Where a voluntary patient has requested to be discharged from a psychiatric facility, the

attending psychiatrist may issue an order for an involuntary psychiatric assessment of the patient, where (a) the attending psychiatrist has reasonable grounds to believe that

(i) the patient has a mental disorder, and (ii) as a result of the mental disorder, the patient

(A) has caused or is likely to cause harm to the patient or others, or (B) is likely to suffer substantial physical or mental deterioration or

impairment; and (b) the patient refuses or is unable to consent to a psychiatric assessment.

Contents of order (3) An order under subsection (2) shall be in the prescribed form and signed by the attending

psychiatrist, set out the reasonable grounds and confirm the patient''s refusal or inability to consent to a psychiatric assessment.

Authority under order (4) An order made under this section is sufficient authority for the attending psychiatrist to

(a) detain, restrain and observe the patient in a psychiatric facility for not more than 72 hours; and

(b) conduct an involuntary psychiatric assessment of the patient.

Duty to inform (5) Where an attending psychiatrist detains a voluntary patient under subsection (4), the

psychiatrist shall, as soon as is reasonably practicable, (a) inform the patient and, where requested by the patient or required by law, a

representative of (i) where the patient is being detained, (ii) the reasons for the patient''s detention, and (iii) the patient''s right to retain and instruct legal counsel without delay; and (b) provide a copy of the order under which the patient is detained to the patient, the administrator and, where requested by the patient or required by law, a representative.

Page 8

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.9', 0, 'pe-mental-health-act'),
('pemha-10-0', 'PEI Mental Health Act 2023 — s.10 Involuntary admission', '1) A psychiatrist may admit a person to a psychiatric facility without the person''s consent by

issuing a certificate of involuntary admission, where (a) the psychiatrist has conducted a psychiatric assessment of the person within the

previous 72 hours and is of the opinion that (i) the person has a mental disorder, (ii) as a result of the mental disorder, the person

(A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or

impairment, and (iii) the person requires care and treatment in a psychiatric facility; and (b) the person refuses or is unable to consent to admission to a psychiatric facility.

Certificate of involuntary admission (2) A certificate of involuntary admission shall be in the prescribed form and contain the following

information: (a) a statement by the psychiatrist confirming the psychiatrist has personally conducted a

psychiatric assessment of the person who is named or described in the certificate within the previous 72 hours, making careful inquiry into all of the facts necessary to form an opinion as to the nature of the person''s mental condition; (b) a statement by the psychiatrist confirming the psychiatrist''s opinion that (i) the person has a mental disorder, (ii) as a result of the mental disorder, the person

(A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or

impairment, and (iii) the person requires care and treatment in a psychiatric facility;

ct

Current to: February 1, 2024

Page 9', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.10', 0, 'pe-mental-health-act'),
('pemha-11-0', 'PEI Mental Health Act 2023 — s.11 Psychiatric assessment of involuntary patient', '1) The attending psychiatrist shall conduct a psychiatric assessment of an involuntary patient

(a) at any time the attending psychiatrist has reasonable grounds to believe that the patient no longer meets the criteria for involuntary admission in subclauses 10(1)(a)(i) to (iii) and clause 10(1)(b); and

(b) within the 72 hours immediately before the expiration of the certificate of involuntary admission.

End of involuntary admission (2) Where, as a result of a psychiatric assessment referred to in subsection (1), the attending

psychiatrist is of the opinion that the involuntary patient no longer meets the criteria for involuntary admission in subclauses 10(1)(a)(i) to (iii) and clause 10(1)(b), the attending psychiatrist shall (a) cancel the certificate of involuntary admission in respect of the patient; and (b) either

(i) admit the person to a psychiatric facility as a voluntary patient under section 9, where the criteria for voluntary admission are met,

Page 10

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.11', 0, 'pe-mental-health-act'),
('pemha-12-0', 'PEI Mental Health Act 2023 — s.12 Transfer between facilities', '1) A certificate of involuntary admission or a certificate of renewal is sufficient authority for a

psychiatrist to transfer an involuntary patient (a) from a psychiatric facility to another psychiatric facility; and (b) from a psychiatric facility to a hospital or other health care facility to receive treatment

that can''t be provided in the psychiatric facility, and back to a psychiatric facility on completion of that treatment.

ct

Current to: February 1, 2024

Page 11', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.12', 0, 'pe-mental-health-act'),
('pemha-13-0', 'PEI Mental Health Act 2023 — s.13 Transfer of involuntary patient to another jurisdiction', '1) The attending psychiatrist may authorize, in writing, the transfer of an involuntary patient to

another jurisdiction where (a) it appears to the attending psychiatrist that

(i) the involuntary patient''s care and treatment is the responsibility of the other jurisdiction, or

(ii) it would be in the involuntary patient''s best interests to receive care and treatment in the other jurisdiction; and

(b) the attending psychiatrist has arranged for the hospitalization of the involuntary patient in the other jurisdiction.

Transfer of involuntary patient to the province (2) A psychiatrist may authorize, in writing, the transfer of an involuntary patient in another

jurisdiction to a psychiatric facility in the province where (a) it appears to the psychiatrist that

(i) the involuntary patient''s care and treatment is the responsibility of the province, or

(ii) it would be in the involuntary patient''s best interests to receive care and treatment in the province; and

(b) the psychiatrist is satisfied that suitable arrangements have been made for the transport, care and custody of the involuntary patient.

Written authorization deemed to be certificate (3) The written authorization under subsection (2) is deemed to be a certificate of involuntary

admission in respect of the involuntary patient. 2023,c.28,s.13.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.13', 0, 'pe-mental-health-act'),
('pemha-14-0', 'PEI Mental Health Act 2023 — s.14 Admission under other legislation', '1) A person admitted to a psychiatric facility under another enactment or an Act of the Parliament

of Canada shall be admitted to, detained in and discharged from the psychiatric facility in accordance with that enactment or Act of Parliament.

Treatment (2) A person referred to in subsection (1) is considered to be an involuntary patient under this Act

only for the purposes of treatment. 2023,c.28,s.14.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.14', 0, 'pe-mental-health-act'),
('pemha-15-0', 'PEI Mental Health Act 2023 — s.15 Authorized leave', '1) Subject to any detention that is legally authorized otherwise than under this Act, the attending

psychiatrist of an involuntary patient may issue a certificate of leave in the prescribed form authorizing the patient to be absent from the psychiatric facility for a specified period of time, subject to any conditions specified on the certificate.

Page 12

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.15', 0, 'pe-mental-health-act'),
('pemha-16-0', 'PEI Mental Health Act 2023 — s.16 Communication rights', '1) A voluntary patient or an involuntary patient of a psychiatric facility has a right to and shall

not be denied (a) access at any time to the patient''s legal counsel, including through a private meeting

in person or by other means; (b) access at any time to clergy, an elder or other spiritual representative; (c) reasonable access to a telephone to make or receive calls; (d) reasonable access to materials or tools necessary to exchange written correspondence; (e) reasonable access to written correspondence sent to the patient; (f) reasonable access to a representative, including through a private meeting in person or

by other means; and (g) where applicable, reasonable access to visitors during scheduled visiting hours.

ct

Current to: February 1, 2024

Page 13', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.16', 0, 'pe-mental-health-act'),
('pemha-17-0', 'PEI Mental Health Act 2023 — s.17 Determination of capacity', '1) The attending psychiatrist shall, as soon as is practicable following the admission of a voluntary

patient or an involuntary patient to a psychiatric facility, determine whether the patient is capable in accordance with the Consent to Treatment and Health Care Directives Act.

Certificate of incapacity (2) Where the attending psychiatrist is of the opinion that the patient is not capable in respect of

particular treatment or treatment in general, the psychiatrist shall issue a certificate of incapacity in the prescribed form, which shall be signed by the attending psychiatrist and include the date and nature of the assessment of the patient''s capacity, the scope of the patient''s incapacity and the reasons for the attending psychiatrist''s opinion.

Duty to inform (3) On issuing a certificate of incapacity, the attending psychiatrist shall, as soon as is reasonably

practicable, (a) determine the appropriate substitute decision-maker in accordance with the Consent to

Treatment and Health Care Directives Act; (b) inform the patient and the substitute decision-maker of

(i) the finding of incapacity, (ii) the reasons for the finding of incapacity, (iii) the patient''s right to retain and instruct legal counsel without delay, and (iv) the patient''s right to apply to the Review Board for a review of the certificate

of incapacity; and (c) provide a copy of the certificate of incapacity to the patient, the substitute decision-

maker and the administrator.

Interim treatment without consent (4) Pending a determination of a patient''s capacity, consent to treatment on behalf of a patient or

an order of the Review Board in respect of treatment, the attending psychiatrist may order or administer psychiatric treatment and related medical treatment to detain and restrain the patient or prevent harm to the patient or another person. 2023,c.28,s.17.

Page 14

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.17', 0, 'pe-mental-health-act'),
('pemha-18-0', 'PEI Mental Health Act 2023 — s.18 Issuance of community treatment order', '(1) A psychiatrist may issue a community treatment order in respect of a person, in the prescribed form, for up to six months, where the following conditions are met: (a) within the previous two years, the person has been (i) admitted as an involuntary patient in a psychiatric facility on two or more separate occasions, for a total of at least 30 days, or (ii) the subject of a prior community treatment order; (b) the psychiatrist has conducted a psychiatric assessment of the person within the previous 72 hours and is of the opinion that (i) the person has a mental disorder, (ii) as a result of the mental disorder, the person (A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or impairment, (iii) the person requires community treatment, and (iv) the person is not capable of giving or refusing consent to community treatment, but is able to comply with a community treatment order; (c) the community treatment the person requires exists in the community and is available and will be provided to the person; (d) the person''s substitute decision-maker has consented on behalf of the person to the community treatment plan.

Contents of order

(2) A community treatment order shall (a) confirm that the conditions in subsection (1) are met and state the facts supporting that confirmation; (b) set out the community treatment plan for the person; (c) require the person who is subject to the order to comply with the order; (d) identify the psychiatrist who is responsible for the supervision and management of the order, subject to the substitution of another psychiatrist, where necessary; (e) provide for the substitution of another psychiatrist to be responsible for the supervision and management of the order, where necessary; (f) state the expiry date of the order; (g) bear the signature of the psychiatrist issuing the order; and (h) meet any other requirement prescribed by the regulations.

Community treatment plan

(3) A community treatment plan shall contain (a) a plan of psychiatric treatment and any necessary supports and services for the person; (b) any conditions relating to the community treatment of the person; (c) the requirements of the person under the plan; (d) any requirements of the substitute decision-maker under the plan;

ct

Current to: February 1, 2024

Page 15', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.18', 0, 'pe-mental-health-act'),
('pemha-19-0', 'PEI Mental Health Act 2023 — s.19 Amendment of community treatment plan', '1) The responsible psychiatrist may amend the community treatment plan under a community

treatment order with the consent of the person''s substitute decision-maker.

Notice of amendment (2) The responsible psychiatrist shall give notice of the amendment to the persons who received

notice of the order under clause 18(4)(a) 2023,c.28,s.19..', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.19', 0, 'pe-mental-health-act'),
('pemha-20-0', 'PEI Mental Health Act 2023 — s.20 Renewal of community treatment order', '1) On or before the expiry of a community treatment order, a responsible psychiatrist may renew

the order for a period of up to six months, where the conditions in clauses 18(1)(b) to (d) are met.

Original requirements and terms apply (2) Subsections 18(2) to (6) apply in respect of the renewed order with the necessary changes.

Application for review (3) Where a community treatment order is renewed and on every second renewal after that, the

person is deemed to have applied to the Review Board for a review of the order. 2023,c.28,s.20.

Page 16

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.20', 0, 'pe-mental-health-act'),
('pemha-22-0', 'PEI Mental Health Act 2023 — s.22 Order for psychiatric assessment', '1) The responsible psychiatrist may order the involuntary psychiatric assessment of a person

subject to a community treatment order, where (a) either

(i) despite reasonable efforts to assist the person, the person does not comply with the community treatment order, or

(ii) the revocation of the community treatment order is required under section 23; (b) the psychiatrist has reasonable grounds to believe that

(i) the person has a mental disorder, and (ii) as a result of the mental disorder, the person

(A) has caused or is likely to cause harm to the person or others, or (B) is likely to suffer substantial physical or mental deterioration or

impairment; and (c) the person refuses or is unable to consent to a psychiatric assessment.

Authority of order (2) An order made under subsection (1) is valid for 30 days and is sufficient authority

(a) for a peace officer to apprehend the person who is named in the order and take the person to a psychiatric facility; and

(b) for a psychiatrist to (i) detain, restrain and observe the person in a psychiatric facility for not more than 72 hours, and (ii) conduct an involuntary psychiatric assessment of the person.

Duty to inform (3) Where a psychiatrist detains a person under subsection (2), the psychiatrist shall, as soon as is

reasonably practicable, (a) inform the person and the person''s substitute decision-maker of

(i) where the person is being detained, (ii) the reasons for the person''s detention, and (iii) the person''s right to retain and instruct legal counsel without delay; and (b) provide a copy of the order under which the person is detained to the person, the substitute decision-maker and the administrator.

ct

Current to: February 1, 2024

Page 17', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.22', 0, 'pe-mental-health-act'),
('pemha-23-0', 'PEI Mental Health Act 2023 — s.23 Revocation of community treatment order', '(1) The responsible psychiatrist shall revoke a community treatment order, where, at any time during the term of the order, (a) the responsible psychiatrist is of the opinion that any of the criteria in subclauses 18(1)(b)(i) to (iv) are no longer met; (b) the community treatment the person requires no longer exists in the community or is no longer available or provided to the person; or (c) the person''s substitute decision-maker no longer consents to the community treatment plan.

Notice of revocation

(2) The responsible psychiatrist shall give notice of the revocation to the persons who received notice of the order under clause 18(4)(a). 2023,c.28,s.23.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.23', 0, 'pe-mental-health-act'),
('pemha-24-0', 'PEI Mental Health Act 2023 — s.24 Limits on liability of responsible psychiatrist', '(1) Where the responsible psychiatrist believes, on reasonable grounds and in good faith, that the persons who have agreed to be responsible for the general supervision and management of the community treatment plan or provide community treatment under a community treatment plan are doing so in accordance with the plan, the psychiatrist is not liable for any default or neglect by those persons in the provision of community treatment.

Limits on liability of other community treatment providers

(2) Where a person who agreed to be responsible for the general supervision and management of a community treatment plan or provide community treatment under a community treatment plan believes, on reasonable grounds and in good faith, that the responsible psychiatrist is supervising and managing the community treatment order and providing community treatment in accordance with the plan, the person is not liable for any default or neglect by the responsible psychiatrist in the provision of community treatment. 2023,c.28,s.24.

Page 18

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.24', 0, 'pe-mental-health-act'),
('pemha-25-0', 'PEI Mental Health Act 2023 — s.25 Review Board', '(1) The Review Board established under the Mental Health Act R.S.P.E.I. 1988, Cap. M-6.1, is continued as the Mental Health Act Review Board to hear and decide applications under this Part, and shall be composed of seven members appointed by the Lieutenant Governor in Council as follows: (a) three lawyers who are members in good standing of the Law Society of Prince Edward Island, one of whom shall be the chairperson and preside at meetings of the Review Board; (b) two psychiatrists; (c) two other persons who are not lawyers or psychiatrists.

Qualifications

(2) A person appointed to the Review Board shall have knowledge, experience or a diverse perspective that will assist the Review Board to achieve its mandate.

Term of appointment

(3) A member of the Review Board shall be appointed for a term of three years. 2023,c.28,s.25.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.25', 0, 'pe-mental-health-act'),
('pemha-26-0', 'PEI Mental Health Act 2023 — s.26 Application for review, involuntary patient', '1) A voluntary patient or an involuntary patient, or a representative, may apply to the Review

Board, in the form required by the Review Board, for a review of the following, as applicable: (a) a certificate of involuntary admission or certificate of renewal issued in respect of the

patient; (b) the proposed transfer of the patient to a psychiatric facility in another jurisdiction; (c) the denial of the patient''s communication rights under section 16; (d) the cancellation of a certificate of leave issued in respect of the patient; (e) a certificate of incapacity issued in respect of the patient; (f) the selection or authority of the patient''s substitute decision-maker.

Application for review, community treatment (2) A person who is subject to a community treatment order, or a representative, may apply to the

Review Board, in the form required by the Review Board, for a review of any of the following: (a) the issuance or renewal of the community treatment order in respect of the person; (b) the selection or authority of the person''s substitute decision-maker. 2023,c.28,s.26.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.26', 0, 'pe-mental-health-act'),
('pemha-27-0', 'PEI Mental Health Act 2023 — s.27 Application for treatment order, attending psychiatrist', '(1) The attending psychiatrist of a voluntary patient or an involuntary patient may apply to the Review Board, in the form required by the Review Board, for an order authorizing the attending psychiatrist to give the patient specified psychiatric treatment and related medical treatment without consent.

Supporting material

(2) The Review Board shall not consider an application under subsection (1) unless it is accompanied by statements signed by the attending psychiatrist and another psychiatrist, each

ct

Current to: February 1, 2024

Page 19', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.27', 0, 'pe-mental-health-act'),
('pemha-28-0', 'PEI Mental Health Act 2023 — s.28 Panel', '1) Subject to section 29, within two clear days of the receipt of an application, the chairperson

shall (a) establish a panel of three members of the Review Board, comprised of one member

appointed under each of clauses 25(1)(a), (b) and (c), to hear and decide the application; (b) designate a chairperson of the panel; and (c) refer the application to the chairperson of the panel.

Disqualification (2) A member of the Review Board shall not sit as a member of a panel where

(a) the member''s participation in the panel would give rise to a reasonable apprehension of bias; or

(b) the member sat on a Criminal Code review board hearing in respect of a patient who is a party to the application.

Quorum (3) A quorum for a panel is the three members of the panel.

Majority decision (4) A decision of a panel shall be made by majority vote and each member of a panel is entitled to

one vote.

Replacement (5) Where a member of a panel is unable to continue participating on the panel, the chairperson of

the Review Board may replace that member of the panel with a person who was appointed to the Review Board under the same provision of the Act as the member being replaced.

2023,c.28,s.28.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.28', 0, 'pe-mental-health-act'),
('pemha-29-0', 'PEI Mental Health Act 2023 — s.29 Power to dismiss an application', '1) The chairperson of the Review Board may summarily dismiss an application without referring

it to a panel where

Page 20

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.29', 0, 'pe-mental-health-act'),
('pemha-30-0', 'PEI Mental Health Act 2023 — s.30 Hearing', '1) A panel shall hear and determine an application as soon as is reasonably possible and, in any

event, not more than 10 clear days after receipt of the referral under section 28.

Notice (2) Within two clear days of receipt of the referral of the application under section 28, the

chairperson of the panel shall give notice of the hearing to the parties to the application, which shall (a) state the date, time, place and purpose of the hearing; (b) include a copy of the application; and (c) advise that each party may

(i) make representations to the panel either in person or in writing, and (ii) submit evidence relevant to the application by a date to be set out in the notice.

Parties (3) The following persons are parties to an application:

(a) the patient or person who is subject to a community treatment order, as the case may be;

(b) the administrator, where applicable; (c) the substitute decision-maker, where applicable; (d) the responsible psychiatrist, where applicable; (e) a person who, in the opinion of the panel, has a significant interest in the application.

2023,c.28,s.30.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.30', 0, 'pe-mental-health-act'),
('pemha-31-0', 'PEI Mental Health Act 2023 — s.31 Duties and powers of panel', '1) A panel shall hear and consider applications in accordance with this Act and the regulations

and for that purpose a member of the panel has all the powers, duties and immunities of a commissioner appointed under the Public Inquiries Act R.S.P.E.I. 1988, Cap. P-31.

Additional duties and powers (2) It is the duty of a panel to inform itself fully of the facts by means of the hearing, and for this

purpose, a panel may (a) require the attendance of witnesses and the production of documents and records, in

addition to the witnesses called and the documents and records produced by a party; (b) arrange for the patient to be examined by a psychiatrist; (c) engage independent medical, psychiatric or other professional persons to present

evidence and make submissions with regard to a matter before the panel; and

ct

Current to: February 1, 2024

Page 21', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.31', 0, 'pe-mental-health-act'),
('pemha-32-0', 'PEI Mental Health Act 2023 — s.32 Conduct of proceedings', '1) Every proceeding before a panel shall be conducted in private and in accordance with the

principles of natural justice.

Attendance by non-parties (2) Notwithstanding subsection (1), the panel may permit a person who is not a party to be present

during all or part of a hearing where (a) the patient requests or consents to the attendance of that person; and (b) the panel is of the opinion that there is no risk of harm or injustice to the patient.

Evidence (3) In a proceeding before the panel

(a) all evidence shall be given under oath or affirmation, and for this purpose, an oath or affirmation may be administered by electronic or other means;

(b) a record shall be made of all evidence received or adduced in support of the application, and for this purpose, the record may be created in writing or by electronic recording; and

(c) the standard of proof is on the balance of probabilities and the onus of proof shall be on the administrator or the attending psychiatrist, as the case may be. 2023,c.28,s.32.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.32', 0, 'pe-mental-health-act'),
('pemha-33-0', 'PEI Mental Health Act 2023 — s.33 Rights of parties', '1) A party to the proceedings has the right to

(a) be personally present during the presentation of evidence to the panel; (b) be represented by legal counsel or another person; (c) examine documentary evidence placed before the panel; (d) present evidence; and (e) cross-examine witnesses.

Capacity to retain and instruct legal counsel (2) For the purpose of paragraph (1)(b), the patient or person who is the subject of a community

treatment order, as the case may be, is considered to have the capacity to retain and instruct legal counsel for the purpose of a hearing before a panel and a judicial review of the decision of a panel.

Exception, disclosure of information (3) Notwithstanding paragraphs (1)(a) and (c), where a panel is of the opinion that disclosure of

certain information to the patient or person who is the subject of a community treatment order, as the case may be, would seriously endanger the health or safety of that party or another person, the panel shall disclose the information to the legal counsel or a representative of that party but may refuse to disclose the information to that party. 2023,c.28,s.33.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.33', 0, 'pe-mental-health-act'),
('pemha-34-0', 'PEI Mental Health Act 2023 — s.34 Decision', '1) Within three clear days following the conclusion of its review, the chairperson of the panel

shall provide

Page 22

Current to: February 1, 2024

tc

Mental Health Act', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.34', 0, 'pe-mental-health-act'),
('pemha-35-0', 'PEI Mental Health Act 2023 — s.35 Order of the panel', '(1) In its decision, a panel may

(a) with respect to an application under clause 26(1)(a),

(i) where it determines that the criteria for issuing a certificate of involuntary admission or certificate of renewal set out in subsection 10(1) were met, confirm the person''s status as an involuntary patient, or

(ii) where it determines that the criteria for issuing a certificate of involuntary admission or certificate of renewal set out in subsection 10(1) were not met,

(A) cancel the certificate, and

(B) order the release of the involuntary patient from detention in the psychiatric facility, subject to any detention that is lawfully authorized otherwise than under this Act;

(b) with respect to an application under clause 26(1)(b), (i) where it determines that the transfer is in the best interests of the involuntary patient or the jurisdiction in question is responsible for the care and treatment of the involuntary patient, as the case may be, confirm the transfer of the involuntary patient, or

(ii) where it determines that the transfer is not in the best interests of the involuntary patient or the jurisdiction in question is not responsible for the care and treatment of the involuntary patient, as the case may be, order that the involuntary patient remain in a psychiatric facility in the province;

(c) with respect to an application under clause 26(1)(c), determine whether the patient''s rights were violated and make an order for corrective action, where appropriate;

(d) with respect to an application under clause 26(1)(d), (i) where it determines that one of the criteria for issuing a certificate of cancellation of leave under subsection 15(2) was met, confirm the certificate, or

(ii) where it determines that no criteria for issuing a certificate of cancellation of leave under subsection 15(2) were met, cancel the certificate and reinstate the certificate of leave;

(e) with respect to an application under clause 26(1)(e), (i) where it determines that the involuntary patient does not have capacity, confirm the determination made by the attending psychiatrist; or

ct

Current to: February 1, 2024

Page 23', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.35', 0, 'pe-mental-health-act'),
('pemha-38-0', 'PEI Mental Health Act 2023 — s.38 Transitional, former Act', '1) In this section, "former Act" means the Mental Health Act R.S.P.E.I. 1988, Cap. M-6.1.

Previous orders, certificates etc. not affected (2) Except as otherwise provided in this section, the coming into force of this Act does not affect

or invalidate an application, an order or a decision made, or a warrant or certificate issued, under the former Act.

Application to Review Board (3) An application made to the Review Board under the former Act but not yet determined on the

coming into force of this Act, shall be determined under the former Act as if this Act were not in force.

Transitional, Review Board members (4) A person who is a member or an alternate member of the Review Board under the former Act,

immediately before the coming into force of this Act, shall continue as a member of the Review Board under this Act until the member''s term expires or the member sooner ceases to hold office.

Detention periods and mandatory review, certificate of renewal (5) A certificate of renewal issued under the former Act shall be considered in the calculation of

detention periods under subsection 11(6) of this Act and in respect of a mandatory review by the Review Board under subsection 11(8) of this Act.

Review under former Act (6) A review conducted by the Review Board under the former Act shall be considered in respect

of the limitations on the frequency of reviews in subsection 29(2) of this Act. 2023,c.28,s.38.', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.38', 0, 'pe-mental-health-act'),
('pemha-39-0', 'PEI Mental Health Act 2023 — s.39 Adult Protection Act', '(1) The Adult Protection Act R.S.P.E.I. 1988, Cap. A-5, is amended as provided by this section.

(2) Clause 15(1)(a) of the Act is repealed.

(3) Clause 30(d) of the Act is amended by the deletion of the words ", the Mental Health Act".', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.39', 0, 'pe-mental-health-act'),
('pemha-40-0', 'PEI Mental Health Act 2023 — s.40 Consent to Treatment and Health Care Directives Act', '(1) The Consent to Treatment and Health Care Directives Act R.S.P.E.I. 1988, Cap. C-17.2, is amended as provided by this section.

(2) Subclause 1(p)(i) of the Act is amended by the addition of the words "R.S.P.E.I. 1988, Cap. M-6.2" after the words "the Mental Health Act".

ct

Current to: February 1, 2024

Page 25', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.40', 0, 'pe-mental-health-act'),
('pemha-41-0', 'PEI Mental Health Act 2023 — s.41 Correctional Services Act', '(1) The Correctional Services Act R.S.P.E.I. 1988, Cap. C-26.1, is amended as provided by this section.

(2) Subclause 1(h)(i) of the Act is amended

(a) by the deletion of the words "arrested or committed" and the substitution of the words "apprehended or detained"; and

(b) by the deletion of the words "M-6" and the substitution of the words "M-6.2".', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.41', 0, 'pe-mental-health-act'),
('pemha-42-0', 'PEI Mental Health Act 2023 — s.42 Child and Youth Advocate Act', '(1) The Child and Youth Advocate Act R.S.P.E.I. 1988, Cap. C-4.3, is amended as provided by this section.

(2) Subclause 1(l)(vii) of the Act is amended by the deletion of the words ", section 40 of the Mental Health Act R.S.P.E.I. 1988, Cap. M-6.1".', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.42', 0, 'pe-mental-health-act'),
('pemha-43-0', 'PEI Mental Health Act 2023 — s.43 Health Information Act', '(1) The Health Information Act R.S.P.E.I. 1988, Cap. H-1.41, is amended as provided by this section.

(2) Subsection 24(2) of the Act is amended by the deletion of the words "M-6.1" and the substitution of the words "M-6.2".

44. Repeal The Mental Health Act R.S.P.E.I. 1988, Cap. M-6.1 is repealed.

45. Commencement This Act comes into force six months following Royal Assent or on a date to be proclaimed by the Lieutenant Governor in Council, whichever is earlier.

Page 26

Current to: February 1, 2024

tc', 'Mental Health Act SPEI 2023 c.28 (PEI Legislative Counsel — unofficial consolidation) — PEI statute', 'https://www.princeedwardisland.ca/sites/default/files/legislation/m-06-2-mental_health_act.pdf', 'en', 'corpus', 's.43', 0, 'pe-mental-health-act');


-- P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute — generated by scripts/ingest_legal.py
-- (qcmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'qc-protection-persons';

delete from public.portal_knowledge where source_key = 'qc-protection-persons';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('qcmha-1-0', 'Québec P-38.001 Protection of Persons — s.1 s.1', 'The provisions of this Act complement the provisions of the Civil Code concerning the confinement in a

health and social services institution of persons whose mental state presents a danger to themselves or to others, and the provisions concerning the psychiatric assessment carried out to determine the necessity for such confinement.

1997, c. 75, s. 1.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.1', 0, 'qc-protection-persons'),
('qcmha-2-0', 'Québec P-38.001 Protection of Persons — s.2 s.2', 'The psychiatric examination to which a person is required to submit by law or by a court decision must

be carried out by a psychiatrist. However, if it is not possible to obtain the services of a psychiatrist in due time, the examination may be carried out by any other physician.

The person who carries out the examination may not be the spouse, a close relative or relative by marriage or a civil union or the representative of the person undergoing the examination or of the person who requested the examination.

1997, c. 75, s. 2; 2002, c. 6, s. 151.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.2', 0, 'qc-protection-persons'),
('qcmha-3-0', 'Québec P-38.001 Protection of Persons — s.3 s.3', 'The report made following a psychiatric examination must be signed by the examining physician. He

must, in particular, state in the report

(1) that he himself has examined the person;

(2) the date of the examination;

(3) his diagnosis, even if only provisional, concerning the mental state of the person;

(4) in addition to what is provided in article 29 of the Civil Code, his opinion as to the gravity and probable consequences of the person''s mental state;

(5) the reasons and facts upon which his opinion and diagnosis are based and, among the facts mentioned, those which he himself has observed and those which have been communicated to him by others.

1997, c. 75, s. 3.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.3', 0, 'qc-protection-persons'),
('qcmha-4-0', 'Québec P-38.001 Protection of Persons — s.4 s.4', 'Where an institution has been required to administer a psychiatric examination, it is incumbent on the

medical and professional services director, in the case of a public institution within the meaning of the Act respecting the governance of the health and social services system (chapter G-1.021), or on the director of professional services, in any other case, to transmit the physician''s report to the court that ordered the examination. If there is no such director, that responsibility is incumbent, respectively, on the institution''s president and executive director or executive director.

1997, c. 75, s. 4; 2023, c. 34, s.11981.

0', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.4', 0, 'qc-protection-persons'),
('qcmha-5-0', 'Québec P-38.001 Protection of Persons — s.5 s.5', 'The disc2losure of the report by the institution is governed by the provisions of the Act respecting health

and social ser3vices information (chapter R-22.1), and does not require the authorization of the court under

article 29 of th,e Civil Code.

c

1997, c. 75, s. 5; 2. 023, c. 5, s.228.1

irTnehpte,20343lhaeacemAmcetennrdetm,spewenhctestirnemgtahhdaeetalstbehyctsie2or0nv2ia3cpe, psclai.ens5d,tsoost.chiea2l2rs8eecroavrridecsesionffobfroeCnrcerefeieceiNaxcraietepisvteinapsearnrseoignnasstri(dtcushtiatoopntetrrheefSe-r5tro)edatnhtdoe

U©pQdautéebdectoOO10ffcitcoibael rPc5. 1u5b,li2s0h2er6

P-38.001 / 2 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

the information they contain; See Order in Council 946-2024 dated 5 June 2024, (2024) 156 G.O. 2, 2123.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.5', 0, 'qc-protection-persons'),
('qcmha-6-0', 'Québec P-38.001 Protection of Persons — s.6 s.6', 'Only an institution operating a local community service centre equipped with the necessary facilities or a

hospital centre may be required to place a person under preventive confinement or temporary confinement for psychiatric examination.

1997, c. 75, s. 6.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.6', 0, 'qc-protection-persons'),
('qcmha-7-0', 'Québec P-38.001 Protection of Persons — s.7 s.7', 'A physician practising in such an institution may, notwithstanding the absence of consent, place a person

under preventive confinement for not more than 72 hours in a facility maintained by the institution, without the authorization of the court and prior to psychiatric examination, if he is of the opinion that the mental state of the person presents a grave and immediate danger to himself or to others. A specialized nurse practitioner who practises for such an institution may also, if of that opinion, take such action.

The physician or the specialized nurse practitioner who places the person under confinement must immediately inform the medical and professional services director, in the case of a Santé Québec institution or a grouped institution, or the director of professional services, in any other case. If there is no such director, the physician or nurse must inform, respectively, the institution''s president and executive director or executive director.

On the expiry of the 72 hour period, the person must be released, unless a court has ordered an extension of the confinement for psychiatric assessment. However, if the seventy-two hour period ends on a Saturday or on a holiday, if no judge having jurisdiction in the matter is able to act and if termination of confinement presents a danger, the confinement may be extended until the expiry of the next working day.

1997, c. 75, s. 7; I.N. 2016-01-01 (NCCP); 2020, c. 6, s.16;122023, c. 34, s.1199.1

0

200', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.7', 0, 'qc-protection-persons'),
('qcmha-8-0', 'Québec P-38.001 Protection of Persons — s.8 s.8', 'A peace officer may, withou2t the autho20ri2zation of the court, take a person against his will to an

institution described in section 6 0

023

,

,0,

(1) at the request of a membecr of a crisis c,inc tervention unit who considers that the mental state of the

person presents a grave and immedi.ate danger to.ch. imself or to others;

6

.63

(2) at the request of the person having pa6re4ntal authority, the tutor to a minor or any of the persons

mentioned in article 15 of the Civil Code, wher,e no member of a crisis intervention unit is available in due

time to assess the situation. In such a case, the pseace officer must have good reason to believe that the mental

state of the person concerned presents a grave an.d immediate danger to himself or to others.

Subject to the provisions of section 23 and to1more pressing medical emergencies, the institution to which

the person is brought must take charge of the612person upon arrival and have the person examined by a

physician or a specialized nurse practitioner. The physician or nurse may then place the person under

preventive confinement in accordance with section 7.

In this section, "crisis intervention unit" means a unit designed to take action in crisis situations pursuant to the mental health service organization plans provided for by the legislation respecting health services and social services.

1997, c. 75, s. 8; 2020, c. 6, s.17.1 0

Updated to O1 ctober215, 2026 © Québec O0fficial P0ublisher

, c .

P-38.001 / 3 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

DIVISION II CONFINEMENT AUTHORIZED BY A COURT PURSUANT TO ARTICLE 30 OF THE CIVIL CODE', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.8', 0, 'qc-protection-persons'),
('qcmha-9-0', 'Québec P-38.001 Protection of Persons — s.9 s.9', 'Only an institution operating a hospital centre, rehabilitation centre, residential and long-term care centre

or reception centre that is equipped with the necessary facilities for receiving and treating mentally ill persons, may be required to place a person under confinement following a court judgment pursuant to article 30 of the Civil Code.

1997, c. 75, s. 9.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.9', 0, 'qc-protection-persons'),
('qcmha-10-0', 'Québec P-38.001 Protection of Persons — s.10 s.10', 'Where the court has set a duration of confinement exceeding 21 days, the person under confinement

must be examined periodically to ascertain whether continued confinement is necessary, and reports of such examinations must be produced at the following times:

(1) 21 days from the date of the decision made by the court pursuant to article 30 of the Civil Code;

(2) every three months thereafter.

The psychiatric examination reports shall be kept by the institution as part of the person''s record.

1997, c. 75, s. 10.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.10', 0, 'qc-protection-persons'),
('qcmha-11-0', 'Québec P-38.001 Protection of Persons — s.11 s.11', 'A person under confinement may, at his request, be transferred to another institution, if the

organization and resources of that institution permit of such a transfer. Subject to the same condition, the attending physician may transfer the person to another institution which he considers better able to meet the person''s needs. In the latter case, the physician must obtain the consent of the person concerned, unless the transfer is necessary to ensure the person''s safety or that of other persons. The physician''s decision in that respect must contain reasons and be filed in the person''s record.

No transfer may take place unless the attending physician attests, by way of a certificate containing reasons, that in his opinion such a measure does not present any serious and immediate risks for the person or for others.

Following a transfer, confinement continues in the new institution and a copy of the record of the person under confinement shall be forwarded to that institution.

1997, c. 75, s. 11.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.11', 0, 'qc-protection-persons'),
('qcmha-12-0', 'Québec P-38.001 Protection of Persons — s.12 s.12', 'Confinement ends, with no further formality,

(1) as soon as a certificate attesting that confinement is no longer justified has been issued by the attending physician or a specialized nurse practitioner;

(2) on the expiry of a time limit prescribed by section 10, if no psychiatric examination report has been produced by that time;

(3) on the expiry of the time fixed in the judgment ordering confinement;

(4) upon a decision to that effect by the Administrative Tribunal of Québec or a court of justice.

1997, c. 75, s. 12; 2020, c. 6, s.18.1

0', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.12', 0, 'qc-protection-persons'),
('qcmha-13-0', 'Québec P-38.001 Protection of Persons — s.13 s.13', 'Where a2 person ceases to be under confinement but must be detained or lodged, otherwise than in

accordance wit0h this Act, the institution must take the necessary steps to entrust the person to the care of a

person in autho,rity at an appropriate detention centre or lodging facility.

c 1997, c. 75, s. 13. .

6 Updated to O1 ctober 15, 2026

© Québec O0fficial Publisher

P-38.001 / 4 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.13', 0, 'qc-protection-persons'),
('qcmha-14-0', 'Québec P-38.001 Protection of Persons — s.14 s.14', 'A peace officer acting under section 8 or any person who, in accordance with a court order, takes a

person to an institution for confinement and psychiatric assessment must inform him of that fact, of the place where he is being taken and of his right to contact his close relatives and an advocate immediately.

The peace officer or person remains responsible for that person until he is taken in charge by the institution.

1997, c. 75, s. 14.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.14', 0, 'qc-protection-persons'),
('qcmha-15-0', 'Québec P-38.001 Protection of Persons — s.15 s.15', 'As soon as the person has been taken in charge by the institution, or as soon as he seems able to

understand the information, the institution must inform him of the place where he is being confined, of the reasons for the confinement and of his right to contact his close relatives and an advocate immediately.

1997, c. 75, s. 15.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.15', 0, 'qc-protection-persons'),
('qcmha-16-0', 'Québec P-38.001 Protection of Persons — s.16 s.16', 'The institution placing a person under confinement pursuant to a judgment referred to in section 9

must, at the time the person is placed under confinement and after each examination report required by section 10, give the person a document in conformity with the schedule.

If the person under confinement is unable to understand the information contained in the document, the institution shall transmit a copy of it to the person qualified to give consent to the confinement. Should there be no such person, the institution shall make reasonable efforts to transmit the information to a person showing a special interest in the person under confinement.

1997, c. 75, s. 16.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.16', 0, 'qc-protection-persons'),
('qcmha-17-0', 'Québec P-38.001 Protection of Persons — s.17 s.17', 'A person under confinement must be allowed to communicate freely and confidentially with the

persons of his choice, unless the attending physician or a specialized nurse practitioner decides, in the interest of the person under confinement, to prohibit or restrict certain communications.

A prohibition or restriction as to communication can only be temporary. It must be set out in writing and contain reasons, and it must be given to the person under confinement and noted in his record.

No restriction may, however, be imposed on communications between the person under confinement and his representative, the person qualified to give consent to the care required by his state of health, an advocate, the Public Curator or the Administrative Tribunal of Québec.

1997, c. 75, s. 17; 2020, c. 6, s.19.1

0', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.17', 0, 'qc-protection-persons'),
('qcmha-18-0', 'Québec P-38.001 Protection of Persons — s.18 s.18', 'The per2son under confinement must be immediately informed by the institution of the end of the

confinement. 0

, 1997, c. 75, s. 18. c

19.

.

The inst6itution must, in the case of a minor, give the person having parental authority or, if there is no

such person, the tutor, or in the case of a person of full age who is represented, the mandatary or tutor, notice

of

(1) the decision of a physician to place the person under preventive confinement pursuant to section 7;

Updated to 1October 15, 2026 © Québec O0fficial Publisher

P-38.001 / 5 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

(2) the necessity for continued confinement, after each of the examinations required by section 10; (3) any application presented to the Administrative Tribunal of Québec under section 21 of which the institution has been informed; (4) the end of the confinement.

Notice must be given in writing, except a notice under subparagraph 1 of the first paragraph.

1997, c. 75, s. 19; 2020, c. 11, s.2541. 0

DIVISION II 2

0

ADMINISTRA,TIVE TRIBUNAL OF QUÉBEC

c', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.18', 0, 'qc-protection-persons'),
('qcmha-20-0', 'Québec P-38.001 Protection of Persons — s.20 s.20', 'The inst.itution in which a person is under confinement must inform the Administrative Tribunal of

Québec, withou1t delay, of the conclusions of each of the psychiatric examination reports required by section 10, and of the e1nd of the confinement.

1997, c. 75, s. 20.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.20', 0, 'qc-protection-persons'),
('qcmha-21-0', 'Québec P-38.001 Protection of Persons — s.21 s.21', 'Any person who is dissatisfied with the continuance of confinement or with a decision made under this

Act, with regard to himself or to a person that he represents or in whom he shows a special interest, may contest the continuance of confinement or the decision before the Administrative Tribunal of Québec. A letter to the Tribunal from the person under confinement setting out the subject and grounds of the contestation constitutes a motion within the meaning of section 110 of the Act respecting administrative justice (chapter J- 3).

The Tribunal may also act on its own initiative to review the continuance of confinement or a decision made under this Act with regard to any person under confinement.

A proceeding before the Tribunal, or the intervention of the Tribunal on its own initiative, does not suspend confinement or the execution of the decision, unless a member of the Tribunal decides otherwise.

1997, c. 75, s. 21.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.21', 0, 'qc-protection-persons'),
('qcmha-22-0', 'Québec P-38.001 Protection of Persons — s.22 s.22', 'An institution must, when so required by the Tribunal, forward to it the complete record of a person

under confinement.

1997, c. 75, s. 22.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.22', 0, 'qc-protection-persons'),
('qcmha-23-0', 'Québec P-38.001 Protection of Persons — s.23 s.23', 'Any institution which, owing to its organization or resources, is unable to provide for a psychiatric

examination or place a person under confinement, must immediately direct any person for whom such services are required to another institution equipped with the necessary facilities.

1997, c. 75, s. 23.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.23', 0, 'qc-protection-persons'),
('qcmha-24-0', 'Québec P-38.001 Protection of Persons — s.24 s.24', 'The Minister of Health and Social Services is responsible for the administration of this Act.

1997, c. 75, s. 24.

The Minister responsible for Social Services and the Fight Against Homelessness exercises the functions and responsibilities of the Minister of Health and Social Services provided for in this Act. Order in Council 612-2026 dated 21 April 2026, (2026) 158 G.O. 2 (French), 2453.

Updated to O1 ctober 15, 2026 © Québec O0fficial Publisher

P-38.001 / 6 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.24', 0, 'qc-protection-persons'),
('qcmha-26-0', 'Québec P-38.001 Protection of Persons — s.26 s.26', 'In any Act, regulation, order in council, order, contract, agreement or other document, any reference to

the Mental Patients Protection Act (chapter P-41) or to a provision thereof is deemed to be a reference to this Act or to the equivalent provision of this Act.

1997, c. 75, s. 26.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.26', 0, 'qc-protection-persons'),
('qcmha-27-0', 'Québec P-38.001 Protection of Persons — s.27 s.27', 'Until 1 April 1998, a reference to the Administrative Tribunal of Québec in this Act shall be read as a

reference to the Commission des affaires sociales.

1997, c. 75, s. 27.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.27', 0, 'qc-protection-persons'),
('qcmha-36-0', 'Québec P-38.001 Protection of Persons — s.36 s.36', '(Amendment integrated into c. C-25, heading of Sec. II of Chap. II of Title II of Book V).

1997, c. 75, s. 36.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.36', 0, 'qc-protection-persons'),
('qcmha-37-0', 'Québec P-38.001 Protection of Persons — s.37 s.37', '(Amendment integrated into c. C-25, a. 778).

1997, c. 75, s. 37.

Updated to O1 ctober 15, 2026 © Québec O0fficial Publisher

P-38.001 / 7 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.37', 0, 'qc-protection-persons'),
('qcmha-43-0', 'Québec P-38.001 Protection of Persons — s.43 s.43', 'Until 1 April 1998, section 25.1 of the Act respecting the Commission des affaires sociales (chapter C-

34) is amended by replacing the words "is confidential" by the words "and the records forwarded to it pursuant to article 782 of the Code of Civil Procedure (chapter C-25) or pursuant to the Act respecting the protection of persons whose mental state presents a danger to themselves or to others (Statutes of Québec, 1997, chapter 75) are confidential".

1997, c. 75, s. 43.', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.43', 0, 'qc-protection-persons'),
('qcmha-51-0', 'Québec P-38.001 Protection of Persons — s.51 s.51', '(Amendment integrated into c. S-5, s. 1).

1997, c. 75, s. 51.

Updated to O1 ctober 15, 2026 © Québec O0fficial Publisher

P-38.001 / 8 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.51', 0, 'qc-protection-persons'),
('qcmha-61-0', 'Québec P-38.001 Protection of Persons — s.61 s.61', '(Omitted).

1997, c. 75, s. 61.

Updated to O1 ctober 15, 2026 © Québec O0fficial Publisher

P-38.001 / 9 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

SCHEDULE INFORMATION DOCUMENT ON THE RIGHTS OF, AND REMEDIES AVAILABLE TO, A PERSON UNDER CONFINEMENT

(Act respecting the protection of persons whose mental state presents a danger to themselves or to others, s. 16)

....

(name of person under confinement)

You have been placed under confinement pursuant to a court decision based on two psychiatric examination reports. You have legal rights:

(1) You have the right to be transferred to another institution, if your attending physician is of the opinion that such a transfer presents no serious and immediate risks for you or for others, and if the organization and resources of that institution allow it to receive you.

(2) You have the right to require that you be released from confinement without delay if a psychiatric examination report, confirming the necessity of continuing your confinement, has not been produced within 21 days after the court decision and at least once every three months thereafter.

In your case, the court decision was made on ......... and psychiatric examination reports were produced on the following dates:

....

(date of each psychiatric examination report produced)

(3) You are required to submit to the psychiatric examinations referred to in paragraph 2. However, you may categorically refuse any other examination, care or treatment. If you do, your decision must be respected by the institution and by your physician, except if the examination or treatment was ordered by a judge, or in the case of emergency care or personal hygiene.

(4) Even though you are under confinement, you may communicate confidentially, orally or in writing, with any person of your choice. However, your attending physician may decide, in your own interest, to prohibit you from communicating with certain persons or to impose restrictions on your communications. In such a case, the prohibition or restriction can only be temporary, and the physician''s decision must be given to you in writing and set out the reasons on which it is based.

Your physician may not, however, prevent you from communicating with your representative, the person qualified to give consent to your care, an advocate, the Public Curator or the Administrative Tribunal of Québec.

(5) If you disagree with a decision made to continue your confinement, or with any other decision made in your respect, you may refer your case to the Administrative Tribunal of Québec.

....

(address)

.... ....

(telephone number)

(fax number)

This is how you proceed:

Updated to 1October 15, 2026 © Québec O0fficial Publisher

P-38.001 / 10 of 12', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.61', 0, 'qc-protection-persons'),
('qcmha-61-1', 'Québec P-38.001 Protection of Persons — s.61 s.61', 'PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

(a) you yourself may write to the Tribunal or ask a family member or your tutor or mandatary to write on your behalf; (b) you must explain in your letter, to the best of your ability, why you disagree with the continuance of confinement or the decision made in your respect; (c) your letter will constitute your application to the Tribunal, and must be sent to the above address within 60 days of the decision with which you disagree, but if you miss this deadline, the Tribunal may still decide to hear you if you give reasons to explain your delay; (d) the Tribunal may order your release from confinement or overturn the decision made concerning you, but must meet with you before reaching its decision; (e) you have the right to be represented by a lawyer at the meeting with the Tribunal, and to produce witnesses.

(6) You must be released from confinement (a) as soon as a certificate concluding that confinement is no longer justified has been issued by your physician; (b) if a psychiatric examination report is not produced within the time limits set out in paragraph 2, upon the expiry of those time limits; (c) on the expiry of the period of confinement fixed in the judgment; (d) upon a decision to that effect by the Administrative Tribunal of Québec; or (e) upon an order to that effect from a court of justice. The institution where you are being kept under confinement must inform you immediately of your release from confinement.

1997, c. 75, Schedule; 2020, c. 11, s.203.1 0 2 0 , c . 1 1

Updated to 1October 15, 2026 © Québec O0fficial Publisher

P-38.001 / 11 of 12

PROTECTION OF PERSONS WHOSE MENTAL STATE PRESENTS A DANGER

REPEAL SCHEDULE In accordance with section 9 of the Act respecting the consolidation of the statutes and regulations (chapter R- 3), chapter 75 of the statutes of 1997, in force on 1 April 1999, is repealed, except sections 28 to 33 and 61, effective from the coming into force of chapter P-38.001 of the Revised Statutes.

Updated to 1October 15, 2026 © Québec O0fficial Publisher

P-38.001 / 12 of 12', 'P-38.001 Protection of persons whose mental state presents a danger (Québec — unofficial copy) — Québec civil-commitment statute', 'https://www.legisquebec.gouv.qc.ca/en/pdf/cs/P-38.001.pdf', 'en', 'corpus', 's.61', 1, 'qc-protection-persons');


-- Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute — generated by scripts/ingest_legal.py
-- (nsmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'ns-involuntary-treatment';

delete from public.portal_knowledge where source_key = 'ns-involuntary-treatment';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('nsmha-5-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.5 s.5', 'Any assessments of the capability of a voluntary patient to consent to treatment or the appointment of a substitute decision-maker shall be carried out pursuant to the relevant provisions of the Hospitals Act. 2005, c. 42, s. 5.

Voluntary patient may consent', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.5', 0, 'ns-involuntary-treatment'),
('nsmha-6-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.6 s.6', 'Subject to Section 7, a voluntary patient who is capable of consenting to admission or discharge from a psychiatric facility may do so or a substitute decision-maker may do so on behalf of the patient. 2005, c. 42, s. 6.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.6', 0, 'ns-involuntary-treatment'),
('nsmha-7-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.7 Detention of voluntary patient', 'A member of the treatment staff of a psychiatric facility may

detain and, where necessary, restrain a voluntary patient requesting to be discharged if the staff member believes on reasonable grounds that the patient

(a) has a mental disorder;

(b) because of the mental disorder, is likely to cause serious harm to himself or herself or to another person or to suffer serious mental or physical deterioration if the patient leaves the psychiatric facility; and

(c) needs to have a medical examination conducted by a physician.

(2) A patient who is detained under subsection (1) must be examined by a physician within three hours.

MEDICAL EXAMINATION AND INVOLUNTARY PSYCHIATRIC ASSESSMENT', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.7', 0, 'ns-involuntary-treatment'),
('nsmha-8-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.8 Certificate for involuntary assessment', 'Where a physician has completed a medical examination of a person

and has reasonable and probable grounds to believe that the person apparently has a mental disorder and that

(a) the person, as a result of the mental disorder,

(i) is threatening or attempting to cause serious harm to himself or herself or has recently done so, has recently caused serious harm to himself or herself, is seriously harming or is threatening serious harm towards another person or has recently done so, or

(ii) as the result of the mental disorder, the person will suffer serious physical impairment or serious mental deterioration, or both; and

(b) the person would benefit from psychiatric inpatient treatment in a psychiatric facility and is not suitable for inpatient admission as a voluntary patient,

the physician may complete a certificate for involuntary psychiatric assessment for the person.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

7', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.8', 0, 'ns-involuntary-treatment'),
('nsmha-9-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.9 Form and contents of certificate', 'A certificate for involuntary psychiatric assessment must be in

the form prescribed by the regulations and a physician who signs a certificate shall

(a) set out in the certificate

(i) that the physician has conducted a medical examination of the person who is the subject of the certificate within the previous seventy-two hours,

(ii) the date on which the physician examined the person, and

(iii) that the physician made careful inquiry into the facts relating to the case of the person while providing reasons to support the opinion that the person has a mental disorder and that the criteria in clauses 8(a) and (b) are fulfilled; and

(b) distinguish in the certificate between facts observed by the physician and facts communicated to the physician by any other person.

(2) The certificate for involuntary psychiatric assessment must be signed by the physician who examined the person.

(3) A certificate for involuntary psychiatric assessment is not effective unless the physician signs it within seventy-two hours after the medical examination.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.9', 0, 'ns-involuntary-treatment'),
('nsmha-10-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.10 Two certificates are sufficient authority', 'Notwithstanding anything contained in this Act, two certifi-

cates for involuntary psychiatric assessment are sufficient authority for

(a) any peace officer to take the person into custody as soon as possible and to a suitable place for an involuntary psychiatric assessment as soon as possible;

(b) the person to be detained, restrained and observed in a psychiatric facility for not more than seventy-two hours; and

(c) a psychiatrist to conduct an involuntary psychiatric assessment.

(2) Notwithstanding subsection (1), one certificate for involuntary psychiatric assessment signed by a physician is sufficient authority for the purpose of clauses (1)(a), (b) and (c) where the physician determines compelling circumstances exist and where a second physician is not readily available to examine the person and execute a second certificate.

Certificate is prima facie evidence', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.10', 0, 'ns-involuntary-treatment'),
('nsmha-11-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.11 s.11', 'Every medical certificate made and given under this Act is prima facie evidence of the facts therein appearing and that the judgment therein set out has been formed by the physician on such facts as if the matters therein appearing have been verified on oath. 2005, c. 42, s. 11.

AUGUST 13, 2024

8

involuntary psychiatric treatment

2005, c. 42

Right to leave facility', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.11', 0, 'ns-involuntary-treatment'),
('nsmha-12-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.12 s.12', 'Where, within seventy-two hours of detention pursuant to Section 10, the person has not been admitted to the psychiatric facility as an involuntary patient under Section 17 or as a voluntary patient under Section 4, the chief executive officer shall ensure that the person is promptly informed that the person has the right to leave the psychiatric facility, subject to any detention that is lawfully authorized otherwise than under this Act. 2005, c. 42, s. 12.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.12', 0, 'ns-involuntary-treatment'),
('nsmha-13-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.13 Judicial order for examination', 'Any person may make a written statement under oath or affir-

mation before a judge requesting an order for the medical examination of another person by a physician and setting out the reasons for the request, and the judge shall receive the statement.

(2) A judge who receives a statement under subsection (1) shall consider the statement and, where the judge considers it not to be frivolous, vexatious or malicious, hear and consider, after appropriate notice has been given to both parties, the allegations of the person who made the statement and the evidence of any witnesses.

(3) A judge under subsection (2) may, where the judge considers it necessary under the circumstances, proceed with the hearing ex parte.

(4) The judge may issue an order for the medical examination of the other person if the judge has reasonable and probable grounds to believe that the other person

(a) has a mental disorder;

(b) will not consent to undergo a medical examination by a physician; and

(c) as a result of the mental disorder,

(i) is threatening or attempting to cause serious harm to self or has recently done so, or has recently caused serious harm to self,

(ii) is seriously harming or is threatening serious harm towards another person or has recently done so, or

(iii) will suffer serious physical impairment or serious mental deterioration, or both.

(5) An order under subsection (4) for the medical examination of a person by a physician shall direct

(a) a member of a police force named in the order; or

(b) an individual named in the order,

or both, to take the person named or described in the order into custody and take the person forthwith to a place where the person may be detained for the medical examination.

(6) An order under subsection (4) is valid for a period of seven days from and including the day that it is made.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

9', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.13', 0, 'ns-involuntary-treatment'),
('nsmha-14-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.14 Powers of peace officer', 'A peace officer may take a person into custody and take the person

forthwith to a place for a medical examination by a physician if the peace officer has reasonable and probable grounds to believe that

(a) the person apparently has a mental disorder;

(b) the person will not consent to undergo medical examination;

(c) it is not feasible in the circumstances to make application to a judge for an order for a medical examination pursuant to Section 13; and

(d) the person,

(i) as a result of the mental disorder, is threatening or attempting to cause serious harm to himself or herself or has recently done so, has recently caused serious harm to himself or herself, is seriously harming or is threatening serious harm towards another person or has recently done so,

(ii) as a result of the mental disorder, will suffer serious physical impairment or serious mental deterioration, or both, or

(iii) is committing or about to commit a criminal offence.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.14', 0, 'ns-involuntary-treatment'),
('nsmha-15-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.15 Detention for twenty-four hours', 'Where a person is taken in custody for a medical examination

pursuant to Sections 13 or 14, the person may be detained for up to twenty-four hours, or such shorter period of time as may be prescribed by the regulations, in an appropriate place in order for a medical examination to take place.

(2) For the purpose of subsection (1), an appropriate place where a person may be detained means a hospital, the office of a physician or another suitable place for a medical examination, but does not include a jail or lock-up unless no other suitable place is available.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.15', 0, 'ns-involuntary-treatment'),
('nsmha-16-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.16 Medical examination', 'A peace officer or other authorized individual who takes a

person into custody for a medical examination shall convey the person by the least intrusive means possible without compromising the safety of the person.

(2) Subject to the regulations, the peace officer or other authorized individual shall remain at the place of the medical examination and shall retain custody of the person until the medical examination is completed.

(3) Where a person is taken for a medical examination and it is decided not to recommend involuntary psychiatric assessment of the person, the peace officer or other authorized individual shall arrange and pay for the return of the person to the place where the person was taken into custody or, at the person''s request, to some other appropriate place.

AUGUST 13, 2024

10

involuntary psychiatric treatment

2005, c. 42

INVOLUNTARY ADMISSION', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.16', 0, 'ns-involuntary-treatment'),
('nsmha-17-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.17 Admission as involuntary patient', 'Where a psychiatrist has conducted an involuntary psychiatric assess-

ment and has reasonable and probable grounds to believe that

(a) the person has a mental disorder;

(b) the person is in need of the psychiatric treatment provided in a psychiatric facility;

(c) the person, as a result of the mental disorder,

(i) is threatening or attempting to cause serious harm to himself or herself or has recently done so, has recently caused serious harm to himself or herself, is seriously harming or is threatening serious harm towards another person or has recently done so, or

(ii) will suffer serious physical impairment or serious mental deterioration, or both;

(d) the person requires psychiatric treatment in a psychiatric facility and is not suitable for inpatient admission as a voluntary patient; and

(e) as a result of the mental disorder, the person does not have the capacity to make admission and treatment decisions,

the psychiatrist may admit the person as an involuntary patient by completing and filing with the chief executive officer a declaration of involuntary admission in the form prescribed by the regulations.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.17', 0, 'ns-involuntary-treatment'),
('nsmha-18-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.18 Capacity to make admission and treatment decisions', 'In determining a patient''s capacity to make admission and

treatment decisions pursuant to clause 17(e), the psychiatrist shall assess whether the patient has the ability, with or without support, to

(a) understand information relevant to making a decision; and

(b) appreciate the reasonably foreseeable consequences of making or not making a decision including, for greater certainty, the reasonably foreseeable consequences of the decision to be made.

(2) In determining a patient''s capacity to make a treatment decision pursuant to clause 17(e), the psychiatrist shall assess whether the patient has the ability, with or without support, to

(a) understand the nature of the condition for which the specific treatment is proposed;

(b) understand the nature and purpose of the specific treatment;

(c) appreciate the risks and benefits involved in undergoing the specific treatment; and

(d) appreciate the risks and benefits involved in not undergoing the specific treatment.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

11

(3) In determining a patient''s capacity to make a treatment decision, the psychiatrist shall also consider whether the patient''s mental disorder

affects the patient''s ability to appreciate the consequences of making the treatment

decision.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.18', 0, 'ns-involuntary-treatment'),
('nsmha-19-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.19 Contents of declaration', 'A psychiatrist who signs the declaration of involuntary admission shall

(a) set out in the declaration

(i) that the psychiatrist personally examined the person who is the subject of the declaration,

(ii) the date or dates on which the psychiatrist examined the person, and

(iii) the reasons to support the psychiatrist''s opinion that

(A) the person has a mental disorder, and

(B) the criteria in clauses 17(a) to (e) are fulfilled,[;]

(b) distinguish in the declaration between facts observed by the psychiatrist and facts communicated to the psychiatrist by any other person; and

(c) indicate to which psychiatric facility the person is to be admitted.

Psychiatric facility to admit', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.19', 0, 'ns-involuntary-treatment'),
('nsmha-20-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.20 s.20', 'Notwithstanding Section 19, a person in respect of whom a declaration of involuntary admission has been executed shall be admitted to the psychiatric facility to which the person is taken. 2005, c. 42, s. 20.

Treatment plan 20A (1) Not later than thirty days after the issuance of a declaration of

involuntary admission, a psychiatrist shall complete a written, individualized treatment plan for the patient.

(2) A treatment plan must

(a) set out a plan of treatment for the patient;

(b) include any conditions relating to the treatment or care and supervision of the patient; and

(c) be in accordance with any other requirement prescribed by the regulations.

(3) The chief executive officer shall ensure that the patient and the patient''s substitute decision-maker are promptly provided with a copy of the treatment plan.

Declaration of renewal', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.20', 0, 'ns-involuntary-treatment'),
('nsmha-21-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.21 s.21', 'Before the expiry of a declaration of involuntary admission, the attending psychiatrist shall examine the patient and assess the patient''s mental condition and may renew the patient''s status as an involuntary patient by complet-

AUGUST 13, 2024

12

involuntary psychiatric treatment

2005, c. 42

ing and filing with the chief executive officer a declaration of renewal in the form prescribed by the regulations, if the prerequisites for admission as an involuntary patient as set out in Section 17 are met.

(2) Where the attending psychiatrist does not renew the patient''s status as an involuntary patient, the psychiatrist shall promptly inform the patient that the patient has the right to leave the psychiatric facility, subject to any detention that is lawfully authorized otherwise than under this Act.

(3) Section 19 applies mutatis mutandis in respect of a declaration of renewal.

(4) Subsection (1) applies mutatis mutandis with respect to the expiry of a declaration of renewal.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.21', 0, 'ns-involuntary-treatment'),
('nsmha-22-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.22 Time limitations', 'An involuntary patient may be detained, observed and examined in a

psychiatric facility

(a) for not more than thirty days under a declaration of involuntary admission; and

(b) for not more than

(i) thirty additional days under a declaration of renewal,

(ii) sixty additional days under a second declaration of renewal,

(iii) ninety additional days under a third declaration of renewal, and

(iv) ninety additional days for any subsequent declarations of renewal.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.22', 0, 'ns-involuntary-treatment'),
('nsmha-23-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.23 Examination of declarations', 'Immediately after the filing of a declaration of involuntary

admission or a declaration of renewal, the chief executive officer shall examine the declaration to ascertain whether or not the declaration has been completed in accordance with this Act.

(2) Where, in the opinion of the chief executive officer, the declaration has not been completed in accordance with this Act before the expiry of the period of detention authorized by this Act, the chief executive officer shall ensure that the attending psychiatrist is so informed.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.23', 0, 'ns-involuntary-treatment'),
('nsmha-24-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.24 Change to voluntary status', 'An involuntary patient

(a) who does not continue to meet the requirements of clauses 17(a) to (e); or

(b) whose authorized period of detention has expired,

shall be changed to the status of a voluntary patient, subject to any detention that is lawfully authorized otherwise than under this Act.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

13

(2) An attending psychiatrist may change the status of an involuntary patient to that of a voluntary patient by completing and filing with the chief executive officer a declaration of change of status.

(3) Where a patient''s status is changed to that of a voluntary patient, the chief executive officer shall ensure that the patient is promptly informed that the patient is a voluntary patient and has the right to leave the psychiatric facility, subject to any detention that is lawfully authorized otherwise than under this Act.

Change to involuntary status', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.24', 0, 'ns-involuntary-treatment'),
('nsmha-25-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.25 s.25', 'After examining a voluntary patient and assessing the patient''s mental condition, the attending psychiatrist may change the status of the patient to that of an involuntary patient by completing and filing with the chief executive officer a declaration of involuntary admission if the prerequisites for admission as an involuntary patient set out in Section 17 are met. 2005, c. 42, s. 25.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.25', 0, 'ns-involuntary-treatment'),
('nsmha-26-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.26 Duty to inform patient', 'Where a declaration of involuntary admission or a declaration

of renewal is filed, the chief executive officer shall promptly inform the patient and the patient''s substitute decision-maker in writing, in language that the patient is likely to best understand,

(a) that the patient has been admitted or continued as an involuntary patient or had the patient''s status changed to that of an involuntary patient, as the case may be, of the psychiatric facility and the reason or reasons for the admission, renewal or change of status;

(b) the function of the Review Board;

(c) that the patient has the right to apply to the Review Board for a review of the patient''s status and the cancellation of the declaration;

(d) how the patient may make an application to the Review Board;

(e) the patient''s right to retain and instruct legal counsel without delay;

(f) the steps the patient may follow to obtain free legal counsel;

(g) the function of the patient-advisor service; and

(h) the patient''s right to obtain free and timely access to the patient''s medical records under the Personal Health Information Act and this Act, and the steps the patient may follow in order to do so.

(2) Where a declaration of involuntary admission or a declaration of renewal is filed, the chief executive officer shall promptly

(a) deliver a copy of the declaration to the patient and the patient''s substitute decision-maker;

AUGUST 13, 2024

14

involuntary psychiatric treatment

2005, c. 42

(b) consult with the patient to determine whether the patient wishes to be contacted by the patient-advisor service, and shall, where the patient wishes to be contacted by the patient-advisor service, notify the patient-advisor service; and

(c) consult with the patient to determine whether the patient wishes to consult legal counsel, and shall, if the patient wishes to consult legal counsel, assist the patient in contacting legal counsel.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.26', 0, 'ns-involuntary-treatment'),
('nsmha-27-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.27 Admission under warrant or order', 'A psychiatric facility shall admit as a patient any person

named in a warrant or order purporting to be made under an Act of the Parliament of Canada or of the Province.

(2) The psychiatric facility shall

(a) notify the Attorney General forthwith upon the admission of a person pursuant to this Section;

(b) report to the Attorney General immediately upon the recovery of such person and, in any event, at intervals of not more than one year on the condition and progress of all persons detained in the psychiatric facility, including progress of all persons detained in the psychiatric facility pursuant to this Section; and

(c) make any report required by the terms of the committing order or warrant.

(3) The provisions of this Act respecting discharge or transfer of patients do not apply to patients admitted pursuant to this Section if the terms of the committing order or warrant conflict with those provisions.

c. 17, s. 14.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.27', 0, 'ns-involuntary-treatment'),
('nsmha-28-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.28 Admission pursuant to other laws', 'In addition to the circumstances outlined in Section 27, a per-

son may be admitted to a psychiatric facility pursuant to an Act of the Parliament of Canada or of the Province.

(2) A person admitted to a psychiatric facility pursuant to subsection (1) shall be admitted to the psychiatric facility, detained there and discharged from there in accordance with the appropriate legislation governing that person or any regulations, orders in council, orders of a court or warrants made pursuant to such legislation.

Transfer of involuntary patient', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.28', 0, 'ns-involuntary-treatment'),
('nsmha-29-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.29 s.29', 'Where the chief executive officer believes that it is in the best interests of an involuntary patient to be treated in a psychiatric facility other than the psychiatric facility the patient is currently in, the chief executive officer may transfer the involuntary patient upon the agreement of the chief executive officer of that psychiatric facility. 2005, c. 42, s. 29.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

15

Transfer for hospital treatment', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.29', 0, 'ns-involuntary-treatment'),
('nsmha-30-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.30 s.30', 'When an involuntary patient requires hospital treatment that cannot be provided in a psychiatric facility, the chief executive officer may transfer the patient to a hospital for treatment and return the patient to the psychiatric facility on the conclusion of the treatment. 2005, c 42, s. 30.

Transfer from other jurisdiction', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.30', 0, 'ns-involuntary-treatment'),
('nsmha-31-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.31 s.31', 'A psychiatric facility may admit on transfer a patient who is in a psychiatric facility in another jurisdiction or in a hospital under the jurisdiction of the Government of Canada and may detain such person for the purpose of an involuntary psychiatric assessment. 2005, c. 42, s. 31.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.31', 0, 'ns-involuntary-treatment'),
('nsmha-32-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.32 Transfer to other jurisdiction', 'When it appears to the Minister that

(a) an involuntary patient has come or been brought into the Province and the patient''s care and treatment is the responsibility of another jurisdiction; or

(b) it would be in the best interests of an involuntary patient to be cared for in another jurisdiction,

the Minister may, having complied with the laws of the other jurisdiction, transfer the involuntary patient to the other jurisdiction.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.32', 0, 'ns-involuntary-treatment'),
('nsmha-33-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.33 Certificate remains in force on transfer', 'When an involuntary patient is transferred pursuant to Section 29 or

30, the authority conferred by any certificates relating to the patient continues in force in the psychiatric facility or hospital to which the patient is transferred. 2005,

c. 42, s. 33.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.33', 0, 'ns-involuntary-treatment'),
('nsmha-34-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.34 Authority to treat transferred patient', 'Where a patient in a psychiatric facility is transferred to another psy-

chiatric facility or hospital, the psychiatric facility or hospital receiving the patient has the same authority to detain or treat the patient as the psychiatric facility from which the patient was transferred had.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.34', 0, 'ns-involuntary-treatment'),
('nsmha-35-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.35 Notification and transfer of records', 'When a psychiatric facility transfers a patient pursuant to Sec-

tion 29, 30 or 32, the psychiatric facility shall immediately notify the patient''s substitute decision-maker.

(2) On the transfer of the patient referred to in subsection (1), the psychiatric facility transferring the patient shall forward to the new psychiatric facility or hospital to which the patient is transferred a copy of all relevant documents and information pertaining to the patient.

Review by Review Board', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.35', 0, 'ns-involuntary-treatment'),
('nsmha-36-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.36 s.36', 'Upon receiving an application for review pursuant to Section 26, the Review Board shall, as soon as possible, but no later than twenty-one days after the Review Board receives the request, review a patient''s status to determine

AUGUST 13, 2024

16

involuntary psychiatric treatment

2005, c. 42

whether the prerequisites for admission as an involuntary patient as set out in Section 17

(a) were met when the declaration of involuntary admission or the declaration of renewal, as the case may be, was filed in respect of the patient; and

(b) continue to be met at the time of the hearing of the application.

(2) The Review Board may, by order, confirm the patient''s status as an involuntary patient if the Review Board determines that the prerequisites for admission as an involuntary patient set out in Section 17

(a) were met when the declaration of involuntary admission or the declaration of renewal was filed and continued to be met at the time of the hearing of the application; or

(b) were not met when the declaration of involuntary admission or the declaration of renewal was filed but were met at the time of the hearing of the application.

(3) The Review Board shall, by order, rescind the declaration of involuntary admission or the declaration of renewal if the Review Board determines that the prerequisites for admission as an involuntary patient set out in Section 17

(a) were not met when the declaration of involuntary admission or the declaration of renewal was filed and were not met at the time of the hearing of the application; or

(b) were met when the declaration of involuntary admission or the declaration of renewal was filed but did not continue to be met at the time of the hearing of the application.

(4) An order of the Review Board confirming or rescinding a declaration of involuntary admission or a declaration of renewal applies to the declaration of involuntary admission or the declaration of renewal in force immediately before the making of the order.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.36', 0, 'ns-involuntary-treatment'),
('nsmha-37-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.37 Periodic reviews', 'The Review Board shall review the file of each person

detained under a declaration of involuntary admission and the patient is deemed to have made an application to the Review Board

(a) sixty days from the date of the initial declaration of involuntary admission;

(b) at the end of the one hundred and eightieth day, first year, first year and one hundred and eightieth day and second year stage from the date of the initial declaration of involuntary admission; and

(c) where a declaration of involuntary admission is still necessary after two years, every year thereafter.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

17

(2) Where an application is deemed to be made under subsection (1), the facility to which the patient has been admitted shall immediately notify the

Review Board of the deemed application in writing.

SUBSTITUTE DECISION-MAKERS', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.37', 0, 'ns-involuntary-treatment'),
('nsmha-38-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.38 Who may give or refuse consent', 'For the purpose of this Act, consent may be given or refused

on behalf of an involuntary patient or a patient on a community treatment order by a substitute decision-maker who has capacity and is willing to make the decision to give or refuse the consent from the following in descending order:

(a) a person who has been authorized to give consent under the Medical Consent Act or a delegate authorized under the Personal Directives Act;

(b) the patient''s guardian or representative appointed by a court of competent jurisdiction;

(c) the spouse of the patient;

(d) an adult child of the patient;

(e) a parent of the patient;

(f) a person who stands in loco parentis to the patient;

(fa) an adult sibling of the patient;

(fb) a grandparent of the patient;

(fc) an adult grandchild of the patient;

(fd) an adult aunt or uncle of the patient;

(fe) an adult niece or nephew of the patient;

(g) any other adult next of kin of the patient; or

(h) the Public Trustee.

(2) Where a person in a category in subsection (1) fulfils the criteria for a substitute decision-maker as set out in subsection (4) but refuses consent on the patient''s behalf, the consent of a person in a subsequent category is not valid.

(3) Where two or more persons who are not described in the same clause of subsection (1) claim the authority to give or refuse consent under that subsection, the one under the clause occurring first in that subsection prevails.

(4) A person referred to in clauses 1(c)[(1)(c)] to (g) shall not exercise the authority given by that subsection unless the person

(a) excepting a spouse, has been in personal contact with the patient over the preceding one-year period or has been granted a court order to shorten or waive the twelve-month [one-year] period;

(b) is willing to assume the responsibility for consenting or refusing consent;

(c) knows of no person of a higher category who is able and willing to make the decision; and

AUGUST 13, 2024

18

involuntary psychiatric treatment

2005, c. 42

(d) makes a statement in writing certifying the person''s relationship to the patient and the facts and beliefs set out in clauses (a) to (c).

(5) The psychiatrist is responsible for obtaining consent from the appropriate person referred to in subsection (1).

c. 17, s. 17.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.38', 0, 'ns-involuntary-treatment'),
('nsmha-39-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.39 Basis for decision', 'A substitute decision-maker shall, when making a decision in

relation to psychiatric treatment and other related medical treatment,

(a) follow any clear and relevant instructions given by the patient while the patient had capacity, including instructions contained in the most recent personal directive made by the patient, unless

(i) the patient subsequently expressed a contrary wish while the patient still had capacity, or

(ii) the substitute decision-maker has reasonable and probable grounds to believe that following the patient''s instructions would endanger the physical or mental health or safety of the patient or another person;

(b) in the absence of the instructions referred to in clause (a), act in accordance with the patient''s current wishes unless the substitute decision-maker has reasonable and probable grounds to believe that to do so would endanger the physical or mental health or safety of the patient or another person;

(c) in the absence of the instructions referred to in clause (a) or the wishes referred to in clause (b), act in accordance with what the substitute decision-maker reasonably believes the wishes of the patient would be, based on what the substitute decision-maker knows of the values and beliefs of the patient; and

(d) in the absence of the instructions referred to in clause (a) or the wishes referred to in clause (b) and, where the substitute decision-maker is not able to determine in accordance with clause (c) what the wishes of the patient would be, act in the manner that the substitute decision-maker reasonably believes would best promote and protect the patient''s best interests.

(2) When the substitute decision-maker is attempting to ascertain the patient''s instructions, wishes, values and beliefs in order to make a decision, the substitute decision-maker shall

(a) consult with the patient;

(b) advise the patient of the options that are reasonably and practically available;

(c) encourage and facilitate the patient''s participation in decision-making; and

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

19

(d) make reasonable efforts to consult with any persons who the substitute decision-maker has reason to believe may be familiar with the patient''s instructions, wishes, values and beliefs.

(3) The substitute decision-maker shall ensure that the patient is informed of any significant decision, including a decision to give or refuse consent to treatment, made by the substitute decision-maker on the patient''s behalf.

(4) Notwithstanding subsections (1) to (3), a substitute decisionmaker may not give consent on behalf of an involuntary patient or a patient on a community treatment order to

(a) any treatment prescribed in the regulations as one to which a substitute decision-maker may not give consent; or', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.39', 0, 'ns-involuntary-treatment'),
('nsmha-39-1', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.39 Basis for decision', '(b) any treatment prescribed in the regulations as one to which a substitute decision-maker may only give consent in certain circumstances or under certain conditions if the circumstances are not present or conditions are not satisfied.

Right to information 39A Notwithstanding the Personal Health Information Act,

(a) a substitute decision-maker may access, use and disclose personal health information about the patient; and

(b) a custodian under the Personal Health Information Act shall disclose personal health information to the substitute decision-maker,

only to the extent the personal health information is relevant to a decision that the substitute decision-maker is required to make under this Act, and the access, use or disclosure is necessary for the purpose of making the decision.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.39', 1, 'ns-involuntary-treatment'),
('nsmha-40-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.40 Determining best interest', 'In order to determine the best interest of the patient for the purpose of

clause 39(1)(d), regard shall be had to whether

(a) the mental condition of the patient will be or is likely to be improved by the specified psychiatric treatment;

(b) the mental condition of the patient will improve or is likely to improve without the specified psychiatric treatment;

(c) the anticipated benefit to the patient from the specified psychiatric treatment and other related medical treatment outweighs the risk of harm to the patient; and

(d) the specified psychiatric treatment is the least restrictive and least intrusive treatment that meets the requirements of clauses (a), (b) and (c).', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.40', 0, 'ns-involuntary-treatment'),
('nsmha-41-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.41 Reliance on statement', 'Whoever seeks a person''s consent on a patient''s behalf is entitled to

rely on that person''s statement in writing as to the person''s relationship with the patient and as to the facts and beliefs mentioned in clauses 38(4)(a) to (c), unless it is not reasonable to believe the statement.

AUGUST 13, 2024

20

involuntary psychiatric treatment

2005, c. 42', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.41', 0, 'ns-involuntary-treatment'),
('nsmha-42-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.42 Review of treatment decisions', 'Where a substitute decision-maker approves or refuses treat-

ment on behalf of a person pursuant to subsection 38(1), the Review Board may review the provision or refusal of consent when upon application of the attending psychiatrist or the patient to determine whether the substitute decision-maker has rendered a capable informed consent.

(2) Where the Review Board finds that a substitute decisionmaker has not rendered a capable informed consent, the next suitable decisionmaker in the hierarchy in subsection 38(1) becomes the substitute decision-maker.

CERTIFICATE OF LEAVE', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.42', 0, 'ns-involuntary-treatment'),
('nsmha-43-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.43 Issuance of certificate', 'Notwithstanding any declaration of involuntary admission or

declaration of renewal with respect to an involuntary patient, the psychiatrist of an involuntary patient may issue a certificate of leave for up to one hundred eighty days, in such form as prescribed by the regulations, allowing the patient to live outside the psychiatric facility subject to specific written conditions as may be specified in the certificate.

(2) A certificate of leave is not effective without the consent of the involuntary patient''s substitute decision-maker.

(3) A patient for whom a certificate of leave is issued shall

(a) attend appointments with the psychiatrist or with any other health professional referred to in the certificate at the times and places scheduled from time to time; and

(b) comply with the psychiatric treatment described in the certificate.

(4) A psychiatrist who issues a certificate of leave shall give a copy of it to

(a) the patient;

(b) a substitute decision-maker who consented to the issuance of the certificate under subsection (1);

(c) the chief executive officer; and

(d) any other health professional involved in the treatment plan.

(5) The provisions of this Act respecting an involuntary patient continue to apply in respect of a patient who is subject to a certificate of leave.

(6) This Section does not authorize placing a patient on leave where the patient is subject to detention otherwise than under this Act. 2005, c. 42,

s. 43;

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

21', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.43', 0, 'ns-involuntary-treatment'),
('nsmha-44-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.44 Cancellation of leave', 'The psychiatrist, by a certificate of cancellation of leave, may,

without notice, cancel the certificate of leave for breach of a condition or if the psychiatrist is of the opinion that

(a) the patient''s condition may present a danger to the patient or others; or

(b) the patient has failed to report as required by the certificate of leave.

(2) A certificate of cancellation of leave is sufficient authority for thirty days after it is signed for a peace officer to take the patient named in it into custody and to a psychiatric facility for an involuntary psychiatric assessment. 2005,

c. 42, s. 44;', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.44', 0, 'ns-involuntary-treatment'),
('nsmha-45-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.45 Review respecting breach of condition', 'On application, the Review Board shall review the status of

the patient to determine whether or not there has been a breach of a specific written condition of the certificate of leave.

(2) The Review Board, by order, may confirm or rescind the certificate of cancellation of leave.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.45', 0, 'ns-involuntary-treatment'),
('nsmha-46-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.46 Absence without leave', 'Where an involuntary patient leaves a psychiatric facility

when a certificate of leave has not been granted, a peace officer, or other person appointed by the chief executive officer, may apprehend, without warrant, the person named in the order and return that person to the facility.

(2) An involuntary patient who has not been returned within thirty days after the patient''s absence has become known shall, unless subject to detention otherwise than under this Act, be deemed to have been discharged from the psychiatric facility.

(3) A person who is returned to a facility under this Section may be detained for the remainder of the declaration of involuntary admission to which the person was subject when the person''s absence was discovered.

TREATMENT IN THE COMMUNITY', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.46', 0, 'ns-involuntary-treatment'),
('nsmha-47-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.47 Community treatment order', 'In this Section, "in the community" means outside of a psy-

chiatric facility.

(1A) The purpose of a community treatment order is to provide a person who suffers from a serious mental disorder with a comprehensive plan of community-based treatment or care and supervision that is less restrictive than being detained in a psychiatric facility, in order to reduce or prevent a pattern whereby the person is admitted to a psychiatric facility where the person''s condition may be stabilized, but after being released from the facility, the person''s condition changes such that the person must be re-admitted to a psychiatric facility.

AUGUST 13, 2024

22

involuntary psychiatric treatment

2005, c. 42

(2) A psychiatrist may issue a community treatment order respecting a person where the criteria in clause (3)(a) exist.

(3) A community treatment order must

(a) state that the psychiatrist has examined the person named in the community treatment order within the immediately preceding seventy-two hours and that, on the basis of the examination and any other pertinent facts regarding the person or the person''s condition that have been communicated to the psychiatrist, the psychiatrist has reasonable and probable grounds to believe that

(i) the person has a mental disorder for which the person is in need of treatment or care and supervision in the community and the treatment and care can be provided in the community,

(ii) the person, as a result of the mental disorder,

(A) is threatening or attempting to cause serious harm to himself or herself or has recently done so, has recently caused serious harm to himself or herself, is seriously harming or is threatening serious harm towards another person or has recently done so, or

(B) will suffer serious physical impairment or serious mental deterioration, or both,

(iii) as a result of the mental disorder, the person does not have the capacity to make treatment decisions,

(iv) during the immediately preceding two-year period, the person

(A) has been detained in a psychiatric facility for a total of sixty days or longer,

(B) has been detained in a psychiatric facility on two or more separate occasions, or

(C) has previously been the subject of a community treatment order, and

(v) the services that the person requires in order to reside in the community

(A) exist in the community,

(B) are available to the person, and

(C) will be provided to the person;

(b) state that the person''s substitute decision-maker has consented to the person being placed on a community treatment order;

(c) state the facts on which the psychiatrist has formed the opinion that the person meets the criteria set out in clause (a);

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

23', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.47', 0, 'ns-involuntary-treatment'),
('nsmha-47-1', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.47 Community treatment order', '(d) describe the services that will be provided to the person and the community treatment plan that is recommended for the person;

(e) state that the person is to submit to the medical treatment that is prescribed by the physician and is to attend appointments with the physician or with the responsible individuals identified in clause (f) in the places as scheduled, from time to time, consistent with good medical practice;

(f) identify the names of the health professionals who will be providing treatment and support services pursuant to clause (d);

(g) show the date on which the examination was made;

(h) be signed by the psychiatrist in the presence of one subscribing witness; and

(i) be in the prescribed form.

(4) For the purpose of determining whether the criteria in clause [subclause] (3)(a)(iii) are met, Section 18 applies.

(5) Where a community treatment order has been issued or renewed, the psychiatrist who issued or renewed the order shall ensure that the patient and the patient''s substitute decision-maker are promptly informed in writing, in language that the patient is likely to best understand,

(a) that the patient has been made subject to the community treatment order or that the order has been renewed, and the reason or reasons for the order;

(b) the function of the Review Board;

(c) that the patient has the right to apply to the Review Board for a review of the patient''s status and the cancellation of the order;

(d) how the patient may make an application to the Review Board;

(e) the patient''s right to retain and instruct legal counsel without delay;

(f) the steps the patient may follow to obtain free legal counsel;

(g) the function of the patient-advisor service; and

(h) the patient''s right to obtain free and timely access to the patient''s medical records under the Personal Health Information Act and this Act, and the steps the patient may follow in order to do so.

(6) Where a community treatment order is issued or renewed, the psychiatrist who issued or renewed the order shall promptly

(a) deliver a copy of the order to the patient, the patient''s substitute decision-maker, the chief executive officer, and any other health practitioner or other person who has obligations under the community treatment plan;

AUGUST 13, 2024

24

involuntary psychiatric treatment

2005, c. 42

(b) consult with the patient to determine if the patient wishes to be contacted by the patient-advisor service, and shall, where the patient wishes to be contacted by the patient-advisor service, notify the patient-advisor service;', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.47', 1, 'ns-involuntary-treatment'),
('nsmha-47-2', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.47 Community treatment order', '(c) consult with the patient to determine if the patient wishes to consult legal counsel, and shall, where the patient wishes to consult legal counsel, assist the patient in contacting legal counsel.

(7) For greater certainty, the issuance of a community treatment order terminates any existing declaration of involuntary admission respecting the person named in the community treatment order.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.47', 2, 'ns-involuntary-treatment'),
('nsmha-48-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.48 Community treatment plan', 'A community treatment plan shall contain

(a) a plan of treatment for the person subject to the community treatment order;

(b) any conditions relating to the treatment or care and supervision of the person;

(c) the obligations of the person subject to the community treatment order;

(d) the obligations of the substitute decision-maker, if any;

(e) the name of the psychiatrist, if any, who has agreed to accept responsibility for the general supervision and management of the community treatment order;

(f) the names of all persons or organizations who have agreed to provide treatment or care and supervision under the community treatment plan and their obligations under the plan;

(g) provision for the naming of another psychiatrist if the psychiatrist who issued the order under subsection 47(2) is unable to carry out that person''s responsibilities under the order; and

(h) any other requirement as prescribed by the regulations. 2005,

c. 42, s. 48.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.48', 0, 'ns-involuntary-treatment'),
('nsmha-49-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.49 Variation of plan', 'The psychiatrist may vary any part of the community treat-

ment plan.

(2) In the event of a variation pursuant to subsection (1), the psychiatrist shall provide notice to the individuals named in subsection 47(5). 2005,

c. 42, s. 49.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.49', 0, 'ns-involuntary-treatment'),
('nsmha-50-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.50 Voluntary continuation under plan', 'Where a person on a community treatment order no longer fulfils the

criteria in subclause 47(3)(a)(iii), the person may choose to voluntarily continue with the obligations of the community treatment plan until its expiry, but the psychiatrist shall terminate the community treatment order.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

25', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.50', 0, 'ns-involuntary-treatment'),
('nsmha-51-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.51 Expiration of order', 'A community treatment order expires one hundred eighty days after

the day it is made unless

(a) it is renewed in accordance with Section 52; or

(b) it is terminated earlier in accordance with Section 55, 56 or 57.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.51', 0, 'ns-involuntary-treatment'),
('nsmha-52-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.52 Renewals of order', 'A community treatment order may be renewed by a psychia-

trist for a period of one hundred eighty days at any time before its expiry if

(a) the community treatment order has demonstrated efficacy;

(b) the criteria listed in clause 47(3)(a) continue to exist; and

(c) the substitute decision-maker of the person named in the community treatment order has consented to the renewal.

(2) There are no limits on the number of renewals under subsection (1).', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.52', 0, 'ns-involuntary-treatment'),
('nsmha-53-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.53 Responsibility of issuing psychiatrist', 'A psychiatrist who issues or renews a community treatment

order is responsible for the general supervision and management of the order.

(2) Where the psychiatrist who issues or renews a community treatment order is absent or, for any other reason, is unable to carry out the psychiatrist''s responsibilities under subsection (1) or under Section 55, 56 or 57, the psychiatrist may appoint another psychiatrist to act in the psychiatrist''s place, with the consent of that other psychiatrist.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.53', 0, 'ns-involuntary-treatment'),
('nsmha-54-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.54 No liability where belief is reasonable', 'Where the psychiatrist who issues or renews a community

treatment order or a psychiatrist appointed under subsection 53(2) believes, on reasonable grounds and in good faith, that the persons who are responsible for providing treatment or care and supervision under a community treatment plan are doing so in accordance with the plan, the psychiatrist is not liable for any default or neglect by those persons in providing the treatment or care and supervision.

(2) Where a person who is responsible for providing an aspect of treatment or care and supervision under a community treatment plan believes, on reasonable grounds and in good faith, that the psychiatrist who issued or renewed the community treatment order or a psychiatrist appointed under subsection 53(2) is providing treatment or care and supervision in accordance with the plan, the person is not liable for any default or neglect by the psychiatrist in providing the treatment or care and supervision.

Review of condition', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.54', 0, 'ns-involuntary-treatment'),
('nsmha-55-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.55 s.55', 'At the request of the substitute decision-maker for a person who is subject to a community treatment order, the psychiatrist who issued or

AUGUST 13, 2024

26

involuntary psychiatric treatment

2005, c. 42

renewed the order shall review the person''s condition to determine if the person is able to continue to live in the community without being subject to the order.

(2) The psychiatrist may refuse to review the file of a patient upon request of the patient at any time during the ninety days following the date the file was previously reviewed.

(3) Where the psychiatrist determines, upon reviewing the person''s condition, that the circumstances described in subclauses 47(3)(a)(i), (ii) and (iii) no longer exist, the psychiatrist shall

(a) terminate the community treatment order;

(b) notify the person that the person may live in the community without being subject to the community treatment order; and

(c) notify the persons referred to in subsection 47(5) that the community treatment order has been terminated.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.55', 0, 'ns-involuntary-treatment'),
('nsmha-56-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.56 Failure to comply with order', 'Where a psychiatrist who issued or renewed a community

treatment order has reasonable cause to believe that the person subject to the order has failed in a substantial or deleterious manner to comply with that person''s obligations under clause 48(c), the psychiatrist shall request a peace officer to take the person into custody and promptly convey the person to the psychiatrist for a medical examination.

(2) The psychiatrist shall not make a request to a peace officer under subsection (1) unless

(a) the psychiatrist has reasonable cause to believe that the criteria set out in subclauses 47(3)(a)(i), (ii) and (iii) continue to be met; and

(b) reasonable efforts have been made to

(i) locate the person,

(ii) inform the person''s substitute decision-maker of the failure to comply,

(iii) inform the substitute decision-maker of the possibility that the psychiatrist may make a request under subsection (1) and of the possible consequences, and

(iv) provide reasonable assistance to the person to comply with the terms of the order.

(3) A request under subsection (1) is sufficient authority, for thirty days after it is issued, for a peace officer to take the person named in it into custody and convey the person to a psychiatrist who shall examine the person to determine whether

(a) the person should be released without being subject to a community treatment order;

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

27

(b) the psychiatrist should issue another community treatment order if the person''s substitute decision-maker consents to the community treatment plan; or

(c) the psychiatrist should conduct a psychiatric assessment to determine if the person should be admitted as an involuntary patient under a declaration of involuntary admission.

(4) A community treatment order issued under clause (3)(b) is deemed to be a renewal of the community treatment order referred to in subsection (1).', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.56', 0, 'ns-involuntary-treatment'),
('nsmha-57-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.57 Where services become unavailable', 'Where the services required for a community treatment order

become unavailable, the psychiatrist shall

(a) terminate the community treatment order;

(b) notify the person of the termination of the order and the requirement for the psychiatrist to review the person''s condition pursuant to subsection (2); and

(c) notify the persons referred to in subsection 47(5) that the community treatment order has been terminated.

(2) Within seventy-two hours after receipt of the notice, the psychiatrist shall review the person''s condition to determine if the person is able to continue to live in the community without being subject to the order.

(3) Where the person subject to the community treatment order fails to permit the psychiatrist to review the person''s condition and the psychiatrist has reasonable cause to believe that the criteria set out in subclauses 47(3)(a)(i), (ii) and (iii) continue to be met, the psychiatrist may, within the seventy-two hour period, request a peace officer to take the person into custody and promptly convey the person to a psychiatric facility for an involuntary psychiatric assessment.

(4) A request under subsection (3) is sufficient authority, for thirty days after it is issued, for a peace officer to take the person named in it into custody and then promptly convey the person to the psychiatrist who made the request.

(5) The psychiatrist shall promptly examine the person to determine whether

(a) the person should be released; or

(b) the psychiatrist should conduct a psychiatric assessment to determine if the person should be admitted as an involuntary patient under a declaration of involuntary admission.

Application to Review Board respecting order', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.57', 0, 'ns-involuntary-treatment'),
('nsmha-58-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.58 s.58', 'A person who is subject to a community treatment order or the person''s substitute decision-maker may apply to the Review Board to inquire into whether the criteria for issuing or renewing a community treatment order have been met.

AUGUST 13, 2024

28

involuntary psychiatric treatment

2005, c. 42

(2) An application pursuant to subsection (1) may be made each time a community treatment order is issued or renewed.

(3) When a community treatment order is renewed and on the occasion of every second renewal thereafter, the person is deemed to have applied to the Review Board unless an application has already been made in the preceding thirty days.

(4) A psychiatrist who issues or renews a community treatment order or a psychiatrist appointed under subsection 53(2) shall notify the Review Board in writing immediately upon a deemed application being made pursuant to subsection (3).', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.58', 0, 'ns-involuntary-treatment'),
('nsmha-59-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.59 Review by Minister', 'The Minister shall undertake a review of the following matters:

(a) whether community treatment orders were or were not used during the review period;

(b) the effectiveness of community treatment orders during the review period;

(c) the methods used to evaluate the outcome of any treatment used under community treatment orders; and

(d) any further matters prescribed by the regulations.

(2) The review must be undertaken during the sixth year after the date on which Sections 47 to 59 come into force utilizing data collected on community treatment orders for the entire five-year period.

(3) The Minister shall make available to the public for inspection and table, in the House of Assembly, the written report of the review completed under subsection (1).

PATIENT-ADVISOR SERVICE AND PATIENT RIGHTS', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.59', 0, 'ns-involuntary-treatment'),
('nsmha-60-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.60 Regulations designating services and qualifications', 'The Governor in Council may make regulations designating

an organization as a patient-advisor service and the qualifications of a patient advisor.

(2) A patient-advisor service or a patient advisor in the employment of such a service or organization designated under subsection (1) shall not be employed by or have privileges at a health authority, as defined by the Health Authorities Act.

(3) The exercise by the Governor in Council of the authority contained in subsection (1) is regulations within the meaning of the Regulations Act.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.60', 0, 'ns-involuntary-treatment'),
('nsmha-61-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.61 Functions and duties of patient-advisor service', 'The patient-advisor service may offer advice and assistance to

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

29

(a) a person who is undergoing an involuntary psychiatric assessment;

(b) an involuntary patient who is subject to a declaration of involuntary admission;

(c) a patient who is on a community treatment order or an involuntary patient who is subject to a certificate of leave; or

(d) a substitute decision-maker of a patient referred to in clause (a), (b) or (c).

(2) A patient-advisor service shall

(a) meet as soon as possible with an involuntary patient, unless the patient objects, and the patient''s substitute decision-maker, unless the substitute decision-maker objects;

(b) explain the significance of the situation to the patient;

(c) identify available options;

(d) communicate information in a neutral, non-judgemental manner;

(e) assist the patient in making application to the Review Board;

(f) assist in obtaining legal counsel, if requested, and applying for legal aid;

(g) accompany the patient to Review Board hearings, unless the patient or the substitute decision-maker objects; and

(h) repealed

(i)

c. 17, s. 30.

maintain patient confidentiality.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.61', 0, 'ns-involuntary-treatment'),
('nsmha-62-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.62 Notice to service', 'A chief executive officer shall ensure that the patient-advisor service

is given notice of

(a) a decision to admit a person as an involuntary patient;

(b) a decision to change the status of a voluntary patient to that of an involuntary patient or to change the status of an involuntary patient to that of a voluntary patient;

(c) the filing of each declaration of renewal in respect of an involuntary patient;

(d) the issuance of a community treatment order;

(e) the issuance of a certificate of leave; or

(f) an application to the Review Board in respect of an involuntary patient.

AUGUST 13, 2024

30

involuntary psychiatric treatment

2005, c. 42', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.62', 0, 'ns-involuntary-treatment'),
('nsmha-63-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.63 Right to meet and confer', 'Subject to the wishes of an involuntary patient or a substitute

decision-maker, a patient advisor has the right at all reasonable times to meet and confer with an involuntary patient.

(2) Notwithstanding subsection (1), an involuntary patient may not object to a substitute decision-maker meeting with a patient advisor and vice versa.

Rights and privileges not to be deprived', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.63', 0, 'ns-involuntary-treatment'),
('nsmha-64-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.64 s.64', 'A person who has been detained under a certificate for involuntary psychiatric assessment, a patient who has been admitted to a psychiatric facility by a declaration of involuntary admission or a patient who is the subject of a community treatment order shall not be deprived of any right or privilege enjoyed by others by reason of receiving or having received mental health services, subject to those rights prescribed by the regulations. 2005, c. 42, s. 64.

REVIEW BOARD', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.64', 0, 'ns-involuntary-treatment'),
('nsmha-65-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.65 Appointment of Review Board', 'The Governor in Council shall establish a Review Board to

hear and consider applications under this Act.

(2) The Governor in Council shall appoint the members of the Review Board from a roster of

(a) psychiatrists who are members pursuant to the Medical Act, one of whom shall be a psychiatrist with a specialized knowledge of adolescent psychiatry;

(b) lawyers who are barristers pursuant to the Barristers'' and Solicitors Act and who express an interest in mental health issues; and

(c) persons who do not meet the criteria of clauses (a) and (b) and who express an interest in mental health issues and preferably are or have been a consumer of mental health services.

(3) The Governor in Council shall determine the term of these appointments.

(3A) A member of the Review Board whose term of office expires continues to hold office until the member is re-appointed, a successor is appointed or the appointment of the member is revoked.

(4) A member of the Review Board is eligible for re-appointment after the expiry of the member''s appointment.

(4A) A member of the Review Board may resign the member''s appointment by providing notice in writing to the Chair of the Review Board.

(5) The Governor in Council shall designate one of the members of the Review Board appointed pursuant to clause (2)(b) as Chair of the Review Board.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

31

(6) The Governor in Council may designate one of the members of the Review Board appointed under clause (2)(b) as the Vice-chair of the Review Board.

(7) The Vice-chair of the Review Board may act as Chair of the Review Board if the Chair is unable to act or has ceased to hold office for any reason.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.65', 0, 'ns-involuntary-treatment'),
('nsmha-66-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.66 Panels of Review Board', 'A panel of at least three members of the Review Board shall

be appointed by the Chair of the Review Board or the Chair''s designate to hold a review pursuant to Section 68.

(2) A panel may exercise all the jurisdiction and powers of the Review Board.

(3) A panel shall consist of at least one member appointed pursuant to each of clauses 65(2)(a), (b) and (c).

(4) Where a review concerns a patient who is under nineteen years of age, the panel should preferably include a psychiatrist who specializes in adolescent psychiatry.

(5) The Chair of the Review Board or the Chair''s designate shall appoint a chair of the panel who must be a member of the Review Board appointed pursuant to clause 65(2)(b).

(6) A quorum for a panel consists of at least one member appointed pursuant to each of clauses 65(2)(a), (b) and (c).', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.66', 0, 'ns-involuntary-treatment'),
('nsmha-67-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.67 Conflict of interest or bias', 'A member of the Review Board is not eligible to sit on a panel

for an application relating to a patient if the member

(a) is the patient''s spouse or common-law partner;

(b) is related by blood or marriage to the patient;

(c) is a psychiatrist or a physician who is treating or has treated the patient;

(d) is an officer, employee or staff member of the psychiatric facility in which the person is being treated;

(e) is a lawyer who is acting for or has acted for the patient or the psychiatric facility in which the person is being treated; or

(f) has a close personal or professional relationship with a person referred to in clauses (a) to (e).

(2) Where there is a reasonable apprehension of bias, a member of the Review Board shall remove himself or herself from the panel.

AUGUST 13, 2024

32

involuntary psychiatric treatment

2005, c. 42

(3) A member of the Review Board who has sat on a Criminal Code (Canada) review board hearing for a patient shall not sit as a member on a

panel of the Review Board for that patient.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.67', 0, 'ns-involuntary-treatment'),
('nsmha-69-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.69 Conduct of hearings', 'Subject to the regulations, the Review Board shall conduct its

hearings for the review of a patient''s file pursuant to Sections 37 and 68 as full oral hearings.

(2) A hearing must begin as soon as reasonably possible after an application is received by the Review Board but no later than twenty-one days from the receipt of the application.

(2A) For the purpose of subsection (2), the Review Board is deemed to have received an application when the application is delivered by a patient to the facility to which the patient has been admitted.

(2B) When a facility receives an application from a patient, the facility shall immediately forward the application to the Review Board.

(3) In every application to the Review Board, the patient or any person who has applied on behalf of the patient, the patient''s substitute decision-maker and the attending psychiatrist are parties and the chief executive officer is entitled to be a party.

(4) The Review Board may add as a party any person who, in the opinion of the Review Board, has a substantial interest in matters under review.

Virtual hearings 69A Subject to subsection 69(1) and the regulations, the Review Board

may hold hearings by means of synchronous telecommunication, video-conferencing or other electronic medium.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.69', 0, 'ns-involuntary-treatment'),
('nsmha-70-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.70 Notice', '(2) the application to

repealed

(a) every party; (b) every person who is entitled to be a party;

AUGUST 13, 2024

34

involuntary psychiatric treatment

2005, c. 42

(c) the patient advisor if no one has been authorized to act on behalf of the involuntary patient; and

(d) to any person who, in the opinion of the Review Board, has a substantial interest in the subject-matter of the application.

(3) The notice period referred to in subsection (2) may be waived by the parties.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.70', 0, 'ns-involuntary-treatment'),
('nsmha-71-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.71 Closed hearing and representation', 'A hearing before the Review Board shall be closed except for

the parties, the patient advisor, any person having material evidence, any person required for security and any other person the Review Board determines.

(2) Subject to the regulations, where the patient is unable or unwilling to attend a hearing before the Review Board, or where the Review Board determines that the patient is not capable of effectively representing the patient''s interests in a hearing before the Review Board, and the patient has not appointed someone to act on the patient''s behalf, the Review Board shall appoint a person to attend the hearing and act on behalf of the patient, or represent the patient''s interests, and where necessary, to instruct legal counsel for that purpose, subject to such conditions as the Review Board may require.

Entitlement to representation', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.71', 0, 'ns-involuntary-treatment'),
('nsmha-72-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.72 s.72', 'Every party is entitled to be represented by counsel or an agent in a hearing before the Review Board. 2005, c. 42, s. 72.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.72', 0, 'ns-involuntary-treatment'),
('nsmha-73-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.73 Evidence', 'Every party is entitled to present such evidence as the Review

Board considers relevant and to question witnesses.

(2) Every party, where possible, shall be given an opportunity to examine and to copy, before the hearing, any recorded evidence that will be produced or any report the contents of which will be given in evidence at the hearing.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.73', 0, 'ns-involuntary-treatment'),
('nsmha-74-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.74 Powers of Review Board during hearing', 'The Review Board shall inform itself fully of the facts by

means of the hearing and, for this purpose, the Review Board may require the attendance of witnesses and the production of documents in addition to the witnesses called and documents produced by the parties.

(2) For the purpose of a hearing, the Review Board may arrange for the patient to be examined by a second psychiatrist.

(3) Provided that no party is prejudiced thereby, the Review Board may disregard trivial, minor or insubstantial errors in forms or other documents.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

35

Public Inquiries Act', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.74', 0, 'ns-involuntary-treatment'),
('nsmha-75-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.75 s.75', 'Members of the Review Board have the powers and privileges of commissioners appointed under the Public Inquiries Act. 2005, c. 42, s. 75.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.75', 0, 'ns-involuntary-treatment'),
('nsmha-76-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.76 Decision', 'Within six clear days after each review, the Review Board

shall forward a written decision, setting out fully the conclusion of the Review Board, to

(a) the applicant;

(b) the patient and the patient''s representative;

(c) the patient''s substitute decision-maker;

(d) the attending psychiatrist;

(e) the chief executive officer; and

(f) the Minister.

(2) The written decision referred to in subsection (1) may make an order as to the following:

(a) where an application is made to review a declaration of involuntary admission or a declaration of renewal, or to cancel a declaration of involuntary admission or a declaration of renewal, the Review Board may, or may refuse to,

(i) cancel the declaration and change the patient''s status to that of a voluntary patient;[,] or

(ii) where the Review Board is satisfied that the criteria set out in clause 47(3)(a) exist, require the chief executive officer to cause the issuance of a community treatment order in accordance with clauses 47(3)(d), (e), (f), (h) and (i) and subsections 47(5) and (6), within a reasonable time, and a community treatment order issued pursuant to this subclause is deemed to be a community treatment order made under Section 47 for all purposes under this Act;

(b) where the application is to review a physician''s opinion that a patient is not competent to handle their personal affairs, the Review Board may cancel the declaration of competency or may refuse to do so;

(c) where the application is to review whether a substitute decision-maker made a capable informed consent, or the status of a substitute decision-maker referred to in clauses 38(1)(c) to (g), the Review Board may appoint another person to be the patient''s substitute decision-maker or may refuse to do so;

(d) where the application is to review a certificate of leave, the Review Board may revoke the certificate of leave and allow the patient to live in the community without being subject to the certificate of leave or may refuse to do so;

AUGUST 13, 2024

36

involuntary psychiatric treatment

2005, c. 42

(e) where the application is to review a certificate of cancellation of leave, the Review Board may confirm the cancellation or may refuse to do so; or

(f) where the application is to review a community treatment order, the Review Board may revoke the community treatment order and allow the patient to live in the community without being subject to the community treatment order or may refuse to do so.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.76', 0, 'ns-involuntary-treatment'),
('nsmha-77-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.77 Onus of proof', 'The onus of proof during a Review Board hearing shall be borne by

the psychiatric facility.

Standard of proof', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.77', 0, 'ns-involuntary-treatment'),
('nsmha-78-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.78 s.78', 'In a proceeding under this Act before the Review Board, the standard of proof is proof on the balance of probabilities. 2005, c. 42, s. 78.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.78', 0, 'ns-involuntary-treatment'),
('nsmha-79-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.79 Appeal', 'A party may appeal on any question of law from the findings

of the Review Board to the Nova Scotia Court of Appeal and any findings of fact made by the Review Board are binding on the Court.

(2) The notice of appeal shall be filed at the Nova Scotia Court of Appeal and served upon the other party not later than thirty days after the party receives the final decision or order of the Review Board.

(3) The Civil Procedure Rules governing appeals from the Supreme Court of Nova Scotia to the Nova Scotia Court of Appeal that are not inconsistent with this Act apply mutatis mutandis to appeals to the Court of Appeal pursuant to this Section.

(4) Where a matter is appealed to the Nova Scotia Court of Appeal pursuant to this Section, the decision of the Review Board takes effect immediately unless the Court of Appeal grants a stay of any order made pursuant to this Act where, in its discretion, it deems fit.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.79', 0, 'ns-involuntary-treatment'),
('nsmha-80-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.80 Annual report', 'Each year the Review Board shall make a report to the Minis-

ter of its activities during the preceding year.

(2) The Minister shall table the report in the Assembly within twenty days after it is made to the Minister if the Assembly is then sitting and, if it is not then sitting, within twenty days of the commencement of the next sitting of the Assembly.

(3) The annual report of the Review Board to the Minister shall not contain any personal information of patients.

AUGUST 13, 2024

2005, c. 42

involuntary psychiatric treatment

37

GENERAL', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.80', 0, 'ns-involuntary-treatment'),
('nsmha-81-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.81 No action lies', 'No action lies or shall be instituted against any person who performs

a duty, exercises a power or carries out a responsibility pursuant to this Act or the regulations for any loss or damage suffered by any person by reason of anything done in good faith, caused or permitted or authorized to be done, attempted to be done or omitted to be done by that person in the performance or supposed performance of that duty, the exercise or supposed exercise of that power or the carrying out or supposed carrying out of that responsibility.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.81', 0, 'ns-involuntary-treatment'),
('nsmha-82-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.82 Application of Personal Health Information Act and Hospitals Act', 'The Personal Health Information Act applies to the records of

a patient in a psychiatric facility.

(2) For greater certainty, any issues dealing with an involuntary patient''s competency to administer the patient''s estate shall be dealt with pursuant to the Hospitals Act.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.82', 0, 'ns-involuntary-treatment'),
('nsmha-83-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.83 Regulations', 'The Governor in Council may make regulations

(a) designating psychiatric facilities;

(b) designating patient-advisor services;

(c) respecting patient rights;

(ca) prescribing periods of time for the purpose of subsection 15(1);

(cb) respecting circumstances during a medical examination under Section 16 in which a peace officer or other authorized individual is required or not required to remain at the place of a medical examination or retain custody of the person examined;

(cc) respecting requirements for treatment plans made under Section 20A;

(cd) prescribing treatments to which a substitute decisionmaker may not give consent for the purpose of clause 39(4)(a);

(ce) prescribing treatments to which a substitute decisionmaker may give consent only in certain circumstances or under certain conditions for the purpose of clause 39(4)(b);

(cf) establishing the circumstances and conditions under which a substitute decision-maker may give consent to a treatment prescribed under clause (ce);

(d) prescribing further items to be included in a community treatment plan pursuant to clause 48(h);

(e) respecting further items for the review of community treatment orders pursuant to clause 59(1)(d);

(f) prescribing the manner in which applications may be made to the Review Board;

AUGUST 13, 2024

38

involuntary psychiatric treatment

2005, c. 42

(g) governing proceedings of the Review Board;

(ga) prescribing types of hearings and circumstances in which a full oral hearing may not be required;

(gb) prescribing procedures, conditions and requirements for hearings which are not full oral hearings;

(gc) respecting the circumstances or conditions under which hearings may be held by means of synchronous telecommunication, video-conferencing or other electronic medium;

(gd) respecting rules, conditions or requirements for hearings held by means of synchronous telecommunication, video-conferencing or other electronic medium;

(ge) respecting the circumstances or conditions under which examinations and assessments may be held by means of synchronous telecommunication, video-conferencing or other electronic medium;

(gf) respecting standards and conditions for examinations and assessments held by means of synchronous telecommunication, video-conferencing or other electronic medium;

(gg) respecting the appointment of a person to attend a hearing and act on behalf of a patient, or represent the patient''s interests under subsection 71(2);

(gh) prescribing standards and conditions for the assessment of a person''s capacity to make decisions for purposes of this Act;

(h) respecting forms and providing for their use;

(i) defining any word or expression used but not defined in this Act;

(j) further defining or redefining any word or expression defined in this Act;

(k) deemed necessary or advisable to carry out effectively the intent and purpose of this Act.

(2) The exercise by the Governor in Council of the authority contained in subsection (1) is regulations within the meaning of the Regulations Act.', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.83', 0, 'ns-involuntary-treatment'),
('nsmha-84-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.84 Independent review of Act', 'The Minister shall undertake and have completed an inde-

pendent review of this Act during the sixth year after the date on which this Act comes into force.

(2) The Minister shall table the review in the House of Assembly at the next sitting of the House.

CONSEQUENTIAL AMENDMENTS', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.84', 0, 'ns-involuntary-treatment'),
('nsmha-92-0', 'Nova Scotia Involuntary Psychiatric Treatment Act — s.92 s.92', 'This Act comes into force on such day as the Governor in Council orders and declares by proclamation. 2005, c. 42, s. 92.

Proclaimed - April 24, 2007

In force

- July 3, 2007

__________

AUGUST 13, 2024', 'Involuntary Psychiatric Treatment Act SNS 2005 c.42 (Nova Scotia — unofficial consolidation) — NS statute', 'https://nslegislature.ca/sites/default/files/legc/statutes/involuntary%20psychiatric%20treatment.pdf', 'en', 'corpus', 's.92', 0, 'ns-involuntary-treatment');


-- Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute — generated by scripts/ingest_legal.py
-- (ntmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'nt-mental-health-act';

delete from public.portal_knowledge where source_key = 'nt-mental-health-act';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('ntmha-1-0', 'NWT Mental Health Act — s.1 Definitions', '1) In this Act,

"assisted community treatment certificate" means an assisted community treatment certificate issued under subsection 37(1); (certificat de traitement en milieu communautaire assisté)

"certificate of involuntary admission" means a certificate of involuntary admission issued under subsection 13(1); (certificat d’admission involontaire)

"certificate of involuntary assessment" means a certificate of involuntary assessment issued under subsection 10(1); (certificat d’évaluation non volontaire)

"certificate of mental incompetence" means a certificate of mental incompetence issued under paragraph 79(2)(a); (certificat d’incapacité mentale)

"chairperson" means the chairperson of the Review Board; (président)

"community treatment plan" means a community treatment plan referred to in subsection 37(3); (plan de traitement en milieu communautaire)

"designated facility" means a facility designated by the regulations for the examination, care and treatment of persons with mental disorders; (établissement désigné)

"director" means, in respect of a facility, the person employed in the facility who is in charge of the administration and management of the facility; (directeur)

"dwelling place" means the whole or any part of a building or structure that is kept or occupied as a permanent or temporary residence, and includes

(a) a building within the curtilage of a dwelling place that is connected to it by a doorway or a covered and enclosed passageway, and

(b) a unit that is designed to be mobile and to be used as a permanent or temporary residence and that is being used as such a residence; (lieu d’habitation)

"health professional" means

(a) a medical practitioner who is entitled under the Medical Profession Act to practise psychiatry in the Northwest Territories,

(b) a medical practitioner other than one referred to in paragraph (a),

(c) a registered nurse, a nurse practitioner or a registered psychiatric nurse, each as defined in subsection 1(1) of the Nursing Profession Act,

(d) a person licensed under an Act to practise as a psychologist in the Northwest Territories, or

(e) a prescribed person or class of persons; (professionnel de la santé)

"involuntary admission criteria" means the criteria specified in subparagraphs 13(1)(b)(i), (ii) and (iii); (critères d’admission involontaire)

"involuntary patient" means a person admitted to a designated facility under the authority of a certificate of involuntary admission, and includes a person who

(a) is subject to a renewal certificate,

(b) is absent from the facility without authorization,

(c) is absent from the facility under the authority of a short term leave certificate, or

(d) resides outside the facility under the authority of an assisted community treatment certificate; (patient en placement non volontaire)

"involuntary psychiatric assessment" means a psychiatric assessment of a person to determine whether a certificate of involuntary admission of the person or a renewal certificate should be issued; (évaluation psychiatrique non volontaire)', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.1', 0, 'nt-mental-health-act'),
('ntmha-1-1', 'NWT Mental Health Act — s.1 Definitions', '"justice of the peace" means a justice of the peace within the meaning of the Justices of the Peace Act; (juge de paix)

"mental disorder" means a substantial disorder of thought, mood, perception, orientation or memory that grossly impairs judgement, behaviour, capacity to recognize reality or ability to meet the ordinary demands of life; (troubles mentaux)

"peace officer" means a member of the Royal Canadian Mounted Police or a prescribed person or class of persons; (agent de la paix)

"psychiatric assessment" means an examination of a person and an assessment of the mental condition of the person for the purpose of determining whether the person suffers from a mental disorder; (évaluation psychiatrique)

"Public Trustee" means the Public Trustee appointed under the Public Trustee Act; (curateur public)

"renewal certificate" means a renewal certificate issued under paragraph 17(2)(b); (certificat de renouvellement)

"Review Board" means the Review Board referred to in subsection 60(1); (conseil de révision)

"review panel" means a review panel referred to in subsection 62(1); (comité de révision)

"short term leave certificate" means a short term leave certificate issued under subsection 35(1); (certificat de congé de courte durée)

"substitute decision maker" means a substitute decision maker designated under subsection 30(2); (mandataire spécial)

"treatment decision" includes a decision as to whether or not to consent to psychiatric or other medical treatment; (décision liée au traitement)

"treatment decision certificate" means a treatment decision certificate issued under subsection 29(3); (certificat relatif aux décisions liées au traitement)

"voluntary patient" means a person admitted to a designated facility under subsection 3(1). (patient en placement volontaire)

Definition: "medical practitioner"(2) Except for the purposes of the definition

"health professional" in subsection (1), a reference to

"medical practitioner" means a medical practitioner who is entitled under the Medical Profession Act to practise psychiatry in the Northwest Territories, or if a psychiatrist is not available, another medical practitioner.

Interpretation: mentally competent to consent(3) For the purposes of this Act, a person is mentally competent to consent if the person has the ability to understand the subject matter in respect of which consent is required and the ability to appreciate the consequences of giving or withholding consent. SNWT 2023,c.7,s.25(2); SNWT 2023,c.32,s.119;

Conflict with Personal Directives Act2.In the event of a conflict or inconsistency between this Act and the Personal Directives Act, that Act prevails to the extent of the conflict or inconsistency.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.1', 1, 'nt-mental-health-act'),
('ntmha-2.1-0', 'NWT Mental Health Act — s.2.1 Definition: person who is subject to this Act', '1) In this section, "person who is subject to this Act" means

(a) a person who, under this Act, is a patient; or

(b) a person who is or who may be apprehended under this Act.

Principles(2) This Act must be administered and interpreted in accordance with the following principles:

(a) there should be no unreasonable delay in making or carrying out decisions affecting a person who is subject to this Act;

(b) decisions that affect a person who is subject to this Act should respect the person’s cultural, linguistic and spiritual or religious ties;

(c) the least restrictive measures should be used when actions are taken or decisions are made in respect of a person who is subject to this Act, taking into consideration the safety of the person and other persons;

(d) the importance of family and community involvement in the care and treatment of people suffering from mental disorders should be recognized;

(e) a person who is subject to this Act is entitled to make decisions on his or her own behalf, to the extent of his or her capacity to do so;

(f) the privacy of persons who are subject to this Act should be respected.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.2.1', 0, 'nt-mental-health-act'),
('ntmha-3-0', 'NWT Mental Health Act — s.3 Requirements for voluntary admission', '1) Subject to subsection (2), a medical practitioner may admit a person to a designated facility as a voluntary patient, if the medical practitioner

(a) has examined the person and assessed the mental condition of the person; and

(b) is of the opinion that the person would benefit from in-patient admission and treatment at the facility.

Consent to admission(2) A person may not be admitted to a designated facility under subsection (1) unless he or she consents to the admission and is, in the opinion of the medical practitioner, mentally competent to consent to the admission.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.3', 0, 'nt-mental-health-act'),
('ntmha-3.1-0', 'NWT Mental Health Act — s.3.1 Question about notification', '1) A medical practitioner who admits a person to a designated facility as a voluntary patient shall ask the patient who, if anyone, should be notified of the admission.

Notification(2) Reasonable efforts must be made, as soon as practicable, to notify a person identified under subsection (1).

Discharge of voluntary patient4.Subject to subsection 5(1), a voluntary patient may, on his or her request, be discharged from a designated facility.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.3.1', 0, 'nt-mental-health-act'),
('ntmha-5-0', 'NWT Mental Health Act — s.5 Voluntary patient detained for examination', '1) A member of the treatment staff of a designated facility may detain and, if necessary, restrain a voluntary patient who requests to be discharged, if the staff member believes on reasonable grounds that

(a) the patient is suffering from a mental disorder;

(b) the patient is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, if he or she leaves the facility; and

(c) a medical practitioner should examine the patient to determine if a certificate of involuntary assessment of the patient should be issued.

Examination within 24 hours(2) No later than 24 hours after being detained under subsection (1), a voluntary patient must be examined by a medical practitioner to determine whether a certificate of involuntary assessment of the patient should be issued.

Change of patient’s status6.The attending medical practitioner of a voluntary patient may, in accordance with sections 13, 14 and 15, change the patient’s status to that of an involuntary patient.

Involuntary Admission Process', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.5', 0, 'nt-mental-health-act'),
('ntmha-7-0', 'NWT Mental Health Act — s.7 Involuntary admission requirements', '1) A person may only be admitted to a designated facility as an involuntary patient if

(a) a health professional has examined the person and has issued a certificate of involuntary assessment of the person in accordance with subsections 10(1) and (2); and

(b) a medical practitioner has conducted an involuntary psychiatric assessment of the person and has issued a certificate of involuntary admission in accordance with section 13.

Detention of person for examination(2) A person may only be detained for an examination referred to in subsection 10(1), in accordance with

(a) the authority under subsection 5(1) to detain a voluntary patient;

(b) the authority under paragraph 11(7)(c) to detain a person when a court order is issued under subsection 11(6);

(c) the authority under paragraph 12(2)(b) to detain a person apprehended by a peace officer under subsection 12(1); or

(d) the authority under paragraph 25(2)(c) to detain a patient transferred to a designated facility under section 25.

Detention of person for involuntary psychiatric assessment(3) A person may only be detained for an involuntary psychiatric assessment for the purpose of subsection 13(1) in accordance with the authority under paragraph 10(3)(c) to detain a person when a certificate of involuntary assessment of the person is issued.

Patient Rights', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.7', 0, 'nt-mental-health-act'),
('ntmha-8-0', 'NWT Mental Health Act — s.8 Information on detention under certificate', '1) On the detention in a health facility of a person under the authority of a certificate of involuntary assessment, certificate of involuntary admission or renewal certificate, the health professional who issued the certificate or the director of the facility where the person is detained shall, at the earliest opportunity, provide the following information to the person in written and verbal form:

(a) the authority under which the certificate was issued;

(b) the reasons the certificate was issued;

(c) the function of the Review Board;

(d) the right to apply to the Review Board for an order cancelling the certificate;

(e) the address of the Review Board;

(f) prescribed information.

Rights on involuntary admission(2) Subject to subsection (3), on the admission of a person to a designated facility as an involuntary patient, the patient has the right to

(a) consult with and instruct legal counsel in private;

(a.1) identify a person who is to be notified of the involuntary admission;

(b) access to his or her substitute decision maker;

(c) access to visitors during scheduled visiting hours;

(d) access to a telephone to make or receive calls;

(e) access to materials and resources to write and send correspondence; and

(f) access to correspondence sent to him or her.

Reasonable limits(3) The rights referred to in subsection (2) are subject to reasonable prescribed limits.

Information on involuntary admission(4) The director of a designated facility shall ensure that an involuntary patient is informed of the rights referred to in subsection (2) at the earliest opportunity after admission.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.8', 0, 'nt-mental-health-act'),
('ntmha-9-0', 'NWT Mental Health Act — s.9 Information about rights', '1) The director of a designated facility shall make every reasonable effort to ensure that a patient is given information in respect of his or her rights under this Act in a language and manner that the patient understands.

Duty regarding information(2) A person who informs a patient of his or her rights under this Act shall

(a) make every reasonable effort to ensure that the patient understands the rights; and

(b) inform the director if he or she is unsure whether the patient understands the rights.

Right to second medical opinion9.1.A voluntary patient or an involuntary patient who objects to being discharged from a designated facility has the right, prior to discharge, to be examined by a second medical practitioner to determine whether the patient should remain in the facility.

Examination by Health Professional', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.9', 0, 'nt-mental-health-act'),
('ntmha-10-0', 'NWT Mental Health Act — s.10 Certificate of involuntary assessment', '1) A health professional who examines a person may require the person to undergo an involuntary psychiatric assessment by issuing a certificate of involuntary assessment, if the health professional is of the opinion that

(a) the person is suffering from a mental disorder;

(b) because of the mental disorder, the person

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, or

(ii) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm; and

(c) the person should undergo an involuntary psychiatric assessment to determine whether he or she should be admitted to a designated facility as an involuntary patient.

Timing(2) A certificate of involuntary assessment of a person may not be issued under subsection (1) later than 24 hours after the examination to which it relates.

Authorized acts(3) Subject to this Act, a certificate of involuntary assessment of a person authorizes

(a) apprehension of the person by a peace officer and conveyance of the person by a peace officer or other authorized person to a designated facility;

(b) care for and observation, examination, assessment and treatment of the person

(i) for 72 hours after conveyance of him or her to a designated facility, or

(ii) if the person is at a designated facility when the certificate is issued, for 72 hours after the certificate is issued; and

(c) detention and control of the person for the purposes of paragraphs (a) and (b).

Expiration of authority(4) The authority under paragraph (3)(a) to apprehend a person and convey him or her to a designated facility expires at the end of the seventh day after the certificate of involuntary assessment is issued.

Order for Involuntary Examination

Definition: "justice"11.(1) In this section, "justice" means justice of the peace or territorial judge.

Application for order(2) Subject to subsection (3), any person may apply to a justice for an order that another person be examined involuntarily by a health professional to determine whether a certificate of involuntary assessment of the person should be issued.

Grounds(3) A person who makes an application under subsection (2) must have reasonable grounds to believe that

(a) the other person is suffering from a mental disorder;

(b) because of the mental disorder, the other person

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, or

(ii) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm; and', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.10', 0, 'nt-mental-health-act'),
('ntmha-10-1', 'NWT Mental Health Act — s.10 Certificate of involuntary assessment', '(c) the other person has refused to undergo or appears not to be mentally competent to consent to an examination by a health professional to assess the mental state of that person.

Form of application(4) An application under subsection (2) must

(a) be made in writing;

(b) state the grounds for the request; and

(c) be supported by an affidavit made under oath or affirmation.

Procedure(5) A justice may, if he or she considers it warranted in the circumstances, consider the application and evidence of any witnesses without notice to the person who is the subject of the application.

Order(6) After considering an application made under subsection (2) and the evidence of any witnesses, the justice may issue an order that the person who is the subject of the application be examined involuntarily by a health professional, if the justice finds that

(a) the person appears to be suffering from a mental disorder;

(b) because of the mental disorder, the person

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, or

(ii) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm;

(c) the person should be examined by a health professional to determine whether an involuntary psychiatric assessment of the person is required; and

(d) the person has refused to undergo or appears not to be mentally competent to consent to an examination by a health professional to assess the mental state of the person.

Authorized acts(7) Subject to this Act, an order issued under subsection (6) for an involuntary examination of a person authorizes

(a) apprehension of the person by a peace officer and conveyance of the person by a peace officer or other authorized person to a health facility;

(b) care for and observation, examination, assessment and treatment of the person for 72 hours after conveyance of the person to a health facility; and

(c) detention and control of the person for the purposes of paragraphs (a) and (b).

Expiration of authority(8) The authority under paragraph (7)(a) to apprehend a person and convey him or her to a health facility expires at the end of the seventh day after the order referred to in subsection (6) is issued.

Peace Officer Authority to Apprehend for Involuntary Examination', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.10', 1, 'nt-mental-health-act'),
('ntmha-12-0', 'NWT Mental Health Act — s.12 Apprehension by peace officer', '1) A peace officer may, without an order issued under subsection 11(6), apprehend a person and convey him or her to a health facility for the purpose of an examination by a health professional to determine whether a certificate of involuntary assessment of the person should be issued, if the peace officer has reasonable grounds to believe that

(a) the person is suffering from a mental disorder;

(b) because of the mental disorder, the person

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, or

(ii) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm;

(c) the person should be examined by a health professional to determine whether an involuntary psychiatric assessment of the person is required;

(d) the person is unwilling to undergo or appears not to be mentally competent to consent to an examination by a health professional to assess the mental state of the person; and

(e) by reason of exigent circumstances, it would be impracticable to obtain an order under subsection 11(6).

Direct conveyance(1.1) Subject to subsection (1.2), the authority of a peace officer under subsection (1) is authority to apprehend a person and convey him or her directly to a health facility.

Exception(1.2) If it is not possible to convey a person apprehended under subsection (1) directly to a health facility, any temporary detention of the person must be in accordance with the regulations.

Authorized acts(2) Where, under subsection (1), a peace officer conveys a person to a health facility,

(a) a health professional may examine the person to determine whether to issue a certificate of involuntary assessment of the person; and

(b) the person may be detained and controlled for the purposes of apprehension and conveyance under subsection (1) and examination under paragraph (a).

Expiration of authority(3) Subject to the regulations, the authority under this section to convey a person to a health facility and detain the person expires 24 hours after he or she is apprehended.

Involuntary Admission', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.12', 0, 'nt-mental-health-act'),
('ntmha-13-0', 'NWT Mental Health Act — s.13 Certificate of involuntary admission', '1) A medical practitioner who has conducted an involuntary psychiatric assessment of a person may require the admission of the person to a designated facility as an involuntary patient by issuing a certificate of involuntary admission, if

(a) a certificate of involuntary assessment of the person is in effect; and

(b) the medical practitioner has personally examined the person and is of the opinion that the person

(i) is suffering from a mental disorder,

(ii) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment if he or she is not admitted as an involuntary patient, and

(iii) is not suitable to be admitted as a voluntary patient.

Requirement(2) A certificate of involuntary admission of a person may not be issued under subsection (1) by the medical practitioner who issued the certificate of involuntary assessment of the person.

Definition: "issuer"14.(1) In this section, "issuer" means the medical practitioner who issues a certificate of involuntary admission.

Contents of certificate(2) A certificate of involuntary admission must include the following information:

(a) the name of the person who is subject to the certificate;

(b) the name and address of the issuer;

(c) the date and time when the issuer personally examined the person named in the certificate;

(d) the facts on which the issuer relied to form the opinion that the person named in the certificate met the involuntary admission criteria, distinguishing the facts observed by the issuer from facts communicated to him or her by others;

(e) the name and address of the designated facility where the person named in the certificate was examined;

(f) the name and address of the designated facility where the person is to be admitted as an involuntary patient;

(g) the date and time the certificate is issued;

(h) the date and time of expiration of the certificate, which must not be later than the expiration of the period referred to in paragraph (3)(b).

Authorized acts(3) Subject to this Act, a certificate of involuntary admission of a person authorizes

(a) conveyance of the person by a peace officer or other authorized person to the designated facility where the person is to be admitted as a patient;

(b) care for and observation, examination, assessment and treatment of the person for a period not exceeding 30 days after the certificate is issued; and

(c) detention and control of the person for the purposes of paragraphs (a) and (b).', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.13', 0, 'nt-mental-health-act'),
('ntmha-15-0', 'NWT Mental Health Act — s.15 Admission as involuntary patient', '1) Subject to subsection (2), a person who is subject to a certificate of involuntary admission must be promptly admitted as an involuntary patient to the designated facility referred to in paragraph 14(2)(f).

Delay in conveying person(2) In circumstances where it is impracticable to promptly convey a person who is subject to a certificate of involuntary admission to the designated facility named in the certificate, the person may be detained, pending admission to the facility, at a location authorized by the regulations, for a period not exceeding seven days.

Renewal of certificate16.A certificate of involuntary admission may be renewed in accordance with section 17.

Renewal Process', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.15', 0, 'nt-mental-health-act'),
('ntmha-17-0', 'NWT Mental Health Act — s.17 Requirement for assessment', '1) The attending medical practitioner of an involuntary patient shall conduct an involuntary psychiatric assessment of the patient within 72 hours before the expiration of

(a) the certificate of involuntary admission of the patient; or

(b) a renewal certificate.

Cancellation or renewal certificate(2) On concluding an involuntary psychiatric assessment under subsection (1) of an involuntary patient,

(a) if the medical practitioner is of the opinion that the involuntary admission criteria are no longer met, he or she shall cancel the certificate of involuntary admission of the patient and any renewal certificate; or

(b) if the medical practitioner is of the opinion that the involuntary admission criteria continue to be met, he or she may renew the certificate of involuntary admission of the patient by issuing a renewal certificate.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.17', 0, 'nt-mental-health-act'),
('ntmha-18-0', 'NWT Mental Health Act — s.18 First renewal certificate', '1) A first renewal certificate authorizes

(a) care for and observation, examination, assessment and treatment of the patient who is subject to it for a period not exceeding 30 days after the certificate is issued; and

(b) detention and control of the patient who is subject to it for the purposes of paragraph (a).

Second renewal certificate(2) A second renewal certificate authorizes

(a) care for and observation, examination, assessment and treatment of the patient who is subject to it for a period not exceeding 60 days after the certificate is issued; and

(b) detention and control of the patient who is subject to it for the purposes of paragraph (a).

Third or subsequent renewal certificate(3) A third or subsequent renewal certificate authorizes

(a) care for and observation, examination, assessment and treatment of the patient who is subject to it for a period not exceeding 90 days after the certificate is issued; and

(b) detention and control of the patient who is subject to it for the purposes of paragraph (a).

Definition: "issuer"19.(1) In this section, "issuer" means the medical practitioner who issues a renewal certificate.

Contents of certificate(2) A renewal certificate must include the following information:

(a) the name of the patient who is subject to the certificate;

(b) the name and address of the issuer;

(c) the date and time when the issuer personally examined the patient named in the certificate;

(d) the facts on which the issuer relied to form the opinion that the patient named in the certificate met the involuntary admission criteria, distinguishing the facts observed by the issuer from facts communicated to him or her by others;

(e) the name and address of the designated facility where the patient named in the certificate was examined;

(f) the date and time the certificate is issued;

(g) the date and time of expiration of the certificate, which must not be later than the expiration of the applicable period referred to in paragraph 18(1)(a), (2)(a) or (3)(a).

Ongoing Assessment', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.18', 0, 'nt-mental-health-act'),
('ntmha-20-0', 'NWT Mental Health Act — s.20 Requirement for assessment', '1) The attending medical practitioner of an involuntary patient shall conduct psychiatric assessments of the patient on a reasonable ongoing basis to determine whether the involuntary admission criteria continue to be met.

Cancellation of certificate(2) If the medical practitioner referred to in subsection (1) is of the opinion that the involuntary admission criteria are no longer met, he or she shall cancel the certificate of involuntary admission of the patient and any renewal certificate.

Effect of Expiration or Cancellation

Change of patient status and notice21.On the expiration or cancellation of a certificate of involuntary admission of a person and any renewal certificate,

(a) the person who was subject to the certificate ceases to be an involuntary patient; and

(b) the director of the facility where the person was admitted or the attending medical practitioner of the person shall ensure that the person is notified that he or she is no longer an involuntary patient.

Release or change in status22.On the expiration or cancellation of a certificate of involuntary admission of a person who is detained in a designated facility, and any renewal certificate,

(a) the attending medical practitioner shall notify the person

(i) that he or she is free to leave the facility, and

(ii) that he or she may request to remain in the facility as a voluntary patient; and

(b) the person must be released from the designated facility unless his or her status is changed, with his or her consent, to that of a voluntary patient.

Transfer of Involuntary Patients', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.20', 0, 'nt-mental-health-act'),
('ntmha-23-0', 'NWT Mental Health Act — s.23 Transfer within NWT', '1) The director of a designated facility may, in writing, authorize the transfer of an involuntary patient to another designated facility or to another health facility, if

(a) the director is satisfied that the transfer is in the best interests of the patient; and

(b) an agreement to admit the patient has been entered into with the receiving facility.

Best interests of involuntary patient(2) The director of a designated facility shall, when determining the best interests of an involuntary patient for the purposes of paragraph (1)(a),

(a) consult with the attending medical practitioner, the patient’s other health care providers, the patient and, if applicable, his or her substitute decision maker; and

(b) in the case of a patient who is subject to a treatment decision certificate, consider any wishes expressed by the patient when he or she was mentally competent to make treatment decisions.

Authority of certificates(3) The authority conferred by any certificates to which an involuntary patient is subject under this Act continues in effect in the designated facility or other health facility to which the patient is transferred.

Status of patient on transfer to health facility(4) Until the time a certificate of involuntary admission of a patient and any renewal certificate ceases to have effect, if an involuntary patient is transferred to a health facility that is not a designated facility,

(a) the patient continues as an involuntary patient; and

(b) the health facility to which the patient is transferred is deemed to be a designated facility for the purposes of the application of this Act.

Authority to convey patient(5) A written authorization issued under subsection (1) authorizes conveyance of the involuntary patient by a peace officer or other authorized person to the receiving designated facility or other health facility and detention and control of the patient for the purpose of conveyance.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.23', 0, 'nt-mental-health-act'),
('ntmha-24-0', 'NWT Mental Health Act — s.24 Transfer out of NWT', '1) The director of a designated facility may issue a certificate authorizing the transfer of an involuntary patient to a psychiatric facility or hospital outside the Northwest Territories where hospitalization has been arranged, if

(a) the patient has come to or been brought into the Northwest Territories from elsewhere and the hospitalization is the responsibility of the jurisdiction to which the patient is to be transferred;

(b) the director is satisfied that the transfer is in the best interests of the patient; or

(c) a medical practitioner certifies that the patient cannot be properly cared for, observed, examined, assessed, treated, detained or controlled in a designated facility or health facility in the Northwest Territories.

Consent required(2) A certificate may not be issued under paragraph (1)(a) or (b) unless the patient or, if applicable, his or her substitute decision maker consents.

Best interests of involuntary patient(3) The director of a designated facility shall, when determining the best interests of an involuntary patient for the purposes of paragraph (1)(b),

(a) consult with the attending medical practitioner, the patient’s other health care providers, the patient and, if applicable, his or her substitute decision maker; and

(b) in the case of a patient who is subject to a treatment decision certificate, consider any wishes expressed by the patient when he or she was mentally competent to make treatment decisions.

Authority to convey patient(4) A certificate issued under subsection (1) authorizes conveyance of the involuntary patient by a peace officer or other authorized person for the purpose of transfer out the of Northwest Territories and detention and control of the patient for the purpose of conveyance.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.24', 0, 'nt-mental-health-act'),
('ntmha-25-0', 'NWT Mental Health Act — s.25 Transfer into NWT', '1) The director of a designated facility may, in writing, authorize the transfer of a patient to the facility from a health facility outside the Northwest Territories, if the director is satisfied that

(a) the Northwest Territories is responsible for the patient’s hospitalization; or

(b) it would be in the best interests of the patient to be in a designated facility in the Northwest Territories.

Authorized acts(2) If a patient who is subject to a written authorization issued under subsection (1) is, under the law of the transferring jurisdiction, subject to an order or certificate similar to a certificate of involuntary admission, the written authorization issued under subsection (1) authorizes

(a) apprehension of the patient by a peace officer and conveyance of the patient by a peace officer or other authorized person to the designated facility;

(b) care for and observation, examination, assessment and treatment of the patient for 72 hours after conveyance of the patient to the health facility; and

(c) detention and control of the patient for the purposes of paragraphs (a) and (b).

Examination(3) A patient transferred to a designated facility from a health facility outside the Northwest Territories must be examined by a medical practitioner as soon as possible to determine whether a certificate of involuntary assessment of the patient should be issued.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.25', 0, 'nt-mental-health-act'),
('ntmha-28-0', 'NWT Mental Health Act — s.28 Emergency treatment', '1) Subject to subsections (2) and (3), if the delay required to obtain consent will prolong suffering by a patient who is subject to this Act, or put the patient at risk of sustaining serious bodily harm, emergency treatment may be provided, without consent, to

(a) a patient who lacks the capacity to consent, in the case of a patient who is not subject to a treatment decision certificate; or

(b) a patient, pending consent by a substitute decision maker or an order in respect of treatment from a review panel or court, in the case of a patient who is subject to a treatment decision certificate.

Second opinion(2) Except where a second medical practitioner is not available, emergency treatment must not be provided under subsection (1) unless a second medical practitioner

(a) confirms the incapacity and the need for treatment, in the case of paragraph (1)(a); or

(b) confirms the need for treatment, in the case of paragraph (1)(b).

Termination of authority(3) The authority under subsection (1) to provide emergency treatment without consent ceases,

(a) in respect of paragraph (1)(a), when the patient gains capacity to consent or a treatment decision certificate is issued in respect of the patient; or

(b) in respect of paragraph (1)(b), when a treatment decision is made by a substitute decision maker, or an applicable order is made by a review panel or a court.

Mental Competence to Make Treatment Decisions', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.28', 0, 'nt-mental-health-act'),
('ntmha-29-0', 'NWT Mental Health Act — s.29 Determining mental competence', '1) The attending medical practitioner of a patient

(a) shall, as soon as reasonably possible after the patient is admitted to a designated facility, determine whether the patient is mentally competent to make treatment decisions; and

(b) may, at other times, determine whether the patient is mentally competent to make treatment decisions.

Factors(2) In determining the mental competence of a patient to make treatment decisions, the medical practitioner shall consider

(a) whether the patient understands

(i) the conditions for which treatment is proposed,

(ii) the nature and purpose of the treatment,

(iii) the risks and benefits involved in undergoing the treatment, and

(iv) the risks and benefits involved in not undergoing the treatment; and

(b) whether the mental condition of the patient affects his or her ability to appreciate the consequences of making treatment decisions.

Treatment decision certificate(3) An attending medical practitioner who is of the opinion that a patient is not mentally competent to make treatment decisions shall issue a treatment decision certificate in respect of the patient, with reasons for the opinion.

Inquiries for substitute decision maker(4) Where a treatment decision certificate is issued in respect of a patient, the attending medical practitioner or the director of the designated facility where the patient is admitted shall make reasonable inquiries to find a substitute decision maker for the patient.

Review required(5) The attending medical practitioner of a patient who is subject to a treatment decision certificate shall periodically review the mental condition of the patient to determine whether the patient has gained mental competence to make treatment decisions.

Cancellation of certificate(6) The attending medical practitioner of a patient who is subject to a treatment decision certificate shall cancel the certificate if the medical practitioner is of the opinion that the patient has gained mental competence to make treatment decisions.

Expiration of certificate(7) A treatment decision certificate expires when the person who is subject to it ceases to be a patient.

Substitute Decision Makers and Treatment Decisions

Definition: "nearest relative"30.(1) In this section,"nearest relative" means, with respect to a patient,

(a) the living relative of the patient who is the adult relative first listed in the following subparagraphs and who is the eldest of two or more relatives of the same category:

(i) spouse,

(ii) child,

(iii) parent,

(iv) sibling,

(v) grandparent,

(vi) grandchild,

(vii) parent’s sibling,

(viii) sibling’s child; and

(b) in the absence of a relative referred to in paragraph (a), an adult friend of the person.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.29', 0, 'nt-mental-health-act'),
('ntmha-29-1', 'NWT Mental Health Act — s.29 Determining mental competence', 'Designation of substitute decision maker(2) A substitute decision maker must be designated, in writing, to make treatment decisions on behalf of a patient who is subject to a treatment decision certificate, by the attending medical practitioner or the director of the designated facility where the patient is admitted.

Requirements for designation(3) To be eligible for designation as a substitute decision maker, a person must be

(a) available to make treatment decisions on behalf of the patient;

(b) willing to make treatment decisions on behalf of the patient; and

(c) apparently mentally competent.

Eligible persons(4) Subject to this section, each of the following persons is eligible to be designated as a substitute decision maker for a patient:

(a) a person who has lawful custody of or lawful authority in respect of a patient who is a minor;

(b) a legal guardian of the patient;

(c) an agent of the patient under a personal directive within the meaning of the Personal Directives Act;

(d) if paragraphs (a), (b) and (c) do not apply, the nearest relative of the patient.

Conditions: nearest relative(5) A potential substitute decision maker under paragraph (4)(d) may not be designated as the substitute decision maker for a patient unless the potential substitute decision maker

(a) has been in personal contact with the patient within the previous 12-month period;

(b) is willing to assume responsibility for making treatment decisions on behalf of the patient; and

(c) makes a written statement certifying

(i) his or her relationship with the patient,

(ii) that he or she has been in personal contact with the patient within the previous 12-month period, and

(iii) that he or she is willing to assume responsibility for making treatment decisions on behalf of the patient.

Reliance on statement(6) A medical practitioner may rely on the accuracy of information provided in a statement referred to in paragraph (5)(c) unless it is not reasonable to do so.

Application(7) Subsections (8), (9) and (10) apply notwithstanding the priority under subsection (1) for determining the nearest relative of a patient.

Patient’s choice of substitute decision maker(8) A patient must be given the opportunity to choose a substitute decision maker from the persons referred to in subsection (1), if

(a) paragraph (4)(d) applies in respect of the designation of a substitute decision maker; and

(b) there are reasonable grounds to believe that the patient is competent to participate in a decision regarding his or her substitute decision maker.

Designation(9) A person chosen under subsection (8) who meets the requirements of subsections (3) and (5) must be designated as the substitute decision maker for the patient.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.29', 1, 'nt-mental-health-act'),
('ntmha-29-2', 'NWT Mental Health Act — s.29 Determining mental competence', 'Consideration of patient’s wishes(10) The attending medical practitioner of a patient, or the director, may designate any person described in subsection (1) to be the substitute decision maker for the patient, if

(a) paragraph (4)(d) applies in respect of the designation of a substitute decision maker;

(b) there are not reasonable grounds to believe that the patient is competent to participate in a decision regarding his or her substitute decision maker;

(c) the patient

(i) objects to the nearest relative acting as his or her substitute decision maker, or

(ii) expresses a wish in respect of who, described in subsection (1), should be designated as substitute decision maker; and

(d) the medical practitioner or director who makes the designation is satisfied, on giving consideration to the wishes of the patient, that it is appropriate to designate the person.

SNWT 2023,c.7,s.25(3);

Limitation of liability31.A medical practitioner is not liable for failure to request a treatment decision from a potential substitute decision maker, if the medical practitioner

(a) has acted on a treatment decision made by a substitute decision maker designated under subsection 30(2), following reasonable inquiries for a substitute decision maker; or

(b) has acted on a treatment decision made otherwise in accordance with the law.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.29', 2, 'nt-mental-health-act'),
('ntmha-32-0', 'NWT Mental Health Act — s.32 Wishes of patient', '1) Subject to subsection (2), if a patient expressed wishes in respect of treatment when he or she was apparently mentally competent to make treatment decisions, the substitute decision maker for the patient shall make treatment decisions on behalf of the patient in accordance with those wishes.

Best interests of patient(2) A substitute decision maker shall make treatment decisions on behalf of a patient in accordance with what the substitute decision maker believes to be in the best interests of the patient, if

(a) the substitute decision maker does not have knowledge of wishes referred to in subsection (1); or

(b) following the patient’s express wishes would endanger the physical or mental health or safety of the patient or another person.

Determining best interests(3) A substitute decision maker shall consider the following factors when determining the best interests of a patient:

(a) whether the condition of the patient will be or is likely to be improved by the treatment;

(b) whether the condition of the patient will deteriorate or is likely to deteriorate without the treatment;

(c) whether the anticipated benefits from the treatment outweigh the risks of harm to the patient;

(d) whether the treatment is the least restrictive and least intrusive to meet treatment objectives;

(e) wishes expressed by the patient when he or she was mentally competent to make treatment decisions.

Other Treatment Matters', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.32', 0, 'nt-mental-health-act'),
('ntmha-33-0', 'NWT Mental Health Act — s.33 Treatment despite refusal of consent by patient', '1) A medical practitioner may, in accordance with an order from a review panel, provide treatment for which consent has been refused by an involuntary patient who is mentally competent to make treatment decisions.

Treatment despite refusal of consent by substitute decision maker(2) A medical practitioner may, in accordance with an order from a review panel, provide treatment for which consent has been refused on behalf of a patient by a substitute decision maker.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.33', 0, 'nt-mental-health-act'),
('ntmha-34-0', 'NWT Mental Health Act — s.34 Patient consent required for psychosurgery', '1) Notwithstanding this Act, no person shall perform any procedure on a patient that, by direct or indirect access to the brain, removes, destroys, or interrupts the continuity of histologically normal brain tissue, or that inserts indwelling electrodes for pulsed electrical stimulation for the purpose of altering behaviour or treating psychiatric illness, unless

(a) the patient is, in the opinion of his or her attending medical practitioner, mentally competent to make treatment decisions;

(b) the patient consents to the procedure; and

(c) if the patient is an involuntary patient, a review panel makes an order directing that the procedure may be performed.

Exception(2) The prohibition in subsection (1) does not include neurological procedures used to diagnose or treat intractable physical pain or epilepsy where those conditions are clearly demonstrable.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.34', 0, 'nt-mental-health-act'),
('ntmha-35-0', 'NWT Mental Health Act — s.35 Short term leave certificate', '1) Subject to subsection (2), the attending medical practitioner of an involuntary patient admitted to a designated facility may issue a short term leave certificate authorizing the patient to be released from the facility on short term leave, subject to any conditions that the medical practitioner considers appropriate, for a period not exceeding 30 days after the certificate is issued.

Consent required(2) A short term leave certificate for an involuntary patient may not be issued unless the patient or, if applicable, his or her substitute decision maker consents.

Expiration and conditions(3) A short term leave certificate for an involuntary patient must include the date and time it expires and any conditions that the patient must comply with, including any conditions in respect of treatment and attendance at appointments, during the short term leave.

No change in status(4) A person’s status as an involuntary patient is not affected by short term leave taken under the authority of a short term leave certificate.

Return to designated facility(5) An involuntary patient released on short term leave shall, by the date and time of expiration specified in the short term leave certificate, return to the designated facility from which the patient was released, unless he or she ceases to be an involuntary patient before that time.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.35', 0, 'nt-mental-health-act'),
('ntmha-36-0', 'NWT Mental Health Act — s.36 Leave cancellation', '1) The attending medical practitioner of an involuntary patient who is subject to a short term leave certificate may cancel the certificate, if the medical practitioner

(a) is of the opinion that the patient’s mental condition may result in harm to the patient or another person if the patient does not return to the designated facility; or

(b) determines that the patient has failed to comply with one or more conditions of the certificate.

Notice of cancellation(2) On receiving notice of the cancellation of a short term leave certificate, an involuntary patient shall immediately return to the designated facility from which he or she was released on short term leave.

Community Treatment', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.36', 0, 'nt-mental-health-act'),
('ntmha-37-0', 'NWT Mental Health Act — s.37 Assisted community treatment certificate', '1) The attending medical practitioner of an involuntary patient may, in accordance with this section and section 38, issue an assisted community treatment certificate authorizing the patient to reside outside a designated facility while receiving supervision and treatment or care.

Notice to director(2) An attending medical practitioner who intends to begin preparations for the issuance of an assisted community treatment certificate for an involuntary patient shall provide notice of that intention to the director of the designated facility where the patient is admitted.

Requirement for community treatment plan(3) Before issuing an assisted community treatment certificate for an involuntary patient, the attending medical practitioner shall, in accordance with the requirements of sections 39 and 40, prepare a community treatment plan.

Consultation with patient(4) If the attending medical practitioner of an involuntary patient is considering the issuance of an assisted community treatment certificate for the patient, the medical practitioner shall consult with the patient and, if applicable, his or her substitute decision maker, in respect of the certificate process and the development of a community treatment plan for the patient.

Wishes of patient(5) For the purpose of subsection (4), when consulting with an involuntary patient who has a substitute decision maker, an attending medical practitioner shall take into account current wishes of the patient as well as any wishes expressed by the patient when apparently mentally competent.

Examination of patient and opinion(6) A medical practitioner may only issue an assisted community treatment certificate for an involuntary patient if the medical practitioner has examined the patient within 72 hours before issuing the certificate and is of the opinion that

(a) the patient is suffering from a mental disorder for which the patient is in need of supervision and treatment or care that can be provided while the patient resides outside the designated facility;

(b) if the patient does not receive supervision and treatment or care while residing outside the designated facility, he or she is likely, because of the mental disorder, to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment;

(c) the patient is capable of complying with the requirements for supervision and treatment or care included in the community treatment plan;

(d) the patient is willing to comply with the requirements for supervision and treatment or care included in the community treatment plan; and

(e) adequate treatment, services and support are available and will be provided to the patient.

Definition: "issuer"38.(1) In this section, "issuer" means the medical practitioner who issues an assisted community treatment certificate.

Contents of certificate(2) An assisted community treatment certificate for an involuntary patient must include the following information:', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.37', 0, 'nt-mental-health-act'),
('ntmha-37-1', 'NWT Mental Health Act — s.37 Assisted community treatment certificate', '(a) the name of the patient who is subject to the certificate;

(b) the name and address of the issuer;

(c) the date and time when the issuer personally examined the patient named in the certificate;

(d) the facts on which the issuer relied to form the opinions referred to in paragraphs 37(6)(a) to (e) distinguishing the facts observed by the issuer from facts communicated to him or her by others;

(e) the name and address of the designated facility where the patient is deemed to be admitted while he or she resides outside the facility;

(f) the date and time the certificate is issued;

(g) a statement that the certificate expires if the patient ceases to be an involuntary patient;

(h) the date and time of expiration of the certificate.

Duration of certificate(3) An assisted community treatment certificate may be issued for a period not exceeding six months and may be

(a) amended in accordance with the regulations; or

(b) renewed, in accordance with the regulations, for subsequent periods not exceeding six months each.

Copy of community treatment plan(4) A copy of a community treatment plan for an involuntary patient must be appended to an assisted community treatment certificate.

No change in status(5) A person’s status as an involuntary patient is not affected by his or her release from a designated facility under the authority of an assisted community treatment certificate.

Admission deemed to continue(6) While an involuntary patient who is subject to an assisted community treatment certificate resides outside the designated facility named in the certificate, the admission of the patient to that facility is deemed to continue in effect.

Expiration on change of patient’s status(7) An assisted community treatment certificate expires when the person who is subject to the certificate ceases to be an involuntary patient.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.37', 1, 'nt-mental-health-act'),
('ntmha-39-0', 'NWT Mental Health Act — s.39 Consultation', '1) If the attending medical practitioner of an involuntary patient is considering the development of a community treatment plan for the patient, the medical practitioner shall consult with health professionals and other persons and bodies proposed to be named in the plan, to ensure that adequate treatment, services and support will be available for the patient.

Agreement required(2) Before a community treatment plan is finalized, a written agreement must be received by the attending medical practitioner from each person and body named in the plan, in respect of the responsibilities of that person or body under the plan.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.39', 0, 'nt-mental-health-act'),
('ntmha-40-0', 'NWT Mental Health Act — s.40 Community treatment plan', '1) A community treatment plan for an involuntary patient must include

(a) a plan for treatment of the patient;

(b) a plan for other support, including income and housing, while the patient resides outside the designated facility;

(c) conditions relating to the supervision and treatment or care of the patient;

(d) the obligations of the patient in respect of supervision, treatment and other matters;

(e) identification of the medical practitioner responsible for general supervision and management of the community treatment plan;

(f) identification of a substitute decision maker, family member or other person who has agreed to monitor the patient, assist in his or her compliance with the plan and report to the medical practitioner responsible for general supervision and management;

(g) the names of health professionals and other persons and bodies who have agreed to provide supervision, treatment, care or other support, and their obligations under the plan; and

(h) the agreement of the patient or, if applicable, his or her substitute decision maker to comply with the plan.

Amendment of plan(2) A community treatment plan may be amended in accordance with the regulations.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.40', 0, 'nt-mental-health-act'),
('ntmha-41-0', 'NWT Mental Health Act — s.41 Responsibility of medical practitioner', '1) Subject to subsection (2), a medical practitioner who issues an assisted community treatment certificate for an involuntary patient is responsible for the general supervision and management of the community treatment plan for the patient.

Designation of medical practitioner(2) A medical practitioner may be designated, in accordance with the regulations, as the medical practitioner who is responsible for the general supervision and management of a community treatment plan for a patient.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.41', 0, 'nt-mental-health-act'),
('ntmha-42-0', 'NWT Mental Health Act — s.42 Responsibility of others', '1) Health professionals and other persons and bodies who have agreed to provide supervision, treatment, care or other support under a community treatment plan are responsible for

(a) implementing the plan to the extent agreed to; and

(b) reporting, in accordance with the plan, to the medical practitioner responsible for the general supervision and management of the plan.

Designation of other responsible persons(2) A person may be designated, in accordance with the regulations, to act in the place of a health professional or other person referred to in subsection (1).', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.42', 0, 'nt-mental-health-act'),
('ntmha-43-0', 'NWT Mental Health Act — s.43 Assessment', '1) In addition to the requirements under this Act to conduct psychiatric assessments of an involuntary patient, a medical practitioner responsible for the general supervision and management of a community treatment plan shall, as required under subsection (2), assess

(a) whether the conditions of the community treatment plan are being adequately met; and

(b) the effectiveness of the community treatment plan for the patient.

Timing for assessment(2) An assessment of an involuntary patient under subsection (1) must be conducted

(a) not later than 30 days after the patient is released from a designated facility under authority of the assisted community treatment certificate;

(b) not later than 30 days after the assessment referred to in paragraph (a);

(c) on a reasonable ongoing basis after the assessment referred to in paragraph (b);

(d) within 72 hours before the expiration of the assisted community treatment certificate for the patient or a renewal of the certificate; and

(e) at the reasonable request of the patient, his or her substitute decision maker or a person who, under the assisted community treatment certificate or community treatment plan, provides supervision, treatment, care or other support.

Patient compliance(3) An assessment under subsection (1) must include a review of whether the involuntary patient

(a) has been attending appointments with the attending medical practitioner and with other health professionals and persons included in the community treatment plan, at the places and times as scheduled from time to time; and

(b) has been complying with the plan for treatment referred to in paragraph 40(1)(a).', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.43', 0, 'nt-mental-health-act'),
('ntmha-44-0', 'NWT Mental Health Act — s.44 Assessment of involuntary admission criteria', '1) A medical practitioner responsible for the general supervision and management of a community treatment plan for an involuntary patient shall, within 72 hours before the expiration of the applicable assisted community treatment certificate, conduct a psychiatric assessment of the patient to determine whether the involuntary admission criteria continue to be met.

Cancellation of certificate(2) If the medical practitioner referred to in subsection (1) is of the opinion that the involuntary admission criteria are no longer met, he or she shall cancel the certificate of involuntary admission of the patient and any renewal certificate.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.44', 0, 'nt-mental-health-act'),
('ntmha-45-0', 'NWT Mental Health Act — s.45 Notice required', '1) Notice must be provided, in accordance with the regulations, to an involuntary patient who is required to return to a designated facility on the expiration of an assisted community treatment certificate.

Requirement to return to designated facility(2) An involuntary patient shall, by the date and time specified in a notice referred to in subsection (1), return to the designated facility specified in the notice, unless he or she ceases to be an involuntary patient before that time.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.45', 0, 'nt-mental-health-act'),
('ntmha-46-0', 'NWT Mental Health Act — s.46 Requirement for reassessment', '1) Within 72 hours after an involuntary patient referred to in subsection 45(2) returns to a designated facility, the attending medical practitioner shall conduct a psychiatric assessment of the patient to determine whether the involuntary admission criteria continue to be met.

Cancellation of certificate(2) If the medical practitioner referred to in subsection (1) is of the opinion that the involuntary admission criteria are no longer met, he or she shall cancel the certificate of involuntary admission of the patient and any renewal certificate.

Mandatory Assessment and Cancellation', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.46', 0, 'nt-mental-health-act'),
('ntmha-47-0', 'NWT Mental Health Act — s.47 Certificate for assessment', '1) A medical practitioner who is responsible for the general supervision and management of a community treatment plan for an involuntary patient, or the director of the designated facility that is named in the applicable assisted community treatment certificate, may issue a certificate requiring the patient to attend a psychiatric assessment and an assessment under subsection 43(1), if

(a) the medical practitioner or director has reasonable grounds to believe that the patient has failed to comply with one or more conditions of the community treatment plan and that assessments are required to determine

(i) whether the involuntary admission criteria continue to be met, and

(ii) the effectiveness of the plan;

(b) reasonable efforts have been made to

(i) assist the patient to comply with the community treatment plan,

(ii) inform the patient of his or her failure to comply with a condition or conditions of the community treatment plan, and

(iii) inform the patient of the possible consequences of failure to comply with a condition or conditions of the community treatment plan; and

(c) the patient has failed or refused to attend an appointment for a psychiatric assessment or an assessment referred to in subsection 43(1).

Authorized acts(2) A certificate issued under subsection (1), requiring an involuntary patient to attend a psychiatric assessment and an assessment under subsection 43(1), authorizes

(a) apprehension of the patient by a peace officer and conveyance of the patient by a peace officer or other authorized person to the health facility specified in the certificate; and

(b) detention and control of the patient for the purposes of paragraph (a) and for the assessments.

Expiration of authority(3) The authority under paragraph (2)(a) to apprehend an involuntary patient and convey him or her to a health facility expires 30 days after the certificate referred to in subsection (1) is issued.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.47', 0, 'nt-mental-health-act'),
('ntmha-48-0', 'NWT Mental Health Act — s.48 Cancellation by medical practitioner', '1) A medical practitioner who is responsible for the general supervision and management of a community treatment plan for an involuntary patient may issue a certificate cancelling the applicable assisted community treatment certificate, if the medical practitioner has reasonable grounds to believe that

(a) the involuntary admission criteria continue to be met; and

(b) as a result of a change in the mental condition of the patient or other circumstances, the patient requires supervision and treatment or care in a designated facility.

Requirement to return to facility(2) On receiving notice of a certificate issued under subsection (1) cancelling an assisted community treatment certificate, an involuntary patient shall immediately return to the designated facility specified in the certificate.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.48', 0, 'nt-mental-health-act'),
('ntmha-49-0', 'NWT Mental Health Act — s.49 Services unavailable', '1) If services under a community treatment plan become unavailable to an involuntary patient, the medical practitioner who is responsible for the general supervision and management of the plan, or the director of the designated facility named in the applicable assisted community treatment certificate, shall attempt to arrange other suitable services.

Cancellation by medical practitioner or director(2) If other suitable services cannot be arranged under subsection (1), the medical practitioner or director may issue a certificate cancelling the applicable assisted community treatment certificate.

Requirement to return to facility(3) On receiving notice of a certificate issued under subsection (2) cancelling an assisted community treatment certificate, an involuntary patient shall immediately return to the designated facility specified in the certificate.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.49', 0, 'nt-mental-health-act'),
('ntmha-50-0', 'NWT Mental Health Act — s.50 Requirement for reassessment on cancellation', '1) Within 72 hours after an involuntary patient referred to in subsection 48(2) or 49(3) returns to a designated facility, the attending medical practitioner shall conduct a psychiatric assessment of the patient to determine whether the involuntary admission criteria continue to be met.

Cancellation of certificate(2) If the medical practitioner referred to in subsection (1) is of the opinion that the involuntary admission criteria are no longer met, he or she shall cancel the certificate of involuntary admission of the patient and any renewal certificate.

Order for Assessment

Definition: "justice"51.(1) In this section, "justice" means justice of the peace or territorial judge.

Application(2) Subject to subsection (3), any person may apply to a justice for an order that an involuntary patient who is subject to an assisted community treatment certificate must undergo an assessment for the purpose of determining whether the certificate should be cancelled under subsection 48(1).

Grounds(3) The person applying for an order under subsection (2) must have reasonable grounds to believe that because of a mental disorder, the involuntary patient

(a) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment; or

(b) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm.

Form of application and reasons(4) An application under subsection (2) must

(a) be made in writing;

(b) state the grounds for the request; and

(c) be supported by an affidavit made under oath or affirmation.

Procedure(5) A justice may, if he or she considers it warranted in the circumstances, consider the application and evidence of any witnesses without notice to the involuntary patient who is the subject of the application.

Order(6) After considering an application made under subsection (2) and the evidence of any witnesses, the justice may issue an order that the involuntary patient who is the subject of the application must undergo an assessment for the purpose of determining whether the assisted community treatment certificate should be cancelled under subsection 48(1), if the justice finds that because of a mental disorder, the patient

(a) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment; or

(b) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm.

Authorized acts(7) Subject to this Act, an order issued under subsection (6) authorizes', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.50', 0, 'nt-mental-health-act'),
('ntmha-50-1', 'NWT Mental Health Act — s.50 Requirement for reassessment on cancellation', '(a) apprehension of the involuntary patient by a peace officer and conveyance of the patient by a peace officer or other authorized person to the health facility specified in the order;

(b) care for and observation, examination, assessment and treatment of the involuntary patient for 72 hours after conveyance of the patient to the health facility; and

(c) detention and control of the involuntary patient for the purposes of paragraphs (a) and (b).

Expiration of authority(8) The authority under paragraph (7)(a) to apprehend an involuntary patient and convey him or her to a health facility expires at the end of the seventh day after the order referred to in subsection (6) is issued.

Peace Officer Authority to Apprehend Patient for Assessment', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.50', 1, 'nt-mental-health-act'),
('ntmha-52-0', 'NWT Mental Health Act — s.52 Apprehension by peace officer', '1) A peace officer may, without an order issued under subsection 51(6), apprehend an involuntary patient who is subject to an assisted community treatment certificate and convey him or her to a health facility for the purpose of an assessment, if the peace officer has reasonable grounds to believe that

(a) because of a mental disorder, the patient

(i) is likely to cause serious harm to himself or herself or to another person, or to suffer substantial mental or physical deterioration, or serious physical impairment, or

(ii) has recently caused serious harm to himself or herself or to another person, or has threatened or attempted to cause such harm;

(b) the patient should be examined by a medical practitioner to determine whether the certificate should be cancelled under subsection 48(1);

(c) the patient is unwilling to undergo or appears not to be mentally competent to consent to an assessment; and

(d) by reason of exigent circumstances, it would be impracticable to obtain an order under subsection 51(6).

Direct conveyance(1.1) Subject to subsection (1.2), the authority of a peace officer under subsection (1) is authority to apprehend a person and convey him or her directly to a health facility.

Exception(1.2) If it is not possible to convey a person apprehended under subsection (1) directly to a health facility, any temporary detention of the person must be in accordance with the regulations.

Authorized acts(2) Where, under subsection (1), a peace officer conveys an involuntary patient to a health facility,

(a) the patient may be cared for, observed, examined, assessed and treated for 72 hours after conveyance of the person to the health facility; and

(b) the patient may be detained and controlled for the purposes of apprehension and conveyance under subsection (1) and for the purpose of paragraph (a).

Expiration of authority(3) Subject to the regulations, the authority under this section for a peace officer to convey an involuntary patient to a health facility expires 24 hours after the patient is apprehended.

Unauthorized Absence', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.52', 0, 'nt-mental-health-act'),
('ntmha-53-0', 'NWT Mental Health Act — s.53 Unauthorized absence statement', '1) A director of a designated facility where an involuntary patient is admitted or the attending medical practitioner of the patient may issue a written statement that the patient is absent from the designated facility without authorization, if

(a) the patient is absent from the designated facility without authority under a short term leave certificate or an assisted community treatment certificate;

(b) the patient was absent under the authority of a short term leave certificate that has expired or been cancelled and he or she has not returned to the designated facility; or

(c) the patient was absent under the authority of an assisted community treatment certificate that has expired or been cancelled and he or she has not returned to the designated facility.

Authorized acts(2) A statement issued under subsection (1) in respect of the absence without authorization of an involuntary patient authorizes

(a) apprehension of the patient by a peace officer and conveyance of the patient by a peace officer or other authorized person to the designated facility specified in the statement; and

(b) detention and control of the patient for the purposes of paragraph (a).

Expiration of authority(3) The authority under paragraph (2)(a) to apprehend an involuntary patient and convey him or her to a designated facility expires 30 days after the statement referred to in subsection (1) is issued.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.53', 0, 'nt-mental-health-act'),
('ntmha-54-0', 'NWT Mental Health Act — s.54 Requirement to file certificate', '1) Subject to subsection (2), a health professional who issues a certificate or who cancels a certificate under this Act shall file the certificate or cancellation with the director of the designated facility where the person who is or was subject to the certificate is or was admitted as a patient.

Certificates of involuntary assessment(2) Certificates of involuntary assessment must be filed in accordance with the regulations.

Designation of substitute decision maker(3) A medical practitioner who designates a substitute decision maker for a patient shall file the designation with the director of the designated facility where the patient is admitted.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.54', 0, 'nt-mental-health-act'),
('ntmha-55-0', 'NWT Mental Health Act — s.55 Duty to examine certificate', '1) At the earliest opportunity after a certificate of involuntary admission or a renewal certificate is filed with the director of a designated facility, the director shall examine the certificate to ascertain whether or not the certificate has been completed in accordance with this Act.

Duty to inform(2) If, in the opinion of the director of a designated facility, a certificate of involuntary admission or renewal certificate has not been completed in accordance with this Act, the director shall, at the earliest opportunity, bring the matter to the attention of the attending medical practitioner of the patient.

Certificates to Minister’s designate56.(1) The director of a designated facility shall, at the earliest opportunity, forward to a designate of the Minister specified in the regulations a copy of each of the following documents that are filed with the director:

(a) certificate of involuntary admission;

(b) cancellation of certificate of involuntary admission;

(c) renewal certificate;

(d) cancellation of renewal certificate.

Registry of involuntary patients(2) A registry of involuntary patients must be maintained, in accordance with the regulations, by the designate of the Minister referred to in subsection (1).', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.55', 0, 'nt-mental-health-act'),
('ntmha-57-0', 'NWT Mental Health Act — s.57 Copy of certificate', '1) A health professional who issues a certificate under this Act, or the director of the facility where the certificate is filed, shall, subject to this Act and the regulations, provide a copy of the certificate to

(a) the patient or other person who is subject to the certificate; and

(b) the following persons, if applicable:

(i) a substitute decision maker for a patient,

(ii) a person designated by a patient in accordance with the regulations,

(iii) a person who has lawful custody of or lawful authority in respect of a patient who is a minor,

(iv) a legal guardian of a patient,

(v) an agent of a patient under a personal directive within the meaning of the Personal Directives Act,

(vi) with the consent of a patient, a relative of the patient if subparagraphs (i) to (v) do not apply.

Notice of cancellation(2) A medical practitioner who cancels a certificate of involuntary admission, a renewal certificate, a treatment decision certificate or a certificate of mental incompetence, or the director of the facility where the certificate is filed, shall, subject to the regulations, provide written notice of the cancellation to the persons who were provided under subsection (1) with copies of the certificate.

Notice of expiration(3) On the expiration of a certificate of involuntary admission and any renewal certificate for a patient, the attending medical practitioner of the patient or the director of the facility where the certificate was filed, shall, subject to the regulations, provide written notice of the expiration to the persons who were provided under subsection (1) with copies of the certificate of involuntary admission or renewal certificate.

Notice to health professional(4) On the expiration or cancellation of a certificate of involuntary admission and any renewal certificate for a patient, the attending medical practitioner of the patient or the director of the facility where the certificate was filed shall, subject to the regulations, provide written notice of the expiration or cancellation to a health professional at a health facility where the former patient will receive follow-up treatment.

Notice of designation58.A medical practitioner or director who designates a substitute decision maker for a patient shall, subject to the regulations, provide a copy of the designation to

(a) the patient;

(b) the substitute decision maker for the patient; and

(c) the following persons, if applicable:

(i) a person designated by the patient in accordance with the regulations,

(ii) a person who has lawful custody of or lawful authority in respect of a patient who is a minor,

(iii) a legal guardian of the patient,

(iv) an agent of the patient under a personal directive within the meaning of the Personal Directives Act.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.57', 0, 'nt-mental-health-act'),
('ntmha-57-1', 'NWT Mental Health Act — s.57 Copy of certificate', 'Information on applications to Review Board59.A health professional or director of a designated facility shall, in accordance with the regulations, provide patients, substitute decision makers and other specified persons with information in respect of

(a) the function of the Review Board;

(b) the right to apply to the Review Board under section 66;

(c) the address of the Review Board;

(d) the process for making an application to the Review Board; and

(e) the right to retain and instruct legal counsel.

Review Board', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.57', 1, 'nt-mental-health-act'),
('ntmha-60-0', 'NWT Mental Health Act — s.60 Establishment of Review Board', '1) The Review Board must be established in accordance with the regulations.

Composition of Review Board(2) The Review Board must be composed of a chairperson and other members appointed in accordance with the regulations.

Population and gender balance(3) The importance of reflecting the diversity of the population and gender balance of the people of the Northwest Territories in the composition of the Review Board must be recognized in the applicable regulations.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.60', 0, 'nt-mental-health-act'),
('ntmha-61-0', 'NWT Mental Health Act — s.61 Chairperson', '1) The chairperson is responsible for the management of applications to the Review Board.

Delegation(2) The chairperson may delegate any of his or her powers, duties or functions to another member of the Review Board.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.61', 0, 'nt-mental-health-act'),
('ntmha-62-0', 'NWT Mental Health Act — s.62 Review panel', '1) Subject to subsection 67(1), an application to the Review Board must be considered by a review panel composed of members of the Review Board appointed by the chairperson under subsection 67(2) or section 68.

Members of review panel(2) A review panel must be composed of three members, including

(a) one person who is entitled to practise psychiatry or medicine under the law of a province or territory;

(b) one person who is entitled to practise law in the Northwest Territories; and

(c) one person other than a person referred to in paragraphs (a) and (b).

Quorum(3) A quorum for a review panel is the three members referred to in subsection (2).

Majority(4) A decision of a majority of members of a review panel is the decision of the panel.

Ineligible members63.A member of the Review Board may not sit on a review panel that is considering an application in respect of a person who is the subject of the application, if the member

(a) is a spouse of or cohabits with the person;

(b) is a relative of the person or related to the person through a spouse;

(c) has provided psychiatric, medical or other treatment or services to the person;

(d) is a staff member of the designated facility where the person is admitted as a patient; or

(e) is a lawyer who is acting for or against or has acted for or against the person.

Annual report64.The Review Board shall, in accordance with the regulations, report annually to the Minister.

Confidentiality of Information', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.62', 0, 'nt-mental-health-act'),
('ntmha-64.1-0', 'NWT Mental Health Act — s.64.1 Duty of Review Board members', '1) A member of the Review Board shall not use or disclose, for a purpose other than the purpose for which information is received, any information that comes to his or her knowledge in the exercise of his or her powers or the performance of his or her duties or functions under this Act.

Duty of others(2) Subsection (1) applies, with such modifications as the circumstances may require, to persons engaged by or employed to assist the Review Board.

Applications to the Review Board

Rules of procedure65.Subject to this Act and the regulations, the Review Board may establish rules of procedure respecting the conduct of hearings.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.64.1', 0, 'nt-mental-health-act'),
('ntmha-66-0', 'NWT Mental Health Act — s.66 Application', '1) An application may be made to the Review Board, in accordance with this section and the regulations, for an order

(a) cancelling a certificate issued under this Act;

(b) in respect of whether a patient is mentally competent to make treatment decisions;

(c) in respect of a designation under subsection 30(2) of a substitute decision maker;

(d) authorizing a medical practitioner to provide treatment for which consent has been refused by an involuntary patient;

(e) authorizing a medical practitioner to provide treatment for which consent has been refused on behalf of a patient by a substitute decision maker;

(f) directing that a procedure referred to in subsection 34(1) may be performed on an involuntary patient who meets the requirements of paragraphs 34(1)(a) and (b);

(g) in respect of an assisted community treatment certificate or the terms and conditions of a community treatment plan; or

(h) in respect of a prescribed matter.

Applicant(2) An application may be made under subsection (1) by

(a) a patient or other person who is subject to a certificate issued under this Act;

(b) a substitute decision maker;

(c) a person referred to in subsection 30(4);

(d) an attending medical practitioner of a patient or a medical practitioner who is responsible for the general supervision and management of a community treatment plan for a patient;

(e) the director of a designated facility where a certificate in respect of a patient is filed or where a patient is admitted;

(f) the Public Trustee in respect of a certificate of mental incompetence; or

(g) any other person with leave of the chairperson or a review panel.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.66', 0, 'nt-mental-health-act'),
('ntmha-67-0', 'NWT Mental Health Act — s.67 Review and dismissal', '1) The chairperson shall review each application made to the Review Board and may dismiss an application, if he or she reasonably believes that

(a) the application is frivolous, vexatious or not made in good faith; or

(b) the panel has, within 30 days before the application is made, considered the same matter under a previous application and there has been no significant change in circumstances.

Matter to review panel(2) Subject to subsection (1), the chairperson shall, within two days after receipt of an application,

(a) appoint members of the Review Board as a review panel to hear the application;

(b) designate a member of the review panel as chair; and

(c) refer the application to the chair of the review panel.

No review or appeal(3) No review or appeal lies under this Act from a dismissal under section (1) or a referral of a matter to a review panel under subsection (2).

Deemed application regarding involuntary patient68.If an involuntary patient has been subject to a certificate of involuntary admission and renewal certificates for a continuous period of six months and a review panel has not considered an application for cancellation of the certificates within the six-month period, or is not in the process of considering the matter, the chairperson shall

(a) deem that an application for review of the certificates has been made;

(b) appoint members of the Review Board as a review panel to hear the application;

(c) designate a member of the review panel as chair; and

(d) refer the application to the chair of the review panel.

Notice to patient or substitute decision maker68.1.The chairperson shall, as soon as possible, provide notice to a patient or substitute decision maker who is a party to an application referred to a review panel under paragraph 67(2)(c) or 68(d), of the right under subsection 71(5) to request that the Review Board engage an Elder or other person as a cultural advisor to the review panel.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.67', 0, 'nt-mental-health-act'),
('ntmha-69-0', 'NWT Mental Health Act — s.69 Parties', '1) The parties to an application to the Review Board are

(a) the applicant;

(b) the patient or other person who is subject to a certificate issued under this Act;

(c) the substitute decision maker for a patient, if applicable;

(d) the attending medical practitioner of a patient or the medical practitioner who is responsible for the general supervision and management of a community treatment plan for a patient; and

(e) the director of the applicable designated facility.

Adding party(2) A review panel may add as a party any person who in its opinion has a substantial interest in the application.

Representation(3) A party may be represented by legal counsel or an agent.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.69', 0, 'nt-mental-health-act'),
('ntmha-70-0', 'NWT Mental Health Act — s.70 Notice of hearing', '1) On receiving an application for consideration, a review panel shall

(a) schedule a hearing at the earliest opportunity, and no later than the prescribed time period; and

(b) give seven days written notice of the date, time, place and purpose of the hearing to the parties.

Hearing private(2) Subject to subsection (3), a hearing must be held in private.

Exception(3) A review panel may permit the public to be present during all or part of a hearing if the patient or other person who is subject to a certificate issued under this Act consents and the panel is of the opinion that there is no risk of serious harm or injustice to any person.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.70', 0, 'nt-mental-health-act'),
('ntmha-71-0', 'NWT Mental Health Act — s.71 Powers of review panel', '1) A review panel may

(a) summon any person as a witness;

(b) require any person to give evidence on oath or affirmation; and

(c) require any person to produce the documents and things the review panel considers necessary.

Additional powers(2) A review panel has the same power as is vested in a court of record in civil cases

(a) to administer oaths and affirmations;

(b) to enforce the attendance of any person as a witness;

(c) to compel any person to give evidence; and

(d) to compel any person to produce any document or thing.

Independent examination(3) The Review Board may arrange for a patient or another person who is subject to a certificate issued under this Act to be examined by a medical practitioner.

Experts(4) The Review Board may engage, to give evidence or make submissions at a hearing,

(a) an Elder or other person as a cultural advisor; or

(b) independent medical, psychiatric or other professional persons.

Cultural advisor(5) On request by a patient, his or her substitute decision maker or the patient’s attending medical practitioner, the Review Board shall engage an Elder or other person as a cultural advisor to a review panel.

Authority to continue hearing(6) Notwithstanding subclause (5), a review panel may hear an application without an Elder or other person as a cultural advisor if, after making reasonable efforts, the Review Board does not locate a person to engage in that capacity.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.71', 0, 'nt-mental-health-act'),
('ntmha-72-0', 'NWT Mental Health Act — s.72 Rules of evidence', '1) A hearing under this Act is not subject to the rules of evidence applicable to judicial proceedings and evidence may be given in any manner that the Review Board or a review panel considers appropriate, including by teleconference, video conference or other means of communication.

Order respecting evidence(2) A review panel may make any order in respect of the taking, hearing or reproduction of evidence that the panel considers necessary, including an order to protect the interests of a patient, another person who is subject to a certificate issued under this Act or a witness.

Evidence from party(3) Each party may present any evidence that the review panel considers relevant and may question witnesses.

Order authorizing treatment73.Before making an order authorizing treatment on an application made under paragraph 66(1)(d) or (e), a review panel must be satisfied, after hearing the evidence of the attending medical practitioner of the patient who is the subject of the application, and any other witnesses, that

(a) the attending medical practitioner has examined the patient; and

(b) the proposed treatment is in the best interests of the patient, having regard to whether

(i) the condition of the patient will be or is likely to be improved by the treatment,

(ii) the condition of the patient will deteriorate or is likely to deteriorate without the treatment,

(iii) the anticipated benefits from the treatment outweigh the risks of harm to the patient, and

(iv) the treatment is the least restrictive and least intrusive to meet treatment objectives.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.72', 0, 'nt-mental-health-act'),
('ntmha-74-0', 'NWT Mental Health Act — s.74 Order respecting certificate', '1) On an application made under paragraph 66(1)(a) for an order to cancel a certificate issued under this Act, the review panel may

(a) order the cancellation of the certificate and make any incidental order that it considers necessary; or

(b) confirm the certificate and make any incidental order that it considers necessary.

Other order(2) On an application made under paragraphs 66(1)(b) to (h) or section 68, the review panel may make the order that it considers appropriate.

Costs(3) A review panel may make any order as to costs that is considers appropriate.

Service of order and notice of appeal right(4) A review panel shall, in accordance with the regulations, serve a copy of an order made under this section on each party to the application and shall include with the order information on the right of appeal to the Supreme Court.

Appeal', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.74', 0, 'nt-mental-health-act'),
('ntmha-75-0', 'NWT Mental Health Act — s.75 Appeal to Supreme Court', '1) A party to an application to the Review Board made under subsection 66(1) or section 68 may, within 30 days after receiving an order of a review panel made under section 74, appeal the order to the Supreme Court in accordance Part 44 of the Rules of the Supreme Court.

Appeal private(2) An appeal under this section must be held in private unless the Supreme Court orders otherwise.

Costs(3) The Supreme Court may make any order as to costs that it considers appropriate.

No further appeal(4) No appeal lies from an order of the Supreme Court made under this section.

Publication

Prohibition76.No person shall publish by any means any report of a hearing, decision, review or appeal held or made under this Act concerning a person who is alleged to be suffering from a mental disorder, in which the name of that person or any information serving to identify that person is disclosed.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.75', 0, 'nt-mental-health-act'),
('ntmha-79-0', 'NWT Mental Health Act — s.79 Examination as to competency', '1) A medical practitioner who issues a certificate of involuntary admission of a person shall examine the person to determine whether he or she is mentally competent to manage his or her estate.

Certificate of mental incompetence(2) If a medical practitioner who examines a person under subsection (1) is of the opinion that the person is not mentally competent to manage his or her estate, the medical practitioner shall

(a) issue a certificate of mental incompetence in respect of the estate of the person; and

(b) provide a copy of the certificate to the Public Trustee.

Exceptional circumstances(3) If circumstances are such that the Public Trustee should immediately assume management of an estate, the medical practitioner shall notify the Public Trustee as soon as possible that a certificate of mental incompetence has been issued.

Exception(4) Subsections (1) to (3) do not apply

(a) to a person whose estate is governed by a trusteeship order made under the Guardianship and Trusteeship Act; or

(b) to restrict an application for a trusteeship order under that Act.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.79', 0, 'nt-mental-health-act'),
('ntmha-80-0', 'NWT Mental Health Act — s.80 Commencement of trusteeship', '1) If there is no other trustee of the estate of a person who is named in a certificate of mental incompetence, the Public Trustee is the trustee and shall assume management of the estate on receipt of the certificate of mental incompetence.

Powers of the Public Trustee(2) If the Public Trustee is a trustee under subsection (1), he or she has the same powers and duties as if the Public Trustee had been appointed trustee under the Guardianship and Trusteeship Act, including all the powers specified in section 36 of that Act.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.80', 0, 'nt-mental-health-act'),
('ntmha-81-0', 'NWT Mental Health Act — s.81 Cancellation of certificate', '1) The attending medical practitioner of an involuntary patient shall cancel a certificate of mental incompetence if, after examining the patient, the medical practitioner determines that the patient is mentally competent to manage his or her estate.

Notice to Public Trustee(2) On cancelling a certificate under subsection (1), the medical practitioner shall forward a notice of cancellation to the Public Trustee.

Notice of change of status82.If a certificate of mental incompetence is in force in respect of a person who ceases to be an involuntary patient, the director of the designated facility where the person was admitted shall provide notice to the Public Trustee that the person is no longer an involuntary patient.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.81', 0, 'nt-mental-health-act'),
('ntmha-83-0', 'NWT Mental Health Act — s.83 Leave to bring action', '1) A person other than the Public Trustee may not, without the leave of a judge of a court in which an action is intended to be brought, bring an action as next friend of a person of whose estate the Public Trustee is trustee under this Act.

Notice of application(2) The Public Trustee must be served with notice of an application for leave referred to in subsection (1).', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.83', 0, 'nt-mental-health-act'),
('ntmha-84-0', 'NWT Mental Health Act — s.84 Service of documents', '1) If an action or proceeding is commenced against a person who is subject to a certificate of mental incompetence, who is a patient in a designated facility, and for whose estate a trustee has not been appointed, and the action or proceeding is in connection with the estate of that person, the document by which the action or proceeding is commenced, and any other document requiring personal service, must be

(a) endorsed with the name of the designated facility in or of which that person is a patient;

(b) served on the Public Trustee; and

(c) served on that person.

Exception(2) Notwithstanding paragraph (1)(c), all documentation referred to in subsection (1) must be served on the director of the designated facility where the person referred to in that paragraph is a patient, instead of on the person, if the attending medical practitioner is of the opinion that personal service on that person would or would likely cause serious harm to him or her by reason of his or her mental condition.

Commencement of action or proceeding85.An involuntary patient who is mentally competent to manage his or her estate and legally entitled to do so may commence an action or proceeding in respect of the estate in his or her own name, or may name a representative to commence an action or proceeding in respect of the estate on the patient’s behalf.

Transportation Arrangements', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.84', 0, 'nt-mental-health-act'),
('ntmha-86-0', 'NWT Mental Health Act — s.86 Transportation arrangements if no certificate of involuntary assessment', '1) Transportation arrangements must be made, in accordance with the regulations and Government policies, to return a person apprehended under the authority of an order issued under subsection 11(6), or the authority of a peace officer under subsection 12(1), to the place where he or she was apprehended, or to another appropriate place, if the person is released because a certificate of involuntary assessment of the person is not issued.

Transportation arrangements if no certificate of involuntary admission(2) Transportation arrangements must be made, in accordance with the regulations and Government policies, to return a person apprehended under a certificate of involuntary assessment to the place where he or she was apprehended, or to another appropriate place, if the person is released because

(a) an involuntary psychiatric assessment of the person was not conducted within 72 hours after the person was apprehended; or

(b) an involuntary psychiatric assessment of the person was conducted, but the person was not admitted as a patient.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.86', 0, 'nt-mental-health-act'),
('ntmha-90-0', 'NWT Mental Health Act — s.90 Duties on apprehension', '1) A peace officer who apprehends a person under this Act

(a) may, subject to subsection (2), take reasonable measures, including the entering of premises and use of physical restraint, for the apprehension and conveyance of the person;

(a.1) shall promptly inform the person of the reasons for the apprehension;

(a.2) shall inform the person of his or her right to retain and instruct counsel without delay and shall endeavour, to the extent that is practicable, to facilitate that person’s access to counsel;

(b) shall, as soon as practicable, convey the person to the designated facility or other location to which the peace officer is authorized to convey the person;

(b.1) shall, in the event of any delay in conveying the person to a designated facility, provide the person with the opportunity to contact a family member, health professional or other person;

(c) shall convey the person by the least intrusive means possible without compromising the safety of the person or the public; and

(d) shall remain with the person or arrange for another peace officer to do so until a designated facility or other location, or an authorized person, accepts custody of the person being conveyed.

Contact with medical professional(1.1) A peace officer who apprehends a person under this Act shall contact a health professional to discuss the condition and circumstances of the person if there is any delay between the apprehension of the person and the conveyance of the person to a designated facility or other location to which the peace officer is authorized to convey the person.

Requirement for warrant(2) A peace officer shall not, without a warrant, enter a dwelling place to apprehend a person unless

(a) a resident of the dwelling place consents; or

(b) section 92 applies.

Entry in Dwelling Place

Definition: "justice"91.(1) In this section, "justice" means justice of the peace or territorial judge.

Warrant to enter dwelling place(2) A justice may issue a warrant authorizing a peace officer to enter a dwelling place described in the warrant for the purposes of apprehending a person identified or identifiable by the warrant if the justice is satisfied by information on oath or affirmation that there are reasonable grounds to believe that

(a) the peace officer is authorized pursuant to this Act to apprehend the person; and

(b) the person to be apprehended is or will be present in the dwelling place.

Terms and conditions(3) A justice who issues a warrant under subsection (2) may include in the warrant any terms and conditions that he or she considers advisable to ensure that the entry into the dwelling place is reasonable in the circumstances.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.90', 0, 'nt-mental-health-act'),
('ntmha-90-1', 'NWT Mental Health Act — s.90 Duties on apprehension', 'Information submitted by telephone(4) If a peace officer believes that it would be impracticable in the circumstances to appear personally before a justice to make an application for a warrant under subsection (2), the warrant may be issued on information submitted by telephone or other means of telecommunication.

Expiration of authority(5) The authority under a warrant issued under subsection (2) expires at the end of the seventh day after the warrant is issued.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.90', 1, 'nt-mental-health-act'),
('ntmha-92-0', 'NWT Mental Health Act — s.92 Authority to enter dwelling place without warrant', '1) A peace officer may, without a warrant, enter a dwelling place for the purpose of apprehending a person if

(a) the peace officer is authorized pursuant to this Act to apprehend the person;

(b) the peace officer has reasonable grounds to believe that the person to be apprehended is or will be present in the dwelling place; and

(c) by reason of exigent circumstances it would be impracticable to obtain a warrant.

Exigent circumstances(2) For the purposes of section (1), exigent circumstances include circumstances in which the peace officer has reasonable grounds to suspect that entry into the dwelling place is necessary to prevent imminent bodily harm or death to any person.

Prior announcement93.A peace officer who enters a dwelling place under the authority of a warrant issued under subsection 91(2), or under the authority of subsection 92(1), may not enter the dwelling place without prior announcement unless he or she has, immediately before entering the dwelling place, reasonable grounds to suspect that prior announcement of the entry would expose the peace officer or any person to imminent bodily harm or death.

Other Authorized Persons

Powers and duties94.A person, other than a peace officer, who is authorized under this Act to convey a person to a designated facility or other location

(a) may take reasonable measures, including the use of physical restraint, for the conveyance of the person;

(b) shall, as soon as practicable, convey the person to the facility or other location;

(c) shall convey the person by the least intrusive means possible without compromising the safety of the person or the public; and

(d) shall remain with the person or arrange for a peace officer to do so until a designated facility or other location, or an authorized person, accepts custody of the person being conveyed.

Control of Patient', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.92', 0, 'nt-mental-health-act'),
('ntmha-95-0', 'NWT Mental Health Act — s.95 Scope of authority', '1) The authority under this Act to control a person is authority to control the person, without his or her consent, to the extent necessary to prevent bodily harm to the person or to another person by the minimal use of force, mechanical means or medication as is reasonable, having regard to the physical and mental condition of the person.

Restriction(2) The reference in subsection (1) to authority to control a person by medication must not be construed as authorizing a person to administer medication unless he or she is otherwise authorized to do so.

Patient Information', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.95', 0, 'nt-mental-health-act'),
('ntmha-96-0', 'NWT Mental Health Act — s.96 Responsibility for record', '1) The director of a designated facility is responsible for maintaining a record of the diagnostic and treatment services provided to each person detained in the facility.

Transfer of record(2) Notwithstanding subsections 43(3) and 44(3) of the Health Information Act, where a patient is transferred under subsection 23(1) or 24(1) of this Act to another facility, the director of the designated facility from which the patient is transferred shall, as soon as possible, forward to the receiving facility a copy of the record of the diagnostic and treatment services provided to the patient.

Definition: "personal health information"97.(1) For the purposes of this section, "personal health information" has the meaning assigned by subsection 1(1) of the Health Information Act.

Disclosure of personal health information(2) The director of a designated facility where a patient is admitted, or the attending medical practitioner of the patient, may disclose personal health information relating to the patient to

(a) the Public Trustee, if the personal health information is, in the opinion of the person making the disclosure, relevant to

(i) the making of a trusteeship order in respect of the patient under the Guardianship and Trusteeship Act, or

(ii) the role of the Public Trustee when a certificate of mental incompetence in respect of the patient is issued under this Act; or

(b) the Public Guardian under the Guardianship and Trusteeship Act, if the personal health information is, in the opinion of the person making the disclosure, relevant to the making of a guardianship order in respect of the patient under that Act.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.96', 0, 'nt-mental-health-act'),
('ntmha-98-0', 'NWT Mental Health Act — s.98 Opinion regarding harm', '1) If two medical practitioners are of the opinion that disclosure of information in a health record, or in a specified part of a health record, of a person who is or has been a voluntary patient or an involuntary patient, is likely to result in a risk of serious harm to the health or safety of the person or another person, the medical practitioners may add a written notice of that opinion to the health record.

Exception to authorized disclosure(2) Notwithstanding this Act and the Health Information Act, a person who is authorized under an enactment to disclose information in a record referred to in subsection (1) shall take into consideration a notice referred to in that subsection when deciding whether or not to disclose the record or part.

Exception to required disclosure(3) Notwithstanding this Act and the Health Information Act, a person who is required under an enactment or under a subpoena, order, direction, notice or similar requirement to disclose information in a record referred to in subsection (1) shall, subject to subsection (4), refuse to disclose information that is subject to a notice referred to in subsection (1).

Court order(4) On application, a court before which a matter may be at issue, or the Supreme Court, may order disclosure of information that is withheld under subsection (3).

Agreements

Services in NWT, province or territory99.The Minister may, on behalf of the Government of the Northwest Territories, enter into agreements with the Government of Canada or the government of a province or territory for the reception, care, observation, examination, assessment, treatment or detention

(a) in a designated facility of persons suffering from a mental disorder; or

(b) in a hospital or other facility in a province or another territory of persons suffering from a mental disorder.

Designated Facilities

Standards100.A designated facility must conform with standards established or adopted under this Act.

Limitation of Liability

Immunity101.No action or proceeding lies or may be commenced against the Minister, the director of a designated facility or other health facility, a health professional, a member of the Review Board or any other person or body for anything done or not done in good faith in the exercise of powers or the performance of duties or functions under this Act, the regulations or a community treatment plan.

Validity of Certificate

Irregularity, informality, insufficiency102.A certificate issued under this Act must not be held invalid by reason only of an irregularity, informality or insufficiency in it.

Offences and Punishment', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.98', 0, 'nt-mental-health-act'),
('ntmha-98-1', 'NWT Mental Health Act — s.98 Opinion regarding harm', 'Abuse prohibited103.Subject to this Act and to other exceptions under the law, no person involved in the care, observation, examination, assessment or treatment of a person under this Act, and no person involved in the detention or control of a person for those purposes, shall subject the person to any act that physically, mentally or emotionally injures, damages, causes undue discomfort or fear or takes unfair advantage of the person.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.98', 1, 'nt-mental-health-act'),
('ntmha-104-0', 'NWT Mental Health Act — s.104 Offences and punishment', '1) A person who contravenes or fails to comply with this Act or the regulations is guilty of an offence punishable on summary conviction and is liable to a fine not exceeding $2,000.

Limitation period(2) A prosecution for an offence under this Act or the regulations may not be commenced more than two years after the day the alleged offence was committed.

Review of Act', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.104', 0, 'nt-mental-health-act'),
('ntmha-105-0', 'NWT Mental Health Act — s.105 Mandatory review', '1) Within five years after this section comes into force, and every five years after that, the Legislative Assembly or one of its committees shall commence a comprehensive review of the provisions and operation of this Act, and any other related legislation, policies, guidelines, or directives as the Legislative Assembly or the committee considers appropriate.

Scope of review(2) The review must include an examination of the administration and implementation of this Act and the effectiveness of its provisions, and may include recommendations for changes to this Act.

Regulations', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.105', 0, 'nt-mental-health-act'),
('ntmha-106-0', 'NWT Mental Health Act — s.106 Regulations', '1) The Commissioner, on the recommendation of the Minister, may make regulations

(a) designating facilities for the purpose of the definition "designated facility" in subsection 1(1);

(b) prescribing persons or classes of persons as health professionals for the purpose of the definition "health professional" in subsection 1(1) and persons or classes of persons as peace officers for the purpose of the definition "peace officer" in subsection 1(1);

(c) defining any word or expression used but not defined in this Act;

(d) defining "attending medical practitioner" and respecting the designation of other medical practitioners to act on behalf of an attending medical practitioner;

(e) authorizing and respecting the delegation to a person by a director of a facility of any of the director’s powers, duties or functions under this Act or the regulations, or the designation of a person by the director of a facility to exercise any of the powers or perform any of the duties or functions of the director under this Act or the regulations;

(f) respecting patient rights;

(g) prescribing information for the purposes of paragraph 8(1)(f);

(h) prescribing reasonable limits for the purposes of subsection 8(3) and respecting notice of prescribed limits;

(i) respecting examinations of persons for the purpose of issuing certificates of involuntary assessment;

(j) respecting the apprehension, conveyance, detention and control of persons under this Act;

(k) respecting the authorization of persons, other than peace officers, who may, under this Act, convey persons to health facilities or other locations;

(l) authorizing and respecting the temporary detention of a person, pending or during conveyance of the person pursuant to authority under this Act, at a location other than the facility to which conveyance is otherwise authorized;

(m) respecting the assessment of persons for the purposes of this Act;

(n) respecting care for and observation, examination and treatment of persons for the purposes of this Act;

(o) authorizing and respecting the extension, in specified circumstances, of the time period specified in subsection 12(3);

(p) authorizing locations, for the purpose of subsection 15(2), where persons may be detained pending admission to a designated facility and respecting those locations;

(q) respecting agreements relating to the transfer of patients;

(r) respecting agreements with other jurisdictions in respect of the admission of patients to designated facilities;

(s) requiring and respecting notification to the Minister or his or her designate in respect of the transfer of patients to psychiatric facilities or hospitals outside the Northwest Territories;

(t) respecting assisted community treatment certificates, including the process for issuing them, and respecting the amendment and renewal of assisted community treatment certificates;

(u) respecting community treatment plans and the amendment and renewal of community treatment plans;', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.106', 0, 'nt-mental-health-act'),
('ntmha-106-1', 'NWT Mental Health Act — s.106 Regulations', '(v) respecting designations under subsection 41(2) of medical practitioners who are responsible for the general supervision and management of community treatment plans;

(w) respecting designations under subsection 42(2) of persons to act in the place of health professionals or other persons;

(x) respecting the requirement for notice under subsection 45(1);

(y) authorizing and respecting the extension, in specified circumstances, of the time period specified in subsection 52(3);

(z) respecting the filing of certificates of involuntary assessment for the purpose of subsection 54(2);

(z.1) specifying the Minister’s designate for the purpose of section 56;

(z.2) respecting the registry referred to in subsection 56(2);

(z.3) respecting the requirement under subsection 57(1) to provide copies of certificates to specified persons and respecting exceptions to the requirement, including exceptions for the purpose of protecting privacy interests of a patient;

(z.4) respecting designations by patients of persons for the purposes of subparagraphs 57(1)(b)(ii) and 58(c)(i), and conditions for making designations, including consent by a person who is designated;

(z.5) respecting exceptions to subsections 57(2), (3) and (4), including exceptions for the purpose of protecting privacy interests of a patient;

(z.6) respecting the requirement under section 58 to provide a copy of a designation of a substitute decision maker to specified persons and respecting exceptions to the requirement, including exceptions for the purpose of protecting privacy interests of a patient;

(z.7) respecting the requirement under section 59 to provide information to patients, substitute decision makers and other specified persons;

(z.8) establishing or respecting the establishment of the Review Board for the purpose of subsection 60(1);

(z.9) respecting the Review Board, including

(i) the composition of the Review Board and the appointment of members to the Review Board,

(ii) duties of and reporting requirements by the Review Board and its members, and

(iii) remuneration for and expenses of Review Board members;

(z.10) respecting applications to the Review Board, including their form and content;

(z.11) respecting hearings by review panels, including rules of procedure for the conduct of hearings;

(z.12) respecting conflict of interest guidelines for members of review panels;

(z.13) requiring reviews by a review panel, without application by a party, in respect of specified matters in specified circumstances;

(z.14) prescribing, for the purposes of paragraph 66(1)(h), matters in respect of which applications for orders may be made to the Review Board;

(z.15) prescribing a time period for the purpose of paragraph 70(1)(a);

(z.16) prescribing exceptions for the purposes of subsection 77(2);

(z.17) respecting the issue, on information submitted by telephone or other means of telecommunication, of warrants to enter dwelling places;', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.106', 1, 'nt-mental-health-act'),
('ntmha-106-2', 'NWT Mental Health Act — s.106 Regulations', '(z.18) respecting transportation arrangements for persons and payment for transportation for the purposes of section 86, including the development of Government policies in respect of these matters;

(z.19) respecting authorized persons referred to in paragraphs 90(1)(d) and 94(d);

(z.20) respecting applications under subsection 98(4);

(z.21) establishing requirements, guidelines or standards in respect of designated facilities or respecting the establishment by the Minister of guidelines or a code of rules or standards in respect of designated facilities;

(z.22) respecting the enforcement of, compliance with and monitoring of compliance with requirements, guidelines, rules or standards established or adopted under this Act;

(z.23) establishing and respecting notice requirements for the purposes of this Act;

(z.24) respecting the service of documents for the purposes of this Act;

(z.25) respecting the charging of fees;

(z.26) respecting forms for the purposes of this Act;

(z.27) respecting information that must be included in certificates issued under this Act;

(z.28) prescribing any other matter or thing that by this Act may or is to be prescribed; and

(z.29) respecting any other matter the Commissioner considers necessary or advisable for carrying out the purposes and provisions of this Act.

Adoption of code of rules or standards(2) Where a code of rules or standards in respect of mental health facilities has been established by an association, person or body of persons and is available in written form, the Commissioner, on the recommendation of the Minister, may, by regulation, adopt the code as established, or as amended from time to time, and upon adoption the code is in force, either in whole or in part, or with such variations as may be specified in the regulations.

TRANSITIONAL

Definition: "former Act"107.(1) In this section, "former Act" means the Mental Health Act, R.S.N.W.T. 1988, c.M-10.

Transition from former Act(2) On the coming into force of this section,

(a) subsections 8(1) and (2) of the former Act continue in effect to authorize, in respect of a person who is subject to an order made under subsection 8(1) of that Act, the detention and examination of the person under this Act for the purpose of determining whether a certificate of involuntary assessment of the person should be issued;

(b) if an order authorizing a psychiatric assessment of a person, issued under subsection 9(6) of the former Act, is in effect, the order is deemed to be a certificate of involuntary assessment and subsections 10(3) and (4) of this Act apply in respect of the order;

(c) subsections 12(2) and (3) of this Act apply in respect of a person taken into custody by a peace officer under subsection 11(1) of the former Act;', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.106', 2, 'nt-mental-health-act'),
('ntmha-106-3', 'NWT Mental Health Act — s.106 Regulations', '(d) an application to admit a person as an involuntary patient, made under paragraph 13(h) or 14(c) of the former Act, is deemed to be a certificate of involuntary assessment under this Act;

(e) an examination of an application referred to in subsection 16(1) of the former Act is suspended, and subsection 10(3) of this Act applies pending an involuntary psychiatric assessment under this Act of each person detained in a designated facility who was the subject of an application suspended under this paragraph;

(f) a certificate of involuntary admission issued under paragraph 16(2)(c) of the former Act is deemed to be a certificate of involuntary admission under this Act;

(g) a certificate of transfer issued under subsection 19(1) of the former Act is deemed to be a certificate issued under subsection 24(1) of this Act;

(h) a finding of mental incompetence made in the prescribed form under paragraph 19.1(3)(a) of the former Act is deemed to be a treatment decision certificate issued under this Act;

(i) a prescribed form in respect of a substitute consent giver, that was completed under paragraph 19.2(7)(a) of the former Act, is deemed to be a written designation of a substitute decision maker under subsection 30(2) of this Act;

(j) a certificate of renewal completed under subsection 23(1) of the former Act is deemed to be a renewal certificate issued under this Act;

(k) a person detained in a designated facility under the authority of section 23.3 of the former Act is deemed under this Act to be detained under a renewal certificate for a further period not exceeding 72 hours, pending an involuntary psychiatric assessment under subsection 17(1) of this Act;

(l) an order made under paragraph 23.4(6)(a) of the former Act is deemed to be a renewal certificate issued under this Act;

(m) if a hearing has commenced on an application to the Supreme Court for a review under subsection 26(1), 26.1(1) or 26.1(2) of the former Act, the hearing may continue if the Court determines that the matter under consideration relates to a determination that could be made by a review panel under this Act, or by a court on a review of a matter relating to this Act; and

(n) a certificate of mental incompetence issued under paragraph 51(2)(a) of the former Act is deemed to be a certificate of mental incompetence issued under this Act.

CONSEQUENTIAL AMENDMENTS

Property Assessment and Taxation Act108.Subsection 74(2) of the Property Assessment and Taxation Act is amended by repealing paragraph (c) and substituting the following:

(c) used by a designated facility as defined in subsection 1(1) of the Mental Health Act;

REPEAL

Mental Health Act109.The Mental Health Act, R.S.N.W.T. 1988, c.M-10 is repealed.

COMMENCEMENT', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.106', 3, 'nt-mental-health-act'),
('ntmha-106-4', 'NWT Mental Health Act — s.106 Regulations', 'Coming into force110.This Act or any provision of this Act comes into force on a day or days to be fixed by order of the Commissioner.', 'Mental Health Act SNWT 2015 c.26 (NWT Dept. of Justice consolidation via OpenNWT — unofficial copy) — NWT statute', 'https://laws.opennwt.ca/legislation/mental-health-act-snwt-2015-c26/', 'en', 'corpus', 's.106', 4, 'nt-mental-health-act');


-- Yukon Mental Health Act guides — Capability & Consent Board + involuntary-admission process (Law Society of Yukon) — generated by scripts/ingest_legal.py
-- (ytmha config). Statute/page sections; nav chrome, citation
-- tails and license furniture stripped. Delete+insert so regeneration
-- is clean; embeddings refill via the corpus backfill.

update public.portal_knowledge_sources
  set status = 'active', ingested_at = now(), updated_at = now()
  where key = 'yukon-mha-guides';

delete from public.portal_knowledge where source_key = 'yukon-mha-guides';

insert into public.portal_knowledge
  (slug, title, body, source_label, source_url, lang, kind, section_ref, chunk_index, source_key) values
('ytmha-1-0', 'Yukon Mental Health Act guide', 'Capability & Consent Board It''s all about HUMAN RIGHTS & DIGNITY

The Capability and Consent Board is a review board created by the Yukon government through the Care Consent Act. It reviews matters under the Mental Health Act and the Care Consent Act. Board members include community members, lawyers, physicians and other care providers. A panel of three Board members is required to hold a review..

MENTAL HEALTH ACT preamble recognizes.... the justice of special provision for persons suffering from mental disorder the right to treatment the cultural, ethnic, and religious diversity of the Yukon care and treatment of persons suffering from mental disorder should be provided in the least restrictive and least intrusive manner the civil and human rights of persons suffering from mental disorder must be protected

The Board has authority to deal with the following matters:

Mental Health Act · Review of an involuntary admission · Review of a renewal of involuntary admissions · Review of an application to transfer an involuntary patient to a hospital outside of the Yukon · Review of a certificate related to involuntary admission · Review of a certificate of return · Consideration of whether to authorize specified treatments in addition to substitute consent · Consideration of whether to withhold all or part of the patient''s record

Care Consent Act · Review of a decision that a person is incapable (or capable) to consent to health care, admission to a care facility or personal assistance services · Review of a last resort substitute decision made by care providers to major health care or admission to a care facility · Review of a care providers'' choice of a substitute decision-maker · Review of a substitute decision-maker''s decision regarding major health care or admission to a care facility · Review of a certificate of need for financial protection · Choice of a substitute decision-maker where equally-ranked decision-makers cannot agree on the care decision · Consideration of a request from a substitute decision maker for directions regarding wishes

What is a "mental disorder"? "A mental disorder defined as a substantial disorder of thought, mood, perception, orientation and/or memory which grossly impaired their judgment, behaviour, capacity to recognize reality and/or ability to meeting the ordinary demands of life."

THE MENTAL HEALTH ACT CAN BE INVOKED IN FOUR WAYS:

· They are being seen by a physician as a patient, are brought to a physician, nursing station or hospital by family or friend, and a Recommendation for Psychiatric Assessment is done by a nurse or physician

5(1) A physician who has examined a person may recommend involuntary psychiatric assessment of the person if at least one of the following conditions applies:', 'Yukon Mental Health Act guides — Capability & Consent Board + involuntary-admission process (Law Society of Yukon)', 'https://lawsocietyyukon.com/resources/', 'en', 'corpus', 's.1', 0, 'yukon-mha-guides'),
('ytmha-1-1', 'Yukon Mental Health Act guide', '(a) The physician believes on reasonable grounds that the person as a result of a mental disorder

(i) is threatening or attempting to cause bodily harm to themselves or has recently done so, (ii) is behaving violently towards another person or has recently done so, or (iii)is causing another person to fear bodily harm or has recently done so, and the physician

believes that the person as a result of the mental disorder is likely to cause serious bodily harm to themselves or to another person;

· The Yukon Territorial Court orders a person to be taken to Whitehorse General Hospital for Assessment

. 6(1) Any person who reasonably believes that another person suffers from a mental disorder may make a written statement under oath or affirmation before a judge requesting an order for an involuntary examination of the other person by a physician and setting out the reasons for the request.

(2) The judge who receives a statement under subsection (1) shall consider the statement

and, if the judge considers it desirable to do so, hear and consider without notice the allegations of the person who made the statement and the evidence of any witnesses.

(3) The judge may issue an order for the involuntary examination by a physician of the person

alleged to be mentally disordered if the judge believes on reasonable grounds that the person will not consent to an examination by a physician and that at least one of the following conditions applies (a) As a result of a mental disorder the person,

(i) is threatening or attempting to cause bodily harm to themselves, or has recently done so, (ii) is behaving violently towards another person, or has recently done so, or (iii) is causing another person to fear bodily harm, or has recently done so, and the person is

likely to cause serious bodily harm to themselves or to another person; or (b) As a result of a mental disorder, the person shows or has recently shown a lack of ability to

care for themselves and is likely to suffer impending serious physical impairment.

(4) If the judge considers that the criteria set out in subsection (3) have not been established,

the judge shall so endorse the statement made under subsection (1).

(5) An order under subsection (3) for the involuntary examination of a person by a physician

shall direct a peace officer or other individual named in the order to take the person named in the order into custody and take that person immediately to the health facility or other place set out in the order where the person may be detained for involuntary examination.', 'Yukon Mental Health Act guides — Capability & Consent Board + involuntary-admission process (Law Society of Yukon)', 'https://lawsocietyyukon.com/resources/', 'en', 'corpus', 's.1', 1, 'yukon-mha-guides'),
('ytmha-1-2', 'Yukon Mental Health Act guide', '(6) An order under subsection (3) is valid until the end of the sixth day after the day it was

made.

OR

7(1) A judge may issue an order for the involuntary examination by a physician of a person appearing before the judge as a result of being charged with an offence against a provision of an Act or regulation of the Yukon if the judge has reasonable grounds to believe that the person is suffering from a mental disorder and will not consent to an examination by a physician and that at least one of the conditions mentioned in subsection 6(3) applies.

(2) An order under subsection (1) shall direct a peace officer or other individual named in the order to take the person to the health facility or other place set out in the order where the person may be detained for involuntary examination.

(3) The results of an examination under the order shall be communicated in writing to the judge immediately on completion. S.Y. 1989- 90, c.28, s.7.

· The RCMP determine that a person may be suffering from a mental disorder

8(1) A peace officer may take a person into custody if at least one of the following conditions applies

(a) The peace officer believes on reasonable grounds that the person as a result of a mental disorder

(i) is threatening or attempting to cause bodily harm to themselves or has recently done

so,

(ii) is behaving violently towards another person or has recently done so, or (iii)is causing another person to fear bodily harm or has recently done so, and the peace

officer further believes on reasonable grounds that the person as a result of the mental disorder is likely to cause serious bodily harm to themselves or to another person; or (b) The peace officer believes on reasonable grounds that the person as a result of the mental disorder shows or has recently shown a lack of ability to care for themselves and the peace officer further believes on reasonable grounds that the person as a result of the mental disorder is likely to suffer impending serious physical impairment. (2) A peace officer who has taken someone into custody pursuant to subsection (1), shall immediately take that person to a physician or a health facility and shall

· Upon Arrival at Whitehorse General Hospital a physician completes a "Form 4  Recommendation for Psychiatric Assessment" which provides authority for the hospital to detain the person against their will, and to provide treatment as necessary for up to 24 hours.

INVOLUNTARY ADMISSION', 'Yukon Mental Health Act guides — Capability & Consent Board + involuntary-admission process (Law Society of Yukon)', 'https://lawsocietyyukon.com/resources/', 'en', 'corpus', 's.1', 2, 'yukon-mha-guides'),
('ytmha-1-3', 'Yukon Mental Health Act guide', '· Within 24 hours the person is assessed and if two physicians determine the criteria Involuntary Admission has been met, the person is advised of their Rights and detained as an Involuntary Patient for up to 21 days.

13(1) The physicians who have examined a person pursuant to a recommendation and who have assessed the person''s mental condition may admit the person as an involuntary patient of the hospital by each completing and filing with the person in charge of the hospital a certificate of involuntary admission in the prescribed form if the physicians believe on reasonable grounds

(a) that the person is suffering from a mental disorder that, unless the person remains in the custody of a hospital, is likely to result in

(i)serious bodily harm to the person or to another person, or (ii) the person''s impending serious mental or physical impairment; and

(b) that the person is not suitable for admission as a voluntary patient.

Patient arrives at the hospital or at

a community health centre.

Form 3 - RCMP

Form 2 - Judge''s Order to

Apprehend

Involuntary Admission under the Mental Health Act

Change of Status - Form 4 or 5

Form 4  Doctor Form 5  Nurse

Change of Status - Form 7

24 hours / WGH

2 x Form 7 - Diagnosis - Harm - Why not

Voluntary?

Change of Status - Form 12

Involuntary Admission

Board upholds/ does not uphold

Involuntary Admission

7 days Waiver or Hearing

Renewal 2 x Form 11

21 days Admission', 'Yukon Mental Health Act guides — Capability & Consent Board + involuntary-admission process (Law Society of Yukon)', 'https://lawsocietyyukon.com/resources/', 'en', 'corpus', 's.1', 3, 'yukon-mha-guides');

