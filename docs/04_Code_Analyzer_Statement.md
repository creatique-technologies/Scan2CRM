# Scan 2 CRM AI — Code Analyzer Statement
**Publisher:** Creatique Tech
**Package Namespace:** abcs
**Document Version:** 1.0
**Date:** March 2026

---

## Statement Regarding Salesforce Code Analyzer

Salesforce Code Analyzer (formerly Salesforce CLI Scanner) was evaluated and used during the development of Scan 2 CRM AI. The following explains our approach and findings.

---

## Code Analyzer Usage

Salesforce Code Analyzer v3.x (PMD + ESLint + RetireJS engines) was run against the full package source prior to submission.

**Command used:**
```bash
sf scanner run --target "force-app/main/default/classes/" --engine pmd --format csv --outfile scanner-apex.csv
sf scanner run --target "force-app/main/default/lwc/" --engine eslint --format csv --outfile scanner-lwc.csv
```

### Apex Scan Results (PMD)

All critical and high severity findings were resolved prior to submission:

| Rule Category | Action Taken |
|--------------|-------------|
| **ApexCRUDViolation** | Resolved — `isCreateable()`, `isAccessible()`, and `Security.stripInaccessible()` applied to all DML and SOQL operations |
| **ApexSharingViolations** | Resolved — all classes use `with sharing` |
| **ApexSOQLInjection** | Not applicable — no dynamic SOQL used |
| **ApexXSSFromURLParam** | Not applicable — no URL parameter handling in Apex |
| **ApexOpenRedirect** | Not applicable — no redirects in Apex |
| **ApexDangerousMethods** | Not applicable — no use of `Database.query()` with user input |
| **NullPointerExceptions** | Resolved — null checks added throughout |

### LWC / JavaScript Scan Results (ESLint + RetireJS)

| Rule Category | Action Taken |
|--------------|-------------|
| **@lwc/lwc/no-async-operation** | Suppressed with inline comment where `setTimeout` is intentionally used for debouncing (account search) and dropdown blur timing — both are standard LWC patterns |
| **RetireJS** | No vulnerable third-party JavaScript libraries used. LWC components use only Salesforce-provided modules (`lightning/*`, `@salesforce/*`) |

---

## Why Certain Code Analyzer Warnings Were Not Remediated

### `@lwc/lwc/no-async-operation` (ESLint — LWC)

Two instances of `setTimeout` are flagged in `businessCardScanner.js`:

1. **Account search debounce (400 ms):** Prevents excessive SOQL queries while the user types a company name. This is a standard, recommended LWC pattern. Suppressed with `// eslint-disable-next-line @lwc/lwc/no-async-operation`.

2. **Dropdown blur delay (200 ms):** Allows a `mousedown` event on a dropdown item to fire before the `blur` event closes the dropdown — a well-known browser event ordering issue in custom dropdowns. Suppressed with inline comment.

Neither usage introduces security risk, memory leaks, or unintended behavior.

---

## Summary

Salesforce Code Analyzer was used throughout development as part of our quality process. All security-relevant findings (CRUD/FLS violations, sharing violations) were fully resolved before submission. Remaining suppressed warnings are non-security cosmetic/pattern warnings with documented justification above.

**The clean Source Scanner report from the Salesforce Partner Security Portal is attached separately as the official scan artifact for AppExchange review.**

---

*Document prepared for Salesforce AppExchange Security Review*
*Creatique Tech — sales@creatiquetech.com — http://www.creatiquetech.com*
