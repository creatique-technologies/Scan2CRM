# Scan 2 CRM AI — Sample API Callouts
**Publisher:** Creatique Tech
**Package Namespace:** abcs
**Document Version:** 1.0
**Date:** March 2026

---

## Overview

This package makes exactly **one external API callout**: an HTTP POST to the OpenAI Responses API to extract structured data from a business card image. The callout is made from the Apex class `BCS_OpenAIService` via the Salesforce Named Credential `OpenAI_NC`.

The Authorization header is injected automatically by the Salesforce Named Credential framework and is **never present in Apex code or visible in logs**.

---

## Callout 1 — Business Card Extraction

### Endpoint
```
POST https://api.openai.com/v1/responses
```

### Apex Code Reference
**File:** `force-app/main/default/classes/BCS_OpenAIService.cls`
```apex
HttpRequest req = new HttpRequest();
req.setMethod('POST');
req.setEndpoint('callout:abcs__OpenAI_NC/v1/responses');
req.setHeader('Content-Type', 'application/json');
req.setBody(JSON.serialize(payload));
req.setTimeout(60000);
Http http = new Http();
HttpResponse res = http.send(req);
```

---

### Sample HTTP Request

```
POST /v1/responses HTTP/1.1
Host: api.openai.com
Authorization: Bearer sk-proj-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
Content-Type: application/json
Content-Length: 4821
User-Agent: SFDC-Callout/58.0
```

**Request Body:**
```json
{
  "model": "gpt-4.1-mini",
  "input": [
    {
      "role": "user",
      "content": [
        {
          "type": "input_text",
          "text": "Extract business card fields and return ONLY valid JSON with these exact keys: fullName, firstName, lastName, title, company, email, phone, mobile, fax, website, street, city, state, postalCode, country, extraPhones, rawText, confidence. Rules: phone = primary office/direct number. mobile = cell/mobile number. fax = fax number. extraPhones = JSON array of any additional numbers not fitting the above three fields. If a field is missing use empty string. extraPhones defaults to []. confidence is 0..1."
        },
        {
          "type": "input_image",
          "image_url": "data:image/jpeg;base64,/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoH..."
        }
      ]
    }
  ]
}
```

> **Note:** The `image_url` field contains a base64-encoded JPEG data URL of the business card image. The actual image data has been truncated above for brevity. In production, this is a complete base64 JPEG string up to ~1.2 MB.

---

### Sample HTTP Response — Success (200 OK)

```
HTTP/1.1 200 OK
Content-Type: application/json
openai-organization: org-xxxxxxxxxxxxxxxxxxxx
openai-processing-ms: 1842
openai-version: 2020-10-01
x-ratelimit-limit-requests: 500
x-ratelimit-limit-tokens: 200000
x-ratelimit-remaining-requests: 499
x-ratelimit-remaining-tokens: 199512
x-ratelimit-reset-requests: 120ms
x-ratelimit-reset-tokens: 144ms
x-request-id: req_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
cf-cache-status: DYNAMIC
cf-ray: xxxxxxxxxxxxxxxx-LHR
strict-transport-security: max-age=15724800; includeSubDomains
```

**Response Body:**
```json
{
  "id": "resp_xxxxxxxxxxxxxxxxxxxxxxxxxx",
  "object": "response",
  "created_at": 1741234567,
  "model": "gpt-4.1-mini",
  "output": [
    {
      "type": "message",
      "id": "msg_xxxxxxxxxxxxxxxxxxxxxxxxxx",
      "role": "assistant",
      "content": [
        {
          "type": "output_text",
          "text": "{\"fullName\":\"John Smith\",\"firstName\":\"John\",\"lastName\":\"Smith\",\"title\":\"Senior Sales Manager\",\"company\":\"Acme Corporation\",\"email\":\"john.smith@acme.com\",\"phone\":\"+1 415 555 0100\",\"mobile\":\"+1 415 555 0199\",\"fax\":\"\",\"website\":\"www.acme.com\",\"street\":\"123 Market Street, Suite 400\",\"city\":\"San Francisco\",\"state\":\"CA\",\"postalCode\":\"94105\",\"country\":\"USA\",\"extraPhones\":[],\"rawText\":\"John Smith | Senior Sales Manager | Acme Corporation | john.smith@acme.com | +1 415 555 0100 | 123 Market Street Suite 400 San Francisco CA 94105\",\"confidence\":0.97}"
        }
      ],
      "status": "completed"
    }
  ],
  "usage": {
    "input_tokens": 1024,
    "output_tokens": 128,
    "total_tokens": 1152
  },
  "status": "completed"
}
```

**Parsed `output_text` (extracted JSON):**
```json
{
  "fullName": "John Smith",
  "firstName": "John",
  "lastName": "Smith",
  "title": "Senior Sales Manager",
  "company": "Acme Corporation",
  "email": "john.smith@acme.com",
  "phone": "+1 415 555 0100",
  "mobile": "+1 415 555 0199",
  "fax": "",
  "website": "www.acme.com",
  "street": "123 Market Street, Suite 400",
  "city": "San Francisco",
  "state": "CA",
  "postalCode": "94105",
  "country": "USA",
  "extraPhones": [],
  "rawText": "John Smith | Senior Sales Manager | Acme Corporation...",
  "confidence": 0.97
}
```

---

### Sample HTTP Response — Quota Exceeded (429 Too Many Requests)

```
HTTP/1.1 429 Too Many Requests
Content-Type: application/json
retry-after: 30
x-ratelimit-limit-requests: 500
x-ratelimit-remaining-requests: 0
x-ratelimit-reset-requests: 30s
```

**Response Body:**
```json
{
  "error": {
    "message": "Rate limit reached for model `gpt-4.1-mini` in organization `org-xxx`. Limit: 500 RPM.",
    "type": "requests",
    "param": null,
    "code": "rate_limit_exceeded"
  }
}
```

**Apex handling:** The error is caught and the user sees a toast: *"OpenAI returned 429 (rate limit / quota). Please try again in 30–60 seconds."*

---

### Sample HTTP Response — Unauthorized (401)

```
HTTP/1.1 401 Unauthorized
Content-Type: application/json
```

**Response Body:**
```json
{
  "error": {
    "message": "Incorrect API key provided. You can find your API key at https://platform.openai.com/account/api-keys.",
    "type": "invalid_request_error",
    "param": null,
    "code": "invalid_api_key"
  }
}
```

**Apex handling:** Throws `OpenAIException` with message `"OpenAI call failed: 401 ..."` — surfaced to the user via `AuraHandledException`.

---

## Data Flow for This Callout

```
LWC (browser)
  │  base64 JPEG string
  ▼
BCS_Controller.extractBusinessCard()    [Apex]
  │  base64 JPEG string + mimeType
  ▼
BCS_OpenAIService.extractFromImageBase64()   [Apex]
  │  HTTP POST (Named Credential injects Authorization header)
  ▼
https://api.openai.com/v1/responses
  │  JSON response with output_text
  ▼
BCS_OpenAIService (parses output_text → BusinessCardDTO)
  │  BusinessCardDTO object
  ▼
BCS_Controller (returns to LWC)
  │  Serialized DTO
  ▼
LWC (renders extracted fields for user review)
```

---

## No Other External Callouts

This package makes **no other HTTP callouts** to any external system. All other operations (SOQL, DML, FeatureManagement) are internal to the Salesforce Platform.

---

*Document prepared for Salesforce AppExchange Security Review*
*Creatique Tech — sales@creatiquetech.com — http://www.creatiquetech.com*
