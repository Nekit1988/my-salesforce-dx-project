List<OpenLibraryService.BookDTO> books = OpenLibraryService.searchBySubject('science_fiction', 5, 0);
System.debug(LoggingLevel.INFO, 'Fetched ' + books.size() + ' books; first: ' +
    (books.isEmpty() ? 'none' : books[0].title + ' / ' + books[0].isbn));
