# Consumer camera measurement accuracy: ARKit / TrueDepth blendshapes for eye closure, blink duration and yawns

Evidence labels used throughout:
- **[DIRECT]** validated on ARKit / TrueDepth itself
- **[SIMILAR]** validated only on comparable technology (RGB landmarks, ML Kit, infrared driver cameras)
- **[UNTESTED]** no validation found
- **(snippet)** the figure comes from a search-result summary; I did not read the primary text, so check before quoting

Sources I read in full or in substantial part: Apple's BlendShapeLocation reference, Friedrichs & Yang 2010, Jie et al. 2018, Bonesso et al. 2025 (pages 1-13), and page-level summaries of Aldenhoven et al. 2026 and the eyelid-angle paper (arXiv 2511.19519).

## 1. Validation studies of ARKit / TrueDepth blendshapes for blinks, eye closure, blink duration or facial actions

### Takeaway
I found no study that validates ARKit `eyeBlink` or `jawOpen` against EOG, an eye tracker, high-speed video or manual frame coding. The one peer-reviewed ARKit blendshape evaluation (Sensors 2026) is about posed emotions at 30-40 cm and reports no per-blendshape accuracy.

### Cited Findings
- **[DIRECT, but not blink accuracy]** Aldenhoven et al. (Sensors, 2026) recorded all 52 ARKit blendshapes on an iPhone 14 Pro in 31 healthy adults (median age 28, range 22-87; 11 with glasses, 10 with beards) performing 36 blendshape-targeted movements and 7 emotions. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Same study: a cosine-similarity emotion classifier reached 68.3% accuracy against 58.9% for three human raters; per-emotion AUC at least 0.84. This is emotion classification, not eyelid measurement. (snippet) — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060); [PubMed](https://pubmed.ncbi.nlm.nih.gov/41682575/)
- Same study: `eyeBlink` and `jawOpen` were among the blendshapes with wide dynamic range (maximum values near 1.0, mean near 0.5 during the targeted movements); 17 of 52 blendshapes had means below 0.25; `jawLeft` peaked at only 0.45. No accuracy figure against ground truth is given for any single blendshape. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Same study: cross-talk exists. `eyeWide` and `eyeSquint` overlapped by 0.25 on each side, the authors note "unexpected co-activations (e.g., noseSneer with cheekSquint)", and regional correlations (brow-eye, cheek-mouth, mouth-jaw) were all significant at p < 0.001. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Same study: recordings came out at 60 fps for 80.67% of data and 30 fps for 19.23%, and the authors could not explain the inconsistency. So ARKit does not always deliver 60 fps. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Same study, stated limits: one device, good lighting, mostly frontal poses, posed expressions, about 30-40 cm distance, occlusion untested, glasses recorded but not analysed as a factor. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Apple publishes no accuracy figure. The reference defines each coefficient only as "the current position of that feature relative to its neutral configuration, ranging from 0.0 (neutral) to 1.0 (maximum movement)", and presents blendshapes as a way to animate characters. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation)
- A webcam-based blendshape method (arXiv 2601.08234) reports accuracy similar to ARKit 6, which treats ARKit as the reference, not as the thing under test. (snippet) — [arXiv 2601.08234](https://arxiv.org/abs/2601.08234)
- Developer reports of calibration and accuracy problems with ARKit eye signals exist for gaze (word-level reading on iPhone 14 Pro), which is anecdotal and not about eyelids. (snippet) — [Apple Developer Forums 803872](https://developer.apple.com/forums/thread/803872)

### Inferences
- ARKit `eyeBlink` and `jawOpen` do move through most of their 0-1 range for deliberate full movements, so they can separate "eyes shut" from "eyes open" and "mouth wide" from "mouth shut". How accurately they track intermediate eyelid positions is unknown.
- Every use of ARKit blendshapes for PERCLOS, blink duration or yawn counting is currently **[UNTESTED]** against research-grade instruments. A small in-house check (phone plus 240 fps slow-motion video of the same face, hand-coded) would be the first real evidence.

### Gaps
- No ARKit-versus-EOG, ARKit-versus-eye-tracker or ARKit-versus-high-speed-video blink study turned up in four differently worded searches. Absence from a web search is not proof none exists; Google Scholar and IEEE Xplore were not searched directly.
- No study of Face ID-class depth cameras from other vendors for eyelid measurement was found.
- Whether Aldenhoven et al. include supplementary per-blendshape traces for the blink movement was not checked.

## 2. Accuracy of comparable camera methods (EAR, ML Kit, MediaPipe, infrared driver monitoring)

### Takeaway
Under good conditions (frontal face, primary gaze, phone or webcam at 30 fps) camera blink detection reaches roughly 89-98% against manual coding. In real driving, an infrared driver camera from Seeing Machines gave usable eye signals only 70-90% of the time, and the authors concluded it was "not reliable enough to be the only reference".

### Cited Findings
- **[SIMILAR, phone RGB]** Bonesso et al. (2025) validated a phone app built on Google ML Kit eye-open probability plus normalised EAR against frame-by-frame annotation by an ophthalmologist: 28 healthy adults, 45 videos, 28,975 frames, iPhone 11 and 12 built-in cameras, primary gaze. Frame-level accuracy 98.36%, precision 98.41%, recall 96.97%, F1 97.68% (confusion matrix: 10,007 TP, 162 FP, 313 FN, 18,493 TN). — [arXiv 2511.14361](https://arxiv.org/abs/2511.14361)
- Same study: blink onset when eye-open probability drops below 0.75, end when it rises above 0.98; EAR criterion is a drop below 50% of the person's own open-eye baseline. The probability signal alone missed subtle and partial blinks, which is why EAR was added. — [arXiv 2511.14361](https://arxiv.org/abs/2511.14361)
- Same study: false positives came from landmark jitter, hand-held camera shake and low resolution, where EAR dipped with no eyelid movement. — [arXiv 2511.14361](https://arxiv.org/abs/2511.14361)
- **[SIMILAR, RGB]** A 2025 eyelid-angle paper reports 89.4% average blink detection accuracy on the DMD driver dataset (16 videos of about 5 minutes, 30 fps, 1,578 labelled blinks) and notes annotation inconsistencies in the ground truth. — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- Same paper: against synthetic ground truth, eyelid angle error was larger for nearly closed eyes (mean absolute error 18.3 degrees at a set angle of 0 degrees, falling to 4.1-7.6 degrees at wide openings). Camera estimates are least accurate exactly where PERCLOS needs them. — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- **[SIMILAR, infrared driver camera]** Friedrichs & Yang (2010) used the Seeing Machines Driver State Sensor (640x480 infrared camera, two IR pods, 60 Hz) over 30 real road drives, 23 drivers, 8 with glasses. Eye signals were "relatively good, especially for drivers without glasses". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Same study: after gating on head yaw (within 15 degrees) and eye-signal confidence (at least 55%), the system was active 70-90% of the time for most drives and about 60% for some drivers with glasses. The frame rate "often dropped and introduced measurement gaps of up to half a second". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Same study: correlation with self-rated sleepiness (KSS) was modest. Spearman 0.40 for baselined PERCLOS70, 0.27 for blink duration, about 0.5 for eye-closure speed measures. A neural network on all features classified awake / questionable / drowsy at 82.5% overall, but only 62.6% of drowsy samples were recognised. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Same study, conclusion: camera measures "provide a valuable contribution for a drowsiness reference, but are not reliable enough to be the only reference"; detection "works very well for some drivers, but is ill-posed for others". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- **[SIMILAR, research eye tracker]** A 2024 study on a Tobii Pro Spectrum found blink-rate agreement between pupil-size and eye-openness methods of F1 0.98 with the head centred in the tracking range. (snippet; source attribution uncertain) — [PMC11133197](https://pmc.ncbi.nlm.nih.gov/articles/PMC11133197/)
- **[SIMILAR, webcam]** A study using EAR on 30 fps laptop video found the camera as effective as an eye tracker at detecting blink-rate changes with task difficulty. This is rate, not duration. (snippet; primary source not identified) — [search summary, see arXiv 2511.19519 for related work](https://arxiv.org/html/2511.19519v1)
- Schmidt et al. (Behavior Research Methods, 2017/2018) compared EOG and a driver camera for blink detection across driver states; EOG is described as the more reliable method because of its high sampling rate. (snippet; paywalled, numbers not retrieved) — [Behavior Research Methods, doi 10.3758/s13428-017-0928-0](https://link.springer.com/article/10.3758/s13428-017-0928-0)
- Tools disagree with each other. Susman et al. (2026) compared MediaPipe, OpenFace, InsightFace and 3DDFA for blink velocity and amplitude and found tool-specific patterns; head pitch had a strongly positive effect in MediaPipe and a negative one in InsightFace and some 3DDFA models. The authors conclude the discrepancies reflect methodological bias. — [ACL Anthology 2026.signlang-1.47](https://aclanthology.org/2026.signlang-1.47/)

### Inferences
- The high phone figures (97-98%) describe blink *detection* in cooperative, front-facing, primary-gaze clips of healthy adults. They say nothing about closure degree, blink duration, or hours of unconstrained desk work.
- The driving result is the better guide to real use: expect a meaningful share of time with no valid eye signal, worse with glasses, and large differences between people.
- Blink counting is the most robust of the three target measures; closure degree and velocity are the least.

### Gaps
- No MediaPipe-blendshape-versus-EOG validation was found.
- No published accuracy for commercial driver monitoring systems (Seeing Machines, Smart Eye) newer than the 2010 study was retrieved.
- Schmidt et al. detection rates by driver state could not be read (paywall).

## 3. Frame rate needed to time blink duration

### Takeaway
60 Hz is adequate to detect blinks and to sort them into coarse duration classes, and is judged inadequate for velocity and fine duration work; 30 fps is widely called marginal. Closure-time measures such as PERCLOS are far less demanding than blink kinematics.

### Cited Findings
- With a 60 Hz infrared driver camera: "The detection of eye blinks works well for this frame rate but the calculation of the blinking velocity becomes more inaccurate." — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Svensson is cited as stating the sampling frequency should be at least 500 Hz when measuring blink characteristics such as duration. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- In synthetic videos, measured blink closing duration fell by 32% between 30 Hz and 50 Hz, which the authors call a likely systematic bias; most other blink features converged at higher rates. — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- Same paper, synthetic blink detection accuracy: 51% at 10 Hz, 95% at 30 Hz, 95% at 50 Hz. Detection saturates by 30 Hz; timing does not. — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- A drowsiness classifier trained at one frame rate and tested at another degraded sharply (98% same-rate at 30 Hz versus 46-69% mixed-rate), so features do not transfer across frame rates. — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- A 2025 review says blinks last roughly 100-400 ms, so standard 30 fps video cannot supply the detail bio-signals give, though the field still uses 30 fps with deep learning. (snippet) — [Biomedical Engineering Letters 2025](https://link.springer.com/article/10.1007/s13534-025-00522-3)
- A 240 fps camera was reported as sufficient for blink analysis and comparable to EOG sampling rates (snippet) — [Biomedical Engineering Letters 2025](https://link.springer.com/article/10.1007/s13534-025-00522-3). Another paper puts the need at over 100 fps for precise blink parameters, above the 30-60 fps of typical driver monitoring (snippet) — [arXiv 2010.08278](https://arxiv.org/pdf/2010.08278).
- Counterpoint: an NEC paper reports slow eyelid closure can be captured at about 5 fps, matching a conventional system at 15 fps. (snippet) — [NEC Technical Journal](https://www.nec.com/en/global/techrep/journal/g18/n02/180221.html)
- The UTA-RLDD drowsiness dataset was recorded below 30 fps, which its authors say makes blinks harder to see. (snippet) — [arXiv 1904.07312](https://arxiv.org/pdf/1904.07312)
- Friedrichs & Yang set a minimum blink duration of 130 ms and define blink duration between half-amplitude points; microsleep events are closures longer than 0.5 s. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)

### Inferences
- Arithmetic, not a cited result: at 60 fps samples are 16.7 ms apart, so a duration measured between two threshold crossings carries up to about one frame of error at each end, roughly plus or minus 17 ms. For a 300 ms cut-off that is about 6%. At 30 fps it is about plus or minus 33 ms, or 11%. A normal 100-150 ms blink spans 6-9 frames at 60 fps and 3-5 at 30 fps.
- So 60 fps supports "was this blink 300 ms or longer" with a narrow grey zone (blinks of about 280-320 ms may be classified either way). 30 fps doubles that zone. Neither supports closing or opening velocity.
- PERCLOS is a share of time and tolerates low frame rates; it is the least frame-rate-sensitive of the three targets.
- Frame drops matter more than nominal rate: timestamps, not frame counts, should drive duration, and a gap during a closure makes that blink's duration unknowable.

### Gaps
- Whether ARKit applies temporal smoothing to blendshape coefficients (which would lengthen apparent blink duration and blunt peaks) is undocumented. **[UNTESTED]**
- No study measures blink-duration error of any 60 fps consumer camera against EOG or high-speed video with Bland-Altman limits.
- Thermal throttling or low light forcing ARKit to 30 fps over long sessions is unquantified beyond the unexplained 19% of 30 fps recordings in Aldenhoven et al.

## 4. Confounds: downward gaze, head pose, glasses, lighting, distance, occlusion, squinting and smiling

### Takeaway
Downward gaze is the best-documented false-closure source: the upper lid follows the eye down and a camera in front sees a narrowed eye. Studies handle it with duration floors, head-pose gating, confidence gating and per-person baselines, and none report a validated fix. Glasses and light were the two unsolved problems in the one real-world infrared study.

### Cited Findings
- **Downward gaze.** "A major problem is vertical looks to the dashboard, instrument cluster or head-unit. Such eye movements often occur with short blinks." The authors set a 130 ms minimum blink duration to reject them, and still report that "many of the vertical looks to the dashboard are still recognized as blinks". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- A patent on telling a glance from a closure labels a brief partial closure as a downward glance when head pitch moves down past a threshold (example plus or minus 5 degrees), measured relative to the pitch just before the suspected closure. A claimed design, not validated research. (snippet) — [US 11144756](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/11144756)
- ARKit has separate coefficients: `eyeBlinkLeft` is "closure of the eyelids over the left eye" and `eyeLookDownLeft` is "movement of the left eyelids consistent with a downward gaze". Apple describes look-down in terms of eyelid movement, which is the same anatomy the blink coefficient reads. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation)
- **Head pose.** EAR "is inherently viewpoint dependent, as it relies on 2D landmark distances that distort under head rotation". — [arXiv 2511.19519](https://arxiv.org/html/2511.19519v1)
- Head pitch biases blink amplitude and velocity estimates, in opposite directions for different tools (strongly positive in MediaPipe, negative in InsightFace). — [ACL Anthology 2026.signlang-1.47](https://aclanthology.org/2026.signlang-1.47/)
- The Seeing Machines pipeline suppressed blink detection during head rotation, when confidence dropped, and outside 15 degrees of yaw. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Kalidokit, a MediaPipe-based library, ships a `stabilizeBlink` heuristic that adjusts blink values by head rotation with a maximum rotation setting. A library heuristic, not a validated result. (snippet) — [Kalidokit](https://github.com/h030162/kalidokit)
- **Glasses.** Open issue listed by the authors: "Reflections on glasses lead to bad signal quality". Valid-signal time fell to about 60% for some glasses wearers against 70-90% otherwise, even with IR pods placed to minimise reflections. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- **Lighting.** "Varying light conditions during daytime driving pose problems for the eye signal tracking", including sun backlight, for an infrared system. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- In the original PERCLOS validation work, glare from other equipment prevented video scoring in 4 of 14 subjects. (snippet; attribution to this review uncertain) — [PMC10108649](https://pmc.ncbi.nlm.nih.gov/articles/PMC10108649/)
- **Squinting and smiling.** ARKit separates `eyeSquint` ("contraction of the face around the left eye") and `cheekSquint` from `eyeBlink`, but the only evaluation found shows co-activation between neighbouring eye and cheek shapes and a 0.25 overlap between `eyeWide` and `eyeSquint`. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation); [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- **Occlusion.** Hands over the face are common and informative: hand-over-face gestures were generally more frequent in the drowsy phase, and hand-covered yawns defeat mouth-geometry methods. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- **Between-person differences.** "Baselining was needed, as it was observed that there are huge variations between different drivers, especially regarding to blink duration and frequency." The first 15 minutes of each drive served as the awake baseline. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- A limit of PERCLOS itself, independent of the camera: it "detects fatigue too late and fails to detect participants that are drowsy with eyes wide open". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)

### Inferences
- Desk work is a harder case than driving for the look-down confound. A driver glances down briefly; a person reading a keyboard, phone or lower monitor holds a lowered gaze for seconds to minutes, so a duration floor cannot reject it. Sustained look-down would read as sustained partial closure and inflate PERCLOS directly.
- Practical handling implied by the literature: gate eye-closure samples on head pitch and yaw, on `eyeLookDown` being low, and on tracking confidence; score PERCLOS only over the gated-in time and report how much time that was. Whether `eyeLookDown` actually separates from `eyeBlink` during real downward gaze on ARKit is **[UNTESTED]**.
- Real closure and look-down differ in two checkable ways: closure is usually bilateral with no change in head pitch and drives `eyeBlink` toward 1.0, while look-down should saturate at a partial value. A threshold near full closure is safer than one in the mid-range.
- TrueDepth uses its own infrared illumination, so room lighting should matter less than for RGB methods, but glasses reflections in infrared were still a problem for the driver camera. For ARKit this is **[UNTESTED]**.

### Gaps
- No study quantifies how much downward gaze inflates PERCLOS, on any camera.
- No test of ARKit `eyeBlink` under known gaze angles, head pitch, glasses, or smiling.
- No data on a camera placed below eye level (phone on a desk looking up), which changes the apparent eyelid aperture and is the likely desk geometry.

## 5. Working range of TrueDepth face tracking and behaviour when tracking is lost

### Takeaway
The proposed 0.5-1 m range is outside anything validated. Published ARKit work sits at 30-40 cm, one technical source gives the TrueDepth projector a range of about 40 cm, and Apple declines to say which sensor face tracking relies on.

### Cited Findings
- The only blendshape evaluation recorded at 40 cm on a tripod and states that "a distance of approximately 30-40 cm yielded robust tracking", without testing other distances. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- A KIT publication describes TrueDepth as an infrared dot-pattern sensor with a range of up to 40 cm; two studies report sub-millimetre depth accuracy at close range only. (snippet) — [KIT repository](https://publikationen.bibliothek.kit.edu/1000159135/177522581)
- ARKit eye-to-phone distance on an iPhone X had errors from 0.88% to 9.07% depending on head position, at phone-reading distances; head size, position, device model and temperature affected accuracy. (snippet) — [Sensors 23(9):4486 / PMC10181530](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC10181530/)
- An Apple engineer, asked how far face tracking still relies on TrueDepth: "ARFaceTrackingConfiguration's usage of any particular hardware is an implementation detail, it should not make a difference to your app how it achieves the results it achieves." — [Apple Developer Forums 765494](https://developer.apple.com/forums/thread/765494)
- Developers report poor TrueDepth depth quality beyond 2 m; no authoritative answer in the thread. (snippet) — [Apple Developer Forums 128643](https://developer.apple.com/forums/thread/128643)
- Blendshapes "are computed based on the captured image", per Apple's reference. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation)
- Developer write-ups note that ARKit may fail to track the eyes during a blink. (snippet, anecdotal) — [AR-Eye-Tracker README](https://github.com/Shiru99/AR-Eye-Tracker)

### Inferences
- At 0.5-1 m the face covers fewer infrared dots and fewer image pixels than at the 30-40 cm where ARKit has been studied. Eyelid aperture is a few millimetres, so it is the feature most exposed to that loss. Blendshape quality at desk distance should be measured, not assumed.
- Tracking loss must be handled as missing data, never as "eyes open" or "eyes closed". The driver study's approach is the model: require confidence, measure the share of valid time, and expect it below 100%.
- A specific hazard for PERCLOS: if tracking drops when the head nods forward or the eyes close for long, the most informative moments go missing, biasing PERCLOS downward.

### Gaps
- Apple's stated maximum face-tracking distance, and the documented behaviour of `ARFaceAnchor.isTracked` and of blendshape values on tracking loss (frozen at last value, or anchor removed), were not retrieved; the relevant Apple pages returned no body text. Check the `isTracked` reference directly.
- No independent test of ARKit blendshape quality against distance exists in what I found. **[UNTESTED]**
- Whether newer iPhones' smaller TrueDepth modules changed range is unknown.

## 6. Is a blendshape threshold of 0.8 the same as "80% eyelid closure" for PERCLOS?

### Takeaway
No source supports treating them as equal. PERCLOS P80 is defined on physical lid position (classically, coverage of the pupil, scored by trained humans); an ARKit coefficient is a unitless animation weight between "neutral" and "maximum movement" with no published mapping to millimetres or percent.

### Cited Findings
- PERCLOS is "the proportion of time in three minutes that the eyes are at least 80% closed", first defined by Wierwille et al. — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- A review describes PERCLOS as the percentage of eyelid closure over the pupil over time, reflecting slow closures ("droops") and not blinks; it was introduced by Wierwille et al. in 1994 and validated against PVT lapses by Dinges et al. in 1998, with scoring by trained humans viewing video. (snippet) — [PMC10108649](https://pmc.ncbi.nlm.nih.gov/articles/PMC10108649/); [Dinges et al. 1998, FHWA](https://rosap.ntl.bts.gov/view/dot/113)
- Definitions vary across studies; some use 30% eye opening or other criteria. (snippet) — [PMC10108649](https://pmc.ncbi.nlm.nih.gov/articles/PMC10108649/)
- Variants in use on the same camera data: PERCLOS80, PERCLOS70, and baselined versions; the best-correlated one in that study was the baselined 70% version (Spearman 0.40 with KSS). — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- Apple's definition of the coefficient: position "relative to its neutral configuration, ranging from 0.0 (neutral) to 1.0 (maximum movement)". No statement of linearity or of what physical closure a value represents. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation)
- Observed ARKit ranges differ by blendshape and some never approach 1.0 even for deliberate maximal movement (`jawLeft` peaked at 0.45), so 1.0 is not guaranteed to mean a person's own maximum. — [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)
- Drowsy people often do not fully reopen their eyes: mean eye opening between blinks "was also observed to be a good indicator as the drivers often do not completely open their eyes any more during sleepiness". — [Friedrichs & Yang 2010](https://www.iss.uni-stuttgart.de/forschung/publikationen/friedrichs_iv2010.pdf)
- A phone blink app found a generic eye-open probability missed partial blinks until a per-person baseline (EAR below 50% of own open-eye value) was added. — [arXiv 2511.14361](https://arxiv.org/abs/2511.14361)

### Inferences
- A fixed 0.8 cut-off is an uncalibrated proxy. Three things can break the equivalence: a non-linear mapping from lid position to coefficient, a "neutral" that is not this person's resting open eye (hooded lids, ptosis, glasses, camera below eye level), and a ceiling below 1.0 for a full blink.
- The defensible approach is per-person calibration: record the person's own resting-open value and their own full-blink peak, then place the threshold at 80% of the way between them. This matches the baselining the driving literature found essential.
- The baseline drifts in the direction of interest: as someone tires, the resting value rises. A baseline taken once when alert, not a rolling one, is needed or the measure will normalise away the signal.
- A measure built this way should be described as "PERCLOS-like", since no one has shown it agrees with human-scored P80.

### Gaps
- No published curve relating ARKit `eyeBlink` to measured eyelid aperture. **[UNTESTED]**
- No data on between-person or between-device variation in resting `eyeBlink` value.
- The original Wierwille and Dinges reports were not read directly, so the exact scoring rule (pupil coverage versus proportion of individual maximum aperture) is from secondary summaries.

## 7. Yawn detection from mouth opening

### Takeaway
Mouth opening alone confuses yawns with speech, laughter and eating; duration is the strongest cheap discriminator, since spontaneous yawns averaged about 6 seconds. Reported accuracies near 95% come from trained classifiers that add appearance and eye-region features, not from a jaw-open threshold, and none use ARKit.

### Cited Findings
- **[SIMILAR, RGB]** Jie et al. (2018) recorded 12 participants (7 men, 5 women, ages 19-56) in a driving simulator, once after 24 hours without sleep and once rested, 90 minutes each. They labelled 123 spontaneous yawns with a mean duration of about 6.28 seconds. — [Jie et al. 2018, FG workshop](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- Same study: yawn frequency was significantly higher in the drowsy phase (one-tailed paired t-test, p < 0.01), though several participants yawned rarely or never in either phase. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- Same study: a linear SVM on mouth openness plus HOG and LBP appearance features from mouth and eye regions (OpenFace landmarks) reached 94.63% accuracy and F1 of 92.77% with leave-one-participant-out validation on balanced frames (15,903 yawn, 16,330 non-yawn including speaking). — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- Same study on geometry-only methods: they find it "difficult to differentiate between normal mouth opening (e.g. speaking, smiling, coughing) and yawning", are sensitive to face pose, beards and lighting, and mostly cannot detect hand-covered yawns. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- A classic rule: yawn when mouth height-to-width ratio exceeds 0.5 for more than 20 frames at 30 fps (about 0.67 s), from Wang & Shi 2005 as cited. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- "A single frame of an open mouth can be due to either speaking or yawning", which is why still-image datasets are unreliable. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf)
- YawDD, the standard benchmark, contains acted yawns from people who are not drowsy; its dashboard set has 322 videos covering silent driving, talking or singing, and yawning. — [Jie et al. 2018](https://www.cl.cam.ac.uk/~mmam3/pub/FG2018-HBU-yawining.pdf); [YawDD, IEEE DataPort](https://ieee-dataport.org/open-access/yawdd-yawning-detection-dataset)
- YawDD's video-level labels mark many non-yawn frames as yawns; relabelling at frame level (YawDD+) improved frame accuracy by up to 6% and reached 99.34% classification accuracy and 95.69% detection mAP with learned models. (snippet) — [arXiv 2512.11446](https://arxiv.org/abs/2512.11446)
- ARKit offers the relevant coefficients: `jawOpen` ("an opening of the lower jaw"), `mouthClose` ("closure of the lips independent of jaw position"), `mouthFunnel`, and `mouthSmile`. `jawOpen` had wide dynamic range in the one evaluation. — [Apple: ARFaceAnchor.BlendShapeLocation](https://developer.apple.com/documentation/arkit/arfaceanchor/blendshapelocation); [Sensors 26(3):1060](https://www.mdpi.com/1424-8220/26/3/1060)

### Inferences
- A yawn rule for blendshapes should require sustained high `jawOpen` for seconds, not a peak: with a 6-second mean, a floor of about 2-3 seconds would reject nearly all speech syllables and most laughs while keeping most yawns. This threshold is my suggestion, not a tested value.
- Extra discriminators available from the same data: speech and chewing oscillate (repeated open-close cycles) where a yawn is one slow rise, hold and fall; laughing drives `mouthSmile`; yawns often come with eye narrowing or closure, which the Cambridge study exploited through eye-region features.
- Hand-covered yawns will be missed or will break tracking. Since covering correlates with drowsiness, yawn counts are a lower bound.
- Yawns are sparse and vary greatly between people, so a count is a weak stand-alone signal; it is supporting evidence at best.
- ARKit yawn counting is **[UNTESTED]**; the 95% figures are **[SIMILAR]** and come from simulator video with trained classifiers.

### Gaps
- No false-positive rate for a plain mouth-ratio or jaw-open threshold on talking, eating or laughing was found.
- No study of yawn detection during desk work, video calls or eating.
- The distribution of yawn durations (not just the mean) was not reported, so the miss rate of a 2-3 second floor cannot be estimated.
- Suppressed or closed-mouth yawns are not addressed by any source found.
