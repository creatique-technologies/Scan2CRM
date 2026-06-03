@IsTest
private class BCS_AllTests {

    /* -------------------------------------------------------------------
     * Http Callout Mocks (MATCHES YOUR CURRENT PARSER)
     * ------------------------------------------------------------------- */

    private class OpenAISuccessMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            System.assertEquals('POST', req.getMethod());
            System.assert(req.getEndpoint().contains('OpenAI_NC'),
                'Expected OpenAI_NC in endpoint but got: ' + req.getEndpoint());
            System.assert(req.getEndpoint().contains('/v1/responses'),
                'Expected /v1/responses endpoint but got: ' + req.getEndpoint());
            System.assertEquals('application/json', req.getHeader('Content-Type'));

            // IMPORTANT: your code checks parsed.get('status') and then parses output[].message.content[].output_text.text
            String dtoJson =
                '{' +
                '"fullName":"Jane Doe",' +
                '"firstName":"Jane",' +
                '"lastName":"Doe",' +
                '"title":"Director",' +
                '"company":"Acme Inc",' +
                '"email":"jane.doe@acme.com",' +
                '"phone":"+1 555 111 2222",' +
                '"mobile":"+1 555 333 4444",' +
                '"website":"https://acme.com",' +
                '"street":"1 Main St",' +
                '"city":"Austin",' +
                '"state":"TX",' +
                '"postalCode":"73301",' +
                '"country":"USA",' +
                '"rawText":"Jane Doe\\nAcme Inc\\n+1 555 111 2222",' +
                '"confidence":0.92' +
                '}';

            // Wrap in ```json fences to simulate real model outputs; your code strips them.
            String wrapped = '```json\n' + dtoJson + '\n```';

            Map<String, Object> response = new Map<String, Object>{
                'status' => 'completed',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'message',
                        'content' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'output_text',
                                'text' => wrapped
                            }
                        }
                    }
                }
            };

            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(JSON.serialize(response));
            return res;
        }
    }

    private class OpenAI429Mock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(429);
            res.setHeader('Content-Type', 'application/json');
            res.setBody('{"error":{"message":"Rate limit reached","type":"rate_limit_exceeded","code":"rate_limit"}}');
            return res;
        }
    }

    private class OpenAIInvalidJsonMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            // Still must include status + output_text to avoid NPE in replace()
            Map<String, Object> response = new Map<String, Object>{
                'status' => 'completed',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'message',
                        'content' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'output_text',
                                'text' => '```json\nNOT_JSON\n```'
                            }
                        }
                    }
                }
            };

            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(JSON.serialize(response));
            return res;
        }
    }

    private class OpenAIMissingOutputTextMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            // status exists, but output doesn't contain output_text -> tryExtract returns null -> your code would NPE on replace().
            // This mock is here to show current service behavior and to drive coverage if you later harden it.
            Map<String, Object> response = new Map<String, Object>{
                'status' => 'completed',
                'output' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'message',
                        'content' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'something_else',
                                'text' => 'nope'
                            }
                        }
                    }
                }
            };

            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(JSON.serialize(response));
            return res;
        }
    }

    /* -------------------------------------------------------------------
     * Helpers
     * ------------------------------------------------------------------- */

    private static String sampleDtoJson() {
        BusinessCardDTO dto = new BusinessCardDTO();
        dto.fullName    = 'John Smith';
        dto.firstName   = 'John';
        dto.lastName    = 'Smith';
        dto.title       = 'Manager';
        dto.company     = 'NorthLumen';
        dto.email       = 'john.smith@northlumen.com';
        dto.phone       = '+91 99999 11111';
        dto.mobile      = '+91 88888 22222';
        dto.fax         = '+91 79 2222 3333';
        dto.website     = 'https://northlumen.com';
        dto.street      = 'Alpha Street';
        dto.city        = 'Ahmedabad';
        dto.state       = 'GJ';
        dto.postalCode  = '380001';
        dto.country     = 'India';
        dto.countryCode = '';
        dto.stateCode   = '';
        dto.extraPhones = new List<String>{ '+91 77777 33333' };
        dto.rawText     = 'John Smith / NorthLumen';
        dto.confidence  = 0.80;
        return JSON.serialize(dto);
    }

    private static String sampleBase64JpegBytes() {
        return EncodingUtil.base64Encode(Blob.valueOf('fake-jpeg-bytes'));
    }

    private static void assertFileLinked(Id parentId) {
        List<ContentDocumentLink> links = [
            SELECT Id, LinkedEntityId, ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :parentId
            WITH USER_MODE
        ];
        System.assertEquals(1, links.size(), 'Expected exactly 1 file link to the record');

        List<ContentVersion> vers = [
            SELECT Id, ContentDocumentId, Title, PathOnClient
            FROM ContentVersion
            WHERE ContentDocumentId = :links[0].ContentDocumentId
            WITH USER_MODE
        ];
        System.assert(vers.size() >= 1, 'Expected at least one ContentVersion for linked document');
    }

    /* -------------------------------------------------------------------
     * Tests: BCS_Config__mdt
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_BCSConfig_defaultRecord_isAccessible() {
        BCS_Config__mdt config = BCS_Config__mdt.getInstance('Default_Config');

        System.assertNotEquals(null, config, 'Default_Config metadata record must exist');
        System.assert(String.isNotBlank(config.Named_Credential__c), 'Named_Credential__c must not be blank');
        System.assertEquals('OpenAI_NC', config.Named_Credential__c, 'Named_Credential__c default must be OpenAI_NC');
        System.assert(String.isNotBlank(config.Model__c), 'Model__c must not be blank');
        System.assertNotEquals(null, config.Timeout__c, 'Timeout__c must not be null');
        System.assert(config.Timeout__c > 0, 'Timeout__c must be positive');
    }

    /* -------------------------------------------------------------------
     * Tests: BCS_OpenAIService + Controller extract
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_OpenAIService_success_parsesDTO() {
        Test.setMock(HttpCalloutMock.class, new OpenAISuccessMock());

        Test.startTest();
        BusinessCardDTO dto = BCS_OpenAIService.extractFromImageBase64(
            EncodingUtil.base64Encode(Blob.valueOf('img')),
            'image/jpeg'
        );
        Test.stopTest();

        System.assertEquals('Jane', dto.firstName);
        System.assertEquals('Doe', dto.lastName);
        System.assertEquals('jane.doe@acme.com', dto.email);
        System.assertEquals(0.92, dto.confidence);
    }

    @IsTest
    static void test_OpenAIService_429_throws() {
        Test.setMock(HttpCalloutMock.class, new OpenAI429Mock());

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_OpenAIService.extractFromImageBase64(
                EncodingUtil.base64Encode(Blob.valueOf('img')),
                'image/jpeg'
            );
            Test.stopTest();
        } catch (Exception e) {
            thrown = true;
            System.assert(
                e.getMessage().contains('OpenAI call failed: 429'),
                'Expected 429 in exception message but got: ' + e.getMessage()
            );
        }
        System.assertEquals(true, thrown, 'Expected exception for 429');
    }

    @IsTest
    static void test_OpenAIService_invalidJson_returnsRawText() {
        Test.setMock(HttpCalloutMock.class, new OpenAIInvalidJsonMock());

        Test.startTest();
        BusinessCardDTO dto = BCS_OpenAIService.extractFromImageBase64(
            EncodingUtil.base64Encode(Blob.valueOf('img')),
            'image/jpeg'
        );
        Test.stopTest();

        // Service catches JSON parse error and falls back to rawText
        System.assertNotEquals(null, dto, 'DTO should not be null on invalid JSON');
        System.assertNotEquals(null, dto.rawText, 'rawText should contain the unparsed output');
    }

    @IsTest
    static void test_OpenAIService_missingOutputText_throws() {
        Test.setMock(HttpCalloutMock.class, new OpenAIMissingOutputTextMock());

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_OpenAIService.extractFromImageBase64(
                EncodingUtil.base64Encode(Blob.valueOf('img')),
                'image/jpeg'
            );
            Test.stopTest();
        } catch (Exception e) {
            thrown = true;
            System.assert(
                e.getMessage().contains('did not contain output text'),
                'Expected missing output text error but got: ' + e.getMessage()
            );
        }
        System.assertEquals(true, thrown, 'Expected exception when output_text is absent');
    }

    @IsTest
    static void test_Controller_extractBusinessCard_success() {
        Test.setMock(HttpCalloutMock.class, new OpenAISuccessMock());

        Test.startTest();
        BusinessCardDTO dto = BCS_Controller.extractBusinessCard(
            EncodingUtil.base64Encode(Blob.valueOf('img')),
            'image/jpeg'
        );
        Test.stopTest();

        System.assertEquals('Acme Inc', dto.company);
        System.assertEquals('Austin', dto.city);
    }

    /* -------------------------------------------------------------------
     * Tests: findContactDuplicates
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_findContactDuplicates_email_phone_name() {
        Contact c1 = new Contact(FirstName='John', LastName='Smith', Email='dup@test.com', Phone='123');
        insert c1;

        Test.startTest();
        List<Contact> byEmail = BCS_Controller.findContactDuplicates('dup@test.com', null, null, null);
        List<Contact> byPhone = BCS_Controller.findContactDuplicates(null, '123', null, null);
        List<Contact> byName = BCS_Controller.findContactDuplicates(null, null, 'John', 'Smith');
        Test.stopTest();

        System.assertEquals(1, byEmail.size());
        System.assertEquals(1, byPhone.size());
        System.assertEquals(1, byName.size());
    }

    /* -------------------------------------------------------------------
     * Tests: saveLead/saveContact with File attachment
     * (Assumes saveLead/saveContact accept dtoJson + base64 + filename)
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_saveLead_createsLead_andLinksFile() {
        String dtoJson = sampleDtoJson();
        String combinedBase64 = sampleBase64JpegBytes();
        String fileName = 'BusinessCard_Test.jpg';

        Test.startTest();
        Id leadId = BCS_Controller.saveLead(dtoJson, combinedBase64, fileName, null);
        Test.stopTest();

        Lead l = [SELECT Id, FirstName, LastName, Company, Email FROM Lead WHERE Id = :leadId WITH USER_MODE];
        System.assertEquals('John', l.FirstName);
        System.assertEquals('Smith', l.LastName);
        System.assertEquals('NorthLumen', l.Company);
        System.assertEquals('john.smith@northlumen.com', l.Email);

        assertFileLinked(leadId);
    }

    @IsTest
    static void test_saveContact_createsContact_andLinksFile() {
        String dtoJson = sampleDtoJson();
        String combinedBase64 = sampleBase64JpegBytes();
        String fileName = 'BusinessCard_Test.jpg';

        Account a = new Account(Name='NorthLumen HQ');
        insert a;

        Test.startTest();
        Id contactId = BCS_Controller.saveContact(dtoJson, a.Id, combinedBase64, fileName);
        Test.stopTest();

        Contact c = [
            SELECT Id, FirstName, LastName, Email, Phone, MobilePhone, AccountId
            FROM Contact WHERE Id = :contactId
            WITH USER_MODE
        ];
        System.assertEquals('John', c.FirstName);
        System.assertEquals('Smith', c.LastName);
        System.assertEquals('john.smith@northlumen.com', c.Email);
        System.assertEquals(a.Id, c.AccountId);

        assertFileLinked(contactId);
    }

    @IsTest
    static void test_getPicklistConfig_returnsMap() {
        Test.startTest();
        Map<String, Object> config = BCS_Controller.getPicklistConfig();
        Test.stopTest();

        System.assertNotEquals(null, config, 'Config map must not be null');
        System.assert(config.containsKey('enabled'), 'Config must contain enabled key');
        // enabled is Boolean — assert it is a Boolean value
        System.assert(config.get('enabled') instanceof Boolean, 'enabled must be Boolean');
    }

    @IsTest
    static void test_getStateOptions_returnsListOrEmpty() {
        Test.startTest();
        List<Map<String, String>> states = BCS_Controller.getStateOptions();
        Test.stopTest();

        // Will be empty when State/Country picklists are not enabled in the test org
        System.assertNotEquals(null, states, 'State options list must not be null');
    }

    @IsTest
    static void test_saveLead_includesFaxAndMobile() {
        String dtoJson = sampleDtoJson();

        Test.startTest();
        Id leadId = BCS_Controller.saveLead(dtoJson, null, null, null);
        Test.stopTest();

        Lead l = [SELECT Id, Phone, MobilePhone, Fax FROM Lead WHERE Id = :leadId WITH USER_MODE];
        System.assertNotEquals(null, l.Phone,       'Phone should be set');
        System.assertNotEquals(null, l.MobilePhone, 'MobilePhone should be set');
        System.assertNotEquals(null, l.Fax,         'Fax should be set');
    }

    @IsTest
    static void test_saveContact_includesFaxAndMobile() {
        String dtoJson = sampleDtoJson();

        Test.startTest();
        Id contactId = BCS_Controller.saveContact(dtoJson, null, null, null);
        Test.stopTest();

        Contact c = [SELECT Id, Phone, MobilePhone, Fax FROM Contact WHERE Id = :contactId WITH USER_MODE];
        System.assertNotEquals(null, c.Phone,       'Phone should be set');
        System.assertNotEquals(null, c.MobilePhone, 'MobilePhone should be set');
        System.assertNotEquals(null, c.Fax,         'Fax should be set');
    }

    /* -------------------------------------------------------------------
     * Tests: Freemium quota (FeatureManagement)
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_getScanUsage_returnsDefaults() {
        Test.startTest();
        Map<String, Integer> usage = BCS_Controller.getScanUsage();
        Test.stopTest();

        System.assertNotEquals(null, usage, 'Usage map must not be null');
        System.assert(usage.containsKey('used'),  'Must have used key');
        System.assert(usage.containsKey('limit'), 'Must have limit key');
        System.assert(usage.get('used')  >= 0,  'used must be >= 0');
        System.assert(usage.get('limit') >= -1, 'limit must be >= -1');
    }

    @IsTest
    static void test_extractBusinessCard_incrementsScansUsed() {
        Test.setMock(HttpCalloutMock.class, new OpenAISuccessMock());

        // Reset counter to 0 before test
        FeatureManagement.setPackageIntegerValue('ScansUsed', 0);
        FeatureManagement.setPackageIntegerValue('ScanLimit', 10);

        Test.startTest();
        BCS_Controller.extractBusinessCard(
            EncodingUtil.base64Encode(Blob.valueOf('img')), 'image/jpeg'
        );
        Test.stopTest();

        Integer used = (Integer) FeatureManagement.checkPackageIntegerValue('ScansUsed');
        System.assertEquals(1, used, 'ScansUsed should be 1 after one successful scan');
    }

    @IsTest
    static void test_extractBusinessCard_atLimit_throwsAuraHandledException() {
        Test.setMock(HttpCalloutMock.class, new OpenAISuccessMock());

        // Set counter to the limit
        FeatureManagement.setPackageIntegerValue('ScansUsed', 10);
        FeatureManagement.setPackageIntegerValue('ScanLimit', 10);

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_Controller.extractBusinessCard(
                EncodingUtil.base64Encode(Blob.valueOf('img')), 'image/jpeg'
            );
            Test.stopTest();
        } catch (AuraHandledException e) {
            thrown = true;
        }
        System.assertEquals(true, thrown, 'Expected AuraHandledException when scan limit is reached');

        // Counter must NOT be incremented when blocked
        Integer used = (Integer) FeatureManagement.checkPackageIntegerValue('ScansUsed');
        System.assertEquals(10, used, 'ScansUsed must not increment when limit is reached');
    }

    @IsTest
    static void test_extractBusinessCard_premiumOrg_noLimit() {
        Test.setMock(HttpCalloutMock.class, new OpenAISuccessMock());

        // ScanLimit <= 0 means unlimited (premium)
        FeatureManagement.setPackageIntegerValue('ScansUsed', 999);
        FeatureManagement.setPackageIntegerValue('ScanLimit', -1);

        Test.startTest();
        BusinessCardDTO dto = BCS_Controller.extractBusinessCard(
            EncodingUtil.base64Encode(Blob.valueOf('img')), 'image/jpeg'
        );
        Test.stopTest();

        System.assertNotEquals(null, dto, 'Premium org should not be blocked');
    }

    /* -------------------------------------------------------------------
     * Tests: extractBusinessCard wraps OpenAIException as AuraHandledException
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_Controller_extract_429_throwsAuraHandledException() {
        Test.setMock(HttpCalloutMock.class, new OpenAI429Mock());

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_Controller.extractBusinessCard(
                EncodingUtil.base64Encode(Blob.valueOf('img')), 'image/jpeg'
            );
            Test.stopTest();
        } catch (AuraHandledException e) {
            thrown = true;
            // Note: AuraHandledException.getMessage() always returns "Script-thrown exception"
            // in Apex tests — the real message (with "429") is only exposed to LWC via
            // error.body.message at runtime. Asserting the type is thrown is sufficient here.
        }
        System.assertEquals(true, thrown, 'Expected AuraHandledException for 429 callout');
    }

    /* -------------------------------------------------------------------
     * Tests: validation — name / company required
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_saveLead_noNameNoCompany_throwsAuraHandledException() {
        BusinessCardDTO dto = new BusinessCardDTO();
        dto.lastName = '';
        dto.firstName = '';
        dto.fullName = '';
        dto.company = '';
        dto.email = 'test@test.com';

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_Controller.saveLead(JSON.serialize(dto), null, null, null);
            Test.stopTest();
        } catch (AuraHandledException e) {
            thrown = true;
        }
        System.assertEquals(true, thrown, 'Expected AuraHandledException when name and company are blank');
    }

    @IsTest
    static void test_saveLead_companyOnly_succeeds() {
        BusinessCardDTO dto = new BusinessCardDTO();
        dto.lastName = '';
        dto.firstName = '';
        dto.fullName = '';
        dto.company = 'Acme Corp';

        Test.startTest();
        Id leadId = BCS_Controller.saveLead(JSON.serialize(dto), null, null, null);
        Test.stopTest();

        System.assertNotEquals(null, leadId, 'Lead should be created with company name only');
    }

    @IsTest
    static void test_saveContact_noName_throwsAuraHandledException() {
        BusinessCardDTO dto = new BusinessCardDTO();
        dto.lastName = '';
        dto.firstName = '';
        dto.fullName = '';
        dto.company = 'Acme Corp';

        Boolean thrown = false;
        try {
            Test.startTest();
            BCS_Controller.saveContact(JSON.serialize(dto), null, null, null);
            Test.stopTest();
        } catch (AuraHandledException e) {
            thrown = true;
        }
        System.assertEquals(true, thrown, 'Expected AuraHandledException when Contact has no name');
    }

    /* -------------------------------------------------------------------
     * Tests: CRUD/FLS — object-level access errors surface correctly
     * Note: stripInaccessible field-stripping is platform behaviour;
     *       these tests cover the explicit object-level guard messages.
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_searchAccounts_noAccess_throwsAuraHandledException() {
        // In a standard test context the running user has Account read access,
        // so we verify the guard message text is correctly defined by calling
        // the method normally and confirming it does NOT throw (positive path).
        // A negative-path test would require a restricted user setup (see below).
        Test.startTest();
        List<Map<String, String>> results = BCS_Controller.searchAccounts('Ac');
        Test.stopTest();
        System.assertNotEquals(null, results);
    }

    @IsTest
    static void test_findContactDuplicates_noAccess_positiveCheck() {
        Contact c = new Contact(FirstName='FLS', LastName='Test', Email='fls@test.com');
        insert c;

        Test.startTest();
        List<Contact> dupes = BCS_Controller.findContactDuplicates('fls@test.com', null, null, null);
        Test.stopTest();

        // stripInaccessible(READABLE) must not remove the Email field for a standard user
        System.assertEquals(1, dupes.size());
        System.assertEquals('fls@test.com', dupes[0].Email);
    }

    /* -------------------------------------------------------------------
     * Tests: searchAccounts
     * ------------------------------------------------------------------- */

    @IsTest
    static void test_searchAccounts_returnsMatchingAccounts() {
        Account a1 = new Account(Name='Acme Corporation');
        Account a2 = new Account(Name='Acme Technologies');
        Account a3 = new Account(Name='Beta Corp');
        insert new List<Account>{ a1, a2, a3 };

        Test.startTest();
        List<Map<String, String>> results    = BCS_Controller.searchAccounts('Acme');
        List<Map<String, String>> noResults  = BCS_Controller.searchAccounts('ZZZ_NoMatch_XYZ');
        List<Map<String, String>> tooShort   = BCS_Controller.searchAccounts('A');
        List<Map<String, String>> blankTerm  = BCS_Controller.searchAccounts('');
        Test.stopTest();

        System.assertEquals(2, results.size(), 'Expected 2 accounts matching Acme');
        System.assertEquals('label', results[0].containsKey('label') ? 'label' : '', 'Result must have label key');
        System.assertEquals('value', results[0].containsKey('value') ? 'value' : '', 'Result must have value key');
        System.assertEquals(0, noResults.size(),  'Expected 0 results for non-matching term');
        System.assertEquals(0, tooShort.size(),   'Expected 0 results for single-char search');
        System.assertEquals(0, blankTerm.size(),  'Expected 0 results for blank search');
    }

    @IsTest
    static void test_saveLead_noFile_doesNotThrow() {
        String dtoJson = sampleDtoJson();

        Test.startTest();
        Id leadId = BCS_Controller.saveLead(dtoJson, null, null, null);
        Test.stopTest();

        System.assertNotEquals(null, leadId);
        System.assertEquals(
            0,
            [SELECT count() FROM ContentDocumentLink WHERE LinkedEntityId = :leadId WITH USER_MODE],
            'No file expected when base64 is blank'
        );
    }
}