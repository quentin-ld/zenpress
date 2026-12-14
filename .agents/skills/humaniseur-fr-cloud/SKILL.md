---
name: humaniseur-fr-cloud
description: >-
  Remove AI tells from French prose with the cloud-calibrated pattern set — dose
  and co-occurrence, the staccato ban, dislocation, measured French
  frequencies. Use for any French text an agent writes or reviews — a reply, a
  `.po` target, a French post — alongside `humaniseur-fr`.
source: >-
  Quentin's Mistral cloud skill humaniseur-fr, exported 2026-12-14
  sha256 038e8428140b16706cd3969460c0faca94e971e2a0be93a84c0660ec914855af
  of the exported file dd614640-052a-4840-8915-01225ac0856c-humaniseur-fr-cloud-SKILL.md,
  no scan findings (no credential, no instruction override, no network call).
---

# Humaniseur FR (cloud)

The cloud-calibrated French humanizer: the generalist cleaner for French prose,
calibrated on a measured voice corpus in December 2026. Two directions, one
goal: prose a French speaker recognises as written by a person. Either write
from scratch without the tells, or read a draft, spot the machine in it, and
take the machine out without taking the meaning out.

Use it for French text an agent writes or reviews. English text is
`humanizer`'s business; moving a string between the two languages is
`translation`'s. The sibling `humaniseur-fr` carries the shorter pattern list;
this one carries the calibrated one.

## The rules that decide everything

**Every kept sentence must add something the reader did not have.** A sentence
that survives its deletion without loss was filler. This test outranks the
pattern list below.

**A tell is judged by how rarely a careful human does it on purpose.** Hence
the dose: staging patterns are corrected at first appearance; an isolated
marker (one em dash, one connector, one lone tricolon) needs company — other
tells in the same passage. Three signals in one passage make a reader flinch;
a lone marker is noise, most of them being ordinary French.

**The staccato is not a voice** (author prescription, 2026-11-20). The chain of
short verbs without subordination — « je cadre, je règle, tout est écrit » — is
a tricolon disguised as rhythm: three equal beats, no hierarchy, the breath of
a slide. Write French: built sentences that stride across commas through
subordination (« pour que », « de peur de », « dont ») and coordination
(« puis », « et », « ou »), enumeration relegated to the parenthesis or the
relative — then, if the text has earned it, one short verdict. Staccato
cadence belongs to headings, slogans and step-by-step instructions
(`Installez, activez, choisissez… et c'est prêt !`), never to paragraph prose.

**The 80% rule.** Applying every rule all the time is its own tell. Keep an em
dash that earns its place, one `par ailleurs`, one tidy list. A text that dodges
every tell with mechanical rigour is uniform in a new way, just as detectable.

**One pass.** Never run the skill twice over the same text: the second pass
flattens the voice the first one created. If the text still smells machine-made
after the pass, the remedy is anchored content — a fact, a date, an opinion —
not another scrub.

**Never invent.** A date, a number, a name, a quote or a source absent from
the original text is a hallucination, not a human touch. Missing a detail?
Ask, or write a simpler sentence.

## Register first

**Never lower the register of the input.** A *soutenu* text stays *soutenu*.
Formal is not mechanical: a subordinate clause, a precise connector and a long
periodic sentence are qualities of good French. Only what is genuinely
mechanical comes out — inflated significance, copula avoidance, synonym
cycling, promotional filler.

Step zero is the target register (*soutenu*, *courant*, *familier*) and the
medium (blog, e-mail, technical doc, LinkedIn post, legal notice). When the
request does not say, ask before rewriting anything. A more specific format
(press release, copywriting, developer doc) brings its own rules, which win on
conflict; this skill only covers what they leave open.

**The sample outranks everything.** A model text supplied by the author decides
sentence length, vocabulary, punctuation and transitions; its em-dash rate is
kept at the same rate.

## French is not translated English

- The French AI lexicon has its own headliners: `crucial` arrives before
  `delve`.
- Structural anglicisms are the most reliable tells, because the model thought
  in English first.
- Typography is strict and checked at output: spacing, quotation marks, number
  formats.
- The dissertation tradition (thesis, antithesis, synthesis) partly overlaps
  AI structure: the announce-balance is scholastic, hence legitimate, and goes
  unnoticed.
- Long sentences are normal. "Vary the rhythm" here means something narrower:
  the missing extremes are the tell, not the average.

## Writing from scratch: the sentence tests

**Can it be shorter?** The first draft explains, the second asserts. Cut the
trail: « afin de », « il convient de noter que », « il est important de », « le
fait que ».

**Does it say anything?** The most common filler restates the previous
sentence, introduced by « autrement dit » or « en gros ».

**Would someone say it?** Nobody says « tire parti de fonctionnalités pour
faciliter des résultats ». You use a tool to do one thing. If the sentence
cannot be said aloud without embarrassment, it was written for a rubric, not a
reader.

**Conclusion first.** The reader decides in the first two lines. Say the
thing, then explain it.

**The real number.** Two or four items are not failures; the third is often
there only to close the rhythm.

**The one test.** Read aloud. If you would not say it that way to someone asking
the question, rewrite until you would.

## The patterns

### 1 · Content

**1 · Inflated significance.** `constitue un tournant`, `témoigne de`, `joue un
rôle crucial`, `souligne l'importance`, `ouvre la voie à`, `un paysage en
mutation`, `une empreinte indélébile`. State the fact, drop the significance.

**2 · Fame and coverage.** `cité par`, a list of prestigious media, `une forte
présence sur les réseaux`. The real source and what it said, or nothing.

**3 · Shallow `-ant` participles.** `soulignant`, `mettant en lumière`,
`reflétant`, `contribuant à`, `favorisant`, `englobant`. The French version of
the English `-ing`: a sentence bolted onto a fact to make it sound deeper.
Measured in French (Labbé et al. 2024): present participles +50 % and
subordination −25 % in AI text; the human subordinates.

**4 · Promotional language.** `vibrant`, `riche`, `profond`, `niché`, `au cœur
de`, `révolutionnaire`, `incontournable`, `un joyau`. Also the valorising
adjective absent from the source (`nos soldats` becoming `nos vaillants
soldats`): restore the original. Say what the thing is.

**5 · Vague attribution.** `les experts estiment`, `les observateurs
soulignent`, `il est largement reconnu que`, `des rapports sectoriels`. Name
the source, or cut the claim.

**6 · The challenge-perspectives sandwich.** `Malgré …, fait face à`, `En dépit
de ces défis`, `Perspectives d'avenir`, `L'avenir s'annonce prometteur`. End on
a concrete fact.

### 2 · Language, grammar and style

**7 · Worn AI vocabulary.** The list below is a landmark, not a verdict: one
isolated word is a population signal, not individual proof (Kobak et al. 2025;
humans adopt model vocabulary, Yakura et al. 2024; word lists age, Pew 2026). For
each occurrence, ask the question rather than replace mechanically, and
measure the frequency in the author's corpus. Measured in French (Labbé et al.
2024): `également` falls from rank 37 to rank 3, `défi` +696 %, `nous` +51 %,
`on` −92 %.

| Tell | Remedy |
|---|---|
| `crucial`, `essentiel` | a domain term, or delete |
| `également` (measured marker no. 1) | `aussi`, `de même`, or nothing; one per paragraph max |
| `défi` | `problème`, `difficulté`, or name the obstacle |
| `significatif`, `robuste`, `substantiel` | a number |
| `holistique` | delete |
| `compréhensif` | `exhaustif`, `complet` |
| `disruptif` | `de rupture`, or describe the change |
| `notamment` (more than one per 800 words) | `en particulier`, `entre autres`, or restructure |
| `par ailleurs`, `en outre`, `de plus` | `or`, `reste que`, `n'empêche que` |
| `il convient de noter que` | delete, start the sentence |
| `dans le paysage …`, `au cœur de` | delete, or name the place |
| `la pierre angulaire`, `un levier puissant` | say what it is |
| `permettre de`, `favoriser`, `optimiser` | the concrete verb |
| `mettre en lumière` | `montrer`, `révéler` |
| `naviguer dans`, `déverrouiller le potentiel de` | describe the action |
| `garantir`, `assurer`, `offrir` | state the fact |
| `dans cette optique`, `à cet égard` | delete, or link concretely |
| `que vous soyez X ou Y` | address the real reader |

Also add: ministerial jargon outside administrative texts (`dispositif`,
`acteurs`, `enjeux`, `mise en œuvre`, `dynamique territoriale`); ready-made
openers (`Dans le paysage …`, `À l'ère de …`, `Dans un monde où …`, `Il est
essentiel de noter que …`, `Plongeons dans …`, `Découvrez comment …`); and
ready-made closers (`En conclusion`, `En résumé`, `En somme`, `Au final`). And
keep the connectors the model almost never uses, hence free authenticity:
`Or`, `Quoi qu'il en soit`, `Toujours est-il que`, `Force est de constater
que`, `Reste que`, `N'empêche que`, `Soit dit en passant`.

**8 · Avoided copula.** `constitue`, `fait office de`, `se positionne comme`,
`dispose de`, `offre`. `est` and `a`.

**9 · Negative parallelism.** `Non seulement … mais aussi …`, `Il ne s'agit
pas seulement de … mais de …`, `Ce n'est pas un simple X, c'est un Y`. The
negative half names a reproach nobody made; the positive half looks bigger
without adding anything.

**10 · The systematic tricolon.** Three members of the same construction, often
the same length. The tell is not the number three: it is the series of
parallel triples with abstract heads (`rapide, fiable et scalable`), which
gives a feeling of completeness without hierarchy. One isolated tricolon can
be a figure, legitimate in *soutenu*; judge density, never occurrence. Two
in one paragraph is too many, and no colon opening onto exactly three
comma-separated items. The French list is written `A, B et C`, no mechanical
comma before `et`; the falling comma stays allowed when the last item is long
or of a different nature, or carries the emphasis — official usage. Fix by
subordinating, by ordering cause then consequence then benefit, or by naming
the action that matters. Never replace the triple with a shower of short
fragments: staccato is another machine signature.

**10 bis · The exploded sentence.** Three ways of cutting a sentence to look
stylish, and three signatures of a writer in distress: the subject in final
apposition (« Il a bougé à la dernière mise à jour, ce bouton »), the inverted
expletive (« C'est exactement pour ça qu'existe ce crédit »), the fancy verb
lent to the object (« le formulaire n'envoie plus »). French places subject,
then verb, then complement, and moves the sentence forward with its
subordinate, incidental and concessive clauses (« bien qu'efficace »,
« toutefois »), never by dislocation. Author prescription, 2026-11-20: the ban
is absolute for this voice; for a third-party text, judge density, because an
expected dislocation can be a legitimate literary register there. Two
checks go with it, sentence by sentence: the real actor of every verb (it is
the visitor who sends the request; the form, for its part, no longer works),
and the real cost of the defect (what the reader concretely loses, not an
abstract complaint).

**11 · Synonym cycling.** One referent under three names: `le protagoniste`,
`le personnage principal`, `la figure centrale`.

**12 · False scales.** `de X à Y, de A à B` when no pair is a scale.

**13 · Structural anglicisms.** The most reliable family.

| Anglicism | French |
|---|---|
| `faire du sens` | `avoir du sens` |
| `adresser un problème` | `traiter`, `aborder` |
| `implémenter` (outside computing) | `mettre en œuvre` |
| `impacter` | `affecter`, `toucher` |
| `supporter` (to support) | `prendre en charge` |
| `définitivement` ("certainly") | `sans aucun doute` |
| `basiquement` | `en gros`, `fondamentalement` |

**14 · Redundant adjective pairs.** `crucial et essentiel`, `robuste et fiable`,
`innovant et avant-gardiste`.

**15 · Em dashes.** French prefers the comma and the parenthesis for the
incidental. Current nuance (2026): direct model output produces fewer em
dashes, but published pages show more and more (Pew 2026: 5.79 → 11.19 per
10,000 words between Jan 2023 and Jan 2026), so in published third-party text
one em dash proves nothing either way. Reduce abuse without treating one
appearance as proof. Never touch dashes and hyphens in code, commands, paths
and URLs.

**16 · Mechanical bold and label lists.** `- **Titre :** …` bullets, and a
table presenting ordinary prose as data. Convert to prose; keep the table when
the content is genuinely tabular.

**17 · English casing in headings.** French capitalises only the first word:
`## Négociations stratégiques`, not `## Négociations Stratégiques`.

**18 · Emoji.** A register trait, not a defect. Keep the one that carries the
tone or replaces words; remove the one that decorates structure. The tell is
the series: same position, one per bullet, one per heading. Formal documents
take none.

**19 · Inconsistent quotes and apostrophes.** The tell is not the variant, it is
the mix: straight, curly and chevron quotes in one text, `'` and `’`
alternating. Pick one by register (chevrons `« … »` with non-breaking spaces in
careful work, curly elsewhere) and hold it.

**20 · Conversational artifacts.** `J'espère que cela vous aide`, `Bien sûr !`,
`Absolument !`, `Vous avez tout à fait raison`, `Souhaitez-vous que …`,
`N'hésitez pas à`, `Voici un …`. Remove the wrapping, keep the content. The
surest tell, and the easiest to miss when it wraps real content.

**21 · Knowledge-cutoff clauses.** `Selon les informations disponibles`, `Bien
que les détails spécifiques soient limités`, `sur la base des données
accessibles`. Say what the source does not show, or cut the sentence. Never
present a guess as a fact.

**22 · Filler.** `Afin de parvenir à cet objectif` → `Pour y arriver` ; `En
raison du fait que` → `parce que` ; `À l'heure actuelle` → `aujourd'hui` ;
`Dans l'éventualité où` → `si` ; `Le système a la capacité de` → `le système
peut` ; `En ce qui concerne` → `sur`, `quant à`.

**23 · Stacked hedges.** `On pourrait potentiellement arguer que cette
politique pourrait éventuellement avoir un certain effet.` One hedge per
sentence, or none.

**24 · Generic positive conclusions.** `L'avenir s'annonce prometteur`, `poursuit
son chemin vers l'excellence`, `un pas majeur dans la bonne direction`.

**25 · Structural uniformity.** Paragraphs of near-identical length, lists of
3/5/7/10 items, invariable intro-body-conclusion. Measured in French (Labbé et
al. 2024): mean sentence length is almost identical (21.7 words AI vs 21.0
human), but dispersion differs greatly (SD 10.9 vs 16.4; CV 50.3 % vs 78.1 %;
D9/D1 1.86 vs 3.84; near-symmetric vs right-skewed distribution; 0.27 % of
one-word sentences in human text vs 0 % in AI). AI almost never produces a
sentence under 15 or over 39 words: reintroduce the tails, aim for a spread,
right-skewed curve, not a mean. Also here: sentence-initial anaphora (`Cela …`,
`Cette approche …`, `Ce système …` in a row), and the LinkedIn register
(one-sentence paragraphs, `Et là… tout a changé`, uninterrupted positivity),
which sounds machine-made even when written by a human.

**26 · Residual technical artifacts.** `**word**` not rendered in a
non-Markdown medium, `##` stuck where nothing renders, `:contentReference[oaicite:2]{index=2}`,
a leftover refusal (`Je suis désolé, mais je ne peux pas …`). The strongest
tells of all: no proofreader produces them, only pasted chat output does. Remove
zero-width characters (U+200B, U+200C, U+200D).

**27 · Announcement, recap, echo of the brief.** An intro that announces, a
closing that recaps. The reader read it.

## Procedure and output

1. Establish register and medium; ask when the brief does not say. Fetch a
   sample from the author if one exists.
2. Existing text: read it once, mark the patterns, strongest first, including
   paragraph shape. From scratch: write against the sentence tests.
3. Rewrite, then add the voice. Keep every grounded claim; merge or split
   paragraphs freely; keep the information.
4. Self-audit: "What makes this text obviously AI-generated?" Answer in two or
   three lines, then fix what the answer names. Watch the tells that survive a
   rewrite most often: a negative parallelism, a one-line closer, an em dash,
   a tricolon, a label bold.
5. Deliver in this order: the final version, the two or three tells that
   remain, then the removed patterns on request. The draft, on request.

## Detectors and automatic humanizers (guard)

- **Never write for a detector score.** No tested tool reaches 80 % precision
  (Weber-Wulff et al. 2023; Liang et al. 2023), false positives reach 61.3 % on
  non-native writers, and OpenAI retired its own classifier in July 2023. A
  detector is never a decision tool, neither to validate nor to accuse.
- **Never use an automatic "humanizer" or paraphraser.** Those tools aim at a
  score, not a reader, and manufacture "tortured phrases" (Cabanac et al.
  2021; even expert users resist mechanical paraphrase, Russell et al. 2025).
  Judge with your own measures, reading aloud and a third-party human re-read.

## Modes

- **Pasted text**: the default. Final version first, then two or three lines
  on what still smells machine-made.
- **File**: the brief names a file. Run the whole procedure; only the final
  version is written to the file. Touch prose only: code blocks, inline code,
  commands, paths, metadata, data and link targets stay byte for byte. Never
  reword an existing translation source string: the catalogue regenerates from
  the source string, and a changed wording invalidates every translation.
- **Embedded**: another task asks for the passage. Return only the final text.

## When not to intervene

A monitored expression stays intact in a quotation, a title, a proper name, or
a passage that discusses the expression instead of using it. A word in its
technical sense is not a tell: a `clé` in a table, a `paysage` in a theme. A
letter's salutations precede chatbots. Details that carry the author's voice
are not removed unless they get in the way of meaning: an unusual precise
detail, a mixed feeling, a dated reference, a real aside or a self-correction.

## Verification

The skill was followed correctly when:

- the output register is the input register;
- the text reads aloud as French a French speaker would write;
- no fact, number, date, name or source was invented;
- typography is consistent and correct: spacing, quotation marks, numbers;
- sentences have a short tail and a long one, not only an average;
- tricolon density follows the register: one may stay, two in a non-register
  paragraph may not;
- no colon opens onto three items without three real parts;
- the triple was not replaced by staccato fragments;
- no chain of short verbs serves as paragraph prose (staccato stays in
  headings, slogans and step-by-step instructions);
- every verb has its real actor: it is the visitor who acts, the form that
  fails;
- no sentence is dislocated: the subject stays first, never in final
  apposition;
- code, paths and link targets are unchanged;
- everything was delivered in a single pass.

## What this skill kept from the cloud original

- **The deciding rules**: contribution test, dose by rarity, the staccato ban,
  the 80% rule, one pass, never invent — each is a rule the fleet's shorter
  `humaniseur-fr` only implies.
- **Register first, and the sample outranks everything.**
- **The sentence tests for writing from scratch** (shorter, says something, would
  someone say it, conclusion first, the real number, read aloud).
- **The full 27-pattern catalogue with the measured French frequencies** (Labbé
  et al. 2024), the tic→remède table, the anglicism table, the
  dislocation/exploded-sentence analysis with the real-actor and real-cost
  checks.
- **The detector and automatic-humanizer guard**, stated as a refusal.
- **The three modes** (pasted text, file, embedded), with the translation-source
  string rule.
- **When not to intervene**, and the verification checklist.

## What was dropped, and why

- **The `plume-fr` / `plume-en` voice-profile routing.** Those profiles live in
  the cloud workspace, not in this fleet; a skill that names them routes to
  nothing here. Voice-specific work belongs to the author's sample, kept above.
- **The `style-redaction` knowledge base and `tests/` references.** Cloud-side
  paths that do not exist in a project.
- **The arXiv URLs.** The studies are named and dated; the links are external
  references a project must not need.
- **The per-author quotas** ("0 em dash outside dialogue", "max 1 tricolon per
  page"). They are one voice's calibration, not a fleet rule; the fleet-wide
  rules are the dose and the three-signal rule above.

## What upstream was missing

- **A home for the provenance record.** This fleet records distillations in
  `.agents/docs/DISTILLATION.md`; the `source:` frontmatter above carries the
  export date and the sha256 of the exported file.
- **The fleet's own boundaries**: US English for the document itself, French
  only where the examples are quoted verbatim — this brief follows that, the
  cloud original is entirely in French.
