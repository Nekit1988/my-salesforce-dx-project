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
    static void handlesMalformedDocsGracefully() {
        Test.setMock(HttpCalloutMock.class, new OpenLibraryMock(200, OpenLibraryMock.malformedBody()));

        Test.startTest();
        List<OpenLibraryService.BookDTO> books = OpenLibraryService.searchBySubject('science_fiction', 50, 0);
        Test.stopTest();

        Assert.areEqual(2, books.size(), 'null doc must be skipped without throwing');
        Assert.areEqual('Snow Crash', books[0].title);
        Assert.areEqual(
            '9780316769488',
            books[0].isbn,
            'scalar isbn string must be normalized and accepted'
        );
        Assert.areEqual('Neuromancer', books[1].title);
        Assert.areEqual('9780441569595', books[1].isbn);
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
