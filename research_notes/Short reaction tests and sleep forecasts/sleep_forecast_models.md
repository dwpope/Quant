# Biomathematical fatigue models: forecasting one person's alertness from wearable sleep data

Evidence labels used throughout: **[FT]** = read in full text this session; **[ABS]** = taken from the abstract; **[SNIP]** = taken from a search-result snippet or a search summary, not checked against the paper; **[VENDOR]** = claim by the seller. Support levels: **Well supported / Weakly supported / Untested**.

Access note: PubMed Central, PubMed, DTIC and the CASA site blocked automated reading in this session. The Unified Model equations, the CASA 2014 guidance text and the Van Dongen 2003 / Belenky 2003 full texts were therefore NOT read; what is reported from them is abstract- or snippet-level and is marked.

## 1. The main models: inputs, outputs, and whether they are open enough to implement

### Takeaway
All the major models are variations on one idea (a sleep-pressure process that rises awake and falls asleep, plus a time-of-day rhythm), and a 2004 head-to-head found their predictions differed little from each other. The three-process model (parameters in an open-access 2014 paper) and the Unified Model of Performance (US Army, published) are the two that look openly implementable; FAID and CAS are commercial products driven by work hours rather than measured sleep and are a poor fit for a desk app.

### Cited Findings
- **Common basis.** In the 2004 Fatigue and Performance Modeling Workshop, six modelling teams predicted five scenarios; "differences among the predictions from the six models were relatively small", suggesting a shared basis, and the two chronic sleep restriction scenarios were predicted worse than the others. [SNIP] — [Van Dongen 2004, Aviat Space Environ Med 75(3 Suppl)](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_ASEM_75_3_2004.pdf)
- **Two-process model (Borbély) is the foundation**, with a homeostatic and a circadian process; in its original form it "does not accurately predict the effects of chronic sleep restriction on performance", which is why extended models were built. [SNIP] — [Ramakrishnan et al. 2016, Sleep 39(1)](https://pubmed.ncbi.nlm.nih.gov/26518594/)
- **Three-process model (Åkerstedt & Folkard; "TPM").** Components and published parameter values, as stated in the open-access aircrew validation paper [FT, but the equations themselves are images that could not be read; only the parameter values in the text were captured]:
  - S (sleep pressure awake): falls exponentially with time awake, rate d = -0.0353 per hour, upper asymptote ha = 14.3, lower asymptote la = 2.4.
  - S' (recovery asleep): constant g ≈ -0.3813, with a "brake" at level 12.2 splitting recovery into a fast and a slow phase.
  - C (24-hour rhythm): amplitude 2.5, default peak time 16.8 h, mean 0.
  - U (12-hour rhythm, added to produce the afternoon dip): amplitude 0.5, mean -0.5.
  - W (sleep inertia after waking): Wc = -5.72, Wd = -1.51, exponential decay with time awake.
  - Output is an alertness score (roughly 1-16) converted to the Karolinska Sleepiness Scale (KSS, 1-9) by a linear function: KSS = 10.6 - 0.6 × alertness for the full model; best-fitting variant 9.68 - 0.46 × alertness.
  - Inputs: sleep onset and wake times, clock time. — [Ingre et al. 2014, PLoS ONE 9(10): e108679](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- The TPM's original validation used EEG alpha power in truck drivers, train drivers and lab subjects (r² above 0.70 at group level), and defined alertness at or below 7 on the 16-point scale as critically low. [SNIP] — [Åkerstedt, Folkard & Portin 2004 (copy)](https://cdn.craft.cloud/ca2895c5-8327-4824-8f06-e3438db1d6b7/assets/1.-Three-Process-Model-of-Alertness-Akerstedt-Folkard-Portin-2004.pdf)
- **Unified Model of Performance (UMP; Ramakrishnan, Reifman and colleagues, US Army).** Note: the lead author is Ramakrishnan, not "Rajaraman" (Rajaraman is an author on earlier individualisation papers from the same group; not verified this session). Built on the two-process model with an added sleep-debt term; fitted to PVT lapse data from one study of 7 days at 3, 5, 7 or 9 h in bed per night, then tested on five other studies from four laboratories (total sleep deprivation 40-88 h, restriction 2-6 h, control 8-10 h, naps). Inputs: sleep/wake times (and caffeine dose and time in the later version). Output: PVT performance (lapses or mean reaction time). [ABS] — [Ramakrishnan et al. 2016, Sleep 39(1):249](https://pubmed.ncbi.nlm.nih.gov/26518594/)
- UMP caffeine extension: a dose-dependent caffeine factor multiplies the caffeine-free prediction (a Hill-type multiplier). [ABS/SNIP] — [Ramakrishnan et al. 2016, Sleep 39(10):1827](https://pubmed.ncbi.nlm.nih.gov/27397562/); [Ramakrishnan et al. 2014, J Theor Biol](https://pubmed.ncbi.nlm.nih.gov/24859426/)
- A US Army technical report contains the UMP coefficient table (e.g. circadian harmonic coefficients a3 = 0.07, a4 = 0.03). [SNIP; the PDF returned "403 Forbidden"] — [DTIC AD1015578](https://apps.dtic.mil/sti/pdfs/AD1015578.pdf)
- **2B-Alert app** = UMP plus a Bayesian learning step that adjusts the model's parameters after each PVT the user takes. Before any PVT it uses group-average parameters and assumes 8 h sleep the previous night with no sleep debt. Sleep and caffeine are entered by hand or from a wrist actigraph. PVT length is selectable at 3, 5 or 10 minutes. The app is "available for collaborative research on a case-by-case basis", i.e. not a public download. [FT via page summary] — [Reifman et al. 2019, J Sleep Res](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- **SAFTE / FAST (Hursh).** A "sleep reservoir" drained by wakefulness and refilled by sleep, where refill rate depends on time of day and on the reservoir's current level; later extended so that chronic restriction lowers the reservoir's capacity. Output is "effectiveness" as a percentage. An open-source R implementation ("SAFTEr") exists and has been run on Oura Ring data. [SNIP] — [FAA technical report 2012/12](https://www.faa.gov/data_research/research/med_humanfacs/oamtechreports/2010s/2012/201212); [Hursh chapter, DTIC ADA452991](https://apps.dtic.mil/sti/pdfs/ADA452991.pdf); [MHSRS abstract on SAFTEr](https://mhsrs.health.mil/MHSRS/download/downloadabstractfile/5910)
- The FAST software was re-engineered as a clone from the written SAFTE specification and 8 of 9 test schedules reproduced, which implies the specification is complete enough to implement. [SNIP] — [DTIC ADA443545](https://apps.dtic.mil/sti/pdfs/ADA443545.pdf)
- **McCauley model (Washington State University).** A fast sleep/wake homeostatic process regulated by a slower "allostatic" process (which carries cumulative sleep debt across days), with circadian amplitude that changes dynamically (2013 version). Predicts PVT; later expanded to predict KSS. [SNIP] — [McCauley et al. 2013, Sleep (PMC3825450)](https://pmc.ncbi.nlm.nih.gov/articles/PMC3825450); [McCauley et al. 2024, Front Environ Health](https://www.frontiersin.org/articles/10.3389/fenvh.2024.1362755/full)
- **FAID (InterDynamics).** Inputs are work hours, not sleep: duration and time of day of work and breaks, and work history over the preceding 7 days, with "biological limits on recovery sleep". Output is a FAID score. Sold as software. [VENDOR] — [InterDynamics, FAID score](https://www.interdynamics.com/fatigue-risk-management-solutions/faid-score/)
- The Australian Transport Safety Bureau raised a safety issue that FAID guidance did not explain the model's limits for rosters with minimal work in the previous 7 days, and noted models "differ in their sensitivity to different work patterns". [SNIP] — [ATSB AO-2014-190-SI-16](https://atsb.gov.au/safety-issues/AO-2014-190-SI-16)
- CASA (Australian aviation regulator) publishes a guidance document cataloguing these models with their inputs, outputs and limitations. [Not read: page timed out] — [CASA, Biomathematical fatigue models guidance](https://www.casa.gov.au/biomathematical-fatigue-models-guidance)

### Inferences
- For "simplest to implement", the three-process model is the strongest candidate: about a dozen published constants, closed-form exponentials and cosines, sleep/wake times as the only input, a KSS output that a person can check against their own rating, and an explicit afternoon-dip term. The parameter values above are from an open-access paper; the functional forms still need copying from the paper's equation images or from Åkerstedt, Folkard & Portin 2004.
- UMP is the best candidate if the output should be reaction time on a short reaction test (it is fitted to PVT and has a published caffeine term), but it has no afternoon-dip term that I could confirm, and its equations were not read here.
- FAID and CAS are schedule-driven workforce tools; with measured sleep available they offer nothing a sleep-driven model does not.
- Because the 2004 comparison found the models nearly interchangeable, the choice between them matters less than the quality of the sleep input and whether the output is calibrated to the individual.

### Gaps
- UMP equations and full parameter table: not read (PMC and DTIC blocked). Primary sources to pull by hand: Sleep 2016;39(1):249-262 and Sleep 2016;39(10):1827-1841.
- SAFTE parameter values (Hursh et al. 2004, Aviat Space Environ Med 75(3 Suppl):A44-53): not read.
- McCauley 2009/2013 equations and parameters: not read; I believe they are published in full in the papers but did not verify.
- CAS (Circadian Alertness Simulator, Moore-Ede): no source found this session on its inputs or openness. My recollection, unverified, is that it is proprietary and work-schedule driven.
- Borbély / Daan-Beersma-Borbély original parameter values: not looked up; widely reproduced but unsourced here.

## 2. Accuracy: group level versus one individual, and how much data individualisation needs

### Takeaway
Group averages are predicted reasonably (UMP: overall error about 43 ms on PVT reaction time across 22 conditions), but stable differences between people are large — larger than the effect of a week of 6-hour nights — and no model captures them without first measuring the person. The one tested individualising app needed about 12 PVTs taken during 36 hours without sleep, and explicitly could not learn a person's parameters from PVTs taken on habitual sleep.

### Cited Findings
- **UMP, group average (well supported at group level).** Across 12 studies, 22 sleep and caffeine conditions and 301 subjects: overall root-mean-square error 43 ms (range 15-74 ms across conditions); 80% of PVT measurements fell within the model's prediction intervals (range 41-100%). [ABS] — [Priezjev, Vital-Lopez & Reifman 2023, J Sleep Res 32(2):e13626](https://pubmed.ncbi.nlm.nih.gov/35521938/)
- **UMP, individualised.** Same paper: individualised models could be built for 81% of subjects; overall error 64 ms (range 32-147 ms); 71% of PVTs within prediction intervals (range 41-100%), described as a conservative estimate. [ABS] — [Priezjev et al. 2023](https://pubmed.ncbi.nlm.nih.gov/35521938/)
- UMP group-average error in the earlier validations: 7% to 36% across 14 sleep/wake conditions; within 2 standard errors of the data 87% of the time; 6% to 27% in the caffeine paper, "with greater accuracy for mild and moderate sleep loss than for severe". [ABS] — [Sleep 39(1)](https://pubmed.ncbi.nlm.nih.gov/26518594/); [Sleep 39(10)](https://pubmed.ncbi.nlm.nih.gov/27397562/)
- **2B-Alert individualisation study.** 21 healthy adults aged 18-34; 13 days at home with a diary, then 62 hours of total sleep deprivation in the lab; 5-minute PVTs every 3 hours (20 during deprivation). Results: the individual model came within about 10 ms of the best-fit model after 12 PVTs spanning the first 36 hours awake; average prediction error at the end of the 62 hours was 46 ms. [FT via page summary] — [Reifman et al. 2019, J Sleep Res](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- **The same paper states the app could not learn an individual's response during the at-home phase, when sleep was habitual**, that it "needs sleep deprivation to learn an individual's response", that this may limit widespread use, and that milder restriction (e.g. 5 h per night for a week) was untested. Individual-level prediction of daytime sleep effects, people over 40, and real-world performance were all listed as unvalidated. [FT via page summary] — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- The two parameters the 2B-Alert paper describes as most sensitive are the circadian amplitude and phase. [FT via page summary] — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- **Trait vulnerability (Van Dongen et al. 2004; well supported).** 21 healthy adults (age 21-38) each underwent 36 hours of total sleep deprivation three times, at least 2 weeks apart: twice after a week of 12 h in bed and once after a week of 6 h in bed. Intraclass correlation (share of variance due to stable differences between people) for impairment during deprivation: PVT lapses 0.675; KSS 0.904; word detection 0.922; digit symbol 0.815. Significant for all 13 measures. [FT, Table 2] — [Van Dongen et al. 2004, Sleep 27(3):423-433](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- After adjusting for each person's rested baseline, the trait remained for most measures (PVT 0.611; KSS 0.913). [FT, Table 3] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- **Prior sleep history mattered less than who the person was.** The week of restriction cut sleep by 4.1 h per day on average (4.6 h versus 8.5-8.8 h), yet "the effect of sleep history as operationalized in this experiment was minor relative to trait interindividual variability"; the sleep-history effect was not statistically significant for PVT. [FT] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- **Feeling sleepy and performing badly are separate traits.** Factor analysis gave three independent dimensions: self-rated sleepiness/fatigue/mood, cognitive processing, and sustained attention (PVT, which loaded on its own factor). People most impaired on one were not necessarily most impaired on another. [FT, Table 4] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- Vulnerability was not predicted by age, sex, self-reported habitual sleep duration or chronotype in that sample; pre-study Epworth sleepiness predicted the subjective measures only (about 27-31% of variance). [FT] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- An earlier study by the same group (10 subjects, two 40-hour deprivations) gave an intraclass correlation of 0.58 for PVT lapses. [FT, as cited in the 2004 introduction] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- "None of the currently available biomathematical models of performance can handle inter-individual differences unless the individuals are characterized in advance" (Van Dongen and colleagues, 2007, the paper that introduced Bayesian forecasting for this problem). [SNIP] — [PMC1978411](https://pmc.ncbi.nlm.nih.gov/articles/PMC1978411)
- **Three-process model in real life, individuals.** 136 aircrew, 8,040 KSS ratings (5,744 in the home time zone): residual standard deviation 1.42 KSS units after the model; standard deviation of stable between-person offsets 0.84 KSS units. Population reference limits: 75% of people within +0.57 KSS of the prediction, 90% within +1.07. The paper reports no R² or error per individual. [FT via page summary] — [Ingre et al. 2014, PLoS ONE](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- A 16-shift-worker study tested the three-process model's individual predictions (KSS every 2 h across three shifts); sleep onset/offset predictions were "generally close". [SNIP; alertness accuracy figures not seen] — [Åkerstedt, Axelsson & Kecklund 2007, Somnologie](https://link.springer.com/article/10.1007/s11818-007-0315-7)
- SAFTE field validation in 178 cabin crew: authors conclude it is valid "for population-level prediction", with inter-individual variability noted as a limitation. [SNIP] — [FAA technical report 2012/12](https://www.faa.gov/data_research/research/med_humanfacs/oamtechreports/2010s/2012/201212)

### Inferences
- In the aircrew data the model's whole circadian swing (about 0.9 KSS, see section 3) is smaller than the unexplained scatter of a single rating (1.42 KSS). A single-day forecast for one person therefore carries more noise than signal on the sleepiness scale; the model is informative about averages over many days, not about "today at 2 pm".
- The individualised UMP error (64 ms) being larger than the group-average error (43 ms) does not mean individualising hurts: the first is error against one person's noisy PVTs, the second against a smooth group mean. It does show that tens of milliseconds of unexplained variation per test is the floor to expect for one person. (The abstract does not give a like-for-like comparison.)
- The most decision-relevant finding for a desk app: individual parameters were learnable only when the person was pushed far from rested. On ordinary nights the PVT barely moves, so there is nothing for a learning algorithm to fit. An app for a rested worker cannot rely on 2B-Alert-style individualisation as published.
- What can plausibly be learned in the mild range is a per-person offset and time-of-day phase (the three-process paper fits exactly these), not sleep-loss vulnerability.

### Gaps
- No study found that individualises any model from data collected only in the 6-8 h range. **Untested.**
- Number of KSS ratings needed to fit a personal offset and phase: not reported in what was read.
- The Bayesian forecasting papers (Van Dongen et al. 2007; Smith et al. 2009) were not read; data-point requirements from those are missing.
- The conference abstract for 2B-Alert reports 13 adults where the journal paper reports 21; unresolved (possibly an interim analysis).

## 3. Validity in the mild range and for the afternoon dip

### Takeaway
The mild range is the weakest-evidenced part of the whole field: models are fitted mainly to 3-5 h nights and total sleep deprivation, the 6-hour condition produces measurable PVT decline only as it accumulates over many days, and people's own sleepiness ratings stop tracking it. The afternoon dip is real and partly built-in rather than caused by lunch, but in the one large real-life dataset the model's dip term became unnecessary once each person's circadian timing was allowed to vary.

### Cited Findings
- **Chronic 6 h restriction (well supported, lab).** 14 days at 4, 6 or 8 h in bed: deficits were cumulative and dose-dependent; 6 h or less produced deficits "equivalent to up to 2 nights of total sleep deprivation" by the end. Subjective sleepiness rose at first and then nearly levelled off, did not distinguish the 6 h and 4 h groups, and subjects "were largely unaware of these increasing cognitive deficits". [ABS/SNIP] — [Van Dongen et al. 2003, Sleep 26(2)](https://pubmed.ncbi.nlm.nih.gov/12683469/) ([copy](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Dinges_Sleep_26_3_2003.pdf))
- 7 days at 3, 5, 7 or 9 h in bed: PVT lapses rose steadily in the 3 h group; the 9 h group stayed at baseline. [ABS/SNIP; the 5 h and 7 h group results were not seen] — [Belenky et al. 2003, J Sleep Res](https://pubmed.ncbi.nlm.nih.gov/12603781/)
- UMP's fitting data included a 7 h and a 9 h condition, and its validation included 8-10 h control conditions; accuracy was reported as better for mild and moderate than for severe sleep loss. [ABS] — [Sleep 39(1)](https://pubmed.ncbi.nlm.nih.gov/26518594/); [Sleep 39(10)](https://pubmed.ncbi.nlm.nih.gov/27397562/)
- One week at 6 h in bed versus 12 h in bed changed subsequent vulnerability less than stable differences between people did (section 2). [FT] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- **Afternoon dip exists without lunch (well supported as a phenomenon).** "The post-lunch dip is a real phenomenon that can occur even when the individual has had no lunch and is unaware of the time of day"; linked to the 12-hour harmonic of the circadian system; a high-carbohydrate lunch makes it worse; extreme morning types may be more prone. [ABS] — [Monk 2005, Clin Sports Med, "The post-lunch dip in performance"](https://pubmed.ncbi.nlm.nih.gov/15892914/)
- **How models represent the dip.** The three-process model added a 12-hour component "U" specifically "to simulate the afternoon dip in alertness" (amplitude 0.5 alertness units, against 2.5 for the 24-hour rhythm). [SNIP for the quote; FT for the values] — [Åkerstedt, Folkard & Portin 2004 (copy)](https://cdn.craft.cloud/ca2895c5-8327-4824-8f06-e3438db1d6b7/assets/1.-Three-Process-Model-of-Alertness-Akerstedt-Folkard-Portin-2004.pdf); [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- **The dip term did not survive individual timing.** In the aircrew validation, U improved the fit only with the default circadian phase; once phase was adjusted by self-reported circadian type, U was dropped, and the authors question whether a 12-hour process is needed, suggesting it mostly compensated for mis-timed C. [FT via page summary] — [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- **Chronotype shifts the curve by about 2 hours.** Fitted circadian peak times: 14.61 h (morning types), 15.28 h (intermediate), 15.95 h (evening), 16.62 h (extreme evening); some individuals as late as about 20-21 h. Mean circadian amplitude about 0.91 KSS units. [FT via page summary] — [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- Dip size varies with personality, sex, meal type and task; one review reports stable extroverts and low-anxiety people showing the largest dip. [SNIP] — [Cardiff University repository review](https://orca.cardiff.ac.uk/166013/1/a763eac079ff1049836adc675353fe04.pdf)

### Inferences
- "Short night, expect a dip around 2 pm" combines two claims with different support. That an afternoon dip tends to occur: well supported at group level. That its depth today scales with last night's sleep after a 1-2 hour shortfall, for a given person: untested as far as I found. Models produce this pattern mechanically (lower sleep-pressure curve plus the same rhythm), but nobody appears to have checked the prediction against one person's afternoon measurements.
- A single short night within the 6-8 h range is below what the lab literature resolves on PVT. The 6 h effect becomes clear over a run of nights, so a rolling multi-night sleep-debt figure is better grounded than a last-night figure.
- Because self-rated sleepiness plateaus under chronic mild restriction while performance keeps falling, a forecast validated only against the user's own ratings would under-read accumulated debt; an objective short reaction test is the complementary check.
- The timing of the dip should be tied to the person's own rhythm (wake time or chronotype), not to 2 pm on the clock: published peak times alone span about 2 hours between types.

### Gaps
- No study found testing any model's prediction of afternoon-dip timing or depth in rested office workers. **Untested.**
- Size of the dip in PVT milliseconds or KSS units in rested people, and its between-person spread: not found in a readable primary source this session (Monk 2005 and Carrier & Monk 2000 would have it).
- Whether UMP, SAFTE or McCauley include a 12-hour term: not confirmed. (UMP's circadian term has several harmonics per the DTIC snippet, which would produce some afternoon structure, but this was not verified.)
- Full Belenky 2003 results for the 7 h group, the closest lab analogue to an ordinary short night: not read.

## 4. Inputs from consumer wearables and HealthKit

### Takeaway
Apple Watch detects sleep well and wake poorly, so it tends to overstate total sleep, by anywhere from a few minutes to about 40 minutes on average depending on the study, with large night-to-night scatter in one report. That size of error is about what the 2B-Alert authors say the model tolerates (30 minutes of sleep error giving at most about 10% prediction error), but no fatigue model driven by Apple Watch data has been validated against performance.

### Cited Findings
- **Independent, one night, 35 healthy adults aged 20-50, in-lab polysomnography, Apple Watch Series 8:** sleep-versus-wake sensitivity at least 95%; Apple underestimated wake by 7 min and deep sleep by 43 min and overestimated light sleep by 45 min; sleep duration "similar to PSG". Stage sensitivity 50.5-86.1%. [ABS] — [Robbins et al. 2024, Sensors 24(20):6532](https://pubmed.ncbi.nlm.nih.gov/39460013/)
- **Conference abstract, weaker evidence:** Apple Watch overestimated total sleep time by 39.4 ± 57.7 min and underestimated wake after sleep onset by 45.5 ± 54.6 min. [SNIP; abstract only, sample and watch model not seen] — [Sleep Advances abstract](https://academic.oup.com/sleepadvances/article/6/2/zpaf021/8090472)
- **Apple's own figures [VENDOR]:** median sleep sensitivity 97.9% on 299 validation nights; algorithm developed on 1,171 nights from 858 participants. — [Apple, Estimating Sleep Stages from Apple Watch, Oct 2025](https://www.apple.com/kr/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf)
- Across six consumer wearables against polysomnography (n = 62), specificity for detecting wake was 29-52%, kappa 0.21-0.53, and most devices differed significantly from polysomnography on total sleep time. [SNIP; whether Apple Watch was among the six was not confirmed] — [Hasselt University repository](https://documentserver.uhasselt.be/bitstream/1942/46017/1/A%20performance%20validation%20of%20six%20commercial.pdf)
- **Model sensitivity to sleep input error:** daily sleep-estimate errors of up to 30 minutes produced at most about 10% alertness prediction error in UMP; the app accepts either sleep time or time in bed. [FT via page summary] — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- **Wearable-driven models:** 2B-Alert can take sleep from a wrist actigraph, but its validation used manual entry. SAFTE has been run on 82 days of Oura Ring data from 2 people, compared with schedule- and survey-based inputs; outputs were sensitive to individual sleep habits; no performance outcome reported. [FT via summary; SNIP] — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949); [MHSRS abstract](https://mhsrs.health.mil/MHSRS/download/downloadabstractfile/5910)
- **HealthKit sleep analysis values:** inBed, awake, asleepCore (stages 1-2), asleepDeep (stage 3), asleepREM, asleepUnspecified (replaces the deprecated "asleep"). Each is a sample with start and end time; stage samples overlap an in-bed sample but not each other; `allAsleepValues` matches every asleep stage. — [Apple, HKCategoryValueSleepAnalysis](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis); [WWDC22 session 10005](https://developer.apple.com/wwdc22/10005)
- An Apple engineer on the developer forum reported that Apple Watch stopped writing inBed samples from watchOS 11 / iOS 18 because they were not accurate enough, with no replacement. [Forum post, not official documentation] — [Apple Developer Forums thread 766977](https://developer.apple.com/forums/thread/766977)

### Inferences
- What a model needs (sleep onset, wake time, total sleep) is what the watch measures best; sleep stages, where the watch is weakest, are not inputs to any of these models.
- Expect a systematic overstatement of sleep on restless nights specifically (quiet wakefulness is scored as sleep), which is exactly when a forecast would matter. A short-night forecast will be biased toward "you slept fine".
- With inBed samples gone on recent watchOS, bedtime and time-in-bed must be derived from the first and last asleep/awake samples of the night.
- A 30-60 minute input error is comparable to the 1-2 hour restriction the app wants to detect, so the signal-to-noise ratio on single nights is poor from the input side alone.

### Gaps
- No study found that drives a fatigue model with Apple Watch (or any consumer smartwatch) sleep data and checks the output against PVT or KSS in daily life. **Untested.**
- Reliable Bland-Altman bias and limits of agreement for Apple Watch total sleep time from a full paper: not obtained.
- Nap detection by Apple Watch and how naps appear in HealthKit: not verified (a forum thread exists, not read).

## 5. Existing apps and independent evidence

### Takeaway
I found no independent validation of any consumer alertness-forecast app (Rise, Timeshifter). Evidence exists for the models underneath the professional tools (three-process model for CrewAlert, SAFTE for Readi/FAST, UMP for 2B-Alert), at group level, in aircrew, rail and sleep-deprivation labs.

### Cited Findings
- **2B-Alert:** the only app with a published individual-level validation, in 21 people under 62 hours of sleep deprivation (section 2). A 2.0 version adds personalised caffeine recommendations. Research access only. — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949); [2B-Alert App 2.0 record](https://experts.arizona.edu/en/publications/2b-alert-app-20-personalized-caffeine-recommendations-for-optimal/)
- **CrewAlert (Jeppesen/Boeing):** the published study used a CrewAlert lite app to collect aircrew sleep logs and KSS ratings and validated the three-process model on them; that is evidence for the model in aircrew, not an accuracy figure for the product's individual predictions. — [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- **Fatigue Science Readi (SAFTE):** vendor states the Naval Medical Research Center found it "best-in-class". [VENDOR; source study not checked] — [Fatigue Science, Research & Validation](https://fatiguescience.com/?p=3909)
- **SAFTE:** validated at population level in 178 cabin crew (FAA) and against rail human-factors accident risk (r = -0.93 between group effectiveness bands and accident risk). [SNIP] — [FAA 2012/12](https://www.faa.gov/data_research/research/med_humanfacs/oamtechreports/2010s/2012/201212); [FRA report ORD-06/21](https://railroads.dot.gov/sites/fra.dot.gov/files/fra_net/17499/ord0621.pdf)
- **FAID:** a US Federal Railroad Administration report validated and calibrated it, though calibration required comparison against an already-validated model. [SNIP] — [FRA technical report](https://railroads.dot.gov/elibrary/procedures-validation-and-calibration-human-fatigue-models-fatigue-audit-interdyne-tool)
- CASA's 2024 material says it has reviewed certain applications and considers them suitable for "alertness consideration" by pilots. [SNIP, sentence truncated] — [CASA guidance page](https://www.casa.gov.au/biomathematical-fatigue-models-guidance)

### Inferences
- A consumer app that shows a daily "energy curve" from last night's sleep is presenting a group-average two-process curve shifted by the user's sleep times. Nothing found supports its accuracy for one person on one day.
- The r = -0.93 figure for SAFTE is a correlation across a handful of binned group averages; it says nothing about individual prediction and should not be quoted as accuracy.

### Gaps
- Rise: no peer-reviewed or independent validation found; which model it uses was not confirmed this session (commonly described as two-process based; unverified).
- Timeshifter: no independent validation found; it is a jet-lag light-timing planner rather than an alertness forecaster (unverified).
- Fatigue Science's listed validation papers were not read.

## 6. Caffeine, naps, light and meals

### Takeaway
Caffeine is modelled explicitly only in UMP / 2B-Alert, where it improved predictions substantially in sleep-deprived subjects. Naps are handled by any model that takes sleep episodes as input. Light is generally not an input to alertness prediction, and meals are not modelled by any of them.

### Cited Findings
- **Caffeine (well supported in sleep loss, untested in rested people):** UMP's caffeine factor improved predictions after caffeine by up to 70% across doses from repeated 200 mg to a single 600 mg, in schedules from 5 h sleep per night to 85 h awake. [ABS] — [Ramakrishnan et al. 2016, Sleep 39(10)](https://pubmed.ncbi.nlm.nih.gov/27397562/)
- **Naps:** UMP was validated on nap schedules; average error 15% on total sleep deprivation and nap schedules not used in development. [ABS] — [Sleep 39(1)](https://pubmed.ncbi.nlm.nih.gov/26518594/)
- **Sleep inertia** (grogginess after waking, including after naps) is a separate term in the three-process model (W). [FT via page summary] — [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679)
- **Light:** validation datasets are typically collected in constant dim light (under 50 lux awake, under 1 lux asleep, in Van Dongen 2004); IATA says some models can evaluate light exposure and napping as countermeasures. [FT; SNIP] — [Van Dongen et al. 2004](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf); [IATA annex, April 2025](https://www.iata.org/contentassets/5f976bb3ca2446f3a40e88b18dd61fbb/iata_hftf_uses_and_limitations_of_biomathematical_fatigue_models_annex_april_2025.pdf)
- **Meals:** the dip occurs without lunch; a high-carbohydrate lunch worsens it (Monk 2005). Meal size did not change reaction time but larger meals went with more occasional errors on attention tasks. A 10-person study found no significant high- versus low-carbohydrate difference. [ABS; SNIP; SNIP from press coverage] — [Monk 2005](https://pubmed.ncbi.nlm.nih.gov/15892914/); [Cardiff repository review](https://orca.cardiff.ac.uk/166013/1/a763eac079ff1049836adc675353fe04.pdf); [BBC Science Focus](https://www.sciencefocus.com/wellbeing/beat-afternoon-slump-without-nap-energy)
- **Workload and time on task:** IATA states models "may be better at detecting fatigue risk related to sleep restriction, instead of the fatigue risk in operations related to workload and long duties". [FT] — [IATA white paper, April 2025](https://www.iata.org/contentassets/5f976bb3ca2446f3a40e88b18dd61fbb/iata_hftf_bmm_limitations_of_fatigue_model_guidance_april_2025.pdf)

### Inferences
- A desk worker's morning coffee will shift the afternoon curve in a way none of the non-UMP models represent; ignoring caffeine is a real source of error for exactly the 2 pm question, and logging it is a burden on the user.
- "Time since a break" is a time-on-task effect. None of the models reviewed include it; it would have to be a separate, app-specific term with its own evidence base.
- Meal effects are small and inconsistent enough that omitting them loses little.

### Gaps
- Whether the caffeine model holds for habitual users at ordinary doses when rested: not addressed in what was read. **Untested** as far as found.
- Light as a direct alerting input to any of these models: no source found.
- Break and time-on-task effects on alertness in desk work: outside what was searched.

## 7. Criticisms, limits and regulatory position

### Takeaway
Industry and regulator guidance is consistent: model outputs are population averages that "may not be accurate for specific individuals", are for comparing schedules rather than judging a person, and must not be used alone. Nearly all validation comes from aviation, rail, shift work and sleep-deprivation labs in healthy young adults.

### Cited Findings
- IATA Human Factors Task Force white paper (April 2025), verbatim limitations [FT]:
  - "A model should not be used by individuals, operators or regulators as the sole go/no-go decision-making tool."
  - "Model outputs represent the population average and may not be accurate for specific individuals."
  - "The output of a model does not necessarily correlate to a safety risk."
  - "Model sleep predictions may not reflect actual sleep duration and quality which are fundamental to the validity of a model's output."
  - "It is important for BMM not to be used alone."
  - Models provide "metrics which can be used for relative comparisons of fatigue risks".
  — [IATA white paper](https://www.iata.org/contentassets/5f976bb3ca2446f3a40e88b18dd61fbb/iata_hftf_bmm_limitations_of_fatigue_model_guidance_april_2025.pdf)
- UK rail regulator: models "cannot consider the many individual factors which can make an individual more or less fatigued than a bio-mathematical model may suggest" and are appropriate only "as one element in a wider fatigue risk management system". [SNIP] — [ORR, Appendix D](https://www.orr.gov.uk/managing-rail-staff-fatigue/13-appendix-d-benefits-and-limitations-fatigue-risk-assessment-tools)
- Van Dongen 2004: models "currently treat individuals as being all the same". [SNIP] — [Van Dongen et al. 2004, ASEM](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_etal_ASEM_75_3_2004.pdf)
- Validation populations: UMP on young healthy adults under 40 in labs; 2B-Alert authors list older people, shift work, daytime sleep and real-world performance as unvalidated; three-process model on aircrew and shift workers; SAFTE on cabin crew and rail. — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949); [Ingre et al. 2014](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0108679); [FAA 2012/12](https://www.faa.gov/data_research/research/med_humanfacs/oamtechreports/2010s/2012/201212)
- UMP is built on simple reaction time; "its generalization to other performance measures is unknown". [FT via page summary] — [Reifman et al. 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC7378949)
- Performance on PVT, performance on cognitive-processing tasks and self-rated sleepiness are statistically independent dimensions of response to sleep loss. [FT] — [Van Dongen et al. 2004, Sleep](https://www.med.upenn.edu/uep/assets/user-content/documents/Van_Dongen_Sleep_27_3_2004.pdf)
- One review states SAFE and SAFTE "still lack peer-reviewed validation" for aviation. [SNIP; source paper and date not identified, possibly dated] — reported via search over [Ingre et al. 2014](https://pmc.ncbi.nlm.nih.gov/articles/PMC4203690)

### Inferences
- Summary of support for the proposed desk-app forecast:
  - **Well supported:** group-average shape of alertness across the day from sleep/wake timing; cumulative PVT decline over many nights of 6 h or less; large, stable differences between people; high watch sensitivity for sleep.
  - **Weakly supported:** that one person's curve can be personalised (shown only under severe sleep loss; offsets and phase fitted in aircrew); Apple Watch total sleep time within about 30-40 min on average; afternoon dip as a distinct modellable component.
  - **Untested:** any model driven by consumer-watch sleep predicting one rested individual's afternoon alertness; sensitivity of the forecast to a single 1-2 h short night; caffeine modelling in rested habitual users; generalisation from PVT to knowledge work.
- A defensible product framing is a relative, low-confidence expectation ("after several short nights, afternoons tend to be worse") that is checked against the user's own reaction tests or ratings, not a timed prediction presented as accurate. The regulatory "never alone" position maps directly onto pairing the forecast with a measurement.
- Knowledge work is closer to the "cognitive processing" dimension than to PVT; a PVT-calibrated forecast may not describe how well someone can think, even when it is right about reaction time.

### Gaps
- CASA, FAA and ICAO primary text on model limitations was not read (CASA page timed out; ICAO copy returned 404). The regulatory position here rests on IATA (industry body) full text and a UK rail regulator snippet.
- The critical literature by Dawson, Darwent and Roach on how such models should and should not be used was searched for but not retrieved.
- No published estimate found of how often a group-average model gets the direction of one individual's day-to-day change right in the mild range.
