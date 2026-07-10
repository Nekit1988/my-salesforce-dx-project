# Book Pipeline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship an Agentforce-enabled `Book__c` object fed by the Open Library API through the GitHub Actions CI/CD pipeline into the `devorg` org, proven end-to-end.

**Architecture:** Metadata-first Salesforce DX. All metadata (object, named credential, Apex, flows, permission set) lives in `force-app/main/default/` and deploys via `sf project deploy`. The agent is built in Agent Builder UI on top of source-controlled Flows, then its generated metadata is retrieved into the repo. CI validates PRs (`RunLocalTests`), deploys on merge to `main`.

**Tech Stack:** Salesforce DX (API 66.0), sf CLI, Apex (batch + HTTP callouts), Flow, Agentforce Agent Builder, GitHub Actions, gh CLI.

## Global Constraints

- Target org: alias `devorg`, Org ID `00Dg500000Bk3FlEAJ` (Agentforce Developer Edition). Every `sf` command uses `--target-org devorg` (or the project default set in Task 1).
- Repo: `Nekit1988/my-salesforce-dx-project`. Work branch: `feature/book-pipeline` (based on `feature/test-pipeline`, NOT `main` — main has no metadata and broken workflow paths).
- API version `66.0` in every `-meta.xml`.
- Every `.cls` file gets a matching `.cls-meta.xml` descriptor.
- All Apex classes use `with sharing`.
- The working tree contains untracked junk (`force-app/main/default/lwc`, `aura`, `flows`, `pages`, `applications`, `permissionsets`, `tabs`, `e2e/`, `debugger-project/`, …). NEVER `git add .` or `git add force-app`. Add files by exact path only. NEVER deploy `--source-dir force-app` locally; deploy exact subpaths only. (CI deploys full force-app from a clean checkout — that is fine.)
- Never echo the SFDX auth URL to the terminal or commit it anywhere.
- gh binary lives at `~/.local/bin/gh` (on PATH as `gh`).
- Commit messages end with `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Apex tests cannot make real callouts — all tests use `HttpCalloutMock`.

---

### Task 1: CI/CD repair — point pipeline at devorg

**Files:** none created or modified in the repo (org + GitHub config only).

**Interfaces:**
- Produces: `devorg` as project default org; working `SFDX_AUTH_URL` secret; branch protection on `main` requiring check context `validate`; baseline metadata (DemoController + PipelineTest__c) deployed to devorg with passing tests.

- [ ] **Step 1: Set project default org**

```bash
sf config set target-org devorg
sf config get target-org
```
Expected: `target-org  devorg  true` (local project config).

- [ ] **Step 2: Deploy baseline metadata to devorg (exact paths only)**

```bash
sf project deploy start \
  --source-dir force-app/main/default/classes \
  --source-dir force-app/main/default/objects \
  --target-org devorg --wait 10
```
Expected: `Status: Succeeded`, 5 components (DemoController, DemoControllerTest, PipelineTest__c). If it fails on PipelineTest__c details, read the error — the stale `Pipeline_Test__c` artifacts were already removed in commit `2e4e10c`; any remaining failure is new information, stop and report.

- [ ] **Step 3: Run the existing test class in devorg**

```bash
sf apex test run --class-names DemoControllerTest --result-format human --target-org devorg --wait 10
```
Expected: `Outcome: Passed`. This is the gate for CI's `RunLocalTests` validation.

- [ ] **Step 4: Regenerate the SFDX_AUTH_URL secret (without printing it)**

```bash
sf org display --verbose --target-org devorg --json \
  | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['sfdxAuthUrl'])" \
  | gh secret set SFDX_AUTH_URL -R Nekit1988/my-salesforce-dx-project
gh secret list -R Nekit1988/my-salesforce-dx-project
```
Expected: `SFDX_AUTH_URL` listed with today's update timestamp.

- [ ] **Step 5: Enable branch protection on main**

```bash
gh api -X PUT repos/Nekit1988/my-salesforce-dx-project/branches/main/protection \
  -H "Accept: application/vnd.github+json" \
  --input - <<'EOF'
{
  "required_status_checks": {"strict": false, "contexts": ["validate"]},
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null
}
EOF
gh api repos/Nekit1988/my-salesforce-dx-project/branches/main/protection --jq '.required_status_checks.contexts'
```
Expected: `["validate"]`. (`validate` is the job id in `pr-validation.yml`, which is the check-run name GitHub reports.)

Note: `pr-validation.yml` only triggers on PRs touching `force-app/**`; a docs-only PR would wait forever on the required check. Acceptable — our PR touches force-app.

---

### Task 2: Book__c object, tab, permission set

**Files:**
- Create: `force-app/main/default/objects/Book__c/Book__c.object-meta.xml`
- Create: `force-app/main/default/objects/Book__c/fields/Author__c.field-meta.xml`
- Create: `force-app/main/default/objects/Book__c/fields/Subject__c.field-meta.xml`
- Create: `force-app/main/default/objects/Book__c/fields/ISBN__c.field-meta.xml`
- Create: `force-app/main/default/tabs/Book__c.tab-meta.xml`
- Create: `force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml`

**Interfaces:**
- Produces: `Book__c` sObject with fields `Name` (Text 80, label "Title"), `Author__c` Text(255), `Subject__c` Text(255), `ISBN__c` Text(13) unique external ID. Permission set API name `Book_Agent_Access`. Later tasks upsert on the field token `Book__c.ISBN__c`.

- [ ] **Step 1: Write the object metadata**

`force-app/main/default/objects/Book__c/Book__c.object-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomObject xmlns="http://soap.sforce.com/2006/04/metadata">
    <deploymentStatus>Deployed</deploymentStatus>
    <enableActivities>false</enableActivities>
    <enableBulkApi>true</enableBulkApi>
    <enableFeeds>false</enableFeeds>
    <enableHistory>false</enableHistory>
    <enableReports>true</enableReports>
    <enableSearch>true</enableSearch>
    <enableSharing>true</enableSharing>
    <enableStreamingApi>true</enableStreamingApi>
    <label>Book</label>
    <nameField>
        <label>Title</label>
        <type>Text</type>
    </nameField>
    <pluralLabel>Books</pluralLabel>
    <sharingModel>ReadWrite</sharingModel>
</CustomObject>
```

- [ ] **Step 2: Write the three field files**

`force-app/main/default/objects/Book__c/fields/Author__c.field-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Author__c</fullName>
    <externalId>false</externalId>
    <label>Author</label>
    <length>255</length>
    <required>false</required>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <unique>false</unique>
</CustomField>
```

`force-app/main/default/objects/Book__c/fields/Subject__c.field-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>Subject__c</fullName>
    <externalId>false</externalId>
    <label>Subject</label>
    <length>255</length>
    <required>false</required>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <unique>false</unique>
</CustomField>
```

`force-app/main/default/objects/Book__c/fields/ISBN__c.field-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomField xmlns="http://soap.sforce.com/2006/04/metadata">
    <fullName>ISBN__c</fullName>
    <caseSensitive>false</caseSensitive>
    <externalId>true</externalId>
    <label>ISBN</label>
    <length>13</length>
    <required>false</required>
    <trackTrending>false</trackTrending>
    <type>Text</type>
    <unique>true</unique>
</CustomField>
```

- [ ] **Step 3: Write the tab**

`force-app/main/default/tabs/Book__c.tab-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<CustomTab xmlns="http://soap.sforce.com/2006/04/metadata">
    <customObject>true</customObject>
    <motif>Custom53: Bell</motif>
</CustomTab>
```

- [ ] **Step 4: Write the permission set**

`force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <description>Grants access to Book__c, its fields, and the Book flows. Assign to the Agentforce agent user and to admins working with books.</description>
    <fieldPermissions>
        <editable>true</editable>
        <field>Book__c.Author__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <fieldPermissions>
        <editable>true</editable>
        <field>Book__c.ISBN__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <fieldPermissions>
        <editable>true</editable>
        <field>Book__c.Subject__c</field>
        <readable>true</readable>
    </fieldPermissions>
    <hasActivationRequired>false</hasActivationRequired>
    <label>Book Agent Access</label>
    <objectPermissions>
        <allowCreate>true</allowCreate>
        <allowDelete>false</allowDelete>
        <allowEdit>true</allowEdit>
        <allowRead>true</allowRead>
        <modifyAllRecords>false</modifyAllRecords>
        <object>Book__c</object>
        <viewAllRecords>false</viewAllRecords>
    </objectPermissions>
</PermissionSet>
```
(Flow access entries are added in Task 6 when the flows exist.)

- [ ] **Step 5: Deploy and assign**

```bash
sf project deploy start \
  --source-dir force-app/main/default/objects/Book__c \
  --source-dir force-app/main/default/tabs/Book__c.tab-meta.xml \
  --source-dir force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml \
  --wait 10
sf org assign permset --name Book_Agent_Access
```
Expected: `Status: Succeeded` (6 components); permset assigned to your admin user (gives field visibility).

- [ ] **Step 6: Verify the object exists and accepts an upsert**

```bash
sf data create record --sobject Book__c --values "Name='Smoke Test Book' ISBN__c='0000000000000'"
sf data query --query "SELECT Id, Name, ISBN__c FROM Book__c"
sf data delete record --sobject Book__c --where "ISBN__c='0000000000000'"
```
Expected: record created, queried, deleted.

- [ ] **Step 7: Commit (exact paths)**

```bash
git add force-app/main/default/objects/Book__c \
        force-app/main/default/tabs/Book__c.tab-meta.xml \
        force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml
git commit -m "feat: add Book__c object with tab and permission set

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: Named Credential + OpenLibraryService

**Files:**
- Create: `force-app/main/default/namedCredentials/OpenLibrary.namedCredential-meta.xml`
- Create: `force-app/main/default/classes/OpenLibraryService.cls` (+ `.cls-meta.xml`)
- Create: `force-app/main/default/classes/OpenLibraryMock.cls` (+ `.cls-meta.xml`)
- Test: `force-app/main/default/classes/OpenLibraryServiceTest.cls` (+ `.cls-meta.xml`)

**Interfaces:**
- Produces: `OpenLibraryService.searchBySubject(String subject, Integer pageSize, Integer offset)` returning `List<OpenLibraryService.BookDTO>`; DTO fields `title`, `author`, `isbn`, `subject` (all String). Custom exception `OpenLibraryService.OpenLibraryException`. Test util `OpenLibraryMock` implements `HttpCalloutMock`, constructor `(Integer status, String body)`, static `sampleBody()`.

- [ ] **Step 1: Write the Named Credential**

`force-app/main/default/namedCredentials/OpenLibrary.namedCredential-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<NamedCredential xmlns="http://soap.sforce.com/2006/04/metadata">
    <endpoint>https://openlibrary.org</endpoint>
    <label>OpenLibrary</label>
    <principalType>Anonymous</principalType>
    <protocol>NoAuthentication</protocol>
</NamedCredential>
```

- [ ] **Step 2: Write the service class**

`force-app/main/default/classes/OpenLibraryService.cls`:
```apex
public with sharing class OpenLibraryService {
    public class OpenLibraryException extends Exception {
    }

    public class BookDTO {
        public String title;
        public String author;
        public String isbn;
        public String subject;
    }

    public static List<BookDTO> searchBySubject(String subject, Integer pageSize, Integer offset) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(
            'callout:OpenLibrary/search.json?q=subject:' + EncodingUtil.urlEncode(subject, 'UTF-8') +
            '&fields=title,author_name,isbn&limit=' + pageSize + '&offset=' + offset
        );
        req.setMethod('GET');
        req.setTimeout(60000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new OpenLibraryException('Open Library returned HTTP ' + res.getStatusCode());
        }
        return parse(res.getBody(), subject);
    }

    @TestVisible
    private static List<BookDTO> parse(String jsonBody, String subject) {
        List<BookDTO> books = new List<BookDTO>();
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(jsonBody);
        List<Object> docs = (List<Object>) root.get('docs');
        if (docs == null) {
            return books;
        }
        for (Object docObj : docs) {
            Map<String, Object> doc = (Map<String, Object>) docObj;
            String title = (String) doc.get('title');
            String isbn = pickIsbn((List<Object>) doc.get('isbn'));
            if (String.isBlank(title) || isbn == null) {
                continue; // no ISBN means no upsert key: skip
            }
            BookDTO book = new BookDTO();
            book.title = title.abbreviate(80);
            book.isbn = isbn;
            book.subject = subject.abbreviate(255);
            List<Object> authors = (List<Object>) doc.get('author_name');
            book.author = (authors == null || authors.isEmpty())
                ? null
                : ((String) authors[0]).abbreviate(255);
            books.add(book);
        }
        return books;
    }

    private static String pickIsbn(List<Object> isbns) {
        if (isbns == null || isbns.isEmpty()) {
            return null;
        }
        for (Object candidate : isbns) {
            String value = (String) candidate;
            if (value != null && value.length() == 13) {
                return value; // prefer ISBN-13
            }
        }
        String first = (String) isbns[0];
        return first != null && first.length() <= 13 ? first : null;
    }
}
```

`force-app/main/default/classes/OpenLibraryService.cls-meta.xml` (same file for every class in this plan):
```xml
<?xml version="1.0" encoding="UTF-8"?>
<ApexClass xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <status>Active</status>
</ApexClass>
```

- [ ] **Step 3: Write the callout mock**

`force-app/main/default/classes/OpenLibraryMock.cls`:
```apex
@IsTest
public class OpenLibraryMock implements HttpCalloutMock {
    private final Integer status;
    private final String body;

    public OpenLibraryMock(Integer status, String body) {
        this.status = status;
        this.body = body;
    }

    public HttpResponse respond(HttpRequest req) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setHeader('Content-Type', 'application/json');
        res.setBody(body);
        return res;
    }

    public static String sampleBody() {
        return '{"numFound":3,"docs":[' +
            '{"title":"Dune","author_name":["Frank Herbert"],"isbn":["9780441172719","0441172717"]},' +
            '{"title":"Neuromancer","author_name":["William Gibson"],"isbn":["9780441569595"]},' +
            '{"title":"No ISBN Book","author_name":["Anon"]}' +
            ']}';
    }
}
```
(+ standard `.cls-meta.xml`.)

- [ ] **Step 4: Write the test class**

`force-app/main/default/classes/OpenLibraryServiceTest.cls`:
```apex
@IsTest
private class OpenLibraryServiceTest {
    @IsTest
    static void parsesDocsAndSkipsMissingIsbn() {
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(200, OpenLibraryMock.sampleBody()));

        Test.startTest();
        List<OpenLibraryService.BookDTO> books = OpenLibraryService.searchBySubject('science_fiction', 50, 0);
        Test.stopTest();

        Assert.areEqual(2, books.size(), 'doc without ISBN must be skipped');
        Assert.areEqual('Dune', books[0].title);
        Assert.areEqual('Frank Herbert', books[0].author);
        Assert.areEqual('9780441172719', books[0].isbn, 'ISBN-13 preferred over ISBN-10');
        Assert.areEqual('science_fiction', books[0].subject);
    }

    @IsTest
    static void throwsOnNon200() {
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(500, 'oops'));

        try {
            OpenLibraryService.searchBySubject('science_fiction', 50, 0);
            Assert.fail('expected OpenLibraryException');
        } catch (OpenLibraryService.OpenLibraryException e) {
            Assert.isTrue(e.getMessage().contains('500'));
        }
    }
}
```
(+ standard `.cls-meta.xml`.)

- [ ] **Step 5: Deploy and run tests in devorg**

```bash
sf project deploy start \
  --source-dir force-app/main/default/namedCredentials \
  --source-dir force-app/main/default/classes/OpenLibraryService.cls \
  --source-dir force-app/main/default/classes/OpenLibraryService.cls-meta.xml \
  --source-dir force-app/main/default/classes/OpenLibraryMock.cls \
  --source-dir force-app/main/default/classes/OpenLibraryMock.cls-meta.xml \
  --source-dir force-app/main/default/classes/OpenLibraryServiceTest.cls \
  --source-dir force-app/main/default/classes/OpenLibraryServiceTest.cls-meta.xml \
  --wait 10
sf apex test run --class-names OpenLibraryServiceTest --result-format human --wait 10
```
Expected: deploy succeeds; both tests pass.

- [ ] **Step 6: Live callout smoke test (anonymous Apex, not a unit test)**

```bash
cat > scripts/apex/smoke_openlibrary.apex <<'EOF'
List<OpenLibraryService.BookDTO> books = OpenLibraryService.searchBySubject('science_fiction', 5, 0);
System.debug(LoggingLevel.INFO, 'Fetched ' + books.size() + ' books; first: ' +
    (books.isEmpty() ? 'none' : books[0].title + ' / ' + books[0].isbn));
EOF
sf apex run --file scripts/apex/smoke_openlibrary.apex
```
Expected: debug line with `Fetched 5 books` (or fewer, never an exception). Proves the Named Credential works against the real API.

- [ ] **Step 7: Commit**

```bash
git add force-app/main/default/namedCredentials \
        force-app/main/default/classes/OpenLibraryService.cls \
        force-app/main/default/classes/OpenLibraryService.cls-meta.xml \
        force-app/main/default/classes/OpenLibraryMock.cls \
        force-app/main/default/classes/OpenLibraryMock.cls-meta.xml \
        force-app/main/default/classes/OpenLibraryServiceTest.cls \
        force-app/main/default/classes/OpenLibraryServiceTest.cls-meta.xml \
        scripts/apex/smoke_openlibrary.apex
git commit -m "feat: add Open Library named credential and callout service

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: BookImportBatch + tests

**Files:**
- Create: `force-app/main/default/classes/BookImportBatch.cls` (+ `.cls-meta.xml`)
- Test: `force-app/main/default/classes/BookImportBatchTest.cls` (+ `.cls-meta.xml`)

**Interfaces:**
- Consumes: `OpenLibraryService.searchBySubject(String, Integer, Integer)` → `List<OpenLibraryService.BookDTO>`; `Book__c` with `ISBN__c` external ID.
- Produces: `BookImportBatch(String subject, Integer pageSize, Integer pages)` implementing `Database.Batchable<Integer>`, `Database.AllowsCallouts`, `Database.Stateful`. Run with scope size 1: `Database.executeBatch(new BookImportBatch('science_fiction', 50, 2), 1)`.

- [ ] **Step 1: Write the batch class**

`force-app/main/default/classes/BookImportBatch.cls`:
```apex
public with sharing class BookImportBatch implements Database.Batchable<Integer>, Database.AllowsCallouts, Database.Stateful {
    private final String subject;
    private final Integer pageSize;
    private final Integer pages;
    @TestVisible
    private Integer upserted = 0;
    @TestVisible
    private Integer failed = 0;

    public BookImportBatch(String subject, Integer pageSize, Integer pages) {
        this.subject = subject;
        this.pageSize = pageSize;
        this.pages = pages;
    }

    public Iterable<Integer> start(Database.BatchableContext context) {
        List<Integer> offsets = new List<Integer>();
        for (Integer page = 0; page < pages; page++) {
            offsets.add(page * pageSize);
        }
        return offsets;
    }

    public void execute(Database.BatchableContext context, List<Integer> offsets) {
        Map<String, Book__c> booksByIsbn = new Map<String, Book__c>();
        for (Integer offset : offsets) {
            for (OpenLibraryService.BookDTO dto : OpenLibraryService.searchBySubject(subject, pageSize, offset)) {
                booksByIsbn.put(dto.isbn, new Book__c(
                    Name = dto.title,
                    Author__c = dto.author,
                    ISBN__c = dto.isbn,
                    Subject__c = dto.subject
                ));
            }
        }
        List<Database.UpsertResult> results =
            Database.upsert(booksByIsbn.values(), Book__c.ISBN__c, false);
        for (Database.UpsertResult result : results) {
            if (result.isSuccess()) {
                upserted++;
            } else {
                failed++;
                System.debug(LoggingLevel.WARN, 'Book upsert failed: ' + result.getErrors());
            }
        }
    }

    public void finish(Database.BatchableContext context) {
        System.debug(LoggingLevel.INFO,
            'BookImportBatch finished. Upserted: ' + upserted + ', failed: ' + failed);
    }
}
```
(+ standard `.cls-meta.xml`.)

- [ ] **Step 2: Write the test class**

`force-app/main/default/classes/BookImportBatchTest.cls`:
```apex
@IsTest
private class BookImportBatchTest {
    @IsTest
    static void importsBooksWithIsbnOnly() {
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(200, OpenLibraryMock.sampleBody()));

        Test.startTest();
        Database.executeBatch(new BookImportBatch('science_fiction', 50, 1), 1);
        Test.stopTest();

        List<Book__c> books = [SELECT Name, Author__c, ISBN__c, Subject__c FROM Book__c ORDER BY Name];
        Assert.areEqual(2, books.size(), 'only docs with an ISBN are imported');
        Assert.areEqual('Dune', books[0].Name);
        Assert.areEqual('9780441172719', books[0].ISBN__c);
        Assert.areEqual('science_fiction', books[0].Subject__c);
    }

    @IsTest
    static void reRunUpsertsWithoutDuplicates() {
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(200, OpenLibraryMock.sampleBody()));
        BookImportBatch batch = new BookImportBatch('science_fiction', 50, 1);

        Test.startTest();
        batch.execute(null, new List<Integer>{ 0 });
        batch.execute(null, new List<Integer>{ 0 });
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Book__c], 'second run must not duplicate');
        Assert.areEqual(4, batch.upserted, 'both runs count as successful upserts');
        Assert.areEqual(0, batch.failed);
    }
}
```
(+ standard `.cls-meta.xml`.)

- [ ] **Step 3: Deploy and run all local tests (mirrors CI)**

```bash
sf project deploy start \
  --source-dir force-app/main/default/classes/BookImportBatch.cls \
  --source-dir force-app/main/default/classes/BookImportBatch.cls-meta.xml \
  --source-dir force-app/main/default/classes/BookImportBatchTest.cls \
  --source-dir force-app/main/default/classes/BookImportBatchTest.cls-meta.xml \
  --wait 10
sf apex test run --test-level RunLocalTests --code-coverage --result-format human --wait 20
```
Expected: all tests pass (DemoControllerTest, OpenLibraryServiceTest, BookImportBatchTest); org-wide coverage ≥ 75%.

- [ ] **Step 4: Commit**

```bash
git add force-app/main/default/classes/BookImportBatch.cls \
        force-app/main/default/classes/BookImportBatch.cls-meta.xml \
        force-app/main/default/classes/BookImportBatchTest.cls \
        force-app/main/default/classes/BookImportBatchTest.cls-meta.xml
git commit -m "feat: add BookImportBatch importing Open Library books via upsert

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: Run the real import in devorg

**Files:**
- Create: `scripts/apex/run_book_import.apex`

**Interfaces:**
- Consumes: `BookImportBatch(String, Integer, Integer)`, scope size 1.
- Produces: ~100 `Book__c` rows in devorg.

- [ ] **Step 1: Write the launcher script**

`scripts/apex/run_book_import.apex`:
```apex
Id jobId = Database.executeBatch(new BookImportBatch('science_fiction', 50, 2), 1);
System.debug(LoggingLevel.INFO, 'BookImportBatch started: ' + jobId);
```

- [ ] **Step 2: Run it and wait for completion**

```bash
sf apex run --file scripts/apex/run_book_import.apex
sleep 45
sf data query --query "SELECT Status, JobItemsProcessed, TotalJobItems, NumberOfErrors FROM AsyncApexJob WHERE ApexClass.Name = 'BookImportBatch' ORDER BY CreatedDate DESC LIMIT 1"
```
Expected: `Status: Completed`, `JobItemsProcessed: 2`, `NumberOfErrors: 0`. If still `Processing`, repeat the query.

- [ ] **Step 3: Verify the books**

```bash
sf data query --query "SELECT COUNT(Id) total FROM Book__c"
sf data query --query "SELECT Name, Author__c, ISBN__c FROM Book__c ORDER BY Name LIMIT 5"
```
Expected: total between 50 and 100 (some docs lack ISBNs), plausible book rows.

- [ ] **Step 4: Idempotency check — run again, count must not grow**

```bash
sf apex run --file scripts/apex/run_book_import.apex
sleep 45
sf data query --query "SELECT COUNT(Id) total FROM Book__c"
```
Expected: same total as Step 3 (±0; Open Library result order can shift slightly — a drift of a few records is acceptable, doubling is a bug).

- [ ] **Step 5: Commit**

```bash
git add scripts/apex/run_book_import.apex
git commit -m "feat: add anonymous apex launcher for book import batch

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: Find_Books and Create_Book flows

**Files:**
- Create: `force-app/main/default/flows/Find_Books.flow-meta.xml`
- Create: `force-app/main/default/flows/Create_Book.flow-meta.xml`
- Modify: `force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml` (add flowAccesses)

CAUTION: the untracked working tree already has `force-app/main/default/flows/Create_Contact.flow-meta.xml` and `Review_Opportunity_with_Account_Owner.flow-meta.xml` — leave them untracked, add only the two new files.

**Interfaces:**
- Consumes: `Book__c` fields from Task 2.
- Produces: autolaunched flows `Find_Books` (input `searchText` String → output `foundBooks` Book__c collection) and `Create_Book` (inputs `title`, `author`, `isbn`, `subject` Strings → output `createdBookId` String) — these exact variable names surface as Agentforce action inputs/outputs in Task 7.

- [ ] **Step 1: Write Find_Books**

`force-app/main/default/flows/Find_Books.flow-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Flow xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <description>Finds Book records whose title or author contains the search text. Exposed as an Agentforce action.</description>
    <environments>Default</environments>
    <interviewLabel>Find Books {!$Flow.CurrentDateTime}</interviewLabel>
    <label>Find Books</label>
    <processType>AutoLaunchedFlow</processType>
    <recordLookups>
        <description>Search books by title or author, case-insensitive contains.</description>
        <name>Get_Books</name>
        <label>Get Books</label>
        <locationX>176</locationX>
        <locationY>134</locationY>
        <assignNullValuesIfNoRecordsFound>false</assignNullValuesIfNoRecordsFound>
        <filterLogic>1 OR 2</filterLogic>
        <filters>
            <field>Name</field>
            <operator>Contains</operator>
            <value>
                <elementReference>searchText</elementReference>
            </value>
        </filters>
        <filters>
            <field>Author__c</field>
            <operator>Contains</operator>
            <value>
                <elementReference>searchText</elementReference>
            </value>
        </filters>
        <getFirstRecordOnly>false</getFirstRecordOnly>
        <object>Book__c</object>
        <outputReference>foundBooks</outputReference>
        <queriedFields>Id</queriedFields>
        <queriedFields>Name</queriedFields>
        <queriedFields>Author__c</queriedFields>
        <queriedFields>ISBN__c</queriedFields>
        <queriedFields>Subject__c</queriedFields>
        <sortField>Name</sortField>
        <sortOrder>Asc</sortOrder>
    </recordLookups>
    <start>
        <locationX>50</locationX>
        <locationY>0</locationY>
        <connector>
            <targetReference>Get_Books</targetReference>
        </connector>
    </start>
    <status>Active</status>
    <variables>
        <description>Text to match against the book title or author name.</description>
        <name>searchText</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
    </variables>
    <variables>
        <description>Books whose title or author matched the search text.</description>
        <name>foundBooks</name>
        <dataType>SObject</dataType>
        <isCollection>true</isCollection>
        <isInput>false</isInput>
        <isOutput>true</isOutput>
        <objectType>Book__c</objectType>
    </variables>
</Flow>
```

- [ ] **Step 2: Write Create_Book**

`force-app/main/default/flows/Create_Book.flow-meta.xml`:
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Flow xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <description>Creates a Book record from title, author, ISBN and subject. Exposed as an Agentforce action.</description>
    <environments>Default</environments>
    <interviewLabel>Create Book {!$Flow.CurrentDateTime}</interviewLabel>
    <label>Create Book</label>
    <processType>AutoLaunchedFlow</processType>
    <recordCreates>
        <description>Insert the new book.</description>
        <name>Insert_Book</name>
        <label>Insert Book</label>
        <locationX>176</locationX>
        <locationY>134</locationY>
        <assignRecordIdToReference>createdBookId</assignRecordIdToReference>
        <inputAssignments>
            <field>Author__c</field>
            <value>
                <elementReference>author</elementReference>
            </value>
        </inputAssignments>
        <inputAssignments>
            <field>ISBN__c</field>
            <value>
                <elementReference>isbn</elementReference>
            </value>
        </inputAssignments>
        <inputAssignments>
            <field>Name</field>
            <value>
                <elementReference>title</elementReference>
            </value>
        </inputAssignments>
        <inputAssignments>
            <field>Subject__c</field>
            <value>
                <elementReference>subject</elementReference>
            </value>
        </inputAssignments>
        <object>Book__c</object>
    </recordCreates>
    <start>
        <locationX>50</locationX>
        <locationY>0</locationY>
        <connector>
            <targetReference>Insert_Book</targetReference>
        </connector>
    </start>
    <status>Active</status>
    <variables>
        <description>Title of the book to create.</description>
        <name>title</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
    </variables>
    <variables>
        <description>Author of the book.</description>
        <name>author</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
    </variables>
    <variables>
        <description>ISBN of the book, up to 13 characters.</description>
        <name>isbn</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
    </variables>
    <variables>
        <description>Subject or genre of the book.</description>
        <name>subject</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>true</isInput>
        <isOutput>false</isOutput>
    </variables>
    <variables>
        <description>Record Id of the created book.</description>
        <name>createdBookId</name>
        <dataType>String</dataType>
        <isCollection>false</isCollection>
        <isInput>false</isInput>
        <isOutput>true</isOutput>
    </variables>
</Flow>
```

- [ ] **Step 3: Add flow access to the permission set**

In `Book_Agent_Access.permissionset-meta.xml`, insert between `</fieldPermissions>` (last one) and `<hasActivationRequired>`:
```xml
    <flowAccesses>
        <enabled>true</enabled>
        <flow>Create_Book</flow>
    </flowAccesses>
    <flowAccesses>
        <enabled>true</enabled>
        <flow>Find_Books</flow>
    </flowAccesses>
```

- [ ] **Step 4: Deploy and smoke-run both flows**

```bash
sf project deploy start \
  --source-dir force-app/main/default/flows/Find_Books.flow-meta.xml \
  --source-dir force-app/main/default/flows/Create_Book.flow-meta.xml \
  --source-dir force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml \
  --wait 10
cat > scripts/apex/smoke_flows.apex <<'EOF'
Flow.Interview find = Flow.Interview.createInterview('Find_Books', new Map<String, Object>{ 'searchText' => 'a' });
find.start();
List<Book__c> found = (List<Book__c>) find.getVariableValue('foundBooks');
System.debug(LoggingLevel.INFO, 'Find_Books returned ' + (found == null ? 0 : found.size()) + ' books');

Flow.Interview create = Flow.Interview.createInterview('Create_Book', new Map<String, Object>{
    'title' => 'Flow Smoke Test', 'author' => 'Tester', 'isbn' => '9999999999999', 'subject' => 'testing'
});
create.start();
System.debug(LoggingLevel.INFO, 'Create_Book created ' + create.getVariableValue('createdBookId'));
EOF
sf apex run --file scripts/apex/smoke_flows.apex
sf data delete record --sobject Book__c --where "ISBN__c='9999999999999'"
```
Expected: `Find_Books returned N books` (N > 0 after Task 5 import), a created record Id, then cleanup.

- [ ] **Step 5: Commit**

```bash
git add force-app/main/default/flows/Find_Books.flow-meta.xml \
        force-app/main/default/flows/Create_Book.flow-meta.xml \
        force-app/main/default/permissionsets/Book_Agent_Access.permissionset-meta.xml \
        scripts/apex/smoke_flows.apex
git commit -m "feat: add Find_Books and Create_Book flows for the agent

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: Agent in Agent Builder + retrieve metadata

**Files:**
- Create (via retrieve): `force-app/main/default/bots/**`, `force-app/main/default/genAiPlanners/**` (or `genAiPlannerBundles/**`), `force-app/main/default/genAiPlugins/**`, `force-app/main/default/genAiFunctions/**` — exact names generated by Salesforce.

**Interfaces:**
- Consumes: flows `Find_Books` / `Create_Book`, permission set `Book_Agent_Access`.
- Produces: a working agent with a "Book Management" topic; agent metadata in the repo.

This task is UI-driven (Agent Builder). Drive it with the Playwright MCP browser against `https://orgfarm-4b0b4cdef1-dev-ed.develop.my.salesforce.com` (get a login URL via `sf org open --target-org devorg --url-only`), or hand the user this exact click-path if automation fails:

- [ ] **Step 1: Create the agent**

Setup → search "Agentforce Agents" → New Agent → start from scratch (type: Agentforce Service Agent or "Employee agent" — either works for testing in Builder) → name it **Book Agent** → accept defaults → create, but do NOT activate yet.

- [ ] **Step 2: Add the topic and actions**

In Agent Builder: Topics → New Topic → name **Book Management**; classification description: "Find existing books in the library and add new books when the user asks."; scope: "Search Book records by title or author, and create new Book records." Then: This Topic's Actions → New → Add from Asset Library → add both Flow actions **Find Books** and **Create Book** (they appear because the flows are deployed and active). For each action, confirm input/output descriptions are filled (they inherit the flow variable descriptions).

- [ ] **Step 3: Grant the agent user access**

Find the agent's user: Setup → Users → the agent user created for Book Agent (or in Agent Builder → agent settings, note the user). Assign permission set:
```bash
sf org assign permset --name Book_Agent_Access --on-behalf-of "<agent-user-username>"
```
Expected: assignment succeeds. (If the agent runs as a generic Einstein user that cannot take permission sets in this org edition, note it and grant object access via the agent's assigned profile instead — report what was done.)

- [ ] **Step 4: Test in Builder's conversation preview**

Activate the agent. In the Agent Builder preview panel ask: "find me books about dune" → expect it to call Find Books and answer with imported records; then "add the book 'Test Driven Apex' by Kevin Poorman, ISBN 9781484263006, subject programming" → expect Create Book to run. Verify:
```bash
sf data query --query "SELECT Name, Author__c FROM Book__c WHERE ISBN__c = '9781484263006'"
```
Expected: 1 row.

- [ ] **Step 5: Retrieve the agent metadata into the repo**

```bash
sf project retrieve start --metadata Bot GenAiPlanner GenAiPlugin GenAiFunction --target-org devorg
```
If `GenAiPlanner` is not a known type on this API version, use `GenAiPlannerBundle` instead. Then inspect what landed:
```bash
git status --short -- force-app/main/default/bots force-app/main/default/genAi*
```

- [ ] **Step 6: Commit exactly the agent metadata (nothing else)**

```bash
git add force-app/main/default/bots force-app/main/default/genAiPlanners force-app/main/default/genAiPlugins force-app/main/default/genAiFunctions 2>/dev/null || true
git status --short --cached
git commit -m "feat: add Book Agent metadata with Book Management topic

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```
(Adjust paths to whatever the retrieve actually produced; verify with the staged status output that no untracked junk slipped in.)

Note: agent metadata (Bot type) may fail CI validation if the deploy user context differs — if `pr-validation.yml` fails on bot metadata in Task 8, add the bot folders to `.forceignore` with a comment, keep them in git for reference, and record the caveat in the PR description. The mentorship's deliverable — a working agent action on Book__c — is satisfied either way.

---

### Task 8: End-to-end pipeline proof

**Files:** none new (PR + merges only).

**Interfaces:**
- Consumes: everything above; branch protection from Task 1.

- [ ] **Step 1: Push and open the PR**

```bash
git push -u origin feature/book-pipeline
gh pr create -R Nekit1988/my-salesforce-dx-project \
  --base main --head feature/book-pipeline \
  --title "Book pipeline: Book__c + Open Library import + Agentforce action" \
  --body "$(cat <<'EOF'
Implements mentorship steps 5-8 and 10: Book__c object, Open Library named
credential + callout service, BookImportBatch with tests, Find_Books /
Create_Book flows, Book Agent metadata, plus the workflow-path fix and
baseline metadata that never made it to main.

Telegram bridge (step 9) intentionally deferred.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

- [ ] **Step 2: Watch validation pass**

```bash
gh pr checks --watch -R Nekit1988/my-salesforce-dx-project
```
Expected: `validate` check → pass. If it fails, read the run log (`gh run view --log-failed`), fix, push, re-watch.

- [ ] **Step 3: Merge and watch the deploy**

```bash
gh pr merge -R Nekit1988/my-salesforce-dx-project --merge
gh run list -R Nekit1988/my-salesforce-dx-project --workflow "Deploy to Main on Merge" --limit 1
gh run watch -R Nekit1988/my-salesforce-dx-project <run-id>
```
Expected: deploy workflow completes green.

- [ ] **Step 4: Final org verification (success criteria from the spec)**

```bash
sf data query --query "SELECT COUNT(Id) total FROM Book__c"
sf apex test run --test-level RunLocalTests --result-format human --wait 20
```
Expected: ≥ 50 books; all tests green. Agent behavior was verified in Task 7 Step 4.

- [ ] **Step 5: Save session notes to memory** (per the user's standing preference) and summarize: what shipped, what's deferred (Telegram), any caveats (e.g. bot metadata in .forceignore).
