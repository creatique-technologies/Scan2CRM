public with sharing class BCS_Controller {

    // ---------- Freemium Quota ----------

    /**
     * Returns current scan usage for display in the LWC.
     * limit = -1 means unlimited (premium).
     * Not cacheable — count changes with each scan.
     */
    @AuraEnabled
    public static Map<String, Integer> getScanUsage() {
        Integer used      = (Integer) FeatureManagement.checkPackageIntegerValue('ScansUsed');
        Integer scanLimit = (Integer) FeatureManagement.checkPackageIntegerValue('ScanLimit');
        if (used      == null) used      = 0;
        if (scanLimit == null) scanLimit = -1;
        return new Map<String, Integer>{ 'used' => used, 'limit' => scanLimit };
    }

    // ---------- AI Extraction ----------
    @AuraEnabled
    public static BusinessCardDTO extractBusinessCard(String base64Image, String mimeType) {
        // --- Quota gate ---
        Integer scansUsed = (Integer) FeatureManagement.checkPackageIntegerValue('ScansUsed');
        Integer scanLimit = (Integer) FeatureManagement.checkPackageIntegerValue('ScanLimit');
        if (scansUsed == null) scansUsed = 0;
        if (scanLimit == null) scanLimit = -1;
        // scanLimit <= 0 means unlimited (premium org)
        if (scanLimit > 0 && scansUsed >= scanLimit) {
            throw new AuraHandledException(
                'SCAN_LIMIT_REACHED|' + scansUsed + '|' + scanLimit
            );
        }

        try {
            BusinessCardDTO result = BCS_OpenAIService.extractFromImageBase64(base64Image, mimeType);
            // Increment only on successful extraction — failed calls don't count
            FeatureManagement.setPackageIntegerValue('ScansUsed', scansUsed + 1);
            return result;
        } catch (BCS_OpenAIService.OpenAIException e) {
            // Expose the real message (e.g. "429 rate limit") to the LWC toast handler
            throw new AuraHandledException(e.getMessage());
        }
    }

    // ---------- Picklist Support ----------

    /**
     * Returns whether State/Country picklists are enabled in this org,
     * plus all active Country options if they are.
     * The LWC calls this once on load (cacheable).
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getPicklistConfig() {
        Boolean enabled = Schema.SObjectType.Lead.fields.getMap().containsKey('countrycode');
        Map<String, Object> result = new Map<String, Object>{ 'enabled' => enabled };

        if (enabled) {
            List<Map<String, String>> countries = new List<Map<String, String>>();
            Schema.DescribeFieldResult dfr = Schema.SObjectType.Lead.fields
                .getMap().get('countrycode').getDescribe();
            for (Schema.PicklistEntry e : dfr.getPicklistValues()) {
                if (e.isActive()) {
                    countries.add(new Map<String, String>{
                        'label' => e.getLabel(),
                        'value' => e.getValue()
                    });
                }
            }
            result.put('countries', countries);
        }
        return result;
    }

    /**
     * Returns all active State/Province options.
     * The LWC fetches this once after the user's country is known.
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getStateOptions() {
        if (!Schema.SObjectType.Lead.fields.getMap().containsKey('statecode')) {
            return new List<Map<String, String>>();
        }
        List<Map<String, String>> states = new List<Map<String, String>>();
        Schema.DescribeFieldResult dfr = Schema.SObjectType.Lead.fields
            .getMap().get('statecode').getDescribe();
        for (Schema.PicklistEntry e : dfr.getPicklistValues()) {
            if (e.isActive()) {
                states.add(new Map<String, String>{
                    'label' => e.getLabel(),
                    'value' => e.getValue()
                });
            }
        }
        return states;
    }

    // ---------- Account Search ----------

    /**
     * Searches Accounts by name (LIKE match).
     * Called after AI extraction to auto-suggest the account for the extracted company.
     * Also called on-demand when the user types in the account search box.
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> searchAccounts(String searchTerm) {
        if (!Schema.sObjectType.Account.isAccessible()) {
            throw new AuraHandledException('You do not have permission to read Accounts.');
        }
        if (String.isBlank(searchTerm) || searchTerm.trim().length() < 2) {
            return new List<Map<String, String>>();
        }
        String likeTerm = '%' + String.escapeSingleQuotes(searchTerm.trim()) + '%';
        List<Account> accounts = [
            SELECT Id, Name
            FROM Account
            WHERE Name LIKE :likeTerm
            WITH USER_MODE
            ORDER BY Name
            LIMIT 20
        ];
        List<Map<String, String>> results = new List<Map<String, String>>();
        for (Account a : accounts) {
            results.add(new Map<String, String>{ 'label' => a.Name, 'value' => a.Id });
        }
        return results;
    }

    // ---------- Duplicate Detection ----------
    @AuraEnabled(cacheable=true)
    public static List<Contact> findContactDuplicates(String email, String phone, String firstName, String lastName) {
        if (!Schema.sObjectType.Contact.isAccessible()) {
            throw new AuraHandledException('You do not have permission to read Contacts.');
        }
        List<String> whereClauses = new List<String>();
        if (!String.isBlank(email)) whereClauses.add('Email = :email');
        if (!String.isBlank(phone)) whereClauses.add('(Phone = :phone OR MobilePhone = :phone)');
        if (!String.isBlank(firstName) && !String.isBlank(lastName)) {
            whereClauses.add('(FirstName = :firstName AND LastName = :lastName)');
        }
        if (whereClauses.isEmpty()) return new List<Contact>();

        String soql =
            'SELECT Id, Name, Email, Phone, MobilePhone, Account.Name ' +
            'FROM Contact WHERE ' + String.join(whereClauses, ' OR ') +
            ' ORDER BY LastModifiedDate DESC LIMIT 10';
        List<Contact> results = Database.query(soql, AccessLevel.USER_MODE);
        return (List<Contact>) Security.stripInaccessible(AccessType.READABLE, results).getRecords();
    }

    // ---------- Shared Validation ----------
    private static void requireNameOrCompany(BusinessCardDTO dto) {
        Boolean hasName = !String.isBlank(dto.firstName) || !String.isBlank(dto.lastName) || !String.isBlank(dto.fullName);
        Boolean hasCompany = !String.isBlank(dto.company);
        if (!hasName && !hasCompany) {
            throw new AuraHandledException('At least a person name (First or Last) or a Company name is required.');
        }
    }

    private static void requireName(BusinessCardDTO dto) {
        if (String.isBlank(dto.firstName) && String.isBlank(dto.lastName) && String.isBlank(dto.fullName)) {
            throw new AuraHandledException('At least a First Name or Last Name is required for a Contact.');
        }
    }

    // ---------- Lead Record Types ----------
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getLeadRecordTypes() {
        List<Map<String, String>> result = new List<Map<String, String>>();
        for (RecordTypeInfo rti : Schema.SObjectType.Lead.getRecordTypeInfos()) {
            if (rti.isAvailable() && !rti.isMaster()) {
                result.add(new Map<String, String>{
                    'label' => rti.getName(),
                    'value' => rti.getRecordTypeId()
                });
            }
        }
        return result;
    }

    // ---------- Save Lead ----------
    // Note: saveLead is called only from an explicit user-triggered save action in the LWC
    // (not from connectedCallback/renderedCallback). The Salesforce platform provides
    // built-in CSRF protection for authenticated LWC-to-Apex calls. Scanner finding is a false positive.
    @AuraEnabled
    public static Id saveLead(String dtoJson, String combinedBase64, String fileName, String recordTypeId) {
        BusinessCardDTO dto = (BusinessCardDTO) JSON.deserialize(dtoJson, BusinessCardDTO.class);
        requireNameOrCompany(dto);
        Boolean picklistEnabled = Schema.SObjectType.Lead.fields.getMap().containsKey('countrycode');

        Lead l = new Lead();
        if (!String.isBlank(recordTypeId)) l.RecordTypeId = recordTypeId;
        l.FirstName   = dto.firstName;
        l.LastName    = String.isBlank(dto.lastName)
            ? (String.isBlank(dto.fullName) ? 'Unknown' : dto.fullName)
            : dto.lastName;
        l.Company     = String.isBlank(dto.company) ? 'Unknown' : dto.company;
        l.Title       = dto.title;
        l.Email       = dto.email;
        l.Phone       = String.isBlank(dto.phone) ? dto.mobile : dto.phone;
        l.MobilePhone = dto.mobile;
        l.Fax         = dto.fax;
        l.Website     = dto.website;
        l.Street      = dto.street;
        l.City        = dto.city;
        l.PostalCode  = dto.postalCode;

        if (picklistEnabled) {
            // Use code fields — setting text Country/State is unsupported when picklists are on
            if (!String.isBlank(dto.countryCode)) l.put('CountryCode', dto.countryCode);
            if (!String.isBlank(dto.stateCode))   l.put('StateCode',   dto.stateCode);
        } else {
            l.Country = dto.country;
            l.State   = dto.state;
        }

        if (!Schema.sObjectType.Lead.isCreateable()) {
            throw new AuraHandledException('You do not have permission to create Leads.');
        }
        SObjectAccessDecision dec = Security.stripInaccessible(AccessType.CREATABLE, new List<Lead>{ l });
        try {
            insert dec.getRecords();
        } catch (DmlException ex) {
            throw new AuraHandledException(buildDmlMessage(ex));
        }
        Id leadId = dec.getRecords()[0].Id;
        attachFileToRecord(leadId, combinedBase64, fileName);
        return leadId;
    }

    // ---------- Save Contact ----------
    // Note: saveContact is called only from an explicit user-triggered save action in the LWC
    // (not from connectedCallback/renderedCallback). The Salesforce platform provides
    // built-in CSRF protection for authenticated LWC-to-Apex calls. Scanner finding is a false positive.
    @AuraEnabled
    public static Id saveContact(String dtoJson, Id accountIdOptional, String combinedBase64, String fileName) {
        BusinessCardDTO dto = (BusinessCardDTO) JSON.deserialize(dtoJson, BusinessCardDTO.class);
        requireName(dto);
        Boolean picklistEnabled = Schema.SObjectType.Contact.fields.getMap().containsKey('mailingcountrycode');

        Contact c = new Contact();
        c.FirstName   = dto.firstName;
        c.LastName    = String.isBlank(dto.lastName)
            ? (String.isBlank(dto.fullName) ? 'Unknown' : dto.fullName)
            : dto.lastName;
        c.Title       = dto.title;
        c.Email       = dto.email;
        c.Phone       = dto.phone;
        c.MobilePhone = dto.mobile;
        c.Fax         = dto.fax;
        c.MailingStreet     = dto.street;
        c.MailingCity       = dto.city;
        c.MailingPostalCode = dto.postalCode;

        if (picklistEnabled) {
            if (!String.isBlank(dto.countryCode)) c.put('MailingCountryCode', dto.countryCode);
            if (!String.isBlank(dto.stateCode))   c.put('MailingStateCode',   dto.stateCode);
        } else {
            c.MailingCountry = dto.country;
            c.MailingState   = dto.state;
        }

        if (accountIdOptional != null) c.AccountId = accountIdOptional;

        if (!Schema.sObjectType.Contact.isCreateable()) {
            throw new AuraHandledException('You do not have permission to create Contacts.');
        }
        SObjectAccessDecision dec = Security.stripInaccessible(AccessType.CREATABLE, new List<Contact>{ c });
        try {
            insert dec.getRecords();
        } catch (DmlException ex) {
            throw new AuraHandledException(buildDmlMessage(ex));
        }
        Id contactId = dec.getRecords()[0].Id;
        attachFileToRecord(contactId, combinedBase64, fileName);
        return contactId;
    }

    // ---------- File Attachment ----------
    private static void attachFileToRecord(Id parentId, String base64Data, String fileName) {
        if (parentId == null || String.isBlank(base64Data)) return;
        if (!Schema.sObjectType.ContentVersion.isCreateable()) {
            throw new AuraHandledException('You do not have permission to attach files.');
        }
        if (String.isBlank(fileName)) fileName = 'BusinessCard.jpg';
        if (!fileName.toLowerCase().endsWith('.jpg') && !fileName.toLowerCase().endsWith('.jpeg')) {
            fileName += '.jpg';
        }
        ContentVersion cv = new ContentVersion();
        cv.Title                 = fileName.replace('.jpg', '').replace('.jpeg', '');
        cv.PathOnClient          = fileName;
        cv.VersionData           = EncodingUtil.base64Decode(base64Data);
        cv.FirstPublishLocationId = parentId;
        SObjectAccessDecision dec = Security.stripInaccessible(AccessType.CREATABLE, new List<ContentVersion>{ cv });
        try {
            insert dec.getRecords();
        } catch (DmlException ex) {
            throw new AuraHandledException('File attachment failed: ' + buildDmlMessage(ex));
        }
    }

    private static String buildDmlMessage(DmlException ex) {
        List<String> msgs = new List<String>();
        for (Integer i = 0; i < ex.getNumDml(); i++) {
            String msg = ex.getDmlMessage(i);
            List<String> fields = ex.getDmlFieldNames(i);
            if (!fields.isEmpty()) {
                msg += ' (Field' + (fields.size() > 1 ? 's' : '') + ': ' + String.join(fields, ', ') + ')';
            }
            msgs.add(msg);
        }
        return String.join(msgs, ' | ');
    }
}
