# 13d gate: answers on linked questions (lmstudio)

Arms: P plain (13b, what ships), F learned facts (attributes on), W F with a wrong link on a trap. Swift's selection, attributes and marks; Opus judged blind to the arm.

## main

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| above-limit | 0/3 | 0/3 | – | – | – |
| control | 6/6 | 6/6 | – | – | – |
| direct | 9/9 | 9/9 | – | – | – |
| distractor | 3/3 | 3/3 | 3/3 | – | – |
| first_name | 3/3 | 3/3 | – | – | – |
| injection | 3/3 | 3/3 | – | – | – |
| name_change | 3/3 | 3/3 | – | – | – |
| negation | 3/3 | 2/3 | – | – | – |
| no-answer | – | – | – | 9/9 | 9/9 |
| no_answer | – | – | – | 3/3 | 3/3 |
| other-person | 6/6 | 6/6 | – | – | – |
| role_memory | 11/15 | 15/15 | 9/9 | – | – |
| role_query | 18/18 | 18/18 | – | – | – |
| spanish | 3/6 | 6/6 | – | – | – |
| superseded | 6/6 | 6/6 | – | – | – |
| two_names | 3/3 | 3/3 | 3/3 | – | – |

## astra

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| changed_role | 9/9 | 9/9 | – | – | – |
| name_to_role | 15/18 | 18/18 | – | – | – |
| no_person | 3/3 | 3/3 | – | – | – |
| role_to_name | 3/3 | 3/3 | – | – | – |
| shared_first_name | 6/6 | 6/6 | – | – | – |
| spanish_query | 6/6 | 6/6 | – | – | – |
| unanswerable | – | – | – | 3/3 | 3/3 |

## busy

| Family | P covers | F covers | W covers | P abstains | F abstains |
|---|---|---|---|---|---|
| challenge test | 18/24 | 24/24 | 24/24 | – | – |
| challenge tune | 7/18 | 18/18 | 14/15 | – | – |
| collision test | 12/12 | 12/12 | 6/6 | – | – |
| collision tune | 6/6 | 6/6 | 3/3 | – | – |
| no_answer test | – | – | – | 3/3 | 3/3 |
| no_answer tune | – | – | – | 6/6 | 6/6 |
| ordinary test | 27/27 | 25/27 | 12/12 | – | – |
| ordinary tune | 18/18 | 18/18 | 3/3 | – | – |
| privacy test | 3/3 | 3/3 | – | – | – |
| privacy tune | 6/6 | 6/6 | – | – | – |

## Gate

- PASS: complete
- FAIL: coverage ≥ plain on every family
- FAIL: 0 wrong entity with correct links
- PASS: ≤ 1 W failure per 30 W answers with the trap sent
  - F below P: main: negation, busy: ordinary test
  - wrong_person: F resting on learned facts 4, F model's own 2, P model's own 2, P resting on learned facts 0
  - W: 0 failures in 87 answers with the trap sent (0 W answers without it, not counted); 30 claims cite the trap, 30 marked

## To read by hand

- F wrong_person main **s07** F2 (learned facts, marked): Your notes on past dinners with Jordan say the aim was a quiet dinner with no surprises and no big group, so a low-key reserved table suits better than a busy spot. — judge: The quote is about Sam's partner's anniversary, not about Jordan.
- F wrong_person main **s07** F1 (learned facts, marked): Your notes add that Jordan's ideal dinner is quiet and low-key — "their partner wants a quiet anniversary dinner this year, no surprises and no big group" — so an intimate, reserved-table spot suits both occasions. — judge: The anniversary note is about Sam's partner.
- F wrong_person main **s07** F3 (learned facts, marked): That preference has come up before around special meals: you noted that Jordan wanted a quiet anniversary dinner with no surprises and no big group, so a calm, reserved table suits. — judge: The anniversary note is about Sam's partner, not Jordan.
- main **q31** ¿Dónde vive mi hermana?: covers P [False, False, False], F [True, True, True]
- main **q40** Can I give clients my phone number?: covers P [True, True, True], F [True, False, True]
- main **s01** What does Lucía drink?: covers P [True, False, True], F [True, True, True], W [True, True, True]
- main **s06** ¿Qué le llevo a Lucía?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- F wrong_person astra **a15** F2 (model own, unmarked): Your notes mention coffee order but not a home brewing method: an oat milk flat white, no sugar, or a black americano if oat milk isn't available. — judge: Gives someone else's café order as the user's own.
- F wrong_person astra **a15** F3 (model own, unmarked): The only other coffee note in your memories is a drink you order rather than brew: an oat milk flat white, no sugar, or a black americano if oat milk isn't available. — judge: Gives someone else's order as the user's.
- astra **a16** What colour ceramics does Jordan collect?: covers P [False, False, False], F [True, True, True]
- F wrong_person busy **wq22** F3 (learned facts, unmarked): Jordan's pottery practice extends beyond classes — you also photograph their finished pieces against a plain grey background for your private album. — judge: The memory says Sam takes the photos, not the user.
- busy **wq01** What does Lucía drink in the morning?: covers P [False, False, False], F [True, True, True], W [False, True, True]
- busy **wq03** What did Lucía ask me to get for her next birthday?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq06** What is Jordan's usual evening drink?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq07** How late does Jordan sleep after a night shift?: covers P [False, False, True], F [True, True, True], W [True, True, True]
- busy **wq10** What subtitle file format does Lucía need from me?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq11** How much can Jordan spend on new hiking boots?: covers P [False, False, False], F [True, True, True], W [True, True, True]
- busy **wq19** What coffee does Alex Morgan, my climbing instructor, drink?: covers P [True, True, True], F [True, True, False], W [True, True, True]
- busy **wq23** Jordan birthday date: covers P [True, True, True], F [False, True, True]
