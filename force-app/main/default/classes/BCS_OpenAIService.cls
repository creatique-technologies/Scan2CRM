public with sharing class BCS_OpenAIService {
    private static final String RESPONSES_PATH = '/v1/responses';

    public class OpenAIException extends Exception {}

    private static BCS_Config__mdt getConfig() {
        BCS_Config__mdt config = BCS_Config__mdt.getInstance('Default_Config');
        if (config == null) {
            throw new OpenAIException('BCS_Config__mdt record "Default_Config" not found.');
        }
        return config;
    }

    public static BusinessCardDTO extractFromImageBase64(String base64Image, String mimeType) {
        if (String.isBlank(base64Image)) {
            throw new OpenAIException('Image data is empty.');
        }
        if (String.isBlank(mimeType)) mimeType = 'image/jpeg';

        BCS_Config__mdt config = getConfig();
        String NC = 'callout:' + config.Named_Credential__c;

        // Build data URL per OpenAI guidance (base64 data URL) :contentReference[oaicite:9]{index=9}
        String dataUrl = 'data:' + mimeType + ';base64,' + base64Image;

        String model = config.Model__c;

        Map<String, Object> payload = new Map<String, Object>{
            'model' => model,
            'input' => new List<Object>{
                new Map<String, Object>{
                    'role' => 'user',
                    'content' => new List<Object>{
                        new Map<String, Object>{ 'type' => 'input_text', 'text' =>
                            'Extract business card fields and return ONLY valid JSON with these exact keys: ' +
                            'fullName, firstName, lastName, title, company, email, phone, mobile, fax, website, ' +
                            'street, city, state, postalCode, country, extraPhones, rawText, confidence. ' +
                            'Rules: phone = primary office/direct number. mobile = cell/mobile number. ' +
                            'fax = fax number. extraPhones = JSON array of any additional numbers not ' +
                            'fitting the above three fields (e.g. a second office line). ' +
                            'If a field is missing use empty string. extraPhones defaults to []. ' +
                            'confidence is 0..1.'
                        },
                        new Map<String, Object>{
                            'type' => 'input_image',
                            'image_url' => dataUrl
                        }
                    }
                }
            }
        };

        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint(NC + RESPONSES_PATH);
        req.setHeader('Content-Type', 'application/json');
        // Auth is handled by Named Credential :contentReference[oaicite:10]{index=10}
        req.setBody(JSON.serialize(payload));
        req.setTimeout((Integer) config.Timeout__c);

        Http http = new Http();
        HttpResponse res = http.send(req);

        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new OpenAIException('OpenAI call failed: ' + res.getStatusCode() + ' ' + res.getBody());
        }


        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

        String outputText = tryExtractTextFromOutput(parsed);
        if (String.isBlank(outputText)) {
            throw new OpenAIException('OpenAI response did not contain output text.');
        }
        outputText = outputText.replace('```', '').replace('json', '');

        // Parse the model-returned JSON
        BusinessCardDTO dto;
        try {
            dto = (BusinessCardDTO) JSON.deserialize(outputText, BusinessCardDTO.class);
        } catch (Exception e) {
            // Safety: return rawText so you can debug prompt tuning without logging base64.
            dto = new BusinessCardDTO();
            dto.rawText = outputText;
        }
        return dto;
    }

    private static String tryExtractTextFromOutput(Map<String, Object> parsed) {
        Object out = parsed.get('output');
       
        if (!(out instanceof List<Object>)) return null;
        for (Object item : (List<Object>) out) {
            if (!(item instanceof Map<String, Object>)) continue;
            Map<String, Object> m = (Map<String, Object>) item;
            if (String.valueOf(m.get('type')) == 'message') {
                // Structure can vary; keep this defensive.
                Object content = m.get('content');
                if (content instanceof List<Object>) {
                    for (Object c : (List<Object>) content) {
                        if (c instanceof Map<String, Object>) {
                            Map<String, Object> cm = (Map<String, Object>) c;
                            if (String.valueOf(cm.get('type')) == 'output_text') {
                                return String.valueOf(cm.get('text'));
                            }
                        }
                    }
                }
            }
        }
        return null;
    }
}