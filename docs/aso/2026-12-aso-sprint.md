# ASO sprint, week of 2026-12-09 (DRAFT, founder review)

Listing: "Resume AI - CV Builder", App Store ID 6776752349. Nothing here is in App
Store Connect. No build is submitted. Character counts were measured with Python
on 2026-12-09 (App Store counts characters, spaces included).

Copy rules applied (clean-copy, Resumely pack): Match Score always says
"estimate" / "הערכה"; no ATS pass/beat claims; no prices; no competitor names;
no claim about Hebrew PDF quality (see Risk 1).

## Risks found while drafting

1. **Hebrew PDF export is not QA'd.** `docs/qa/pdf-export-checklist.md:58-62`
   still has the three Hebrew/RTL PDF boxes unchecked. A Hebrew push brings
   users who will export Hebrew CVs. Run that checklist on a real iPhone before
   the Hebrew listing goes live. None of the copy below claims Hebrew PDF.
2. **The old Hebrew description may promise features that are not in the app.**
   `docs/app-store/he-metadata.md` lists interview prep, LinkedIn optimization
   and salary negotiation. The expert modes in code
   (`Features/V2/Expert/ExpertModesViewModel.swift:331-341`) are full rewrite,
   achievement quantifier, ATS report, summary lab, cover letter and screening
   answers. If the live Hebrew description still has those three lines, remove
   them. I did not check the live listing.
3. **Which localizations the Israel store reads is unverified.** Apple indexes
   more than one localization per storefront. I believe Israel reads Hebrew and
   English (U.S.), but I have not checked Apple's current table. Check it in
   App Store Connect help ("Localizations by storefront") before relying on it.

---

## 1. Hebrew keyword research

No volumes or ranks are given: I have no data source for Israeli App Store
volume. "Confidence" means how sure I am that Israeli job seekers type this
phrase, from language knowledge. It says nothing about volume.

Legend: **H** confident, **M** likely, **G** guess.

### A. Make a CV (core intent, best fit)
| Term | Conf. | Note |
|---|---|---|
| קורות חיים | H | Main target |
| קו"ח | H | Common short form. How Apple tokenizes the quote mark is unknown; keyword field uses קוח |
| רזומה | H | Loanword, widely used |
| cv | H | Israelis type the Latin letters |
| כתיבת קורות חיים | H | |
| בניית קורות חיים | M | |
| תבנית קורות חיים | H | |
| דוגמה לקורות חיים | H | Also דוגמאות |
| עיצוב קורות חיים | M | |
| קורות חיים באנגלית | H | Many Israelis apply in English |
| קורות חיים בעברית | M | |
| קורות חיים PDF | M | |
| מחולל קורות חיים | G | |

### B. Improve or tailor an existing CV (best match to the product)
| Term | Conf. | Note |
|---|---|---|
| התאמת קורות חיים למשרה | M | |
| שיפור קורות חיים | M | |
| בדיקת קורות חיים | M | |
| קורות חיים AI | M | |
| קורות חיים בינה מלאכותית | G | |

### C. Application documents
| Term | Conf. | Note |
|---|---|---|
| מכתב מקדים | H | App writes cover letters |
| מכתב מקדים באנגלית | M | |
| מכתב פנייה | M | |
| הגשת מועמדות | M | |
| שאלות סינון | G | App has screening answers |

### D. Job search (high traffic, weak fit: these users want job boards)
| Term | Conf. | Note |
|---|---|---|
| חיפוש עבודה | H | |
| דרושים | H | Job-board intent. Do not target |
| משרות | H | Job-board intent. Do not target |
| ראיון עבודה | H | App has no interview prep. Do not target |

### E. Audience and job titles
| Term | Conf. | Note |
|---|---|---|
| קורות חיים לסטודנט | M | |
| קורות חיים לחייל משוחרר | M | Israel-specific audience |
| קורות חיים ללא ניסיון | M | |
| קורות חיים להייטק | M | |
| קורות חיים למתכנת | G | |
| קורות חיים למורה | G | |
| קורות חיים לאחות | G | |
| קורות חיים למלצר | G | |

Guess: Hebrew prefixes (ל, ב, ו, ה) may stop Apple from matching a base word.
I do not know how Apple tokenizes Hebrew. Treat prefixed phrases as long-tail
until you test them.

### How to verify volume and rank yourself (free)

1. **App Store autocomplete (best free signal).** On an iPhone whose Apple
   Account is in the Israel store, type the first letters of each term in App
   Store search. Terms that autocomplete exist as searches; higher in the list
   usually means more searched. Screenshot the list once a week.
2. **Apple Search Ads popularity.** Sign up for Apple Search Ads Advanced,
   create a campaign for Israel, add keywords, and read the popularity score
   (1-100) beside each one. Leave the campaign paused: no spend. I have not
   checked that Search Ads currently serves Israel; the country list in the
   campaign form will tell you.
3. **Rank check.** Same Israel-store iPhone, search the term, scroll and count
   the position of "Resume AI - CV Builder". Log it in the tracking sheet. Use
   the same device each time; results can vary by account.
4. **Google Trends** (Israel, Hebrew) compares terms against each other. It is
   web search, not App Store search: use it only to rank terms relative to
   each other.

---

## 2. Hebrew localization draft

### Name (30 max)
| ID | Text | Chars |
|---|---|---|
| **N1 (pick)** | `קורות חיים - Resume AI` | 22 |
| N2 | `Resume AI: בניית קורות חיים` | 27 |
| N3 | `Resume AI: קורות חיים, רזומה` | 28 |

Why N1: the exact phrase you want to rank for, first, with "Resume AI" kept
for recognition. N3 packs a second term but reads like a keyword list.

### Subtitle (30 max)
| ID | Text | Chars |
|---|---|---|
| **S1 (pick)** | `רזומה מותאם לכל משרה` | 20 |
| S2 | `בדיקת התאמה למשרה לפני הגשה` | 27 |
| S3 | `רזומה ומכתב מקדים לכל משרה` | 26 |

Why S1: adds רזומה (second core term) and says what the app does.

### Keyword field (for N1 + S1)
```
cv,קוח,כתיבת,בניית,תבנית,דוגמה,מכתב,מקדים,עבודה,חיפוש,מועמדות,התאמה,באנגלית,סטודנט,משוחרר,הייטק
```
95 characters. No word from N1 or S1. If you pick S2, replace `התאמה` with
`שיפור`.

Fallback if App Store Connect counts bytes and refuses it (Hebrew letters are
2 bytes): `cv,קוח,כתיבת,תבנית,מכתב,מקדים,עבודה,דוגמה` (41 chars, 73 bytes).

### Promotional text (170 max)
```
מעלים קורות חיים, מדביקים מודעת דרושים, ורואים מה חסר לפני שמגישים. תיקונים שאתם מאשרים, מכתב מקדים וקובץ PDF, הכל מהאייפון.
```
124 characters.

### Description, first 3 lines
```
קורות חיים שמותאמים למשרה שאתם רוצים, ישירות מהאייפון.
מעלים קובץ PDF או Word, מדביקים את מודעת הדרושים או קישור אליה, ומקבלים הערכת התאמה ורשימה של מה שחסר.
מאשרים רק את התיקונים שמתאימים לכם, ומייצאים קורות חיים ומכתב מקדים כקובץ PDF.
```
Facts checked in code: PDF or DOCX upload up to 5 MB
(`Features/V2/Home/UploadCardCopy.swift:15`), job link input, cover letter
expert mode, PDF export.

---

## 3. English (U.S.) listing

Name stays `Resume AI - CV Builder`.

### Subtitle (30 max)
| ID | Text | Chars |
|---|---|---|
| **E1 (pick)** | `Tailor Your CV to Any Job` | 25 |
| E2 | `Job Match & Cover Letter` | 24 |
| E3 | `Fit Your CV to the Job Post` | 27 |

### Keyword field (for E1)
```
maker,template,cover,letter,match,application,career,checker,writer,format,pdf,ats,creator,editor
```
97 characters. No word from the name (resume, ai, cv, builder) or E1 (tailor,
your, to, any, job). Apple combines words across fields, so "resume maker",
"cv template" and "cover letter" are all covered. `ats` is a search term here,
not a claim. If you pick E2, drop `match`, `cover`, `letter` and add `tailor`,
`job`, `writing`.

### Promotional text (170 max)
```
See what a job post asks for that your resume is missing. Fix it with edits you approve, then export a PDF and cover letter from your iPhone.
```
141 characters.

### Description, first 3 lines
```
Tailor your resume to a real job before you apply.
Upload your CV as a PDF or Word file, paste the job post or its link, and get a Match Score estimate with the gaps that matter.
Approve only the edits you agree with, then export your resume and cover letter as a PDF from your iPhone.
```

---

## 4. Screenshot captions

Slots 1-5 match `MarketingScreenshotSlot` in
`Features/V2/Marketing/MarketingScreenshotView.swift:3-8`. Slot 6 is new and
needs a capture of the app in Hebrew.

| Slot | Screen | English | Hebrew |
|---|---|---|---|
| 1 | Tailor | Tailor your CV to the job you want | קורות חיים מותאמים למשרה שאתם רוצים |
| 2 | Score / blockers | Match Score estimate, section by section | הערכת התאמה לכל סעיף, לפני שמגישים |
| 3 | AI edits | You approve every edit | אתם מאשרים כל תיקון |
| 4 | Templates | Clean templates, export to PDF | תבניות נקיות וייצוא ל-PDF |
| 5 | Expert | Cover letter and screening answers too | גם מכתב מקדים ותשובות לשאלות סינון |
| 6 | App in Hebrew | Works in Hebrew and English | בעברית ובאנגלית |

Slot 6 claims the app interface, not the PDF. Keep it that way until Risk 1 is
closed. Before capturing the Hebrew set, check `MarketingScreenshotView` for
plain `String` text that will not translate (noted in `he-metadata.md`).

---

## 5. In-app rating prompt

Already in the app since 2026-07-23 (`c237db6`) on the main export path:
`Features/V2/Improve/OptimizedResumeView.swift:1501-1517`, gated by
`Core/Review/ReviewPromptGate.swift` (once per app version, skips internal
testers, only after a validated export, fires when the share sheet closes) and
logged as `app_store_review_requested`.

Gap fixed on this branch: the Preview screen's share button
(`Features/V2/Preview/ResumePreviewWebView.swift`) exported a PDF without asking
for a review. It now uses the same gate, sends
`app_store_review_requested` with `source = preview_export_success`, and only
asks after the share sheet for a successful export closes. Apple shows the
prompt at most 3 times in 365 days per user and may show nothing.

---

## 6. Tracking sheet

`docs/aso/2026-12-aso-tracking.csv`. Import it into Google Sheets or Numbers.
One row per check day (suggested: Monday and Thursday). Rank columns: write the
position, or `>200` when you stop scrolling.
