# Scan 2 CRM AI — Solution Architecture and Usage
**Publisher:** Creatique Tech
**Package Namespace:** abcs
**Document Version:** 1.0
**Date:** March 2026

---

## 1. Overview

Scan 2 CRM AI is a 100% native Salesforce Second-Generation Managed Package (2GP) that enables Salesforce users to upload business card images and automatically create Leads or Contacts using AI-powered data extraction. No external servers, proxies, or middleware are involved. All processing occurs either on the Salesforce Platform or directly between Salesforce and the OpenAI API.

---

## 2. Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                        SALESFORCE ORG (Subscriber)                  │
│                                                                      │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │              Lightning Web Component (LWC)                    │  │
│  │           businessCardScanner (runs in browser)               │  │
│  │                                                                │  │
│  │  1. User uploads front/back card image                        │  │
│  │  2. Canvas API resizes + compresses to JPEG (client-side)     │  │
│  │  3. Base64 string sent to Apex via @AuraEnabled callout       │  │
│  └──────────────────────────┬────────────────────────────────────┘  │
│                             │ Apex Wire / Imperative Call            │
│  ┌──────────────────────────▼────────────────────────────────────┐  │
│  │                   BCS_Controller (Apex)                       │  │
│  │  • Enforces CRUD/FLS via Security.stripInaccessible()         │  │
│  │  • Enforces scan quota via FeatureManagement API              │  │
│  │  • Delegates AI extraction to BCS_OpenAIService               │  │
│  └──────────────────────────┬────────────────────────────────────┘  │
│                             │                                        │
│  ┌──────────────────────────▼────────────────────────────────────┐  │
│  │               BCS_OpenAIService (Apex)                        │  │
│  │  • Reads config from BCS_Config__mdt (model, timeout, NC)     │  │
│  │  • Builds JSON payload with base64 image                      │  │
│  │  • Sends HTTP POST via Named Credential (OpenAI_NC)           │  │
│  └──────────────────────────┬────────────────────────────────────┘  │
│                             │ HTTPS (TLS 1.2+)                       │
│  ┌──────────────────────────▼────────────────────────────────────┐  │
│  │         Named Credential: OpenAI_NC (SecuredEndpoint)         │  │
│  │         External Credential: OpenAI_EC (Custom auth)          │  │
│  │         • Injects Authorization: Bearer <API_KEY> header      │  │
│  │         • API key never visible in Apex or LWC code           │  │
│  └──────────────────────────┬────────────────────────────────────┘  │
└─────────────────────────────┼───────────────────────────────────────┘
                              │ HTTPS POST to api.openai.com
┌─────────────────────────────▼───────────────────────────────────────┐
│                     OpenAI API (External)                           │
│              https://api.openai.com/v1/responses                    │
│              Model: gpt-4.1-mini (vision)                           │
│  • Receives: base64 JPEG image + extraction prompt                  │
│  • Returns: structured JSON (name, company, email, phone, etc.)     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Information Flow — Step by Step

| Step | Actor | Action | Data Involved |
|------|-------|--------|---------------|
| 1 | User (Browser) | Uploads business card image via file input | Raw image file (stays in browser memory) |
| 2 | LWC (Browser) | Resizes and compresses image using Canvas API | Image converted to JPEG base64 string — never leaves browser until step 3 |
| 3 | LWC → Apex | Calls `BCS_Controller.extractBusinessCard()` with base64 string | Base64 JPEG, MIME type |
| 4 | Apex | Checks scan quota via `FeatureManagement.checkPackageIntegerValue()` | ScansUsed, ScanLimit integers |
| 5 | Apex | Reads configuration from `BCS_Config__mdt` | Named Credential API name, model name, timeout |
| 6 | Apex → OpenAI | HTTP POST via Named Credential to `https://api.openai.com/v1/responses` | Base64 image + extraction prompt; Authorization header injected by Named Credential |
| 7 | OpenAI → Apex | HTTP 200 response with JSON payload | Extracted text fields: name, title, company, email, phone, address, etc. |
| 8 | Apex → LWC | Returns `BusinessCardDTO` to LWC | Structured extracted data (no PII from Salesforce) |
| 9 | User | Reviews and edits extracted fields in LWC form | — |
| 10 | LWC → Apex | Calls `saveLead()` or `saveContact()` | DTO fields, optional AccountId, base64 image for file attachment |
| 11 | Apex | Applies `Security.stripInaccessible()`, inserts Lead/Contact, creates ContentVersion | Salesforce record created in org |
| 12 | Apex | Increments `ScansUsed` via `FeatureManagement.setPackageIntegerValue()` | Integer counter only |

---

## 4. Authentication

### 4.1 Salesforce User Authentication
Standard Salesforce session authentication. Users must be logged into Salesforce. The LWC runs in the user's session context. Apex runs `with sharing` — Salesforce's row-level sharing rules are automatically enforced.

### 4.2 OpenAI API Authentication
- Each subscriber provides their own OpenAI API key.
- The key is stored in the Salesforce **External Credential** (`OpenAI_EC`) as a Named Principal parameter using the Custom authentication protocol.
- Salesforce encrypts the key at rest using platform-level encryption.
- At callout time, Salesforce's Named Credential framework automatically injects the header `Authorization: Bearer <API_KEY>` into the HTTP request.
- **The API key is never accessible in Apex code, LWC JavaScript, debug logs, or any Salesforce field.**
- Access to the credential is controlled by a Permission Set Mapping on the External Credential principal — only users assigned the mapped permission set can make callouts using this credential.

---

## 5. Encryption on Data Transfer

| Data Transfer Leg | Encryption |
|------------------|------------|
| Browser → Salesforce (LWC to Apex) | HTTPS / TLS 1.2+ enforced by Salesforce Platform |
| Salesforce → OpenAI API | HTTPS / TLS 1.2+ enforced by Salesforce Named Credential (SecuredEndpoint type) |
| OpenAI API → Salesforce | HTTPS / TLS 1.2+ |
| Data at rest in Salesforce | Standard Salesforce platform encryption (API keys in External Credential are encrypted at rest) |

The Named Credential type is `SecuredEndpoint`, which enforces HTTPS and prevents downgrade attacks.

---

## 6. Data Touchpoints

### Data Sent to OpenAI
| Data | Description | Necessary? |
|------|-------------|-----------|
| Base64 JPEG image | The business card image uploaded by the user | Yes — required for AI extraction |
| Extraction prompt | A static text instruction (no user data) | Yes — instructs the model |

**No Salesforce record data, user PII, org IDs, or authentication tokens are sent to OpenAI.**

### Data Received from OpenAI
| Data | Description |
|------|-------------|
| Extracted JSON | Name, title, company, email, phone, address fields extracted from the card image |

OpenAI does not persist the image or extracted data beyond their standard API request lifecycle per their data usage policies.

### Data Stored in Salesforce
| Object | Data Stored | When |
|--------|-------------|------|
| Lead | Extracted contact fields from business card | When user clicks "Save as Lead" |
| Contact | Extracted contact fields from business card | When user clicks "Save as Contact" |
| ContentVersion / ContentDocument | JPEG image of the scanned business card | Attached to Lead or Contact on save |
| BCS_Config__mdt | AI model name, Named Credential name, timeout, contact info | Package default; subscriber-editable |

---

## 7. Package Components

| Component | Type | Purpose |
|-----------|------|---------|
| `businessCardScanner` | Lightning Web Component | Main scanner UI |
| `bcsSetupGuide` | Lightning Web Component | Post-install setup guide tab |
| `bcsImagePreviewModal` | Lightning Web Component | Image preview modal |
| `BCS_Controller` | Apex Class | AuraEnabled controller — CRUD/FLS enforced |
| `BCS_OpenAIService` | Apex Class | HTTP callout service to OpenAI |
| `BusinessCardDTO` | Apex Class | Data transfer object |
| `BCS_AllTests` | Apex Class | Test class (≥75% coverage) |
| `OpenAI_NC` | Named Credential (SecuredEndpoint) | Secure endpoint for OpenAI API |
| `OpenAI_EC` | External Credential (Custom) | Stores subscriber's API key securely |
| `BCS_Config__mdt` | Custom Metadata Type | Subscriber-editable configuration |
| `BCS_User` | Permission Set | App access, Apex class access |
| `ScanLimit` | Feature Parameter (LmoToSubscriber) | Per-subscriber scan quota set by ISV |
| `ScansUsed` | Feature Parameter (SubscriberToLmo) | Per-org scan usage counter |

---

## 8. Basic Usage Instructions

### Post-Installation (Admin)
1. **Enter API Key:** Go to Setup → Named Credentials → External Credentials tab → OpenAI EC → Edit the OpenAI_Principal → enter `Bearer sk-proj-YOUR_KEY` in the Authorization field.
2. **Grant Callout Access:** On the same External Credential page, under Permission Set Mappings, create a new mapping to a permission set or profile of your choice.
3. **Assign BCS User Permission Set:** Go to Setup → Permission Sets → BCS User → Manage Assignments → assign to all users who need access.

### Using the App (End User)
1. Open the **Scan 2 CRM AI** tab from the navigation bar.
2. Click **Choose File** under "Front of Card" (and optionally "Back of Card") to upload images.
3. Click **Scan Card** — the AI processes the image and populates the form fields.
4. Review and edit the extracted fields as needed.
5. Click **Save as Lead** or **Save as Contact**.
6. The record is created in Salesforce with the card image attached as a file.

---

*Document prepared for Salesforce AppExchange Security Review*
*Creatique Tech — sales@creatiquetech.com — http://www.creatiquetech.com*
