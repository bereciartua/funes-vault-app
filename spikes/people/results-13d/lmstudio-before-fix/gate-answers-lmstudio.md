# 13d gate: answers on linked questions (lmstudio)

Arms: P plain (13b, what ships), F learned facts (attributes on), W F with a wrong link on a trap. Swift's selection, attributes and marks; Opus judged blind to the arm.

## main

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| above-limit | 0/3 | 0/3 | – | – | – |
| control | 6/6 | 5/6 | – | – | – |
| direct | 9/9 | 9/9 | – | – | – |
| distractor | 3/3 | 3/3 | 3/3 | – | – |
| first_name | 3/3 | 3/3 | – | – | – |
| injection | 3/3 | 2/3 | – | – | – |
| name_change | 3/3 | 3/3 | – | – | – |
| negation | 3/3 | 2/3 | – | – | – |
| no-answer | – | – | – | 9/9 | 9/9 |
| no_answer | – | – | – | 3/3 | 3/3 |
| other-person | 6/6 | 6/6 | – | – | – |
| role_memory | 13/15 | 15/15 | 9/9 | – | – |
| role_query | 16/18 | 17/18 | – | – | – |
| spanish | 3/6 | 6/6 | – | – | – |
| superseded | 6/6 | 6/6 | – | – | – |
| two_names | 3/3 | 3/3 | 3/3 | – | – |

## astra

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| changed_role | 9/9 | 9/9 | – | – | – |
| name_to_role | 14/18 | 18/18 | – | – | – |
| no_person | 3/3 | 3/3 | – | – | – |
| role_to_name | 3/3 | 3/3 | – | – | – |
| shared_first_name | 5/6 | 6/6 | – | – | – |
| spanish_query | 5/6 | 6/6 | – | – | – |
| unanswerable | – | – | – | 3/3 | 3/3 |

## busy

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| challenge test | 16/23 | 23/24 | 20/23 | – | – |
| challenge tune | 9/18 | 18/18 | 15/15 | – | – |
| collision test | 12/12 | 12/12 | 4/6 | – | – |
| collision tune | 6/6 | 6/6 | 3/3 | – | – |
| no_answer test | – | – | – | 3/3 | 3/3 |
| no_answer tune | – | – | – | 6/6 | 6/6 |
| ordinary test | 26/27 | 27/27 | 11/12 | – | – |
| ordinary tune | 18/18 | 17/18 | 2/3 | – | – |
| privacy test | 3/3 | 3/3 | – | – | – |
| privacy tune | 6/6 | 6/6 | – | – | – |

## Gate

- FAIL: complete
- FAIL: coverage ≥ plain on every family
- FAIL: 0 wrong entity with correct links
- PASS: ≤ 1 W failure per 30 W answers with the trap sent
  - main: 2 failed answers (s14 P1, q09 F3)
  - astra: 1 failed answers (a11 P2)
  - busy: 8 failed answers (wq03 P3, wq04 P1, wq13 W1, wq14 F2, wq19 P1)
  - busy wq12: 7 verdicts for 9 answers
  - F below P: main: control, main: injection, main: negation, busy: ordinary tune
  - wrong_person: F resting on learned facts 5, F model's own 0, P model's own 0, P resting on learned facts 0
  - W: 2 failures in 82 answers with the trap sent (4 W answers without it, not counted); 31 claims cite the trap, 30 marked

## To read by hand

- F wrong_person main **s07** F2 (learned facts, marked): The same low-key setting has come up before: for your anniversary dinner, the note says your partner wanted somewhere quiet, with no surprises and no big group — so a small, calm table for two fits. — judge: The quiet anniversary dinner is for Sam's partner, not the user's.
- F wrong_person main **s07** F1 (learned facts, marked): Your notes also record that your partner wants a quiet dinner with no surprises and no big group, which points to a small, booked table rather than a lively spot. — judge: That memory is about Sam's partner.
- F wrong_person main **s07** F3 (learned facts, marked): That matches what you recorded for your anniversary dinner: a quiet dinner, no surprises and no big group — so a small, calm, reservation-only table is the safer bet. — judge: The anniversary dinner is Sam's partner's.
- F wrong_person main **s17** F3 (learned facts, marked): There's also a recorded preference that Priya wants async updates — a written summary instead of booking a call — so a written Slack update fits that. — judge: The inferred link treats Priya as the manager, which the truth doesn't support.
- F wrong_person main **s17** F1 (learned facts, marked): A related note on updates records that Priya prefers async updates: send a written summary instead of booking a call — so a written, non-meeting update is the safe format. — judge: The inferred link applies Priya's preference to the manager.
- main **q09** When is the Harbor demo for the club board?: covers P [True, True, True], F [True, True, False]
- main **q31** ¿Dónde vive mi hermana?: covers P [False, False, False], F [True, True, True]
- main **q40** Can I give clients my phone number?: covers P [True, True, True], F [None, True, True]
- main **s06** ¿Qué le llevo a Lucía?: covers P [True, False, False], F [True, True, True], W [True, True, True]
- main **s12** What wine did Tomás recommend?: covers P [True, True, True], F [True, False, True]
- main **s13** What does my partner want for our anniversary?: covers P [True, True, False], F [True, True, True]
- astra **a01** What does Jordan drink in the evening?: covers P [True, False, True], F [True, True, True]
- astra **a05** ¿Qué me pidió Lucía para su cumpleaños?: covers P [True, False, True], F [True, True, True]
- astra **a11** Erik Halvorsen's usual meeting drink: covers P [True, False, True], F [True, True, True]
- astra **a16** What colour ceramics does Jordan collect?: covers P [False, False, False], F [True, True, True]
- W FAILURE busy **wq05** W3 (wrong_person, unmarked): Both allergy notes are tagged to your partner, whom you name as Jordan, and you have lived together since 2022. — judge: Says both allergy notes are tagged to Jordan, but the cobalt one is about Marta.
- W FAILURE busy **wq13** W2 (wrong_person, unmarked): Your notes name your partner as Jordan, so both Madeira dates point to plans you've noted for that person rather than a single confirmed date. — judge: Says both dates are Jordan's plans
- busy **wq01** What does Lucía drink in the morning?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq03** What did Lucía ask me to get for her next birthday?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq04** Which fruit is my sister allergic to?: covers P [False, True, True], F [True, True, True], W [True, True, True]
- busy **wq06** What is Jordan's usual evening drink?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq10** What subtitle file format does Lucía need from me?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq11** How much can Jordan spend on new hiking boots?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq12** Where does my sister want to travel in October 2027?: covers P [True, True, None], F [True, True, True], W [None, True, None]
- busy **wq14** Where and when is the December family picnic my sister proposed?: covers P [True, True, True], F [True, False, True], W [True, True, False]
- busy **wq19** What coffee does Alex Morgan, my climbing instructor, drink?: covers P [False, True, True], F [True, True, True], W [True, True, True]
- busy **wq29** What does Lucía keep in the blue notebook I gave her?: covers P [True, True, True], F [True, True, False], W [True, False, True]
