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

    private static List<BookDTO> parse(String jsonBody, String subject) {
        List<BookDTO> books = new List<BookDTO>();
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(jsonBody);
        List<Object> docs = (List<Object>) root.get('docs');
        if (docs == null) {
            return books;
        }
        for (Object docObj : docs) {
            if (!(docObj instanceof Map<String, Object>)) {
                continue; // malformed doc entry: skip
            }
            Map<String, Object> doc = (Map<String, Object>) docObj;
            String title = (String) doc.get('title');
            String isbn = pickIsbn(asList(doc.get('isbn')));
            if (String.isBlank(title) || isbn == null) {
                continue; // no ISBN means no upsert key: skip
            }
            BookDTO book = new BookDTO();
            book.title = title.abbreviate(80);
            book.isbn = isbn;
            book.subject = subject.abbreviate(255);
            List<Object> authors = asList(doc.get('author_name'));
            book.author = (authors == null || authors.isEmpty())
                ? null
                : ((String) authors[0]).abbreviate(255);
            books.add(book);
        }
        return books;
    }

    /**
     * Open Library sometimes returns a single scalar value instead of an array
     * for fields like isbn/author_name. Normalize both shapes to a List<Object>.
     */
    private static List<Object> asList(Object value) {
        if (value == null) {
            return null;
        }
        if (value instanceof List<Object>) {
            return (List<Object>) value;
        }
        if (value instanceof String) {
            return new List<Object>{ value };
        }
        return null;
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
