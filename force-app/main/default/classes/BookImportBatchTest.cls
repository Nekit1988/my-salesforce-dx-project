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
    static void reRunUpdatesExistingBooksWithoutDuplicates() {
        // seed records as if a prior import ran; stale Name proves update-in-place
        insert new List<Book__c>{
            new Book__c(Name = 'Stale Title', ISBN__c = '9780441172719'),
            new Book__c(Name = 'Neuromancer', ISBN__c = '9780441569595')
        };
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(200, OpenLibraryMock.sampleBody()));
        BookImportBatch batch = new BookImportBatch('science_fiction', 50, 1);

        Test.startTest();
        batch.execute(null, new List<Integer>{ 0 });
        Test.stopTest();

        List<Book__c> books = [SELECT Name, ISBN__c FROM Book__c ORDER BY ISBN__c];
        Assert.areEqual(2, books.size(), 're-run must not duplicate');
        Assert.areEqual('Dune', books[0].Name, 'existing record must be updated in place');
        Assert.areEqual(2, batch.upserted, 'both matched records count as successful upserts');
        Assert.areEqual(0, batch.failed);
    }
}
