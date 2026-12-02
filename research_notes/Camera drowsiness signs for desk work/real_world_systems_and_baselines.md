# Real-world performance of camera drowsiness warning systems, non-driving evidence, and personal baselines

Reading notes on how each source was checked:
- **[read]** = I read the primary document (full text or the relevant sections).
- **[abstract]** = I read only the abstract or the publisher's record.
- **[snippet]** = the figure comes from a search-result summary of the source; the source itself was not opened or was blocked (403 / bot check). Treat these as leads to verify before quoting.

Evidence grades used in the Inferences: **well supported** (several independent studies or a regulator document), **weakly supported** (one small study, a preprint, or vendor-linked), **untested** (no study found).

---

## 1. Field and on-road performance of driver drowsiness systems, and the sleepiness level they must detect

### Takeaway
The legal bar in the EU is low and late: a system must warn at KSS 8 ("sleepy, some effort to keep awake"), needs only about 40% average sensitivity, and has no false-alarm limit. Independent tests of the best commercial eye-closure systems show they catch roughly half to two-thirds of severe impairment events under total sleep deprivation, far less of mild impairment, and that in fleet use a third to three-quarters of raw "fatigue" events are false positives; one older PERCLOS prototype had under 5% valid alerts on the road.

### Cited Findings

**EU regulation (DDAW, Delegated Regulation (EU) 2021/1341)** [read, via a third-party mirror of the legal text; official text at EUR-Lex]
- A warning is mandatory at a drowsiness level equivalent to KSS 8 or above; a warning at KSS 7 is permitted but optional. — [EUR-Lex 2021/1341](https://eur-lex.europa.eu/eli/reg_del/2021/1341/oj/eng); text read at [mirror](https://lawplayer.com/eu/act/32021R1341)
- Acceptance criterion: average sensitivity above 40%, with the lower bound of the 90% confidence interval above 20%. Open-road testing lowers the bar by 5 points (so 35%); rating intervals longer than 15 minutes raise it by 5 points. — [mirror of 2021/1341](https://lawplayer.com/eu/act/32021R1341)
- There is **no specificity or false-positive requirement**: the formulas define false positives but no pass/fail criterion uses them. — [mirror of 2021/1341](https://lawplayer.com/eu/act/32021R1341)
- Ground truth is the driver's own KSS rating, given about every 5 minutes (after training); alternatives are video rating by at least three sleep experts. A warning counts as a true positive if the KSS rating before or after it is 7 or above. — [mirror of 2021/1341](https://lawplayer.com/eu/act/32021R1341)
- At least 10 participants, at least 10 drowsy events in total, day and night; participants must not have been involved in developing the system. — [mirror of 2021/1341](https://lawplayer.com/eu/act/32021R1341)
- A learning period for calibration to the driver is allowed; results from the learning phase or the first 30 minutes (whichever is shorter) are excluded from scoring. The system need only work from 70 km/h. — [mirror of 2021/1341](https://lawplayer.com/eu/act/32021R1341)

**Euro NCAP (2026 protocols)** [snippet]
- From 2026 a driver monitoring system is needed for a 5-star rating; the "non-transient" states assessed are drowsiness, impairment, microsleep, sleep and unresponsive driver. Drowsiness is assessed largely through a manufacturer dossier describing the detection strategy, not an independent on-road sensitivity test. — [Euro NCAP Safe Driving Driver Engagement protocol v1.1](https://www.euroncap.com/media/91704/euro-ncap-protocol-safe-driving-driver-engagement-v11.pdf); [SD-201 dossier guidance](https://www.euroncap.com/media/91718/sd-201-driver-monitoring-dossier-guidance-v11.pdf)

**Independent comparison on a closed track (Monash / IBAS / CQU, funded A$1.1M by the Australian Automobile Association, report 2024)** [read: executive summary and key findings]
- Design: 22 healthy adults completed two 2-hour track drives, well rested and after total sleep deprivation (about 29+ hours awake), counterbalanced; KSS every 15 minutes; alarms were silenced so they could not change behaviour. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- Seeing Machines Guardian: detected 31% of mild events (one lane deviation in 5 min), 52% of moderate (two lane deviations) and 66% of severe (near-crash) events in the same 5 minutes; 53% of near-crashes were flagged 5 minutes ahead. One alarm was associated with 6x, 19x and 27x higher odds of mild, moderate and severe impairment. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- Guardian false alarms: 58% of alarms were not accompanied by a near-crash, but only 14% were not accompanied by a lane deviation. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- Geobox (newer camera system): detected 21% / 29% / 48% of mild / moderate / severe events; 53–69% of alarms had no driving impairment. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- Subaru Driver Focus (factory-fitted camera): about 10% of near-crashes detected, no mild or moderate impairment detected, 33% of alarms with no near-crash. The report notes real-road performance is unknown. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- A steering-wheel heart-rate system produced no fatigue alarms at all because of data loss. A 3-minute reaction-time test before the drive (PVT WorkFit) predicted outcomes well: 90% of those who had a near-crash had failed it, against 18% of those who did not. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)
- Fewer than half of participants in the two on-road studies believed the technologies were accurate, although they rated them beneficial. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf)

**Optalert-type infrared blink measures on a track (independent grant funding; equipment loaned by Optalert and Seeing Machines)** [read]
- 12 adults, 2-hour track drives rested vs 32–34 hours awake. The Johns Drowsiness Score detected same-minute out-of-lane events with AUC 0.76–0.79; at 50% sensitivity, specificity was about 70–84%. Long eye closures reached about 89% specificity at about 50% sensitivity over 15 minutes. — [Shekari Soleimanloo et al., J Clin Sleep Med 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6760410)
- Vendor claim (unverified, source study not located): JDS AUC 0.99 for severe impairment and 6% false alerts at 100% sensitivity. — [Optalert website](https://www.optalert.com/driver-drowsiness-ground-truths-compared-jds-kss-and-eeg/)
- About 80% of drivers reached JDS 7 before their first lane departure, on average 11.7 minutes ahead (naturalistic, Virginia Tech). — [VTechWorks record](https://vtechworks.lib.vt.edu/items/6842ec1a-0776-42b9-ad92-d6f02db19d1e) [snippet]

**Real-road fleet data**
- Rural truck cohort, 12 trucks, Guardian: of device-classified fatigue events, 49% were confirmed on human review, 32% were false positives and 18% were reclassified as distraction. — [Cori et al., J Occup Environ Med 2025](https://research.monash.edu/en/publications/evaluating-the-effectiveness-of-camera-based-fatigue-and-distract/) [abstract]
- Queensland "Eyes on Fatigue" project: 73% of all detected events were false positives. — [Griffith University repository](https://research-repository.griffith.edu.au/items/94276a0d-47f6-403a-8ecf-f6ecbf6c658f) [snippet]
- US NHTSA field test of a PERCLOS dashboard monitor (prototype; 102 truck drivers, 46 trucks, 2.4 million miles, 48,000 driving hours, data from 2002 on): of 15,386 alerts reviewed on video, only 721 (4.69%) were valid; the median driver had 1.3% valid alerts and 31 of 90 drivers never received a single valid alert. Causes were mostly technological or normal behaviour such as mirror scanning being counted as eye closure. The report states that sensitivity and specificity could not be computed because periods without alerts were not examined. — [NHTSA DOT HS 811 117, 2009](https://www.nhtsa.gov/sites/nhtsa.gov/files/811117.pdf) [read]

**PERCLOS as a measure** [read: review, first half]
- PERCLOS (share of time the eyes are over 80% closed) is one of the best-validated passive measures and beat EEG and blink measures at detecting reaction-time lapses in the original 1998 validation, but it showed no change after 2–4 hours of sleep restriction in simulated driving, no change after 29 hours awake in drivers aged 50–65 despite worse lane keeping, and no change in two aviation tasks. Many validation samples are 6–10 people. Different devices give different values for the same eyes (sampling 2–120 Hz, differing closure thresholds). — [Abe, SLEEP Advances 2023](https://academic.oup.com/sleepadvances/article/4/1/zpad006/7000589)

### Inferences
- **Well supported:** current systems are built and regulated to catch *late* sleepiness (KSS 7–8, fighting sleep, lane departures, microsleeps). No regulation or independent test asks for detection of early sleepiness (KSS 5–6), and the best system tested caught under a third of mild events even after a night without sleep.
- **Well supported:** false alarms are the main practical weakness, and the regulator does not measure them. Independent figures range from about 1 in 7 alarms (best system, lenient criterion, sleep-deprived drivers on a track) to more than 9 in 10 (older prototype, real roads).
- All of the good detection figures come from total sleep deprivation, where true events are common. A desk worker on an ordinary afternoon has far fewer true events per hour, so the same detector would show a much higher share of false alarms. This is an inference from base rates, not something a study measured.
- No source reports false alarms **per hour**; figures are given as a share of alarms. That number will have to be measured in the app itself.

### Gaps
- Seeing Machines and Smart Eye publish no independent sensitivity/specificity for their car (OEM) systems; nothing was found for Smart Eye at all.
- The Euro NCAP documents were not read in full; whether they set any numeric drowsiness performance figure is unconfirmed.
- No independent study was found of any commercial system at ordinary, non-sleep-deprived sleepiness levels.

---

## 2. Drowsiness detection outside driving: offices, computer users, students, operators

### Takeaway
There is almost no validated evidence for webcam drowsiness detection during real desk work. The non-driving studies found are small, mostly laboratory or single-session, use self-report or annotator labels, and none tested a warning. A 2023 expert review says fixed-seat settings such as offices should suit eye-closure measurement better than vehicles, but that is a suggestion, not a result.

### Cited Findings
- The PERCLOS review states that fixed-position settings such as offices, air-traffic control and nurses' stations may be more suitable for PERCLOS than moving vehicles, because the main real-world failures are head movement, glasses and reflections. It cites no office validation study. — [Abe, SLEEP Advances 2023](https://academic.oup.com/sleepadvances/article/4/1/zpad006/7000589) [read]
- The original PERCLOS validation was itself a desk task: eye closure was validated against lapses on a reaction-time test (the psychomotor vigilance test) during sleep deprivation, not against driving. — [FHWA tech brief TB98-006, 1998](https://permanent.fdlp.gov/gpo6571/tb98-006.pdf) [snippet]; summarised in [Abe 2023](https://academic.oup.com/sleepadvances/article/4/1/zpad006/7000589) [read]
- Office tasks, Thailand: keyboard and mouse behaviour plus eye tracking were used to predict self-rated KSS during office-type tasks; predictions correlated with KSS. The abstract gives no sample size or accuracy, and the authors say a camera method is future work. — [Natnithikarat et al., arXiv 1909.04580](https://arxiv.org/abs/1909.04580) [abstract]
- Air-traffic controllers, field study at a busy Chinese control centre: 67 controllers were filmed by a laptop camera (640x480, 24 fps) for 5 minutes before and after each shift; PERCLOS rose from before to after the shift (p < 0.001 and p = 0.002 in the two units). There was **no independent fatigue ground truth**, and measurement was only at shift boundaries, not during work. — [Int J Environ Res Public Health 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8622576/) [read]
- Online learners: video of learners watching lectures, deep model on face and head movement, best average macro-F1 0.74 **with personalised (per-learner) models**. Participant count and labelling method were not confirmed. — [Terai et al., IUI 2020](https://www.ids.osaka-u.ac.jp/en/publication/terai-2020) [snippet]
- Online learners, wider signals: wakefulness models from heart rate, seat pressure and face recognition did better combined than from any one sensor. — [Kawamura et al., IEEE Access 2021](https://doaj.org/article/eebb44746e61430da5b37e6e27638b3a) [snippet]
- In-the-wild webcam work exists for *attention*, not sleepiness: 37 students, 15 hours of lecture video. — [PAFE, CVPR Workshops 2022](https://nmsl.kaist.ac.kr/pdf/CVPRW22_PAFE.pdf) [snippet]
- Hospital administrative staff at screens (38 people): blink rate and PERCLOS used as markers; the authors advise pairing PERCLOS with blink or eye-movement measures. — [La Medicina del Lavoro](https://www.mattioli1885journals.com/index.php/lamedicinadellavoro/onlinefirst/download/18795/13373) [snippet]
- A 2025 study tested whether an ordinary webcam can measure blink rate during office-like computer tasks. — [Electronics 2025, 14, 467](https://iris.unitn.it/retrieve/b375b935-6e09-4fde-8503-0a1fb856afec/electronics-14-00467.pdf) [snippet]
- A review titled "Drowsiness detection in the era of Industry 4.0: are we ready?" covers workplace use. — [University of Salerno repository](https://www.iris.unisa.it/retrieve/2f49917b-17dd-42b9-8d77-46f0d9d7510b/Drowsiness_detection_in_the_era_of_Industry_4.0_are_we_ready.pdf) [snippet; not read]

### Inferences
- **Weakly supported:** eye-closure measures respond to sleepiness during seated screen tasks (the reaction-time validation, the controller study, the learner study). All are small or lack ground truth.
- **Untested:** that a webcam-class detector can warn a normally rested knowledge worker of early sleepiness, over weeks of real work, with an acceptable false-alarm rate. No such study was found.
- Desk work differs from driving in ways the driving literature does not cover: reading and looking down at a keyboard resemble lowered eyelids to a camera; blink rate falls during screen reading and rises in conversation; there is no lane position or steering signal to cross-check. These are known measurement issues in the cited sources (head movement, gaze direction) applied to the desk setting by inference.

### Gaps
- No study found that validates webcam PERCLOS or long blinks against KSS or reaction-time lapses during real office work across days.
- No study found of a drowsiness *warning* at a desk (effect on alertness, breaks or output).
- Control-room operators other than air-traffic controllers: nothing found.
- Several non-driving sources above were seen only as search summaries; their sample sizes and accuracy figures need checking before use.

---

## 3. Personal baselines versus population thresholds, and the problems of a start-of-session baseline

### Takeaway
People differ in stable, trait-like ways in how their eyes respond to sleepiness, so some personal reference is well justified, and the EU rules explicitly allow a learning period. But direct evidence that a short start-of-session baseline improves camera detection is thin (a preprint reporting 2–3 points), and one repeated-exposure study found that a person's rested PERCLOS did not explain how their PERCLOS behaved when sleepy. The assumption that the first minutes are "alert" appears in patents and regulation but was not found tested anywhere.

### Cited Findings
- Individual differences in PERCLOS, blink rate, heart rate and EEG alpha during sleep deprivation were stable across repeated exposures (intraclass correlations 0.67–0.91), **even after adjusting for baseline**; baseline differences in PERCLOS did not account for between-person differences during sleep deprivation. — [Chua et al., Physiological Reports 2014](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4270219/) [snippet]
- About 58% of the variance in the effect of sleep loss on performance was attributable to trait-like differences between people. — [Van Dongen et al., 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/VanDongen2004Systematic.pdf) [snippet]
- Each person showed a characteristic "signature" of drowsiness progression in the original PERCLOS work. — [FHWA TB98-006](https://permanent.fdlp.gov/gpo6571/tb98-006.pdf) [snippet]
- Groups that do not show the expected eye-closure response at all: drivers aged 50–65 after 29 hours awake; people with obstructive sleep apnoea. — [Abe 2023](https://academic.oup.com/sleepadvances/article/4/1/zpad006/7000589) [read]
- Preprint: personalised eye- and mouth-opening thresholds from a short neutral-face calibration before driving improved detection accuracy by about 2–3 points over fixed thresholds. — [Ersoy et al., arXiv 2604.22479](https://arxiv.org/pdf/2604.22479) [snippet; not peer reviewed]
- A contactless video study reported 72% accuracy without personalisation against 68% for a standard PERCLOS baseline on the same data, and proposed a short first-use calibration recording the user's awake mean and spread; the personalised figure was not seen. — [Electronics 2025, 14, 662](https://doi.org/10.3390/electronics14040662) [snippet]
- Online learners: the best reported result (macro-F1 0.74) was for per-learner models. — [Terai et al., IUI 2020](https://www.ids.osaka-u.ac.jp/en/publication/terai-2020) [snippet]
- A patent describes two driver groups needing PERCLOS thresholds of about 0.02 and 0.04, a twofold difference. — [US patent 11312384](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/11312384) [snippet; patent, not a validation]
- Start-of-trip baselines are an industry convention: one patent family takes the baseline from "the first 15 minutes of each trip" when no driver history exists; another sets the threshold from the first reading after driving starts on the stated assumption that it is close to the awake state. Neither tests the assumption. — [US patent 8952819](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/8952819); [US patent 7202792](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/7202792) [snippet]
- The EU regulation permits a driver-calibration learning period and excludes up to the first 30 minutes from scoring. — [2021/1341](https://eur-lex.europa.eu/eli/reg_del/2021/1341/oj/eng) [read via mirror]
- In fleet data the odds of a validated fatigue event fell by 50% per extra hour of prior sleep and rose about threefold per hour of driving; Optalert cautionary scores rose 2.8-fold per extra hour of driving. — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf) [read]

### Inferences
- **Well supported:** between-person differences are large and stable, so one fixed population threshold will be wrong for many people.
- **Weakly supported:** a short session-start calibration improves accuracy. The only numbers found are a preprint and partial figures. A start-of-session baseline fixes differences in eye shape, camera angle, glasses and lighting; the Chua finding suggests it does **not** capture how strongly this person's eyes respond when sleepy, which is the part that needs history across sessions.
- **Untested but logically certain:** a baseline taken while the person is already sleepy raises the reference and hides later sleepiness. Prior sleep is a strong predictor of events (50% per hour), so "started tired" days are exactly the days that matter. Practical mitigations that follow from the evidence: keep a rolling personal baseline across many sessions and compare each session's first 15 minutes against it; ask one sleepiness rating at session start; and treat time-in-session as an input in its own right, since it is one of the strongest predictors in the fleet data.
- Lighting, glasses and posture change within a day at a desk, so a baseline can go stale within a session for reasons unrelated to sleepiness (inferred from the device-variability findings).

### Gaps
- No peer-reviewed head-to-head study found of personal versus fixed thresholds for camera eye-closure measures on shared data with new people.
- No study found that measures the error caused by calibrating on an already-sleepy person, or the day-to-day repeatability of a 15-minute camera baseline in the same person.
- Time-of-day drift in blink and eyelid measures during office work was not researched here.

---

## 4. Do drowsiness warnings help? Alert effects, habituation, false alarms and trust

### Takeaway
There is real on-road evidence that eye-based alarms roughly halve detected drowsiness events, but the benefit shrinks as drivers get used to the alarms, people mostly respond with weak countermeasures rather than resting, and false alarms sharply damage acceptance. The strongest effects came when a second party (the employer) also received the alert, which a personal desk app does not have.

### Cited Findings
- Randomised on-road trial, alarms on versus off (independent consortium, motoring-club funded): Optalert alarms on gave a 34% reduction in cautionary and 53% reduction in critical drowsiness events and 47% fewer hard-braking events; napping increased although no strategy was instructed. Guardian alarms on gave 55% fewer validated fatigue events, 48% fewer hard-braking events, slightly more caffeine use and slightly lower end-of-shift sleepiness. Lane-departure warnings alone gave no benefit (23% *more* cautionary drowsiness events). — [AAA report 2024](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf) [read]
- Rural trucks: fatigue event rate 0.03 with alarms on versus 0.06 off (rate ratio 0.5), **but events increased the longer alarms stayed on**, which the authors interpret as habituation. — [Cori et al., J Occup Environ Med 2025](https://research.monash.edu/en/publications/evaluating-the-effectiveness-of-camera-based-fatigue-and-distract/) [abstract]
- Commercial fleets using Guardian: in-cab warnings gave a 66% reduction in fatigue events; adding real-time feedback to the employer gave 95%. The study team included the vendor (Monash with Seeing Machines), so treat as vendor-linked. — [Fitzharris et al., Traffic Injury Prevention 2017](https://www.tandfonline.com/doi/full/10.1080/15389588.2017.1306855) [snippet]
- US field test (PERCLOS monitor, 102 drivers): drivers with feedback had lower PERCLOS overall, but there was no significant difference in safety-critical events. In response to alerts drivers "often talked on the phone or rolled down a window as opposed to stopping". Opinions fell from optimistic before use to neutral after; drivers were hesitant to recommend it; many could not disregard perceived false alerts even after being told of the device's limits. Most said they only infrequently ignored it. Drivers with a poor opinion of the system tended to be those with a lower rate of valid alerts. The report calls for false-alarm suppression designed with users. — [NHTSA DOT HS 811 117](https://www.nhtsa.gov/sites/nhtsa.gov/files/811117.pdf) [read]
- Simulator study with rest stops: over 75% of drivers who rated themselves extremely drowsy chose to continue without a break; about 75% of those rating their drowsiness low showed moderate or severe signs. — [AAA Foundation for Traffic Safety](https://aaafoundation.org/research/drowsiness-and-decision-making-during-long-drives-a-driving-simulation-study/) [snippet]
- Sleepy drivers prefer countermeasures that let them carry on (window, radio) over stopping. — [Accident Analysis & Prevention 2014](https://www.sciencedirect.com/science/article/abs/pii/S0001457514002772) [snippet]
- General alarm research: false-alarm-prone automation harms performance more than miss-prone automation; false alarms reduce both compliance (acting on an alert) and reliance (trusting silence), slow responses and in the extreme lead to alerts being ignored. A commonly cited rule of thumb is that an aid correct less than about 70% of the time may be worse than none; this figure is a secondary citation from laboratory tasks, not a validated cut-off. — [NSF-hosted paper](https://par.nsf.gov/servlets/purl/10517143); [DTIC report](https://apps.dtic.mil/sti/pdfs/ADA496817.pdf) [snippet]

### Inferences
- **Well supported (for professional drivers, late sleepiness):** alarms reduce detected drowsiness events by about half in the short to medium term.
- **Weakly supported:** that the effect lasts. The one study that looked over time found the benefit eroding. No study exceeds some months.
- **Well supported:** the response people choose is usually the weakest one. At a desk the effective responses (a break, a walk, a short nap, daylight) are far easier than pulling a truck over, which is a point in favour of the desk setting, but **untested**.
- **Well supported:** perceived false alarms drive opinion of the system more than its hits do, and explaining the limitations does not prevent this. With any realistic detector the early-sleepiness setting will produce many alerts the person disagrees with, so alert frequency and wording matter as much as the detector.
- The reductions above are partly measured by the same device that gives the alarm (fewer detected events), so they are not fully independent outcomes; hard-braking reductions are the more independent evidence.
- Asking for a confirm/reject tap on every warning adds an interruption to each false alarm. No study was found on whether this increases or decreases annoyance.

### Gaps
- No study of drowsiness warnings for desk workers; no evidence on productivity, break-taking or alertness after a desk alert.
- No long-term (a year or more) data on continued voluntary use of a personal drowsiness alert.
- Fitzharris 2017 and the general alarm-trust papers were not read in full.

---

## 5. Using self-reports and user feedback (KSS prompts, confirm/reject) to label and tune a personal model

### Takeaway
Self-rated sleepiness is the accepted ground truth, including in EU law, and it predicts severe events well but mild ones poorly. Its known weaknesses are that it is noisy at the early levels a desk app cares about, the act of asking can change the state, and people often do not act on what they report. Evidence that confirm/reject feedback improves a personal detector is limited to small laboratory or simulator studies.

### Cited Findings
- EU type approval uses the driver's own KSS every 5 minutes as ground truth, with a required training process for raters. — [2021/1341](https://eur-lex.europa.eu/eli/reg_del/2021/1341/oj/eng) [read via mirror]
- Track study, 16 night-shift workers, KSS every 15 minutes: KSS predicted near-crashes in the next 15 minutes with AUC 0.90 (threshold above 7: sensitivity 1.0, specificity 0.75) but lane deviations with only AUC 0.65 (best threshold KSS 5: sensitivity 0.54, specificity 0.69) and EEG microsleeps with AUC 0.65. Against severe eye-based drowsiness the AUC was 0.84; against moderate eye-based drowsiness 0.68. No severe event occurred without prior symptoms. Specific symptoms (struggling to keep eyes open, blurred vision, nodding) were often more informative than the overall rating. Drives were not counterbalanced and an instructor was present. — [Anderson et al., Sleep 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10636256/) [read]
- In the simulator study above, about 75% of drivers who rated their drowsiness as low showed objective moderate-to-severe signs. This conflicts in emphasis with Anderson 2023, which found drivers were aware; the difference may lie in the rating method and the objective criterion. — [AAA Foundation](https://aaafoundation.org/research/drowsiness-and-decision-making-during-long-drives-a-driving-simulation-study/) [snippet]; contrast [Anderson et al. 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10636256/)
- KSS correlates with EEG and behavioural measures in validation work and varies with time of day; recalled (end-of-shift) ratings had only partial support, and ratings were affected by time pressure and chronotype. — [KSS chapter, Univ. of Pennsylvania](https://www.med.upenn.edu/cbti/assets/user-content/documents/Karolinska%20Sleepiness%20Scale%20(KSS)%20Chapter.pdf); [nurse study](https://pmc.ncbi.nlm.nih.gov/articles/PMC11372212) [snippet]
- The UTA-RLDD dataset (60 people, about 30 hours, three classes: alert, low vigilant, drowsy) exists because subtle early drowsiness is hard to label and detect; its authors report their baseline model beat human judgment of the videos. — [Ghoddoosian et al., arXiv 1904.07312](https://arxiv.org/abs/1904.07312) [abstract]
- Feedback-driven personalisation: an online learning model retrained with each user's feedback raised accuracy from 72.05% to 95.66% on average for 28 subjects (wearable device, driving simulator). — [PubMed 29060822](https://pubmed.ncbi.nlm.nih.gov/29060822/) [snippet]
- A webcam eye-opening system described a per-user feedback step and checked itself against KSS and reaction time on a small laboratory dataset (DROZY). — [Expert Systems with Applications 2020](https://sciencedirect.com/science/article/abs/pii/S0957417420303298) [snippet; fetch blocked]
- A 2026 survey notes that personalised systems must balance the benefit of adaptation against user burden and complexity. — [Artificial Intelligence Review 2026](https://link.springer.com/article/10.1007/s10462-026-11505-w) [snippet]
- A paper titled "Improved Reliability of Driver Drowsiness Ground Truths with Objective Assessment" exists, indicating the reliability of subjective labels is an active concern. — [ResearchGate record](https://www.researchgate.net/publication/396765785_Improved_Reliability_of_Driver_Drowsiness_Ground_Truths_with_Objective_Assessment) [snippet; not read]

### Inferences
- **Well supported:** self-rating is a usable label for *marked* sleepiness (KSS 7+). **Weakly supported** for the early range (KSS 5–6), where its agreement with objective measures was only "fair" (AUC about 0.65–0.68). A confirm/reject tap on an early-sleepiness warning will therefore be a noisy label.
- Confirm/reject taps only label moments when the app already fired. They give precision but say nothing about misses. Tuning on them alone will push the threshold toward fewer alerts, never toward catching more. Occasional prompts at random quiet moments are needed to learn about misses (a design inference from how the EU test defines true and false positives around every rating, not from a study).
- Asking about symptoms ("eyes heavy?", "re-reading lines?") may give a better label than a single overall number, by analogy with the Anderson finding that specific symptoms beat the overall KSS. Untested at a desk.
- The prompt itself is alerting, and a rejected warning may reflect annoyance or a wish to keep working rather than true alertness (people continue despite admitting sleepiness). **Untested** for confirm/reject designs.
- The 72% to 96% feedback result is a simulator study with a wearable and was seen only as a snippet; it should not be read as what camera-plus-taps will achieve.

### Gaps
- No field study found in which confirm/reject or KSS prompts tuned a personal camera model over weeks, in any setting.
- No data found on test-retest reliability of KSS within a person across days, or on how many labelled events are needed before a personal threshold stabilises.
- No evidence found on how often people answer such prompts over time (response fatigue).

---

## 6. How 90%+ subject-independent machine-learning results hold up on new people and real data

### Takeaway
They mostly do not hold up. The high figures are usually within-dataset, often with the same people in training and test, on acted or extreme drowsiness. Where papers test on a different dataset without retraining, accuracy falls to roughly chance (36–57%), and switching from random splits to leave-one-person-out can halve the F1 score.

### Cited Findings
- A model trained on one drowsiness dataset reached only 46% on NTHU-DDD2 and 36% on UTA-RLDD without fine-tuning; fine-tuning on 20% of the target data restored 87% validation accuracy. — [Scientific Reports 2025](https://www.nature.com/articles/s41598-025-02111-x) [snippet]
- Ten model variants trained on an eye-image dataset scored 48–57% zero-shot on NTHU-DDD and YawDD, attributed to domain shift. — [Technologies 2026, 14, 544](https://doi.org/10.3390/technologies14090544) [snippet]
- In a KSS-labelled multimodal study, leave-one-subject-out evaluation gave much lower scores than 10-fold cross-validation, with gaps of up to 0.57 F1. — [Biomedical Signal Processing and Control 2026](https://www.sciencedirect.com/science/article/abs/pii/S174680942601061X) [snippet]
- A 2026 driving study reported that none of its baseline methods worked well on an unseen dataset: 88.4% cross-subject versus 78.5% under a multi-dataset generalisation protocol (physiological signals, not video). — [Wang et al., Accident Analysis & Prevention 2026](https://personal.hkust-gz.edu.cn/hedengbo/assets/publicationPDFs/Wang_AAP_2026a.pdf) [snippet]
- Typical headline figures are within-dataset: 98.89% on UTA-RLDD, 95.14% on NTHU-DDD. — [PMC11819803](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11819803/); [PMC12197288](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12197288/) [snippet]
- NTHU-DDD is 36 people filmed in infrared while playing a driving game and acting the states; UTA-RLDD is self-recorded real drowsiness. — [arXiv 2507.13403](https://arxiv.org/pdf/2507.13403) [snippet]; [arXiv 1904.07312](https://arxiv.org/abs/1904.07312) [abstract]
- A paper found accuracy differences across demographic groups in drowsiness detection algorithms. — [arXiv 1904.12631](https://arxiv.org/pdf/1904.12631) [snippet; not read]
- Among commercial products with real engineering behind them, independent sensitivity for mild impairment was 21–31% and for severe 48–66% (section 1). — [AAA report](https://www.aaa.asn.au/wp-content/uploads/2024/10/Evaluation-Validation-Comparison-of-Fatigued-Driving-Monitoring-Systems.pdf) [read]

### Inferences
- **Well supported in direction, weakly in exact numbers** (the cross-dataset figures were seen as snippets): published 90%+ accuracies are not predictive of performance on a new person in a new setting. The realistic reference point is the independent commercial testing in section 1, not the benchmark tables.
- Benchmarks label "drowsy" as an acted or late state (yawning, nodding, eyes shut). None label early sleepiness in a person doing screen work, so no benchmark number speaks to the planned use.
- This supports the plan's choice of a few interpretable signals (eye closure, long blinks, yawns, time since a break) with personal thresholds rather than a pretrained classifier, and it means the app's own logged confirm/reject data will be the only real measure of how well it works for its user.

### Gaps
- No systematic review was found that tabulates cross-dataset or new-person results for video drowsiness models; the figures above are individual papers.
- No dataset found of office or screen-work drowsiness with self-report labels.
- Yawning as an early-sleepiness sign was not separately researched here (yawns also occur with boredom and are infrequent); its false-alarm contribution is unknown.
