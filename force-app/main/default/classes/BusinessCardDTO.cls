public class BusinessCardDTO {
    @AuraEnabled public String fullName;
    @AuraEnabled public String firstName;
    @AuraEnabled public String lastName;
    @AuraEnabled public String title;
    @AuraEnabled public String company;
    @AuraEnabled public String email;
    @AuraEnabled public String phone;
    @AuraEnabled public String mobile;
    @AuraEnabled public String fax;
    @AuraEnabled public String website;

    @AuraEnabled public String street;
    @AuraEnabled public String city;
    @AuraEnabled public String state;       // AI-extracted text (e.g. "Maharashtra")
    @AuraEnabled public String postalCode;
    @AuraEnabled public String country;     // AI-extracted text (e.g. "India")

    // Resolved picklist codes — set by LWC after user selects/confirms.
    // Populated only when State/Country picklists are enabled in the org.
    @AuraEnabled public String countryCode; // e.g. "IN"
    @AuraEnabled public String stateCode;   // e.g. "MH"

    // Additional phone numbers found on the card that didn't fit phone/mobile/fax
    @AuraEnabled public List<String> extraPhones;

    @AuraEnabled public String rawText;      // optional for debugging
    @AuraEnabled public Decimal confidence;  // 0..1 (model-estimated)
}
