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
