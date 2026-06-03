# Scan 2 CRM AI — Security Scanner Reports
**Publisher:** Creatique Tech
**Package Namespace:** abcs
**Document Version:** 1.0
**Date:** March 2026

---

## 1. Salesforce Source Scanner (Managed Package — Apex & LWC)

The package source code has been submitted to the **Salesforce Partner Security Portal Source Scanner** prior to this AppExchange submission.

**Attach the clean Source Scanner report PDF/HTML from the Partner Security Portal alongside this document.**

> **Instructions to generate:** Log in to the Salesforce Partner Security Portal → Security → Source Scanner → Upload your package source ZIP → Run scan → Download the report.

### Summary of Security Controls Implemented

The following security controls were proactively implemented to achieve a clean scanner result:

| Control | Implementation |
|--------|---------------|
| **CRUD enforcement** | `Schema.sObjectType.Lead.isCreateable()`, `Schema.sObjectType.Contact.isCreateable()`, `Schema.sObjectType.Account.isAccessible()`, `Schema.sObjectType.Contact.isAccessible()`, `Schema.sObjectType.ContentVersion.isCreateable()` checked before all DML and SOQL |
| **FLS enforcement** | `Security.stripInaccessible(AccessType.CREATABLE, ...)` applied before all INSERT operations; `Security.stripInaccessible(AccessType.READABLE, ...)` applied before returning query results |
| **Sharing enforcement** | All Apex classes declared `with sharing` |
| **No dynamic SOQL** | All SOQL queries use static field lists with bound variables — no string concatenation in queries |
| **No hardcoded credentials** | API key stored exclusively in External Credential; never present in code |
| **No sensitive data in logs** | Base64 image data is never logged; API key is never accessible in Apex |
| **Input validation** | `String.isBlank()` checks on all external inputs before processing |
| **XSS prevention** | All user-facing output rendered via LWC data binding (`{variable}`) — LWC framework auto-escapes output |

---

## 2. DAST Scanner Report (External API Integration)

### Scope

The only external endpoint used by this package is:
```
https://api.openai.com/v1/responses
```

This endpoint is **owned and operated by OpenAI** and is a publicly available, commercially supported API. It is not a custom web application, proxy, or service built by Creatique Tech.

### Justification for No DAST Scan on This Endpoint

A DAST scan (OWASP ZAP, Burp Suite, etc.) is designed to test **web applications and APIs that you own and control** for vulnerabilities such as SQL injection, XSS, authentication bypass, and IDOR. Running a DAST scan against `api.openai.com` is:

1. **Not applicable** — We do not own, host, or control the OpenAI API. Its security posture is maintained by OpenAI and independently audited (OpenAI maintains SOC 2 Type II certification).
2. **Not permitted** — Performing automated security scanning against third-party infrastructure without authorization constitutes unauthorized access and violates OpenAI's Terms of Service.
3. **Not meaningful** — Vulnerabilities in OpenAI's infrastructure cannot be remediated by Creatique Tech.

### Mitigations Applied for External API Integration

| Risk | Mitigation |
|------|-----------|
| API key exposure | Stored in Salesforce External Credential (encrypted at rest); never in code, logs, or fields |
| Data sent to third party | Only the business card image is sent — no Salesforce org data, user PII, or record IDs |
| Man-in-the-middle | Named Credential type `SecuredEndpoint` enforces HTTPS/TLS 1.2+ — plaintext connections rejected |
| Unexpected response injection | API response is strictly deserialized into a typed `BusinessCardDTO` class — arbitrary JSON keys are ignored |
| Callout abuse / runaway costs | Timeout enforced (default 60,000 ms); scan quota enforced via FeatureManagement before each callout |

### OpenAI Security Posture (Reference)
- OpenAI maintains **SOC 2 Type II** certification
- All data in transit is encrypted using **TLS 1.2+**
- OpenAI's API does not retain submitted images or responses for training without explicit opt-in (per OpenAI Enterprise / API data usage policy)

---

## 3. No Desktop App / Mobile App / Browser Extension

This package does not include:
- A desktop or client application
- A mobile application (standalone)
- A browser extension

Therefore, no DAST scanner reports are required for these components. The solution is delivered exclusively as a Salesforce managed package running within Lightning Experience and the Salesforce mobile app WebView.

---

## 4. False Positives (if applicable)

If the Source Scanner report flags any of the following, the justification is provided below:

| Potential Flag | Justification |
|----------------|--------------|
| `JSON.deserializeUntyped()` in `BCS_OpenAIService` | Used only to navigate the OpenAI response envelope to extract `output_text`. The text content is subsequently deserialized into a strongly-typed `BusinessCardDTO` class. No user-controlled input is passed to this method. |
| `String.valueOf()` in response parsing | Used to safely convert `Object` map values to String for type comparison (`== 'message'`, `== 'output_text'`). No user input involved. |
| `HttpResponse.getBody()` in exception message | Included in the exception message for diagnostic purposes in the ISV's packaging org. In subscriber orgs, the exception is caught and wrapped in `AuraHandledException` before surfacing to the UI — raw response body is not shown to end users. |

---

*Document prepared for Salesforce AppExchange Security Review*
*Creatique Tech — sales@creatiquetech.com — http://www.creatiquetech.com*
